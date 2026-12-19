using System.IO;
using System.IO.Pipes;
using System.Text.Json;
using Ytiv.NativeMessaging;

namespace Ytiv.Desktop.Browser;

public sealed class PipeListener : IDisposable
{
    private readonly CancellationTokenSource stop = new();

    public PipeListener(string name, Func<byte[], Task<byte[]?>> reply)
    {
        var token = stop.Token;
        _ = Task.Run(() => Listen(name, reply, token));
    }

    private static async Task Listen(string name, Func<byte[], Task<byte[]?>> reply, CancellationToken token)
    {
        while (!token.IsCancellationRequested)
        {
            NamedPipeServerStream? pipe = null;
            try
            {
                pipe = new(name, PipeDirection.InOut, NamedPipeServerStream.MaxAllowedServerInstances,
                    PipeTransmissionMode.Byte, LocalPipe.Options);
                await pipe.WaitForConnectionAsync(token);
                _ = Serve(pipe, reply, token);
                pipe = null;
            }
            catch (OperationCanceledException) { return; }
            catch (Exception error) when (error is IOException or UnauthorizedAccessException)
            {
                await Task.Delay(1000);
            }
            finally { pipe?.Dispose(); }
        }
    }

    private static async Task Serve(NamedPipeServerStream pipe, Func<byte[], Task<byte[]?>> reply, CancellationToken token)
    {
        using (pipe)
        using (var idle = CancellationTokenSource.CreateLinkedTokenSource(token))
        {
            try
            {
                while (!token.IsCancellationRequested)
                {
                    idle.CancelAfter(TimeSpan.FromSeconds(15));
                    var bytes = await Frames.Read(pipe, Frames.RequestLimit, idle.Token);
                    if (bytes == null || !LocalPipe.Accept(pipe)) return;
                    var result = await reply(bytes);
                    if (result == null) return;
                    await Frames.Write(pipe, result, Frames.ResponseLimit, idle.Token);
                }
            }
            catch (Exception error) when (error is IOException or InvalidDataException or JsonException or
                UnauthorizedAccessException or OperationCanceledException or System.Security.SecurityException)
            {
                // 单个配置断开或请求无效，其他配置继续同步。
            }
        }
    }

    public void Dispose()
    {
        stop.Cancel();
        stop.Dispose();
    }
}
