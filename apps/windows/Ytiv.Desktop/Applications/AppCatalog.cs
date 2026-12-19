using System.IO;

namespace Ytiv.Desktop.Applications;

public sealed record AppChoice(string Name, string Id)
{
    public override string ToString() => $"{Name} · {Id}";
}

public static class AppCatalog
{
    public static string? Identify(string path, string? appId = null)
    {
        if (appId?.IndexOf('!') > 0 && !appId.EndsWith('!')) return "app:" + appId;
        if (Path.GetFileName(path).ToLowerInvariant() is "applicationframehost.exe" or "rundll32.exe"
            or "dllhost.exe" or "svchost.exe" or "wwahost.exe" or "runtimebroker.exe") return null;
        return Path.IsPathFullyQualified(path) && Path.GetExtension(path).Equals(".exe", StringComparison.OrdinalIgnoreCase)
            ? "exe:" + Path.GetFullPath(path).ToUpperInvariant() : null;
    }

    public static AppChoice? Browse(string path) =>
        Identify(path) is { } id ? new(Path.GetFileNameWithoutExtension(path), id) : null;

    public static IEnumerable<AppChoice> Discover(IEnumerable<string> paths) =>
        paths.Select(Browse).OfType<AppChoice>().DistinctBy(item => item.Id);

    public static AppChoice[] Installed()
    {
        var paths = new List<string>();
        var packages = new List<AppChoice>();
        dynamic shell = Activator.CreateInstance(Type.GetTypeFromProgID("Shell.Application", true)!)!;
        foreach (dynamic item in shell.NameSpace("shell:AppsFolder").Items())
        {
            if (item.ExtendedProperty("System.AppUserModel.ID") is string appId &&
                Identify("", appId) is { } id)
            {
                packages.Add(new((string)item.Name, id));
                continue;
            }
            string? target = item.ExtendedProperty("System.Link.TargetParsingPath") as string;
            if (!string.IsNullOrEmpty(target)) paths.Add(target);
        }
        foreach (var folder in new[] { Environment.SpecialFolder.Programs, Environment.SpecialFolder.CommonPrograms })
        {
            var root = Environment.GetFolderPath(folder);
            if (!Directory.Exists(root)) continue;
            var options = new EnumerationOptions { RecurseSubdirectories = true, AttributesToSkip = FileAttributes.ReparsePoint };
            foreach (var link in Directory.EnumerateFiles(root, "*.lnk", options))
            {
                dynamic? item = shell.NameSpace(Path.GetDirectoryName(link)).ParseName(Path.GetFileName(link));
                if (item?.ExtendedProperty("System.Link.TargetParsingPath") is string path) paths.Add(path);
            }
        }
        return Discover(paths.Where(File.Exists)).Concat(packages).DistinctBy(a => a.Id).OrderBy(a => a.Name).ToArray();
    }
}
