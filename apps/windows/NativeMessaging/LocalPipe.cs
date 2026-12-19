using System.Diagnostics;
using System.IO;
using System.IO.Pipes;
using System.Runtime.InteropServices;
using System.Security.Principal;
using Microsoft.Win32.SafeHandles;

namespace Ytiv.NativeMessaging;

public sealed class LocalPipe(string name) : IDisposable
{
    internal const PipeOptions Options = PipeOptions.Asynchronous | PipeOptions.CurrentUserOnly;
    private static readonly int Session = CurrentSession();
    private static readonly string Sid = CurrentSid();
    public static string Name => $"Ytiv.v1.{Sid}.{Session}";
    private readonly NamedPipeClientStream pipe = new(".", name, PipeDirection.InOut, Options,
        TokenImpersonationLevel.Identification);
    private bool opened;

    private static int CurrentSession()
    {
        using var process = Process.GetCurrentProcess();
        return process.SessionId;
    }

    private static string CurrentSid()
    {
        using var user = WindowsIdentity.GetCurrent();
        return user.User!.Value;
    }

    public static bool SameSession(string sid, int session, string remoteSid, int remoteSession, bool local) =>
        local && sid == remoteSid && session == remoteSession;

    internal static bool Accept(NamedPipeServerStream client)
    {
        if (!GetNamedPipeClientSessionId(client.SafePipeHandle, out int sessionId)) return false;
        var accepted = false;
        client.RunAsClient(() =>
        {
            using var identity = WindowsIdentity.GetCurrent(true);
            if (identity?.User == null || identity.Groups == null) return;
            var network = new SecurityIdentifier(WellKnownSidType.NetworkSid, null);
            accepted = SameSession(Sid, Session, identity.User.Value, sessionId, !identity.Groups.Contains(network));
        });
        return accepted;
    }

    public async Task<byte[]?> Send(byte[] data)
    {
        using var timeout = new CancellationTokenSource(TimeSpan.FromSeconds(3));
        if (!opened)
        {
            await pipe.ConnectAsync(1500, timeout.Token);
            opened = true;
            if (!GetNamedPipeServerSessionId(pipe.SafePipeHandle, out var sessionId) || sessionId != Session)
                throw new UnauthorizedAccessException();
        }
        await Frames.Write(pipe, data, Frames.RequestLimit, timeout.Token);
        return await Frames.Read(pipe, Frames.ResponseLimit, timeout.Token);
    }

    public void Dispose() => pipe.Dispose();

    [DllImport("kernel32")] private static extern bool GetNamedPipeClientSessionId(SafePipeHandle handle, out int id);
    [DllImport("kernel32")] private static extern bool GetNamedPipeServerSessionId(SafePipeHandle handle, out int id);
}
