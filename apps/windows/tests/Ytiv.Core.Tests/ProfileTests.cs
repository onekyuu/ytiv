using System.Text.Json;

namespace Ytiv.Core.Tests;

public class ProfileTests
{
    private static readonly FocusProfile Profile = new("study", "学习") { AppIds = ["chrome"] };

    [Fact]
    public void ApplicationPolicyControlsListedAndUnlistedApps()
    {
        Assert.True(Profile.Permits("chrome"));
        var blocked = Profile with { ApplicationMode = ListMode.Block };
        Assert.False(blocked.Permits("chrome"));
        Assert.True(blocked.Permits("pad"));
        var allowed = Profile with { ApplicationMode = ListMode.Allow };
        Assert.True(allowed.Permits("chrome"));
        Assert.False(allowed.Permits("pad"));
    }

    [Fact]
    public void SharedDomainPolicies()
    {
        var path = Path.Combine(AppContext.BaseDirectory, "fixtures", "domain-rules.json");
        using var data = JsonDocument.Parse(File.ReadAllBytes(path));
        foreach (var example in data.RootElement.EnumerateArray())
        {
            var host = example.GetProperty("host").GetString()!;
            var profile = Profile with
            {
                WebsiteMode = Enum.Parse<ListMode>(example.GetProperty("mode").GetString()!, true),
                Domains = [.. example.GetProperty("domains").EnumerateArray().Select(x => x.GetString()!)]
            };
            Assert.Equal(example.GetProperty("allowed").GetBoolean(), profile.Permits("chrome", host));
        }
    }

    [Fact]
    public void AllowedSiteCannotOverrideBlockedBrowser()
    {
        var profile = Profile with
        {
            ApplicationMode = ListMode.Block,
            WebsiteMode = ListMode.Allow,
            Domains = ["example.org"]
        };
        Assert.True(profile.PermitsWebsite("example.org"));
        Assert.False(profile.Permits("chrome", "example.org"));
    }

    [Fact]
    public void InvalidRuleListsAreRejected()
    {
        Assert.False((Profile with { Domains = ["https://example.org"] }).IsValid);
        Assert.False((Profile with { Domains = ["example..org"] }).IsValid);
        Assert.False((Profile with { Domains = ["-test.org"] }).IsValid);
        Assert.False((Profile with { AppIds = ["pad", "pad"] }).IsValid);
        Assert.True((Profile with { Domains = ["a-1.example.org"] }).IsValid);
    }

    [Fact]
    public void CanonicallyEquivalentTagsCountAsDuplicates()
    {
        Assert.False((Profile with { Tags = ["#café", "#Cafe\u0301"] }).IsValid);
    }
}
