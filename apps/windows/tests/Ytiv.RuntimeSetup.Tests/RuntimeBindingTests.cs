namespace Ytiv.RuntimeSetup.Tests;

public class RuntimeBindingTests
{
    [Fact]
    public void FailedUpgradeRestoresPreviousLinkAndCleanupLeavesSharedFiles()
    {
        if (!OperatingSystem.IsWindows()) return;
        var folder = Directory.CreateTempSubdirectory("ytiv-runtime-");
        var link = Path.Combine(folder.FullName, ".ytiv-runtime");
        var oldRoot = folder.CreateSubdirectory("old runtime");
        var newRoot = folder.CreateSubdirectory("new runtime");
        foreach (var root in new[] { oldRoot, newRoot })
            File.WriteAllText(Path.Combine(root.FullName, "dotnet.exe"), root.Name);
        string Bound() => File.ReadAllText(Path.Combine(link, "dotnet.exe"));

        Assert.Equal(0, RuntimeBinding.Apply(folder.FullName, oldRoot.FullName, () => 0));
        Assert.Equal(1, RuntimeBinding.Apply(folder.FullName, newRoot.FullName, () =>
        {
            Assert.Equal(newRoot.Name, Bound());
            return 1;
        }));
        Assert.Equal(oldRoot.Name, Bound());
        Assert.Equal(0, RuntimeBinding.Apply(folder.FullName, newRoot.FullName, () => 0));
        Assert.Equal(newRoot.Name, Bound());
        Assert.Equal(0, RuntimeBinding.Apply(folder.FullName, null, () => 0));
        Assert.False(Directory.Exists(link));
        foreach (var root in new[] { oldRoot, newRoot })
        {
            var file = Path.Combine(root.FullName, "dotnet.exe");
            Assert.Equal(root.Name, File.ReadAllText(file));
            File.Delete(file);
            root.Delete();
        }
        folder.Delete();
    }
}
