using System.Reflection;
using System.Web;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

[CollectionDefinition(nameof(GoogleEnvironment), DisableParallelization = true)]
public sealed class GoogleEnvironment { }

[Collection(nameof(GoogleEnvironment))]
public class GoogleClientTests
{
    private sealed class Exchange(HttpResponseMessage? failure = null) : HttpMessageHandler
    {
        public List<string> Forms { get; } = [];

        protected override async Task<HttpResponseMessage> SendAsync(HttpRequestMessage request, CancellationToken ct)
        {
            Assert.Equal("https://oauth2.googleapis.com/token", request.RequestUri!.AbsoluteUri);
            Forms.Add(await request.Content!.ReadAsStringAsync(ct));
            if (failure != null) return failure;
            return new() { Content = new StringContent("""{"access_token":"test","refresh_token":"r","expires_in":3600}""") };
        }
    }

    [Theory]
    [InlineData(400, "invalid_request", "client_secret is missing.")]
    [InlineData(401, "invalid_client", "private-marker")]
    public async Task BadClientDoesNotRetryAsNetworkError(int status, string error, string description)
    {
        using var http = new HttpClient(new Exchange(new((System.Net.HttpStatusCode)status)
        {
            Content = new StringContent(System.Text.Json.JsonSerializer.Serialize(new { error, error_description = description }))
        }));
        var auth = new GoogleAuth(http, "test", "synthetic", _ => Assert.Fail());
        await Assert.ThrowsAsync<MissingClientException>(() => auth.Silent("r"u8.ToArray(), true, default));
    }

    [Theory]
    [InlineData(null, null)]
    [InlineData("   ", "orphan")]
    [InlineData(" local ", "paired")]
    [InlineData("other-client", null)]
    public async Task LoginAndRefreshUseOnlyTheMatchingClient(string? local, string? secret)
    {
        const string idKey = "YTIV_GOOGLE_CLIENT_ID", secretKey = "YTIV_GOOGLE_CLIENT_SECRET";
        var previousId = Environment.GetEnvironmentVariable(idKey);
        var previousSecret = Environment.GetEnvironmentVariable(secretKey);
        try
        {
            Environment.SetEnvironmentVariable(idKey, local);
            Environment.SetEnvironmentVariable(secretKey, secret);
            var metadata = typeof(Accounts).Assembly.GetCustomAttributes<AssemblyMetadataAttribute>();
            var builtIn = metadata.SingleOrDefault(a => a.Key == "YtivGoogleClientID")?.Value;
            var builtInSecret = metadata.SingleOrDefault(a => a.Key == "YtivGoogleClientSecret")?.Value;
            var handler = new Exchange();
            using var http = new HttpClient(handler);
            var expected = string.IsNullOrWhiteSpace(local) ? builtIn : local.Trim();
            var expectedSecret = string.IsNullOrWhiteSpace(local) ? builtInSecret : secret;
            bool configured = !string.IsNullOrWhiteSpace(expected) && !string.IsNullOrWhiteSpace(expectedSecret);
            using var loopback = new HttpClient(new HttpClientHandler { UseProxy = false });
            using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(10));
            Task? reply = null;
            var accounts = new Accounts(http, uri =>
            {
                var query = HttpUtility.ParseQueryString(uri.Query);
                Assert.Equal(expected, query["client_id"]);
                Assert.Null(query["client_secret"]);
                var callback = new Uri(query["redirect_uri"]!);
                Assert.True(callback.IsLoopback);
                reply = loopback.GetStringAsync(callback + "?code=test&state=" + query["state"], timeout.Token);
            });
            Assert.Empty(handler.Forms);
            Assert.Null(reply);
            Assert.Equal(configured, accounts.CanConnect(Source.Google));
            Task<Access> Refresh() => accounts.Silent(Source.Google, "r"u8.ToArray(), true, default);
            if (!configured)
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
                Assert.True(form["client_secret"] == expectedSecret);
            }
        }
        finally
        {
            Environment.SetEnvironmentVariable(idKey, previousId);
            Environment.SetEnvironmentVariable(secretKey, previousSecret);
        }
    }
}
