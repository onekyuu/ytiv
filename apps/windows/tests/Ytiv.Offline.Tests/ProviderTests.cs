using System.Net;
using System.Text;
using System.Text.Json;
using System.Web;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

public sealed class ProviderTests
{
    private sealed class Handler(params string[] replies) : HttpMessageHandler
    {
        public List<HttpRequestMessage> Calls { get; } = [];
        public List<string> Bodies { get; } = [];
        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Calls.Add(request);
            Bodies.Add(request.Content == null ? "" : await request.Content.ReadAsStringAsync(ct));
            return new(HttpStatusCode.OK) { Content = new StringContent(replies[Calls.Count - 1]) };
        }
    }

    [Fact]
    public async Task GoogleBrowserChecksScopeAndCallback()
    {
        var handler = new Handler("""{"access_token":"a","refresh_token":"r","expires_in":3600}""");
        using var client = new HttpClient(handler);
        using var loopback = new HttpClient(new HttpClientHandler { UseProxy = false });
        using var cancel = new CancellationTokenSource(TimeSpan.FromSeconds(10));
        string mode = "wrong";
        Task? reply = null;
        var auth = new GoogleAuth(client, "desktop", "", uri =>
        {
            var q = HttpUtility.ParseQueryString(uri.Query);
            Assert.Equal("accounts.google.com", uri.Host);
            Assert.Equal("https://www.googleapis.com/auth/calendar.calendarlist.readonly https://www.googleapis.com/auth/calendar.events.readonly", q["scope"]);
            Assert.Equal("S256", q["code_challenge_method"]);
            Assert.Equal("offline", q["access_type"]);
            var callback = new Uri(q["redirect_uri"]!);
            Assert.True(callback.IsLoopback);
            if (mode == "cancel") cancel.Cancel();
            else reply = loopback.GetStringAsync(callback + "?code=test&state=" + (mode == "wrong" ? "bad" : q["state"]));
        });
        await Assert.ThrowsAsync<ReconnectException>(() => auth.Connect(cancel.Token));
        await reply!;
        Assert.Empty(handler.Calls);
        mode = "ok";
        Assert.NotEmpty(await auth.Connect(cancel.Token));
        await reply!;
        Assert.Contains("code_verifier=", Assert.Single(handler.Bodies));
        mode = "cancel";
        await Assert.ThrowsAnyAsync<OperationCanceledException>(() => auth.Connect(cancel.Token));
        Assert.Single(handler.Calls);
    }

    private static string Sample(string name) =>
        File.ReadAllText(Path.Combine(AppContext.BaseDirectory, "fixtures", "calendars", name + ".json"));

    private static readonly DateTimeOffset Start = DateTimeOffset.Parse("2026-12-20T00:00:00Z");

    [Fact]
    public async Task GoogleExpandedPagesKeepOriginalIdentity()
    {
        var first = Sample("google").Replace("\"items\":", "\"nextPageToken\":\"page\",\"items\":");
        const string last = """
            {"items":[{"status":"cancelled"},{"start":{"date":"2026-12-20"}},{"endTimeUnspecified":true},
              {"id":"move","recurringEventId":"series","originalStartTime":{"dateTime":"2026-12-19T00:00:00Z"},
               "start":{"dateTime":"2026-12-20T01:00:00Z"},"end":{"dateTime":"2026-12-20T03:00:00Z"}}]}
            """;
        var handler = new Handler("""{"items":[],"nextPageToken":"more"}""",
            """{"items":[{"id":"a/b","summary":"old","summaryOverride":"学习"}]}""",
            first, last, last.Replace("01:00", "02:00"));
        var reader = new CalendarReader(new(handler));
        var calendar = Assert.Single(await reader.Catalog(Source.Google, "test"));
        Assert.Equal("学习", calendar.Name);
        var c = new Connection(Source.Google, Guid.NewGuid(), [calendar]);
        var items = await reader.Read(c, calendar, "test", Start);
        Assert.Equal(2, items.Length);
        Assert.Equal("#jp", items[0].Notes);
        Assert.Equal(Start.AddHours(1), items[1].Start);
        Assert.Equal(items[1].Id, Assert.Single(await reader.Read(c, calendar, "test", Start)).Id);
        Assert.Contains("minAccessRole=reader", handler.Calls[0].RequestUri!.Query);
        var page = handler.Calls[3].RequestUri!.AbsoluteUri;
        Assert.Contains("a%2Fb/events", page);
        Assert.Contains("singleEvents=true", page);
        Assert.Contains("pageToken=page", page);
    }

    [Fact]
    public async Task OutlookExceptionKeepsTailAndUtc()
    {
        var sample = Sample("outlook")
            .Replace("singleInstance", "exception")
            .Replace("\"subject\":", "\"seriesMasterId\":\"m\",\"originalStart\":\"2026-12-19T00:00:00Z\",\"subject\":")
            .Replace("#jp", new string('x', 500) + " #jp").Replace(".0000000", ".1234567");
        var handler = new Handler("""{"value":[{"name":"学习","id":"other"}]}""",
            """{"value":[{"isCancelled":true},{"isAllDay":true},{"type":"seriesMaster"}],"@odata.nextLink":"https://graph.microsoft.com/v1.0/next?$skip=1"}""",
            sample, """{"value":[],"@odata.nextLink":"https://graph.microsoft.com.invalid/v1.0/next"}""");
        var reader = new CalendarReader(new(handler));
        var calendar = Assert.Single(await reader.Catalog(Source.Outlook, "test"));
        var c = new Connection(Source.Outlook, Guid.NewGuid(), [calendar]);
        var item = Assert.Single(await reader.Read(c, calendar, "test", Start));
        Assert.Equal(Start.AddTicks(1234567), item.Start);
        Assert.EndsWith(" #jp", item.Notes);
        Assert.Contains("other/calendarView?", handler.Calls[1].RequestUri!.AbsoluteUri);
        Assert.Equal("?$skip=1", handler.Calls[2].RequestUri!.Query);
        Assert.All(handler.Calls, r => Assert.Contains("ImmutableId", r.Headers.ToString()));
        await Assert.ThrowsAsync<JsonException>(() => reader.Read(c, calendar, "test", Start));
        Assert.Equal(4, handler.Calls.Count);
    }

    private const string Schema = """
        {"properties":{"任务":{"id":"title","type":"title"},"时间":{"id":"when","type":"date"},
        "旧":{"id":"old","type":"date"},"备注":{"id":"memo","type":"rich_text"}}}
        """;

    [Fact]
    public async Task NotionSelectsSchemaByStableIds()
    {
        var handler = new Handler("""{"data_sources":[{"id":"1","name":"私人"},{"id":"2","name":"学习"}]}""",
            Schema, Schema.Replace("时间", "新名字"), Schema.Replace("when", "replacement"));
        var reader = new CalendarReader(new(handler));
        var sources = await reader.Catalog(Source.Notion, "test", "db");
        Assert.Equal(2, sources.Length);
        var selected = sources[1];
        var fields = await reader.FieldsFor(selected, "test");
        Assert.Equal("when", fields.Single(f => f.Name == "时间").Id);
        var mapping = new BindingIds("title", "when", "memo");
        await reader.Validate(selected, "test", mapping);
        await Assert.ThrowsAsync<ReselectException>(() => reader.Validate(selected, "test", mapping));
        Assert.All(handler.Calls.Skip(1), r => Assert.EndsWith("/data_sources/2", r.RequestUri!.AbsolutePath));
        Assert.All(handler.Calls, r => Assert.Equal(HttpMethod.Get, r.Method));
    }

    [Fact]
    public async Task NotionExplicitColumnsRejectIncompletePages()
    {
        var sample = Sample("notion").Replace("\r", "");
        var first = sample.Replace("2026-12-20T09", "2026-12-19T23")
            .Replace("false,\n  \"next_cursor\": null", "true,\n  \"next_cursor\": \"next\"");
        var page = JsonSerializer.Deserialize<JsonElement>(sample).GetProperty("results")[0].GetRawText();
        var last = JsonSerializer.Serialize(new { has_more = false, results = new[] {
            page.Replace("2026-12-20T09:00:00", "2026-12-20"),
            page.Replace("\"2026-12-20T10:00:00\"", "null"), page.Replace("false", "true")
        }.Select(s => JsonSerializer.Deserialize<JsonElement>(s)) });
        var handler = new Handler(Schema, first, last, Schema,
            """{"results":[],"has_more":false,"request_status":{"type":"incomplete"}}""");
        var reader = new CalendarReader(new(handler));
        var resource = new Resource("two", "学习");
        var c = new Connection(Source.Notion, Guid.NewGuid(), [resource], "db", new("title", "when", "memo"));
        var item = Assert.Single(await reader.Read(c, resource, "test", Start));
        Assert.True(item.Start < Start);
        Assert.Equal("#jp", item.Notes);
        Assert.Equal("2026-12-01", handler.Calls[1].Headers.GetValues("Notion-Version").Single());
        Assert.Equal(["title","when","memo"], HttpUtility.ParseQueryString(handler.Calls[1].RequestUri!.Query).GetValues("filter_properties")!);
        Assert.Contains("\"is_not_empty\":true", handler.Bodies[1]);
        Assert.Contains("\"start_cursor\":\"next\"", handler.Bodies[2]);
        await Assert.ThrowsAsync<JsonException>(() => reader.Read(c, resource, "test", Start));
    }

    [Fact]
    public async Task SharedIntervalsRejectAmbiguousTimesAndBoundaries()
    {
        var expected = JsonSerializer.Deserialize<JsonElement>(Sample("expected"));
        var resource = new Resource("one", expected.GetProperty("calendarName").GetString()!);
        var id = Guid.NewGuid();
        var keys = new HashSet<string>();
        foreach (var source in Enum.GetValues<Source>())
        {
            var name = source.ToString().ToLowerInvariant();
            var sample = Sample(name);
            var reader = new CalendarReader(new(new Handler(source == Source.Notion ? [Schema, sample] : [sample])));
            var c = new Connection(source, id, [resource], "db", new("title", "when", "memo"));
            var item = Assert.Single(await reader.Read(c, resource, "test", Start));
            Assert.Equal(expected.GetProperty("title").GetString(), item.Title);
            Assert.Equal(expected.GetProperty("notes").GetString(), item.Notes);
            Assert.Equal(expected.GetProperty("start").GetDateTimeOffset(), item.Start);
            Assert.Equal(expected.GetProperty("end").GetDateTimeOffset(), item.End);
            Assert.Contains(expected.GetProperty("instances").GetProperty(name).GetString()!, item.Id);
            Assert.True(keys.Add(item.Id));
        }
        var google = Sample("google");
        var api = new CalendarReader(new(new Handler(google, google)));
        var g = new Connection(Source.Google, id, [resource]);
        Assert.Empty(await api.Read(g, resource, "test", Start.AddHours(1)));
        Assert.Empty(await api.Read(g, resource, "test", Start.AddDays(-7)));
    }

    [Theory]
    [InlineData("America/New_York", "2026-11-01T01:30:00")]
    [InlineData("America/New_York", "2026-03-08T02:30:00")]
    [InlineData("Unknown/City", "2026-12-20T09:00:00")]
    [InlineData("", "2026-12-20T09:00:00")]
    public async Task SharedIntervalsSkipInvalidZones(string zone, string time)
    {
        var data = Sample("notion").Replace("Asia/Tokyo", zone).Replace("2026-12-20T09:00:00", time);
        var resource = new Resource("one", "学习");
        var c = new Connection(Source.Notion, Guid.NewGuid(), [resource], "db", new("title", "when", null));
        var reader = new CalendarReader(new(new Handler(Schema, data)));
        Assert.Empty(await reader.Read(c, resource, "test", DateTimeOffset.Parse(time + "Z")));
    }

    [Fact]
    public async Task SwitchGoogleRefreshRetainsAndRotates()
    {
        var handler = new Handler("""{"access_token":"first","expires_in":3600}""",
            """{"access_token":"next","refresh_token":"new","expires_in":3600}""");
        var auth = new GoogleAuth(new(handler), "desktop", "", _ => Assert.Fail());
        var first = await auth.Silent("previous"u8.ToArray(), false, default);
        Assert.Equal("first", first.Token);
        Assert.Equal("previous", Encoding.UTF8.GetString(first.Cache));
        var again = await auth.Silent(first.Cache, false, default);
        Assert.Single(handler.Calls);
        var next = await auth.Silent(again.Cache, true, default);
        Assert.Equal("new", Encoding.UTF8.GetString(next.Cache));
        Assert.Contains("grant_type=refresh_token", handler.Bodies.Last());
    }

    [Fact]
    public async Task ContractVisibleTextAndBrokenContinuation()
    {
        var sample = Sample("google").Replace("<b>#jp</b>", "intro<br><b>#jp</b><span hidden>#other</span>");
        var handler = new Handler(sample, """{"items":[],"nextPageToken":5}""");
        var reader = new CalendarReader(new(handler));
        var resource = new Resource("one", "学习");
        var choice = new Connection(Source.Google, Guid.NewGuid(), [resource]);
        var item = Assert.Single(await reader.Read(choice, resource, "test", Start));
        Assert.Equal("intro #jp", item.Notes);
        await Assert.ThrowsAsync<JsonException>(() => reader.Read(choice, resource, "test", Start));
    }

    [Theory]
    [InlineData(Source.Google)]
    [InlineData(Source.Outlook)]
    public async Task OnlyVisibleHtmlCanTriggerFocus(Source source)
    {
        const string html = "<span style='display:none'>#jp</span>" +
            "<div style='color:red; VISIBILITY: Hidden !important'><b>#private</b></div>" +
            "<span style='display:inline'>#work</span>";
        var sample = source == Source.Google
            ? Sample("google").Replace("<b>#jp</b>", html)
            : Sample("outlook").Replace("\"text\"", "\"html\"").Replace("#jp", html);
        var reader = new CalendarReader(new(new Handler(sample)));
        var calendar = new Resource("one", "其他");
        var c = new Connection(source, Guid.NewGuid(), [calendar]);
        var item = Assert.Single(await reader.Read(c, calendar, "test", Start));
        Assert.Equal("#work", item.Notes);
        var profile = new Ytiv.Core.FocusProfile("jp", "学习") { Tags = ["#jp"] };
        Assert.Null(new Ytiv.Core.FocusSchedule().Evaluate([item], [profile], Start).Current);
    }
}
