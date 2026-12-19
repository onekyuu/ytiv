using Microsoft.Identity.Client;
using Microsoft.Identity.Client.Extensibility;

namespace Ytiv.Desktop.Cloud;

public sealed class MicrosoftAuth(string clientId, IMsalHttpClientFactory? factory = null, ICustomWebUi? browser = null)
{
    private static readonly string[] Scopes = ["Calendars.Read"];

    public async Task<Access> Acquire(byte[]? cache, bool force, CancellationToken ct)
    {
        var builder = PublicClientApplicationBuilder.Create(clientId)
            .WithAuthority(AzureCloudInstance.AzurePublic, AadAuthorityAudience.AzureAdAndPersonalMicrosoftAccount)
            .WithRedirectUri("http://localhost");
        if (factory != null) builder.WithHttpClientFactory(factory).WithInstanceDiscovery(false);
        var app = builder.Build();
        app.UserTokenCache.SetBeforeAccess(args => args.TokenCache.DeserializeMsalV3(cache, true));
        var saved = cache;
        app.UserTokenCache.SetAfterAccess(args =>
        {
            if (args.HasStateChanged) saved = args.TokenCache.SerializeMsalV3();
        });

        try
        {
            AuthenticationResult result;
            if (cache == null)
            {
                var login = app.AcquireTokenInteractive(Scopes);
                if (browser == null) login.WithUseEmbeddedWebView(false);
                else login.WithCustomWebUi(browser);
                result = await login.ExecuteAsync(ct);
            }
            else
            {
                var account = (await app.GetAccountsAsync()).SingleOrDefault() ?? throw new ReconnectException();
                result = await app.AcquireTokenSilent(Scopes, account).WithForceRefresh(force).ExecuteAsync(ct);
            }
            return new(result.AccessToken, saved ?? throw new ReconnectException());
        }
        catch (MsalException ex) when (ex is MsalUiRequiredException ||
            ex.ErrorCode is "invalid_grant" or "access_denied" or "authentication_canceled")
        {
            throw new ReconnectException();
        }
    }
}
