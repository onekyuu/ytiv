using System.Net;
using Ytiv.RuntimeSetup;

namespace Ytiv.RuntimeSetup.Tests;

public class RuntimeGuideTests : IRuntimeEnvironment
{
    private const string Core = "Microsoft.NETCore.App 10.0.2 [C:\\dotnet]";
    private const string Desktop = "Microsoft.WindowsDesktop.App 10.0.16 [C:\\dotnet]";
    private string[] installed = [];
    private int prompts;
    private int launches;
    private Choice choice = Choice.Cancel;
    public string[] InstalledX64() => installed;
    public Choice Ask() { prompts++; return choice; }
    void IRuntimeEnvironment.ManualInstall() { manual++; if (makeReady) installed = [Core, Desktop]; }
    public string? ValidSigner(string path) { checkedFile = path; return publisher; }
    public int Install(string path)
    {
        Assert.Equal(checkedFile, path);
        Assert.True(File.Exists(path));
        launches++;
        if (makeReady) installed = [Core, Desktop];
        if (exitCode == 1223) throw new System.ComponentModel.Win32Exception(1223);
        return exitCode;
    }

    [Fact]
    public void DoesNotCombineFrameworksFromDifferentRoots()
    {
        installed = [Core, Desktop.Replace(@"C:\dotnet", @"D:\dotnet")];
        Assert.Equal(Outcome.Missing, new RuntimeGuide(this).Ensure(true));
    }

    [Fact]
    public void ExistingRuntimeSkipsPrompt()
    {
        installed = [Core, Desktop];
        Assert.Equal(Outcome.Ready, new RuntimeGuide(this).Ensure(false));
        Assert.Equal(0, prompts);
        Assert.Equal(0, launches);
    }

    [Theory]
    [InlineData("")]
    [InlineData("Microsoft.WindowsDesktop.App 9.0.2 [path]")]
    [InlineData("Microsoft.WindowsDesktop.App 10.0.0-preview.1 [path]")]
    [InlineData("Microsoft.AspNetCore.App 10.0.1 [path]")]
    public void MissingOrWrongRuntimeRequiresConsent(string other)
    {
        installed = [Core, other];
        var guide = new RuntimeGuide(this);
        Assert.Equal(Outcome.Missing, guide.Ensure(true));
        Assert.Equal(0, prompts);
        Assert.Equal(Outcome.Cancelled, guide.Ensure(false));
        Assert.Equal(1, prompts);
        Assert.Equal(0, launches);
    }

    private sealed class Feed(HttpStatusCode status) : HttpMessageHandler
    {
        public List<Uri> Requests { get; } = [];
        protected override Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken token)
        {
            Requests.Add(request.RequestUri!);
            if (status == HttpStatusCode.RequestTimeout) throw new HttpRequestException();
            var reply = new HttpResponseMessage(status) { Content = new ByteArrayContent([1, 2, 3]) };
            reply.Headers.Location = new("https://example.invalid/redirect");
            return Task.FromResult(reply);
        }
    }

    [Theory]
    [InlineData(HttpStatusCode.Redirect)]
    [InlineData(HttpStatusCode.RequestTimeout)]
    public void DownloadOnlyAfterConsentAndNoRedirects(HttpStatusCode status)
    {
        using var feed = new Feed(status);
        var guide = new RuntimeGuide(this, feed);
        Assert.Equal(Outcome.Cancelled, guide.Ensure(false));
        Assert.Empty(feed.Requests);
        choice = Choice.Download;
        Assert.Equal(Outcome.Failed, guide.Ensure(false));
        Assert.Equal("https://builds.dotnet.microsoft.com/dotnet/WindowsDesktop/10.0.16/windowsdesktop-runtime-10.0.16-win-x64.exe",
            Assert.Single(feed.Requests).AbsoluteUri);
        Assert.Equal(0, launches);
    }

    private static readonly string Digest = Convert.ToHexString(
        System.Security.Cryptography.SHA512.HashData(new byte[] { 1, 2, 3 }));
    private string? publisher = "CN=.NET, O=Microsoft Corporation, L=Redmond, S=Washington, C=US";
    private string? checkedFile;

    [Theory]
    [InlineData(false, "CN=.NET, O=Microsoft Corporation, L=Redmond, S=Washington, C=US", 0)]
    [InlineData(true, null, 0)]
    [InlineData(true, "CN=Microsoft Corporation, O=Other Company", 0)]
    [InlineData(true, "CN=.NET, O=Microsoft Corporation, L=Redmond, S=Washington, C=US", 1)]
    public void OnlyVerifiedMicrosoftInstallerRuns(bool intact, string? signer, int expected)
    {
        choice = Choice.Download;
        publisher = signer;
        using var feed = new Feed(HttpStatusCode.OK);
        var result = new RuntimeGuide(this, feed, 3, intact ? Digest : "wrong").Ensure(false);
        if (!intact) Assert.Null(checkedFile);
        else Assert.NotNull(checkedFile);
        Assert.Equal(expected, launches);
        if (expected == 0) Assert.Equal(Outcome.Failed, result);
        Assert.False(File.Exists(checkedFile));
    }

    private bool makeReady;
    private int manual;

    [Theory]
    [InlineData(Choice.Download, false)]
    [InlineData(Choice.Download, true)]
    [InlineData(Choice.Manual, false)]
    [InlineData(Choice.Manual, true)]
    public void RecheckBeforeContinuation(Choice selected, bool available)
    {
        choice = selected;
        makeReady = available;
        using var feed = new Feed(HttpStatusCode.OK);
        var result = new RuntimeGuide(this, feed, 3, Digest).Ensure(false);
        Assert.Equal(available ? Outcome.Ready : Outcome.Missing, result);
        Assert.Equal(selected == Choice.Download ? 1 : 0, launches);
        Assert.Equal(launches, feed.Requests.Count);
        Assert.Equal(1 - launches, manual);
    }

    private int exitCode;

    [Theory]
    [InlineData(1223, Outcome.Cancelled)]
    [InlineData(1602, Outcome.Cancelled)]
    [InlineData(1603, Outcome.Failed)]
    [InlineData(3010, Outcome.Restart)]
    [InlineData(1641, Outcome.Restart)]
    public void InterruptedInstallNeverContinues(int code, Outcome expected)
    {
        choice = Choice.Download;
        makeReady = true;
        exitCode = code;
        using var feed = new Feed(HttpStatusCode.OK);
        Assert.Equal(expected, new RuntimeGuide(this, feed, 3, Digest).Ensure(false));
        Assert.False(File.Exists(checkedFile));
    }

    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void UninstallOnlyChecksDependencies(bool ready)
    {
        if (ready) installed = [Core, Desktop];
        choice = Choice.Download;
        using var feed = new Feed(HttpStatusCode.OK);
        var result = new RuntimeGuide(this, feed).Ensure(false, uninstall: true);
        Assert.Equal(ready ? Outcome.Ready : Outcome.Missing, result);
        Assert.Equal(0, prompts);
        Assert.Empty(feed.Requests);
    }
}
