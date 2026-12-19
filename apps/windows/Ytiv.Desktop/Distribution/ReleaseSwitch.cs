using System.IO;
using System.Security.Cryptography;

namespace Ytiv.Desktop.Distribution;

public static class ReleaseSwitch
{
    public static void Apply(string payload, string root)
    {
        var files = new[] { "Ytiv.Desktop.exe", "Ytiv.Host.exe" }.Concat(
            Directory.GetFiles(Path.Combine(payload, "Chrome")).Select(file =>
                Path.Combine("Chrome", Path.GetFileName(file)))).ToArray();
        if (!files.Contains(Path.Combine("Chrome", "manifest.json")) ||
            !files.Contains(Path.Combine("Chrome", "worker.js"))) throw new InvalidDataException();

        Directory.CreateDirectory(root);
        Directory.CreateDirectory(Path.Combine(root, "Chrome"));
        foreach (var dir in new[] { root, Path.Combine(root, "Chrome") })
            if (File.GetAttributes(dir).HasFlag(FileAttributes.ReparsePoint)) throw new IOException(dir);
        foreach (var name in files)
        {
            var path = Path.Combine(root, name);
            if (!File.Exists(path)) continue;
            if (File.GetAttributes(path).HasFlag(FileAttributes.ReparsePoint)) throw new IOException(path);
            using var check = File.Open(path, FileMode.Open, FileAccess.ReadWrite, FileShare.None);
        }

        // 同卷暂存，完整校验后逐个替换。直到全部切换成功前保留上一份文件。
        string staging = Directory.CreateDirectory(Path.Combine(root, ".stage-" + Guid.NewGuid().ToString("N"))).FullName;
        var changed = new Stack<(string Path, string? Backup)>();
        try
        {
            foreach (var name in files)
            {
                string source = Path.Combine(payload, name);
                var temp = Path.Combine(staging, name);
                Directory.CreateDirectory(Path.GetDirectoryName(temp)!);
                File.Copy(source, temp);
                using var original = File.OpenRead(source);
                using var copy = File.OpenRead(temp);
                if (original.Length == 0 || !SHA256.HashData(original).SequenceEqual(SHA256.HashData(copy)))
                    throw new InvalidDataException();
            }
            foreach (var name in files)
            {
                var dest = Path.Combine(root, name);
                var staged = Path.Combine(staging, name);
                var backup = File.Exists(dest) ? staged + ".old" : null;
                if (backup == null) File.Move(staged, dest);
                else File.Replace(staged, dest, backup);
                changed.Push((dest, backup));
            }
        }
        catch
        {
            while (changed.TryPop(out var item))
            {
                if (item.Backup == null) File.Delete(item.Path);
                else File.Move(item.Backup, item.Path, true);
            }
            Directory.Delete(staging, true);
            throw;
        }
        Directory.Delete(staging, true);
    }
}
