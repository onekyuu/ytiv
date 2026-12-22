using Ytiv.Core;
using Ytiv.Desktop;

namespace Ytiv.Offline.Tests;

public class SettingsTests
{
    private static readonly FocusProfile Study = new("study", "学习")
    {
        Tags = ["#study"], Calendars = ["学习"], AppIds = ["pad"],
        Domains = ["example.org"], ApplicationMode = ListMode.Block, WebsiteMode = ListMode.Allow
    };

    [Fact]
    public void RestartRestoresOrderedProfilesAndPreferences()
    {
        using var env = new OfflineEnvironment();
        var folder = env.Config.FullName;
        const string url = "https://www.bilibili.com/video/BV1AbC2De3Fg";
        var copy = Study with { Id = "copy", IsEnabled = false, AllowedPages = [url] };
        new SettingsStore(folder).Save(new([copy, Study], 7, true));
        var loaded = new SettingsStore(folder).Load();
        Assert.Equal(["copy", "study"], loaded.Profiles.Select(p => p.Id));
        Assert.False(loaded.Profiles[0].IsEnabled);
        Assert.Equal(url, Assert.Single(loaded.Profiles[0].AllowedPages));
        Assert.Empty(loaded.Profiles[1].AllowedPages);
        var profile = loaded.Profiles[1];
        Assert.Equal("pad", Assert.Single(profile.AppIds));
        Assert.Equal("example.org", Assert.Single(profile.Domains));
        Assert.Equal(ListMode.Block, profile.ApplicationMode);
        Assert.Equal(ListMode.Allow, profile.WebsiteMode);
        Assert.Equal(7, loaded.TemporaryAccessMinutes);
        Assert.True(loaded.LinkEnabled);
    }

    [Fact]
    public void FailedReplacementPreservesOriginalAndCleansTempFile()
    {
        using var env = new OfflineEnvironment();
        var store = new SettingsStore(env.Config.FullName);
        store.Save(new([Study]));
        var old = File.ReadAllBytes(store.FilePath);
        // 阻止生成备份，在写完临时文件、替换目标时失败。
        Directory.CreateDirectory(store.FilePath + ".bak");
        Assert.ThrowsAny<IOException>(() => store.Save(new([], 1)));
        Assert.Equal(old, File.ReadAllBytes(store.FilePath));
        Assert.Single(env.Config.GetFiles());
        Directory.Delete(store.FilePath + ".bak");
        store.Save(new([], 1));
        Assert.Equal(old, File.ReadAllBytes(store.FilePath + ".bak"));
    }

    [Fact]
    public void InvalidVersionOrContentCannotReplaceSettings()
    {
        using var env = new OfflineEnvironment();
        var store = new SettingsStore(env.Config.FullName);
        store.Save(new([Study]));
        Assert.Throws<InvalidDataException>(() => store.Save(new([], Version: 2)));
        Assert.Throws<InvalidDataException>(() => store.Save(new([Study, Study])));
        Assert.Throws<InvalidDataException>(() => store.Save(new([], 0)));
        Assert.Equal("study", Assert.Single(store.Load().Profiles).Id);
    }

    [Fact]
    public void DamagedSettingsStartIdleAndBlockOverwrites()
    {
        using var env = new OfflineEnvironment();
        var store = new SettingsStore(env.Config.FullName);
        File.WriteAllText(store.FilePath, "{");
        DesktopSession? session = null;
        Assert.Null(Record.Exception(() => { session = new DesktopSession(store); }));
        Assert.True(session!.NeedsRecovery);
        Assert.Empty(session.Settings.Profiles);
        Assert.False(session.Settings.LinkEnabled);
        Assert.Throws<InvalidDataException>(() => store.Save(new([Study])));
        Assert.Equal("{", File.ReadAllText(store.FilePath));
    }

    [Fact]
    public void RecoveryRequiresExplicitChoiceAndArchivesOriginal()
    {
        using var env = new OfflineEnvironment();
        var store = new SettingsStore(env.Config.FullName);
        store.Save(new([Study]));
        store.Save(new([]));
        File.WriteAllText(store.FilePath, "bad");
        var session = new DesktopSession(store);
        session.Recover(useBackup: true);
        Assert.False(session.NeedsRecovery);
        Assert.Equal("study", Assert.Single(store.Load().Profiles).Id);
        Assert.Equal("bad", File.ReadAllText(Assert.Single(env.Config.GetFiles("*.damaged")).FullName));
        File.WriteAllText(store.FilePath, "bad again");
        new DesktopSession(store).Recover(useBackup: false);
        Assert.Empty(store.Load().Profiles);
        Assert.Equal(2, env.Config.GetFiles("*.damaged").Length);
    }

    [Fact]
    public void LegacyTagCanBeEditedWithoutLosingOtherSettings()
    {
        using var env = new OfflineEnvironment();
        var store = new SettingsStore(env.Config.FullName);
        var legacy = Study with { Tags = ["#jp,test", "#good"] };
        var settings = new DesktopSettings([legacy], 3, true);
        Assert.Throws<InvalidDataException>(() => store.Save(settings));
        File.WriteAllBytes(store.FilePath, System.Text.Json.JsonSerializer.SerializeToUtf8Bytes(settings));
        var session = new DesktopSession(store, env.Clock);
        Assert.False(session.NeedsRecovery);
        session.Save(session.Settings with { TemporaryAccessMinutes = 5 });
        Assert.Equal("#jp,test", store.Load().Profiles[0].Tags[0]);
        session.Publish([new("one", env.Clock.UtcNow, env.Clock.UtcNow.AddHours(1), Title: "#good")]);
        Assert.NotNull(session.Decision.Current);
        session.Save(session.Settings with { Profiles = [Study] });
        Assert.Equal("#study", Assert.Single(store.Load().Profiles[0].Tags));
    }
}
