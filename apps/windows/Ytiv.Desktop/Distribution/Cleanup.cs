using System.IO;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Desktop.Distribution;

public static class Cleanup
{
    public static void Run(SettingsStore store, LoginStartup login, ChromeIntegration chrome, bool keep, ChromeIntegration? edge = null)
    {
        DesktopSettings? settings = null;
        InvalidDataException? damage = null;
        try { settings = store.Load(); }
        catch (InvalidDataException error) { damage = error; }
        // 配置损坏不能阻止清理备份中已知的凭据，原件留给用户显式恢复。
        DesktopSettings? backup = null;
        try { backup = store.Backup(); }
        catch (InvalidDataException error) { damage ??= error; }
        var vault = new CredentialVault(Path.GetDirectoryName(store.FilePath)!);
        foreach (var calendars in new[] { settings?.Calendars, backup?.Calendars })
        {
            if (calendars == null) continue;
            foreach (var id in calendars.Saved.Select(c => c.Id).Concat(calendars.PendingCleanup ?? []).Distinct())
                vault.Delete(id);
        }
        var removed = login.SetEnabled(false);
        try { edge?.Remove(); }
        finally { chrome.Remove(); }
        if (damage != null) throw damage;
        if (settings != null && File.Exists(store.FilePath))
        {
            if (keep) store.Save(settings with { LinkEnabled = false, Calendars = null });
            else File.Delete(store.FilePath);
            File.Delete(store.FilePath + ".bak");
        }
        if (!removed && login.Enabled) throw new IOException("登录启动项清理失败");
    }
}
