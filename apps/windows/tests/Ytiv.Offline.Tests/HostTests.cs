using System.Text;
using Ytiv.NativeMessaging;
using Ytiv.Desktop.Browser;

namespace Ytiv.Offline.Tests;

// Real pipe connections have a short deadline. Keep unrelated suites off the shared worker pool.
[CollectionDefinition(nameof(NativePipeCollection), DisableParallelization = true)]
public sealed class NativePipeCollection { }

[Collection(nameof(NativePipeCollection))]
public class HostTests
{
    private const string Origin = "chrome-extension://kkjebfhpdhgdkgkfkbekpjmmgdfheonn/";

    [Fact]
    public async Task BinaryHostChecksOriginAndFrameLimits()
    {
        var ping = Encoding.UTF8.GetBytes("""{"type":"ping"}""");
        var frame = BitConverter.GetBytes(ping.Length).Concat(ping).ToArray();
        var calls = 0;
        Task<byte[]?> Echo(byte[] bytes) { calls++; return Task.FromResult<byte[]?>(bytes); }
        using var output = new MemoryStream();
        Assert.Equal(0, await Frames.Relay([Origin, "--parent-window=0"], new MemoryStream(frame), output, Echo));
        Assert.Equal(frame, output.ToArray());
        Assert.NotEqual(0, await Frames.Relay([Origin + "evil"], new MemoryStream(frame), output, Echo));
        foreach (var bad in new[] { frame[..2], frame[..^1], BitConverter.GetBytes(4097),
            new byte[] { 1, 0, 0, 0, 255 }, BitConverter.GetBytes(-1) })
            Assert.NotEqual(0, await Frames.Relay([Origin], new MemoryStream(bad), output, Echo));
        Assert.Equal(1, calls);
        Assert.NotEqual(0, await Frames.Relay([Origin], new MemoryStream(frame), output,
            _ => Task.FromResult<byte[]?>(new byte[1048577])));
        Assert.Equal(frame, output.ToArray());
    }

    [Fact]
    public async Task LocalSessionSupportsTwoClients()
    {
        var name = "ytiv-test-" + Guid.NewGuid().ToString("N");
        using var server = new PipeListener(name, b => Task.FromResult<byte[]?>(b));
        using var one = new LocalPipe(name);
        using var two = new LocalPipe(name);
        var ping = Encoding.UTF8.GetBytes("""{"type":"ping"}""");
        var results = await Task.WhenAll(one.Send(ping), two.Send(ping));
        Assert.All(results, reply => Assert.Equal(ping, reply));
        Assert.Equal(ping, await one.Send(ping));
        Assert.False(LocalPipe.SameSession("user", 2, "user", 3, true));
        Assert.False(LocalPipe.SameSession("user", 2, "other", 2, true));
        Assert.False(LocalPipe.SameSession("user", 2, "user", 2, false));
    }
}
