using System.Text.Json;
using Xunit.Abstractions;

namespace Ytiv.Core.Tests;

public class SharedFixtureTests(ITestOutputHelper output)
{
    [Fact]
    public void SharedCasesHaveInputsAndExplicitExpectations()
    {
        var timelines = Read("focus-timelines");
        var domains = Read("domain-rules");
        var protocol = Read("chrome-protocol");
        var messages = 0;
        foreach (var type in new[] { "sync", "state", "clear", "unlock" })
        {
            Assert.Equal(type, protocol.GetProperty(type).GetProperty("type").GetString());
            messages++;
        }
        Assert.Equal("state", protocol.GetProperty("pageState").GetProperty("type").GetString());
        messages += 1 + protocol.GetProperty("invalidRequests").GetArrayLength()
            + protocol.GetProperty("invalidReplies").GetArrayLength();

        var steps = 0;
        var ids = new HashSet<string>();
        foreach (var timeline in timelines.EnumerateArray())
        {
            Assert.True(ids.Add(timeline.GetProperty("id").GetString()!));
            var modes = Ids(timeline.GetProperty("profiles"));
            var events = Ids(timeline.GetProperty("events"));
            var previous = -1;
            foreach (var step in timeline.GetProperty("steps").EnumerateArray())
            {
                var at = step.GetProperty("at").GetInt32();
                Assert.True(at >= previous);
                previous = at;
                var expected = step.GetProperty("expected");
                var instance = expected.GetProperty("event").GetString();
                var mode = expected.GetProperty("profile").GetString();
                Assert.Equal(instance is null, mode is null);
                if (instance != null)
                {
                    Assert.Contains(instance, events);
                    Assert.Contains(mode, modes);
                }
                var next = expected.GetProperty("next");
                Assert.True(next.ValueKind == JsonValueKind.Null || next.GetInt32() > at);
                Assert.Equal(JsonValueKind.Array, expected.GetProperty("grants").ValueKind);
                steps++;
            }
            Assert.True(previous >= 0);
        }
        var counts = (timelines.GetArrayLength(), steps, domains.GetArrayLength(), messages);
        output.WriteLine($"timelines, steps, domains, protocol = {counts}");
        Assert.Equal((7, 25, 9, 12), counts);
    }

    private static string[] Ids(JsonElement items) =>
        items.EnumerateArray().Select(item => item.GetProperty("id").GetString()!).ToArray();

    private static JsonElement Read(string name) =>
        JsonSerializer.Deserialize<JsonElement>(
            File.ReadAllBytes(Path.Combine(AppContext.BaseDirectory, "fixtures", name + ".json")));

    [Fact]
    public void SharedTagValidationAndMatching()
    {
        foreach (var item in Read("tag-rules").EnumerateArray())
        {
            var tag = item.GetProperty("tag").GetString()!;
            var valid = item.GetProperty("valid").GetBoolean();
            var profile = new FocusProfile("p", "学习") { Tags = [tag] };
            Assert.Equal(valid, profile.IsValid);
            var start = DateTimeOffset.UnixEpoch;
            var lesson = new FocusEvent("one", start, start.AddHours(1), Title: $"练习（{tag}）");
            var decision = new FocusSchedule().Evaluate([lesson], [profile], start);
            Assert.Equal(valid, decision.Current != null);
        }
    }
}
