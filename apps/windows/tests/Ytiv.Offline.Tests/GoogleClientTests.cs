using System.Reflection;
using System.Web;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

[CollectionDefinition(nameof(GoogleEnvironment), DisableParallelization = true)]
public sealed class GoogleEnvironment { }

[Collection(nameof(GoogleEnvironment))]
public class GoogleClientTests
{
    private sealed class Exchange : HttpMessageHandler
    {
        public List<string> Forms { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Assert.Equal("https://oauth2.googleapis.com/token", request.RequestUri!.AbsoluteUri);
            Forms.Add(await request.Content!.ReadAsStringAsync(ct));
            return new() { Content = new StringContent("""{"access_token":"test","refresh_token":"r","expires_in":3600}""") };
        }
    }

    [Theory]
    [InlineData(null, null)]
    [InlineData("   ", "orphan")]
    [InlineData(" local ", "paired")]
    public async Task LoginAndRefreshUseOnlyTheMatchingClient(string? local, string? secret)
    {
        const string idKey = "YTIV_GOOGLE_CLIENT_ID", secretKey = "YTIV_GOOGLE_CLIENT_SECRET";
        var previousId = Environment.GetEnvironmentVariable(idKey);
        var previousSecret = Environment.GetEnvironmentVariable(secretKey);
        try
        {
            Environment.SetEnvironmentVariable(idKey, local);
            Environment.SetEnvironmentVariable(secretKey, secret);
            var builtIn = typeof(Accounts).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>()
                .SingleOrDefault(a => a.Key == "YtivGoogleClientID")?.Value;
            var handler = new Exchange();
            using var http = new HttpClient(handler);
            var expected = string.IsNullOrWhiteSpace(local) ? builtIn : local.Trim();
            using var loopback = new HttpClient(new HttpClientHandler { UseProxy = false });
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            Task? reply = null;
            var accounts = new Accounts(http, uri =>
            {
                var query = HttpUtility.ParseQueryString(uri.Query);
                Assert.Equal(expected, query["client_id"]);
                var callback = new Uri(query["redirect_uri"]!);
                Assert.True(callback.IsLoopback);
                reply = loopback.GetStringAsync(callback + "?code=test&state=" + query["state"], timeout.Token);
            });
            Assert.Empty(handler.Forms);
            Assert.Null(reply);
            Assert.Equal(!string.IsNullOrEmpty(expected), accounts.CanConnect(Source.Google));
            Task<Access> Refresh() => accounts.Silent(Source.Google, "r"u8.ToArray(), true, default);
            if (string.IsNullOrEmpty(expected))
            {
                await Assert.ThrowsAsync<MissingClientException>(() => accounts.Login(Source.Google, timeout.Token));
                await Assert.ThrowsAsync<MissingClientException>(Refresh);
                Assert.Empty(handler.Forms);
                return;
            }
            await accounts.Login(Source.Google, timeout.Token);
            await reply!;
            await Refresh();
            Assert.Equal(2, handler.Forms.Count);
            foreach (var body in handler.Forms)
            {
                var form = HttpUtility.ParseQueryString(body);
                Assert.Equal(expected, form["client_id"]);
                Assert.Equal(string.IsNullOrWhiteSpace(local) ? null : secret, form["client_secret"]);
            }
        }
        finally
        {
            Environment.SetEnvironmentVariable(idKey, previousId);
            Environment.SetEnvironmentVariable(secretKey, previousSecret);
        }
    }
}
