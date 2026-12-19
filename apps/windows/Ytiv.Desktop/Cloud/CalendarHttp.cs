using System.Net;
using System.Net.Http;
using System.Text.Json;

namespace Ytiv.Desktop.Cloud;

public sealed partial class CalendarReader
{
    private static string Escape(string s) => Uri.EscapeDataString(s);

    private async Task<JsonElement> Send(Source source, string token, string url, CancellationToken ct,
        HttpContent? body = null)
    {
        using var request = new HttpRequestMessage(body == null ? HttpMethod.Get : HttpMethod.Post, url);
        request.Content = body;
        if (source == Source.Notion) request.Headers.Add("Notion-Version", "2026-12-01");
        request.Headers.Authorization = new("Bearer", token);
        if (source == Source.Outlook)
            request.Headers.Add("Prefer", "outlook.timezone=\"UTC\", IdType=\"ImmutableId\"");
        using var response = await http.SendAsync(request, ct);
        var text = await response.Content.ReadAsStringAsync(ct);
        if (response.StatusCode == HttpStatusCode.Unauthorized) throw new ReconnectException();
        if (response.StatusCode is HttpStatusCode.Forbidden or HttpStatusCode.NotFound &&
            !(source == Source.Google && text.Contains("rateLimitExceeded", StringComparison.OrdinalIgnoreCase)))
            throw new ReselectException();
        if (!response.IsSuccessStatusCode)
        {
            var after = response.Headers.RetryAfter;
            throw new RetryException(after?.Delta ?? (after?.Date - DateTimeOffset.UtcNow));
        }
        return JsonSerializer.Deserialize<JsonElement>(text);
    }

    private async Task<List<JsonElement>> Pages(Source source, string token, string url, CancellationToken ct)
    {
        var items = new List<JsonElement>();
        var seen = new HashSet<string>();
        string? next = url;
        while (next != null)
        {
            if (!seen.Add(next)) throw new JsonException();
            var page = await Send(source, token, next, ct);
            if (source == Source.Outlook)
            {
                items.AddRange(page.Field("value").EnumerateArray());
                next = page.TryGetProperty("@odata.nextLink", out _) ? page.Required("@odata.nextLink") : null;
                if (next != null && (!Uri.TryCreate(next, UriKind.Absolute, out var uri) ||
                    uri.Scheme != "https" || uri.Host != "graph.microsoft.com" || !uri.IsDefaultPort || uri.UserInfo != ""))
                    throw new JsonException();
                continue;
            }
            items.AddRange(page.Field("items").EnumerateArray());
            next = page.TryGetProperty("nextPageToken", out _)
                ? url + "&pageToken=" + Escape(page.Required("nextPageToken")) : null;
        }
        return items;
    }
}
