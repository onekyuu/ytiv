using System.Globalization;
using System.Text.Json;
using System.Text.RegularExpressions;
using System.Xml;
using Ytiv.Core;

namespace Ytiv.Desktop.Cloud;

// Only consume instances expanded by REPORT. A recurrence master is not a single event.
internal static class CalDavEvents
{
    private sealed record Field(string Value, string? Zone)
    {
        public DateTimeOffset? Instant()
        {
            if (!DateTime.TryParseExact(Value.TrimEnd('Z'), "yyyyMMdd'T'HHmmss", CultureInfo.InvariantCulture,
                DateTimeStyles.None, out var time)) return null;
            if (Value.EndsWith('Z')) return new DateTimeOffset(time, TimeSpan.Zero);
            if (Zone == null || !TimeZoneInfo.TryFindSystemTimeZoneById(Zone, out var tz) ||
                tz.IsAmbiguousTime(time) || tz.IsInvalidTime(time)) return null;
            return TimeZoneInfo.ConvertTimeToUtc(time, tz);
        }

        public string Text => Regex.Replace(Value, @"\\(.)", m => m.Groups[1].Value is "n" or "N" ? "\n" : m.Groups[1].Value);
    }

    public static IEnumerable<FocusEvent> Read(string body, Resource resource, Guid id)
    {
        var lines = Regex.Replace(body, @"\r?\n[ \t]", "").Split(['\n','\r'], StringSplitOptions.RemoveEmptyEntries);
        if (lines.FirstOrDefault()?.ToUpperInvariant() != "BEGIN:VCALENDAR" ||
            lines.LastOrDefault()?.ToUpperInvariant() != "END:VCALENDAR") throw new InvalidOperationException();
        var stack = new Stack<string>();
        var fields = new Dictionary<string, Field>();
        bool found = false;
        foreach (var line in lines)
        {
            var colon = line.IndexOf(':');
            if (colon <= 0) throw new InvalidOperationException();
            var parts = line[..colon].Split(';');
            var key = parts[0].ToUpperInvariant();
            var value = line[(colon + 1)..];
            if (key == "BEGIN")
            {
                stack.Push(value.ToUpperInvariant());
                if (stack.Count == 2 && stack.Peek() == "VEVENT")
                {
                    fields.Clear();
                    found = true;
                }
            }
            else if (key == "END")
            {
                if (stack.Pop() != value.ToUpperInvariant()) throw new InvalidOperationException();
                if (stack.Count == 1 && value.ToUpperInvariant() == "VEVENT" &&
                    Event(fields, resource, id) is { } item) yield return item;
            }
            else if (stack.Count == 2 && stack.Peek() == "VEVENT")
            {
                var tz = parts.Skip(1).FirstOrDefault(x => x.StartsWith("TZID=", StringComparison.OrdinalIgnoreCase));
                fields[key] = new(value, tz?[5..].Trim('"'));
            }
        }
        if (!found || stack.Count != 0) throw new InvalidOperationException();
    }

    private static FocusEvent? Event(Dictionary<string, Field> fields, Resource resource, Guid id)
    {
        if (fields.GetValueOrDefault("STATUS")?.Value.ToUpperInvariant() == "CANCELLED" ||
            fields.GetValueOrDefault("DTSTART")?.Instant() is not { } start) return null;
        if (fields.ContainsKey("RRULE") || fields.ContainsKey("RDATE") ||
            fields.GetValueOrDefault("UID")?.Value is not { Length: > 0 } uid) throw new InvalidOperationException();
        var original = fields.GetValueOrDefault("RECURRENCE-ID");
        var occurrence = original?.Instant();
        if (original != null && occurrence == null) return null;
        var end = fields.GetValueOrDefault("DTEND")?.Instant();
        if (!fields.ContainsKey("DTEND") && fields.GetValueOrDefault("DURATION") is { } duration)
        {
            try
            {
                var span = duration.Value.EndsWith('W') && duration.Value.StartsWith('P')
                    ? TimeSpan.FromDays(7d * int.Parse(duration.Value[1..^1], CultureInfo.InvariantCulture))
                    : XmlConvert.ToTimeSpan(duration.Value);
                end = start.Add(span);
            }
            catch (Exception e) when (e is FormatException or OverflowException or ArgumentOutOfRangeException) { return null; }
        }
        if (end == null || end <= start) return null;
        var key = JsonSerializer.Serialize(new { id, resource = resource.Id, uid, occurrence });
        return new(key, start, end.Value, resource.Name, fields.GetValueOrDefault("SUMMARY")?.Text ?? "",
            fields.GetValueOrDefault("DESCRIPTION")?.Text ?? "");
    }
}
