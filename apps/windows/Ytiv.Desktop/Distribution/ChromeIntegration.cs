using System.Security.Cryptography;
using System.IO;
using System.Text.Json;
using Ytiv.NativeMessaging;

namespace Ytiv.Desktop.Distribution;

public sealed class ChromeIntegration(string root, string directory, IHostRegistration registry)
{
    public const string HostName = "local.ytiv.windows";
    private string Manifest => Path.Combine(directory, HostName + ".json");
    public string Export => Path.Combine(directory, "ChromeExtension");

    private string ReceiptPath => Path.Combine(directory, "chrome-integration.json");
    private sealed record Receipt(string Version, bool Disabled, Dictionary<string, string> Files);
    private static readonly bool[] Views = [false, true];

    private Receipt Read()
    {
        if (!File.Exists(ReceiptPath)) return new("", false, []);
        try
        {
            var value = JsonSerializer.Deserialize<Receipt>(File.ReadAllBytes(ReceiptPath));
            if (value?.Files == null || value.Files.Keys.Any(name => name is "." or ".." ||
                name.Length == 0 || name.IndexOfAny(Path.GetInvalidFileNameChars()) >= 0))
                throw new IOException(ReceiptPath);
            return value;
        }
        catch (JsonException ex) { throw new IOException(ReceiptPath, ex); }
    }

    public string RegistrationStatus
    {
        get
        {
            try
            {
                return File.Exists(Manifest) && Views.All(view => registry.Read(view) == Manifest)
                    ? "本机宿主已注册" : "本机宿主尚未注册或需要修复";
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or System.Security.SecurityException)
            {
                return "无法核对本机注册，请检查权限。";
            }
        }
    }

    public bool Disabled => Read().Disabled;
    private string Target(string name) => name == HostName + ".json" ? Manifest : Path.Combine(Export, name);
    private static string Digest(byte[] bytes) => Convert.ToHexString(SHA256.HashData(bytes));

    private static void Replace(string path, byte[] data, bool overwrite)
    {
        var temp = path + "." + Guid.NewGuid().ToString("N");
        try
        {
            File.WriteAllBytes(temp, data);
            File.Move(temp, path, overwrite);
        }
        finally { File.Delete(temp); }
    }

    private bool Owned(Receipt receipt, string name)
    {
        var file = Target(name);
        return receipt.Files.TryGetValue(name, out var expected) &&
            !File.GetAttributes(file).HasFlag(FileAttributes.ReparsePoint) &&
            Digest(File.ReadAllBytes(file)) == expected;
    }

    private void CheckExport()
    {
        if (Directory.Exists(Export) && File.GetAttributes(Export).HasFlag(FileAttributes.ReparsePoint))
            throw new IOException(Export);
    }

    public void Enable()
    {
        var old = Read();
        CheckExport();
        foreach (var view in Views)
            if (registry.Read(view) is { } path && (path != Manifest || !old.Files.ContainsKey(Path.GetFileName(Manifest))))
                throw new IOException(HostName);
        if (Directory.Exists(Export))
            foreach (var file in Directory.EnumerateFileSystemEntries(Export))
                if (!Owned(old, Path.GetFileName(file))) throw new IOException(file);
        if (File.Exists(Manifest) && !Owned(old, Path.GetFileName(Manifest))) throw new IOException(Manifest);

        var host = Path.Combine(root, "Ytiv.Host.exe");
        if (!File.Exists(host)) throw new FileNotFoundException(host);
        var files = Directory.GetFiles(Path.Combine(root, "Chrome"))
            .ToDictionary(file => Path.GetFileName(file), File.ReadAllBytes);
        files.Add(Path.GetFileName(Manifest), JsonSerializer.SerializeToUtf8Bytes(new
        {
            name = HostName, description = "Ytiv Windows", path = host, type = "stdio",
            allowed_origins = new[] { Frames.Origin }
        }));
        Directory.CreateDirectory(Export);
        var receipt = new Receipt(typeof(ChromeIntegration).Assembly.GetName().Version!.ToString(), false,
            new(old.Files));
        foreach (var (name, bytes) in files)
        {
            var path = Target(name);
            var exists = File.Exists(path);
            if (exists && !Owned(old, name)) throw new IOException(path);
            Replace(path, bytes, exists);
            receipt.Files[name] = Digest(bytes);
            Replace(ReceiptPath, JsonSerializer.SerializeToUtf8Bytes(receipt), true);
        }
        foreach (var view in Views)
        {
            if (registry.Read(view) is { } path && path != Manifest) throw new IOException(HostName);
            registry.Write(view, Manifest);
            if (registry.Read(view) != Manifest) throw new IOException(HostName);
        }
    }

    public void Remove()
    {
        var old = Read();
        CheckExport();
        Directory.CreateDirectory(directory);
        var remaining = new Dictionary<string, string>(old.Files);
        var conflict = "";
        foreach (var view in Views)
        {
            if (registry.Read(view) is not { } path) continue;
            if (path != Manifest || !old.Files.ContainsKey(Path.GetFileName(Manifest))) conflict = HostName;
            else registry.Write(view, null);
        }
        foreach (var name in old.Files.Keys)
        {
            var path = Target(name);
            if (File.Exists(path))
            {
                if (!Owned(old, name)) { conflict = path; continue; }
                File.Delete(path);
            }
            remaining.Remove(name);
        }
        Replace(ReceiptPath, JsonSerializer.SerializeToUtf8Bytes(old with { Disabled = true, Files = remaining }), true);
        if (conflict.Length != 0) throw new IOException(conflict);
    }
}
