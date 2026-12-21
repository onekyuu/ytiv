using System.Security.Cryptography;
using System.Text;
using Ytiv.Desktop;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

public sealed class CredentialTests
{

    [Fact]
    public void ProtectedPerConnectionAndUser()
    {
        using var env = new OfflineEnvironment();
        var root = env.Config.FullName;
        var vault = new CredentialVault(root);
        var id = Guid.NewGuid();
        var other = Guid.Parse("8d657d91-c054-4812-82b5-9c48d73f4245");
        var marker = "synthetic-" + Guid.NewGuid();
        var data = Encoding.UTF8.GetBytes(marker);
        vault.Save(id, data);
        Assert.Equal(data, new CredentialVault(root).Load(id));
        var settings = new SettingsStore(root);
        settings.Save(new([]));
        settings.Save(new([], 5));
        foreach (var path in Directory.GetFiles(root, "*", SearchOption.AllDirectories))
            Assert.DoesNotContain(marker, File.ReadAllText(path));
        var blob = File.ReadAllBytes(Path.Combine(root, "credentials", id + ".bin"));
        Assert.Throws<CryptographicException>(() =>
            ProtectedData.Unprotect(blob, other.ToByteArray(), DataProtectionScope.CurrentUser));
        vault.Save(other, data);
        vault.Delete(other);
        Assert.Throws<FileNotFoundException>(() => vault.Load(other));
        Assert.Equal(data, vault.Load(id));
        if (Environment.GetEnvironmentVariable("YTIV_EXPORT_TEST_BLOB") is { } pathForTest)
        {
            vault.Save(other, data);
            File.Copy(Path.Combine(root, "credentials", other + ".bin"), pathForTest, true);
        }
    }
}
