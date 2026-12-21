using System.IO;
using System.Buffers.Text;
using System.Net;
using System.Net.Http;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Web;

namespace Ytiv.Desktop.Cloud;

public sealed class GoogleAuth(HttpClient http, string clientId, string secret, Action<Uri> open)
{
    private const string Scopes = "https://www.googleapis.com/auth/calendar.calendarlist.readonly " +
        "https://www.googleapis.com/auth/calendar.events.readonly";
    private static string RandomValue() => Base64Url.EncodeToString(RandomNumberGenerator.GetBytes(32));

    public async Task<byte[]> Connect(CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        using var timeout = CancellationTokenSource.CreateLinkedTokenSource(ct);
        timeout.CancelAfter(TimeSpan.FromMinutes(5));
        using var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        var redirect = $"http://127.0.0.1:{((IPEndPoint)listener.LocalEndpoint).Port}/";
        var state = RandomValue();
        var verifier = RandomValue();
        var challenge = Base64Url.EncodeToString(SHA256.HashData(Encoding.ASCII.GetBytes(verifier)));
        open(new Uri("https://accounts.google.com/o/oauth2/v2/auth?response_type=code&access_type=offline" +
            $"&client_id={Uri.EscapeDataString(clientId)}&redirect_uri={Uri.EscapeDataString(redirect)}" +
            $"&scope={Uri.EscapeDataString(Scopes)}&state={state}&code_challenge_method=S256&code_challenge={challenge}"));

        using var socket = await listener.AcceptTcpClientAsync(timeout.Token);
        using var stream = socket.GetStream();
        using var reader = new StreamReader(stream);
        var line = (await reader.ReadLineAsync(timeout.Token))?.Split(' ');
        if (line is not ["GET", var path, _] || !path.StartsWith("/?", StringComparison.Ordinal))
            throw new ReconnectException();
        while (await reader.ReadLineAsync(timeout.Token) is { Length: > 0 }) { }
        var q = HttpUtility.ParseQueryString(path[1..]);
        await stream.WriteAsync("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Length: 15\r\n\r\nReturn to Ytiv."u8.ToArray(), timeout.Token);
        socket.Close();
        if (q["state"] != state || q["error"] != null || string.IsNullOrWhiteSpace(q["code"]))
            throw new ReconnectException();
        var token = await Exchange(new()
        {
            ["grant_type"] = "authorization_code", ["code"] = q["code"]!,
            ["code_verifier"] = verifier, ["redirect_uri"] = redirect
        }, null, timeout.Token);
        return token.Cache;
    }

    private async Task<Access> Exchange(Dictionary<string, string> form, string? previous, CancellationToken ct)
    {
        form["client_id"] = clientId;
        if (secret.Length != 0) form["client_secret"] = secret;
        using var response = await http.PostAsync("https://oauth2.googleapis.com/token", new FormUrlEncodedContent(form), ct);
        if (response.StatusCode is HttpStatusCode.BadRequest or HttpStatusCode.Unauthorized)
        {
            var failure = JsonSerializer.Deserialize<JsonElement>(await response.Content.ReadAsStringAsync(ct));
            var error = failure.Text("error");
            if (error == "invalid_client" || (error == "invalid_request" &&
                failure.Text("error_description")?.Contains("client_secret") == true))
                throw new MissingClientException();
            if (error == "invalid_grant") throw new ReconnectException();
        }
        if (!response.IsSuccessStatusCode) throw new RetryException(response.Headers.RetryAfter?.Delta);
        var value = JsonSerializer.Deserialize<JsonElement>(await response.Content.ReadAsStringAsync(ct));
        var refresh = value.Text("refresh_token") ?? previous;
        if (string.IsNullOrWhiteSpace(refresh) || string.IsNullOrWhiteSpace(value.Text("access_token")))
            throw new ReconnectException();
        validUntil = DateTimeOffset.UtcNow.AddSeconds(value.Field("expires_in").GetInt32() - 60);
        return current = new(value.Text("access_token")!, Encoding.UTF8.GetBytes(refresh));
    }

    private Access? current;
    private DateTimeOffset validUntil;

    public Task<Access> Silent(byte[] cache, bool force, CancellationToken ct)
    {
        if (!force && current != null && validUntil > DateTimeOffset.UtcNow && cache.SequenceEqual(current.Cache))
            return Task.FromResult(current);
        var refresh = Encoding.UTF8.GetString(cache);
        return Exchange(new() { ["grant_type"] = "refresh_token", ["refresh_token"] = refresh }, refresh, ct);
    }
}
