using System.IO;
using System.Text.Json;

namespace Ytiv.NativeMessaging;

public static class Frames
{
    public const string Origin = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/";
    public const int RequestLimit = 4096;
    public const int ResponseLimit = 1024 * 1024;

    public static async Task<int> Relay(string[] args, Stream input, Stream output, Func<byte[], Task<byte[]?>> reply)
    {
        if (args.Length is < 1 or > 2 || args[0] != Origin) return 1;
        const string prefix = "--parent-window=";
        if (args.Length == 2 && (!args[1].StartsWith(prefix, StringComparison.Ordinal) ||
            !ulong.TryParse(args[1].AsSpan(prefix.Length), out _))) return 1;
        try
        {
            while (await Read(input, RequestLimit, default) is { } request)
            {
                var response = await reply(request);
                if (response == null) return 1;
                await Write(output, response, ResponseLimit, default);
            }
            return 0;
        }
        catch (Exception error) when (error is IOException or InvalidDataException or JsonException or
            OperationCanceledException or UnauthorizedAccessException or TimeoutException) { return 1; }
    }

    internal static async Task<byte[]?> Read(Stream stream, int limit, CancellationToken token)
    {
        var header = new byte[4];
        if (await stream.ReadAsync(header.AsMemory(0, 1), token) == 0) return null;
        await stream.ReadExactlyAsync(header.AsMemory(1), token);
        int size = BitConverter.ToInt32(header);
        if (size < 1 || size > limit) throw new InvalidDataException();
        var bytes = new byte[size];
        await stream.ReadExactlyAsync(bytes, token);
        using var json = JsonDocument.Parse(bytes);
        if (json.RootElement.ValueKind != JsonValueKind.Object) throw new InvalidDataException();
        return bytes;
    }

    internal static async Task Write(Stream stream, byte[] bytes, int limit, CancellationToken token)
    {
        if (bytes.Length < 1 || bytes.Length > limit) throw new InvalidDataException();
        await stream.WriteAsync(BitConverter.GetBytes(bytes.Length), token);
        await stream.WriteAsync(bytes, token);
        await stream.FlushAsync(token);
    }
}
