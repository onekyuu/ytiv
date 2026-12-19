using System.Text.Json;

namespace Ytiv.Offline.Tests;

public class OfflineEnvironmentTests
{
    [Fact]
    public void ConfigIsPrivateToEachRunAndRemovedOnDispose()
    {
        using var other = new OfflineEnvironment();
        string path;
        using (var run = new OfflineEnvironment())
        {
            path = Path.Combine(run.Config.FullName, "settings.json");
            File.WriteAllText(path, "{}");
            Assert.False(File.Exists(Path.Combine(other.Config.FullName, "settings.json")));
        }
        Assert.False(File.Exists(path));
        Assert.True(Directory.Exists(other.Config.FullName));
    }

    [Fact]
    public void ClockAdvancesWithoutSleeping()
    {
        using var run = new OfflineEnvironment();
        var start = run.Clock.UtcNow;
        run.Clock.Advance(TimeSpan.FromSeconds(29));
        Assert.Equal(start.AddSeconds(29), run.Clock.UtcNow);
        Assert.Equal(TimeSpan.FromSeconds(29), run.Clock.Elapsed);
    }

    [Fact]
    public void WallClockChangeDoesNotExtendElapsedTime()
    {
        using var run = new OfflineEnvironment();
        run.Clock.Advance(TimeSpan.FromSeconds(30));
        run.Clock.UtcNow = DateTimeOffset.UnixEpoch.AddHours(-1);
        Assert.Equal(TimeSpan.FromSeconds(30), run.Clock.Elapsed);
    }

    [Fact]
    public async Task UnconfiguredAuthorizationNeverLeavesTheHandler()
    {
        using var run = new OfflineEnvironment();
        await Assert.ThrowsAsync<InvalidOperationException>(
            () => run.Calendars.PostAsync("https://auth.invalid/token", null));
    }

    [Theory]
    [InlineData("google", "items")]
    [InlineData("outlook", "value")]
    [InlineData("notion", "results")]
    public async Task CalendarResponsesMatchSharedInstances(string provider, string collection)
    {
        using var run = new OfflineEnvironment();
        var expected = File.ReadAllBytes(Path.Combine(
            AppContext.BaseDirectory, "fixtures", "calendars", "expected.json"));
        using var reference = JsonDocument.Parse(expected);
        await using var stream = await run.Calendars.GetStreamAsync(provider);
        using var response = await JsonDocument.ParseAsync(stream);
        Assert.Equal(reference.RootElement.GetProperty("instances").GetProperty(provider).GetString(),
            response.RootElement.GetProperty(collection)[0].GetProperty("id").GetString());
    }
}
