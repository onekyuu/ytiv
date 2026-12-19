namespace Ytiv.Offline.Tests;

public sealed class OfflineEnvironment : IDisposable
{
    public DirectoryInfo Config { get; } = Directory.CreateTempSubdirectory("ytiv-tests-");

    public TestClock Clock { get; } = new();

    public HttpClient Calendars { get; } = new(new CalendarHandler())
    {
        BaseAddress = new Uri("https://calendar.invalid/")
    };

    public void Dispose()
    {
        Calendars.Dispose();
        Config.Delete(recursive: true);
    }

    private sealed class CalendarHandler : HttpMessageHandler
    {
        protected override Task<HttpResponseMessage> SendAsync(
            HttpRequestMessage request, CancellationToken cancellationToken)
        {
            cancellationToken.ThrowIfCancellationRequested();
            var file = request.RequestUri?.AbsoluteUri switch
            {
                "https://calendar.invalid/google" => "google.json",
                "https://calendar.invalid/outlook" => "outlook.json",
                "https://calendar.invalid/notion" => "notion.json",
                _ => throw new InvalidOperationException("未配置的离线请求")
            };
            if (request.Method != HttpMethod.Get)
                throw new InvalidOperationException("仅支持离线读取");

            var path = Path.Combine(AppContext.BaseDirectory, "fixtures", "calendars", file);
            return Task.FromResult(new HttpResponseMessage
            {
                Content = new StringContent(File.ReadAllText(path), System.Text.Encoding.UTF8, "application/json")
            });
        }
    }
}

public sealed class TestClock : Ytiv.Desktop.IClock
{
    public DateTimeOffset UtcNow { get; set; } = DateTimeOffset.UnixEpoch;
    public TimeSpan Elapsed { get; private set; }

    public void Advance(TimeSpan duration)
    {
        ArgumentOutOfRangeException.ThrowIfLessThan(duration, TimeSpan.Zero);
        UtcNow += duration;
        Elapsed += duration;
    }
}
