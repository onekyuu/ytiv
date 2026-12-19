using System.Security.Cryptography;
using System.Text;
using Microsoft.Identity.Client;
using Microsoft.Identity.Client.Extensibility;
using System.Web;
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

    private sealed class MicrosoftStub : HttpMessageHandler, IMsalHttpClientFactory, ICustomWebUi
    {
        public int Interactive;
        public bool Deny;
        public HttpClient GetHttpClient() => new(this, false);
        public Task<Uri> AcquireAuthorizationCodeAsync(Uri authorizationUri, Uri redirectUri, CancellationToken cancellationToken)
        {
            Interactive++;
            Assert.Equal("localhost", redirectUri.Host);
            var query = HttpUtility.ParseQueryString(authorizationUri.Query);
            Assert.Contains("Calendars.Read", query["scope"]);
            Assert.Contains("offline_access", query["scope"]);
            Assert.DoesNotContain("ReadWrite", query["scope"]);
            return Task.FromResult(new Uri(redirectUri + "?code=test&state=" + query["state"]));
        }

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Assert.EndsWith("/token", request.RequestUri!.AbsolutePath);
            var body = await request.Content!.ReadAsStringAsync(ct);
            if (Deny) return new(System.Net.HttpStatusCode.BadRequest)
                { Content = new StringContent("""{"error":"invalid_grant","error_description":"expired"}""") };
            var grant = body.Contains("grant_type=refresh_token") ? "renewed" : "initial";
            return new(System.Net.HttpStatusCode.OK) { Content = new StringContent($$"""
                {"token_type":"Bearer","access_token":"{{grant}}","expires_in":3600,"refresh_token":"synthetic",
                 "scope":"Calendars.Read","client_info":"eyJ1aWQiOiJ1IiwidXRpZCI6InQifQ",
                 "id_token":"e30.eyJvaWQiOiJ1IiwidGlkIjoidCIsInByZWZlcnJlZF91c2VybmFtZSI6InVAZXhhbXBsZS5pbnZhbGlkIn0.test"}
                """) };
        }
    }

    [Fact]
    public async Task MicrosoftBrowserThenSilentRenewal()
    {
        using var env = new OfflineEnvironment();
        var vault = new CredentialVault(env.Config.FullName);
        var connection = Guid.NewGuid();
        using var stub = new MicrosoftStub();
        var auth = new MicrosoftAuth(Guid.NewGuid().ToString(), stub, stub);
        var first = await auth.Acquire(null, false, default);
        Assert.Equal("initial", first.Token);
        vault.Save(connection, first.Cache);
        var renewed = await auth.Acquire(vault.Load(connection), true, default);
        Assert.Equal("renewed", renewed.Token);
        stub.Deny = true;
        var failure = await Assert.ThrowsAsync<ReconnectException>(() => auth.Acquire(renewed.Cache, true, default));
        Assert.Contains("重新连接", failure.Message);
        Assert.Equal(1, stub.Interactive);
    }
}
