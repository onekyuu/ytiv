using System.Net;
using System.Net.Http;
using System.Text.Json;

namespace Ytiv.Desktop.Cloud;

public sealed partial class CalendarReader
{
    private static string Escape(string s) => Uri.EscapeDataString(s);

    private async Task<JsonElement> Send(string token, string url, CancellationToken ct)
    {
        using var request = new HttpRequestMessage(HttpMethod.Get, url);
        request.Headers.Authorization = new("Bearer", token);
        using var response = await http.SendAsync(request, ct);
        var text = await response.Content.ReadAsStringAsync(ct);
        if (response.StatusCode == HttpStatusCode.Unauthorized) throw new ReconnectException();
        if (response.StatusCode is HttpStatusCode.Forbidden or HttpStatusCode.NotFound &&
            !text.Contains("rateLimitExceeded", StringComparison.OrdinalIgnoreCase))
            throw new ReselectException();
        if (!response.IsSuccessStatusCode)
        {
            var after = response.Headers.RetryAfter;
            throw new RetryException(after?.Delta ?? (after?.Date - DateTimeOffset.UtcNow));
        }
        return JsonSerializer.Deserialize<JsonElement>(text);
    }

    private async Task<List<JsonElement>> Pages(string token, string url, CancellationToken ct)
    {
        var items = new List<JsonElement>();
        var seen = new HashSet<string>();
        string? next = url;
        while (next != null)
        {
            if (!seen.Add(next)) throw new JsonException();
            var page = await Send(token, next, ct);
            items.AddRange(page.Field("items").EnumerateArray());
            next = page.TryGetProperty("nextPageToken", out _)
                ? url + "&pageToken=" + Escape(page.Required("nextPageToken")) : null;
        }
        return items;
    }
}
