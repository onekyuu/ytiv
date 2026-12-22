using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using System.Text.Json.Serialization;
using Ytiv.Core;

namespace Ytiv.Desktop.Browser;

public sealed class BrowserSession(DesktopSession session, Func<TimeSpan?> validUntil, string? instance = null)
{
    private readonly string client = instance ?? Guid.NewGuid().ToString("N");
    private static readonly JsonSerializerOptions SnapshotOptions = new()
    {
        DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull
    };
    private int revision;
    private string? previous;
    private DateTimeOffset? epoch;
    public TimeSpan? LastSync { get; private set; }
    public bool Probed { get; private set; }
    public bool Incognito { get; private set; }

    public event Action<AccessTarget>? RequestAccess;

    public byte[]? Reply(byte[] data)
    {
        JsonElement request;
        try { request = JsonSerializer.Deserialize<JsonElement>(data); }
        catch (JsonException) { return null; }
        if (request.ValueKind != JsonValueKind.Object || !request.TryGetProperty("type", out var type) ||
            type.ValueKind != JsonValueKind.String) return null;
        var fields = request.EnumerateObject().Count();
        if (type.GetString() == "ping" && fields == 1)
        {
            Probed = true;
            return JsonSerializer.SerializeToUtf8Bytes(new { type = "pong", client = "Ytiv" });
        }
        if (!request.TryGetProperty("v", out var v) || v.ValueKind != JsonValueKind.Number ||
            !v.TryGetInt32(out var version) || version != 1) return null;
        if (type.GetString() == "unlock" && fields == 5)
        {
            if (!request.TryGetProperty("host", out var host) || host.ValueKind != JsonValueKind.String ||
                !FocusProfile.IsCanonicalDomain(host.GetString()!) ||
                !request.TryGetProperty("instance", out var origin) || origin.ValueKind != JsonValueKind.String ||
                !request.TryGetProperty("revision", out var rev) || rev.ValueKind != JsonValueKind.Number ||
                !rev.TryGetInt32(out int expected)) return null;
            Snapshot();
            var target = new AccessTarget(TargetKind.Website, host.GetString()!);
            var accepted = previous != null && origin.GetString() == client && expected == revision &&
                session.Decision.Current is { } focus && !focus.Profile.PermitsWebsite(target.Value) &&
                !session.HasGrant(target) && RequestAccess != null;
            if (accepted) RequestAccess?.Invoke(target);
            return JsonSerializer.SerializeToUtf8Bytes(new { type = "unlockResult", v = 1, accepted });
        }
        if (type.GetString() != "sync" || fields != 3 || !request.TryGetProperty("incognito", out var flag) ||
            flag.ValueKind is not (JsonValueKind.True or JsonValueKind.False)) return null;
        LastSync = session.Clock.Elapsed;
        Incognito = flag.GetBoolean();
        return Snapshot();
    }

    private byte[] Snapshot()
    {
        var clock = session.Clock;
        var now = clock.UtcNow;
        var elapsed = clock.Elapsed;
        // 单调时钟截止只在系统改时后重新映射，避免每次心跳因采样抖动改变修订。
        if (epoch == null || (now - elapsed - epoch.Value).Duration() > TimeSpan.FromMilliseconds(100))
            epoch = now - elapsed;
        var focus = session.Decision.Current;
        var end = session.Decision.NextChange ?? focus?.Event.End ?? now;
        if (validUntil() is { } expiry && epoch.Value + expiry < end) end = epoch.Value + expiry;
        if (focus == null || focus.Profile.WebsiteMode == ListMode.Unrestricted || now >= end ||
            now < focus.Event.Start)
        {
            Revise(null);
            return JsonSerializer.SerializeToUtf8Bytes(new { v = 1, type = "clear", instance = client, revision });
        }
        var profile = focus.Profile;
        var mode = profile.WebsiteMode == ListMode.Block ? "block" : "allow";
        var pageHashes = profile.WebsiteMode == ListMode.Allow && !profile.AllowedPages.IsEmpty
            ? profile.AllowedPages.Select(page => Convert.ToHexStringLower(SHA256.HashData(Encoding.UTF8.GetBytes(page)))).ToArray()
            : null;
        var endMs = end.ToUnixTimeMilliseconds();
        var grants = new SortedDictionary<string, long>(StringComparer.Ordinal);
        foreach (var target in session.ActiveGrants)
            if (target.Kind == TargetKind.Website && session.GrantDeadline(target) is { } deadline)
                grants[target.Value] = Math.Min(endMs, (epoch.Value + deadline).ToUnixTimeMilliseconds());
        Revise(JsonSerializer.Serialize(new { focus.Event.Id, Profile = profile.Id, profile.Name, mode, profile.Domains,
            pageHashes, endMs, grants }));
        return JsonSerializer.SerializeToUtf8Bytes(new { v = 1, type = "state", instance = client, revision,
            name = profile.Name, mode, domains = profile.Domains, pageHashes, endMs, grants }, SnapshotOptions);
    }

    private void Revise(string? rules)
    {
        if (rules == previous) return;
        revision++;
        previous = rules;
    }

    private readonly Dictionary<string, TimeSpan> monitoring = [];
    private static readonly TimeSpan Grace = TimeSpan.FromSeconds(10);
    public bool Connected => LastSync is { } last && session.Clock.Elapsed - last <= Grace;
    public bool Fallback => monitoring.Keys.Any(Restricts);

    public void Observe(IEnumerable<string> running)
    {
        var profile = session.Decision.Current?.Profile;
        if (profile == null || profile.WebsiteMode == ListMode.Unrestricted ||
            profile.WebsiteMode == ListMode.Block && profile.Domains.Length == 0)
        {
            monitoring.Clear();
            return;
        }
        var allowed = running.Where(id => profile.Permits(id) ||
            session.HasGrant(new(TargetKind.Application, id))).ToHashSet();
        foreach (var id in monitoring.Keys.Except(allowed).ToArray()) monitoring.Remove(id);
        foreach (var id in allowed) monitoring.TryAdd(id, session.Clock.Elapsed);
    }

    public bool Restricts(string id) => monitoring.TryGetValue(id, out var since) &&
        !Connected && session.Clock.Elapsed - since > Grace;
}
