using System.Diagnostics;
using System.Net.Http;
using System.Reflection;

namespace Ytiv.Desktop.Cloud;

public sealed class Accounts
{
    private static string Read(string name) => Environment.GetEnvironmentVariable(name)?.Trim() ?? "";
    private readonly GoogleAuth? google;

    public Accounts(HttpClient http, Action<Uri>? open = null)
    {
        var local = Read("YTIV_GOOGLE_CLIENT_ID");
        var id = local.Length > 0 ? local : typeof(Accounts).Assembly
            .GetCustomAttributes<AssemblyMetadataAttribute>()
            .SingleOrDefault(a => a.Key == "YtivGoogleClientID")?.Value;
        if (string.IsNullOrWhiteSpace(id)) return;
        var secret = local.Length > 0 ? Read("YTIV_GOOGLE_CLIENT_SECRET") : "";
        google = new GoogleAuth(http, id, secret, open ??
            (uri => Process.Start(new ProcessStartInfo(uri.AbsoluteUri) { UseShellExecute = true })));
    }

    public bool CanConnect(Source source) => source == Source.Google && google != null;

    public async Task<Access> Login(Source source, CancellationToken ct)
    {
        if (source != Source.Google || google == null) throw new MissingClientException();
        var cache = await google.Connect(ct);
        return await google.Silent(cache, false, ct);
    }

    public Task<Access> Silent(Source source, byte[] cache, bool force, CancellationToken ct) => source switch
    {
        Source.Google => (google ?? throw new MissingClientException()).Silent(cache, force, ct),
        _ => throw new ArgumentOutOfRangeException(nameof(source))
    };
}

public sealed class MissingClientException : Exception;
