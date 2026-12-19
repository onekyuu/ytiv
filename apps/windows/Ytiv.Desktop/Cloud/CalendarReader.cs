using System.Globalization;
using System.Net.Http;
using System.Text.Json;
using AngleSharp.Html.Parser;
using Ytiv.Core;

namespace Ytiv.Desktop.Cloud;

public sealed partial class CalendarReader(HttpClient http)
{
    private const string Graph = "https://graph.microsoft.com/v1.0/me/calendars";
    private const string Google = "https://www.googleapis.com/calendar/v3/";
    public async Task<Resource[]> Catalog(Source source, string token, string database = "", CancellationToken ct = default)
    {
        if (source == Source.Notion)
        {
            var db = await Send(source, token, Notion + "databases/" + Escape(database), ct);
            return db.Field("data_sources").EnumerateArray()
                .Select(e => new Resource(e.Required("id"), e.Required("name"))).ToArray();
        }
        if (source == Source.Outlook)
            return (await Pages(source, token, Graph, ct))
                .Select(e => new Resource(e.Required("id"), e.Required("name"))).ToArray();
        if (source != Source.Google) throw new NotSupportedException();
        var items = await Pages(source, token, Google + "users/me/calendarList?minAccessRole=reader", ct);
        return items.Select(e => new Resource(e.Required("id"), e.Text("summaryOverride") ?? e.Required("summary"))).ToArray();
    }

    private static string Utc(DateTimeOffset time) => Escape(time.UtcDateTime.ToString("O", CultureInfo.InvariantCulture));

    public async Task<FocusEvent[]> Read(Connection connection, Resource resource, string token, DateTimeOffset from, CancellationToken ct = default)
    {
        using var round = CancellationTokenSource.CreateLinkedTokenSource(ct);
        round.CancelAfter(TimeSpan.FromSeconds(120));
        var events = await ReadAll(connection, resource, token, from, round.Token);
        return events.Where(e => e.Start < from.AddDays(7) && e.End > from).DistinctBy(e => e.Id).ToArray();
    }

    private async Task<FocusEvent[]> ReadAll(Connection connection, Resource resource, string token,
        DateTimeOffset from, CancellationToken ct)
    {
        if (connection.Source == Source.Notion)
            return await Query(connection, resource, token, ct);
        if (connection.Source == Source.Outlook)
        {
            var view = Graph + $"/{Escape(resource.Id)}/calendarView?startDateTime={Utc(from)}&endDateTime={Utc(from.AddDays(7))}";
            return (await Pages(connection.Source, token, view, ct))
                .Select(e => GraphEvent(connection, resource, e)).OfType<FocusEvent>().ToArray();
        }
        if (connection.Source != Source.Google) throw new NotSupportedException();
        var url = Google + $"calendars/{Escape(resource.Id)}/events?singleEvents=true&showDeleted=false&timeZone=UTC" +
            $"&timeMin={Utc(from)}&timeMax={Utc(from.AddDays(7))}";
        var items = await Pages(connection.Source, token, url, ct);
        var result = new List<FocusEvent>();
        foreach (var e in items)
        {
            if (e.Text("status") == "cancelled" || e.Flag("endTimeUnspecified") ||
                e.Field("start").Text("date") != null) continue;
            if (Instant(e.Field("start")) is not { } start || Instant(e.Field("end")) is not { } end) continue;
            var instance = e.Text("recurringEventId") is { } series
                ? new[] { series, Utc(Instant(e.Field("originalStartTime")) ?? throw new JsonException()) }
                : [e.Required("id")];
            if (end > start)
                result.Add(new(Key(connection, resource, instance), start, end, resource.Name,
                    e.Text("summary") ?? "", Visible(e.Text("description"))));
        }
        return result.ToArray();
    }

    private static string Key(Connection c, Resource r, string[] instance) =>
        JsonSerializer.Serialize(new { c.Source, c.Id, Resource = r.Id, instance });

    private static DateTimeOffset? Instant(JsonElement e) => Parse(e.Required("dateTime"), e.Text("timeZone"));

    private static DateTimeOffset? Parse(string value, string? zone = null)
    {
        if (value.Length < 16 || value[10] != 'T') return null;
        if (value.EndsWith('Z') || value.AsSpan(11).ContainsAny('+', '-'))
            return DateTimeOffset.TryParse(value, CultureInfo.InvariantCulture, DateTimeStyles.AdjustToUniversal,
                out var instant) ? instant : null;
        if (string.IsNullOrEmpty(zone) || !DateTime.TryParseExact(value,
            ["yyyy-MM-dd'T'HH:mm:ss.FFFFFFF", "yyyy-MM-dd'T'HH:mm"], CultureInfo.InvariantCulture,
            DateTimeStyles.None, out var local)) return null;
        if (!TimeZoneInfo.TryFindSystemTimeZoneById(zone, out var tz) ||
            tz.IsAmbiguousTime(local) || tz.IsInvalidTime(local)) return null;
        return TimeZoneInfo.ConvertTimeToUtc(local, tz);
    }

    private static string Visible(string? html)
    {
        if (string.IsNullOrEmpty(html)) return "";
        using var document = new HtmlParser().ParseDocument(html);
        foreach (var node in document.QuerySelectorAll("script,style,template,[hidden]")) node.Remove();
        foreach (var node in document.QuerySelectorAll("[style]"))
            if (HiddenByInlineStyle(node.GetAttribute("style")!)) node.Remove();
        foreach (var node in document.QuerySelectorAll("br,p,div,li,tr,h1,h2,h3,h4,h5,h6"))
            node.Parent?.InsertBefore(document.CreateTextNode(" "), node);
        return document.Body?.TextContent.Trim() ?? "";
    }

    // 日历正文在本地解析，不加载远程样式或运行脚本。
    private static bool HiddenByInlineStyle(string style)
    {
        var display = (Hidden: false, Important: false);
        var visibility = (Hidden: false, Important: false);
        foreach (var declaration in style.Split(';', StringSplitOptions.RemoveEmptyEntries))
        {
            var parts = declaration.Split(':', 2, StringSplitOptions.TrimEntries);
            if (parts.Length != 2) continue;
            var value = parts[1].Split('!', 2, StringSplitOptions.TrimEntries);
            var important = value.Length == 2 && value[1].Equals("important", StringComparison.OrdinalIgnoreCase);
            switch (parts[0].ToLowerInvariant())
            {
                case "display" when important || !display.Important:
                    display = (value[0].Equals("none", StringComparison.OrdinalIgnoreCase), important);
                    break;
                case "visibility" when important || !visibility.Important:
                    visibility = (value[0].ToLowerInvariant() is "hidden" or "collapse", important);
                    break;
            }
        }
        return display.Hidden || visibility.Hidden;
    }

    private static FocusEvent? GraphEvent(Connection connection, Resource resource, JsonElement e)
    {
        if (e.Flag("isCancelled") || e.Flag("isAllDay") || e.Text("type") == "seriesMaster") return null;
        if (Instant(e.Field("start")) is not { } start || Instant(e.Field("end")) is not { } end) return null;
        var instance = e.Text("type") is "exception" or "occurrence"
            ? new[] { e.Required("seriesMasterId"), Utc(Parse(e.Required("originalStart")) ?? throw new JsonException()) }
            : [e.Required("id")];
        var notes = "";
        if (e.TryGetProperty("body", out var body))
        {
            notes = body.Text("content") ?? "";
            if (string.Equals(body.Text("contentType"), "html", StringComparison.OrdinalIgnoreCase))
                notes = Visible(notes);
        }
        return end <= start ? null : new(Key(connection, resource, instance), start, end, resource.Name,
            e.Text("subject") ?? "", notes);
    }
}
