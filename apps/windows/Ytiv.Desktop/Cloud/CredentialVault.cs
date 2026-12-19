using System.IO;
using System.Security.Cryptography;

namespace Ytiv.Desktop.Cloud;

public sealed class CredentialVault(string directory)
{
    private string FilePath(Guid id) => Path.Combine(directory, "credentials", id + ".bin");

    public void Save(Guid id, byte[] data)
    {
        var blob = ProtectedData.Protect(data, id.ToByteArray(), DataProtectionScope.CurrentUser);
        var path = FilePath(id);
        Directory.CreateDirectory(Path.GetDirectoryName(path)!);
        var temp = path + "." + Guid.NewGuid();
        try
        {
            File.WriteAllBytes(temp, blob);
            if (!ProtectedData.Unprotect(File.ReadAllBytes(temp), id.ToByteArray(),
                DataProtectionScope.CurrentUser).SequenceEqual(data))
                throw new CryptographicException();
            File.Move(temp, path, true);
        }
        finally { File.Delete(temp); }
    }

    public byte[] Load(Guid id) => ProtectedData.Unprotect(File.ReadAllBytes(FilePath(id)),
        id.ToByteArray(), DataProtectionScope.CurrentUser);

    public void Delete(Guid id)
    {
        if (Directory.Exists(Path.GetDirectoryName(FilePath(id))))
            File.Delete(FilePath(id));
    }
}
