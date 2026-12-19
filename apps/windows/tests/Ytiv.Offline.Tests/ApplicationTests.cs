using Ytiv.Core;
using Ytiv.Desktop;
using Ytiv.Desktop.Applications;

namespace Ytiv.Offline.Tests;

public class ApplicationTests
{
    [Fact]
    public void SameExecutableAcrossListBrowseAndWindow()
    {
        var selected = Assert.Single(AppCatalog.Discover([@"C:\Tools\Pad.exe", @"c:\tools\.\PAD.EXE", "pad.exe"]));
        Assert.Equal(selected.Id, AppCatalog.Browse(@"c:\tools\pad.exe")?.Id);
        Assert.Equal(selected.Id, AppCatalog.Identify(@"C:\Tools\PAD.exe"));
        Assert.NotEqual(selected.Id, AppCatalog.Identify(@"D:\Tools\Pad.exe"));
    }

    [Fact]
    public void PackageIdentitySurvivesUpgradeAndSkipsSharedHost()
    {
        const string id = "Family_abcd!Pad";
        Assert.Equal("app:" + id, AppCatalog.Identify(@"C:\V1\pad.exe", id));
        Assert.Equal("app:" + id, AppCatalog.Identify(@"C:\V2\pad.exe", id));
        Assert.Null(AppCatalog.Identify(@"C:\Windows\System32\ApplicationFrameHost.exe"));
        Assert.Null(AppCatalog.Identify(@"C:\Windows\System32\rundll32.exe"));
    }
}
