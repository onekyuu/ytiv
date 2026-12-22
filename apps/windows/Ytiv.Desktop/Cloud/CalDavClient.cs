using System.Net;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Xml;
using System.Xml.Linq;
using Ytiv.Core;

namespace Ytiv.Desktop.Cloud;

public sealed class CalDavAccount
{
    public Uri Server { get; }
    public string Username { get; }
    public string Password { get; }

    // The marker keeps a CalDAV vault entry from being used as a Google refresh token.
    public Access Authorize() => new("", [0, .. JsonSerializer.SerializeToUtf8Bytes(new[] { Server.AbsoluteUri, Username, Password })]);

    public static CalDavAccount Restore(byte[] cache)
    {
        if (cache is not [0, ..]) throw new ReconnectException();
        try
        {
            var fields = JsonSerializer.Deserialize<string[]>(cache.AsSpan(1));
            if (fields is not [string server, string user, string password]) throw new ReconnectException();
            return new(server, user, password);
        }
        catch (Exception ex) when (ex is JsonException or ArgumentException) { throw new ReconnectException(); }
    }

    public CalDavAccount(string server, string username, string password)
    {
        if (!Uri.TryCreate(server.Trim(), UriKind.Absolute, out var uri) || !Valid(uri) ||
            string.IsNullOrWhiteSpace(username) || string.IsNullOrEmpty(password))
            throw new ArgumentException("请填写 HTTPS 日历地址、用户名和专用密码。");
        Server = uri;
        Username = username;
        Password = password;
    }

    private static bool Valid(Uri uri) => uri.Scheme == "https" && uri.Host.Length > 0 &&
        uri.UserInfo == "" && uri.Query == "" && uri.Fragment == "";

    public Uri Resolve(string href, Uri parent)
    {
        if (string.IsNullOrWhiteSpace(href) || !Uri.TryCreate(parent, href, out var url) ||
            !Valid(url) || url.Authority != Server.Authority) throw new InvalidOperationException();
        return url;
    }
}

public sealed class CalDavClient : IDisposable
{
    private static readonly XNamespace Dav = "DAV:";
    private static readonly XNamespace Cal = "urn:ietf:params:xml:ns:caldav";
    private readonly CalDavAccount account;
    private readonly HttpClient http;
    internal sealed record DirectorySnapshot(Resource[] Resources, IReadOnlyDictionary<string, Uri> Urls);
    internal DirectorySnapshot? Directory { get; set; }

    public CalDavClient(CalDavAccount account, HttpMessageHandler? handler = null)
    {
        this.account = account;
        if (handler == null)
        {
            var credentials = new CredentialCache();
            var origin = new Uri(account.Server, "/");
            var credential = new NetworkCredential(account.Username, account.Password);
            credentials.Add(origin, "Basic", credential);
            credentials.Add(origin, "Digest", credential);
            handler = new HttpClientHandler { Credentials = credentials, AllowAutoRedirect = false, UseCookies = false };
        }
        http = new HttpClient(handler) { Timeout = TimeSpan.FromSeconds(15), MaxResponseContentBufferSize = 8 * 1024 * 1024 };
    }

    public void Dispose() => http.Dispose();

    public async Task<FocusEvent[]> Events(Resource resource, Guid id, DateTimeOffset from, CancellationToken ct = default)
    {
        if (Directory == null || !Directory.Urls.TryGetValue(resource.Id, out var url)) throw new ReselectException();
        var end = from.AddDays(7);
        var range = FormattableString.Invariant($"start=\"{from.UtcDateTime:yyyyMMddTHHmmssZ}\" end=\"{end.UtcDateTime:yyyyMMddTHHmmssZ}\"");
        var query = $"""
            <c:calendar-query xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav">
            <d:prop><c:calendar-data><c:expand {range}/></c:calendar-data></d:prop>
            <c:filter><c:comp-filter name="VCALENDAR"><c:comp-filter name="VEVENT">
            <c:time-range {range}/></c:comp-filter></c:comp-filter></c:filter></c:calendar-query>
            """;
        var rows = await Request(account.Resolve(url.AbsoluteUri, account.Server), 1, ct, query).ConfigureAwait(false);
        var result = new List<FocusEvent>();
        foreach (var row in rows)
        {
            ct.ThrowIfCancellationRequested();
            var body = row.Get(Cal + "calendar-data")?.Value ?? throw new InvalidOperationException();
            result.AddRange(CalDavEvents.Read(body, resource, id));
        }
        return result.Where(e => e.Start < end && e.End > from).DistinctBy(e => e.Id).ToArray();
    }

    private const string Properties = """
        <d:propfind xmlns:d="DAV:" xmlns:c="urn:ietf:params:xml:ns:caldav"><d:prop>
        <d:current-user-principal/><c:calendar-home-set/><d:resourcetype/>
        <d:displayname/><c:supported-calendar-component-set/>
        </d:prop></d:propfind>
        """;

    private sealed record Row(Uri Url, XElement[] Properties)
    {
        public XElement? Get(XName name) => Properties.FirstOrDefault(e => e.Name == name);
    }

    private async Task<Row[]> Request(Uri url, int depth, CancellationToken ct, string? report = null)
    {
        for (int hop = 0; hop < 5; hop++)
        {
            using var request = new HttpRequestMessage(new HttpMethod(report == null ? "PROPFIND" : "REPORT"), url);
            request.Headers.Add("Depth", depth.ToString());
            request.Content = new StringContent(report ?? Properties, Encoding.UTF8, "application/xml");
            using var response = await http.SendAsync(request, ct).ConfigureAwait(false);
            int status = (int)response.StatusCode;
            if (status is 301 or 302 or 307 or 308 && response.Headers.Location is { } next)
            {
                url = account.Resolve(next.OriginalString, url);
                continue;
            }
            if (status == 401) throw new ReconnectException();
            if (status is 404 or 405 && report == null && url.AbsolutePath == "/.well-known/caldav" &&
                account.Server.AbsolutePath == "/")
            {
                url = account.Server;
                continue;
            }
            if (status is 403 or 404 or 410) throw new ReselectException();
            if (status is 408 or 429 or >= 500)
            {
                var retry = response.Headers.RetryAfter;
                throw new RetryException(retry?.Delta ?? retry?.Date - DateTimeOffset.UtcNow);
            }
            if (status != 207) throw new InvalidOperationException();
            using var stream = await response.Content.ReadAsStreamAsync(ct);
            using var reader = XmlReader.Create(stream, new XmlReaderSettings { DtdProcessing = DtdProcessing.Prohibit, XmlResolver = null });
            XElement root;
            try { root = XElement.Load(reader, LoadOptions.PreserveWhitespace); }
            catch (XmlException) { throw new InvalidOperationException(); }
            if (root.Name != Dav + "multistatus" || root.Element(Dav + "error") != null) throw new InvalidOperationException();
            var rows = new List<Row>();
            foreach (var row in root.Elements(Dav + "response"))
            {
                if (row.Element(Dav + "status") is { } statusLine)
                {
                    var code = statusLine.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries).ElementAtOrDefault(1);
                    if (report == null && depth == 1 && code is "403" or "404" or "410") continue;
                    throw new InvalidOperationException();
                }
                var props = row.Elements(Dav + "propstat")
                    .Where(p => p.Element(Dav + "status")?.Value.Split(' ', StringSplitOptions.RemoveEmptyEntries)
                        .ElementAtOrDefault(1) == "200")
                    .Elements(Dav + "prop").Elements().ToArray();
                if (props.Length == 0) throw new InvalidOperationException();
                rows.Add(new Row(account.Resolve(row.Element(Dav + "href")?.Value ?? "", url), props));
            }
            return rows.ToArray();
        }
        throw new InvalidOperationException();
    }

    private static bool Calendar(Row row) => row.Get(Dav + "resourcetype")?.Element(Cal + "calendar") != null;

    public async Task<Resource[]> Calendars(CancellationToken ct = default)
    {
        if (Directory != null) return Directory.Resources;
        var server = account.Server;
        var entryPoint = server.AbsolutePath == "/" ? new Uri(server, "/.well-known/caldav") : server;
        var rows = await Request(entryPoint, 0, ct);
        var row = rows.First();
        if (!Calendar(row))
        {
            if (row.Get(Cal + "calendar-home-set") == null &&
                row.Get(Dav + "current-user-principal")?.Element(Dav + "href")?.Value is { } principal)
                row = (await Request(account.Resolve(principal, row.Url), 0, ct)).First();
            var home = row.Get(Cal + "calendar-home-set")?.Element(Dav + "href")?.Value;
            rows = await Request(home == null ? row.Url : account.Resolve(home, row.Url), 1, ct);
        }
        var collections = new Dictionary<string, Uri>();
        var result = new List<Resource>();
        foreach (var entry in rows.Where(Calendar))
        {
            if (entry.Get(Cal + "supported-calendar-component-set") is { } components &&
                !components.Elements(Cal + "comp").Any(e => (string?)e.Attribute("name") == "VEVENT")) continue;
            var id = Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(entry.Url.AbsoluteUri)));
            if (!collections.TryAdd(id, entry.Url)) continue;
            var name = entry.Get(Dav + "displayname")?.Value;
            result.Add(new(id, string.IsNullOrEmpty(name) ? Uri.UnescapeDataString(entry.Url.Segments.Last().TrimEnd('/')) : name));
        }
        Directory = new(result.ToArray(), collections);
        return Directory.Resources;
    }
}
