using System.Diagnostics;
using System.Net.Http;
using System.Text;

namespace Ytiv.Desktop.Cloud;

public sealed class Accounts(HttpClient http)
{
    private static string Read(string name) => Environment.GetEnvironmentVariable(name)?.Trim() ?? "";
    private readonly GoogleAuth google = new(http, Read("YTIV_GOOGLE_CLIENT_ID"), Read("YTIV_GOOGLE_CLIENT_SECRET"),
        uri => Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true }));
    private readonly MicrosoftAuth outlook = new(Read("YTIV_MICROSOFT_CLIENT_ID"));

    internal static bool CanConnect(Source source) => source switch
    {
        Source.Google => Read("YTIV_GOOGLE_CLIENT_ID") != "",
        Source.Outlook => Read("YTIV_MICROSOFT_CLIENT_ID") != "",
        _ => true
    };

    public async Task<Access> Login(Source source, CancellationToken ct)
    {
        if (!CanConnect(source)) throw new MissingClientException();
        if (source == Source.Google)
        {
            var cache = await google.Connect(ct);
            return await google.Silent(cache, false, ct);
        }
        return await outlook.Acquire(null, false, ct);
    }

    public Task<Access> Silent(Source source, byte[] cache, bool force, CancellationToken ct) => source switch
    {
        Source.Google => google.Silent(cache, force, ct),
        Source.Outlook => outlook.Acquire(cache, force, ct),
        Source.Notion => Task.FromResult(new Access(Encoding.UTF8.GetString(cache), cache)),
        _ => throw new ArgumentOutOfRangeException(nameof(source))
    };
}

public sealed class MissingClientException : Exception;
