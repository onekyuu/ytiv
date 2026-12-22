using System.IO;
using System.Text.Json;
using Ytiv.Core;

namespace Ytiv.Desktop.Cloud;

public sealed partial class CloudManager(DesktopSession session, CredentialVault vault, CalendarReader? reader = null,
    Func<Source, byte[], bool, CancellationToken, Task<Access>>? acquire = null)
{
    private CancellationTokenSource? pending;
    private TimeSpan next;
    private (Guid Id, TimeSpan Until, CalDavClient.DirectorySnapshot Directory)? davCache;
    private readonly Dictionary<Guid, TimeSpan> waits = [];
    private TimeSpan Retry => Current is { } c ? waits.GetValueOrDefault(c.Id) : default;
    private TimeSpan? expires;
    private int failures;
    private bool revoked;
    private bool started;
    private string message = "尚未刷新";
    public bool HasIssue => revoked || session.RetainingCurrent || Retry > Clock.Elapsed ||
        expires <= Clock.Elapsed || resourceIssue;
    private bool resourceIssue;
    public bool NeedsReconnect => revoked;
    public bool CanRefresh => !revoked && pending == null && Retry <= Clock.Elapsed;
    public DateTimeOffset? RetryAt => Retry > Clock.Elapsed ? Clock.UtcNow + (Retry - Clock.Elapsed) : null;
    public DateTimeOffset? OfflineEnd => !session.IsManual && session.RetainingCurrent && expires is { } deadline &&
        session.Decision.Current is { } current ? new[] { current.Event.End, Clock.UtcNow + (deadline - Clock.Elapsed) }.Min() : null;
    public TimeSpan? ValidUntil => expires;
    private IClock Clock => session.Clock;
    public string CleanupWarning => pendingCleanup.Count == 0 ? "" : "旧凭据待清理，请重试";
    public string Status => message + (pendingCleanup.Count == 0 ? "" : " · " + CleanupWarning) +
        (expires != null && Clock.Elapsed >= expires ? " · 数据已失效" : "") +
        (LastSuccess is { } last ? $" · 上次成功 {last.ToLocalTime():MM-dd HH:mm:ss}" : "");
    public DateTimeOffset? LastSuccess { get; private set; }

    public Task Start()
    {
        if (started) return Task.CompletedTask;
        started = true;
        RetryCleanup();
        session.Recovered += RetryCleanup;
        session.SourceChanged += Reset;
        session.PollRequested += Poll;
        session.RefreshRequested += Wake;
        return Refresh();
    }

    private void Reset()
    {
        davCache = null;
        var old = pending;
        pending = null;
        old?.Cancel();
        next = Retry;
        expires = null;
        LastSuccess = null;
        failures = 0;
        revoked = false;
        resourceIssue = false;
        message = "尚未刷新";
    }

    private void Wake() => _ = Refresh();

    private void Poll()
    {
        if (pending == null && Clock.Elapsed >= next) Wake();
    }

    public async Task Refresh()
    {
        if (!session.Settings.LinkEnabled || Current is not { } choice || reader == null || acquire == null) return;
        if (revoked) return;
        if (Clock.Elapsed < Retry)
        {
            message = "等待限流结束后重试";
            return;
        }
        pending?.Cancel();
        using var request = new CancellationTokenSource();
        pending = request;
        var ct = request.Token;
        message = "正在刷新";
        var from = Clock.UtcNow;
        try
        {
            var access = await Renew(choice, false, ct);
            var all = new List<FocusEvent>();
            var replayed = false;
            var unavailable = false;
            using var dav = choice.Source == Source.CalDAV ? reader.OpenCalDav(access) : null;
            var selected = choice.Resources;
            var directoryUntil = Clock.Elapsed.Add(TimeSpan.FromMinutes(5));
            if (dav != null)
            {
                if (davCache is { } cached && cached.Id == choice.Id && Clock.Elapsed < cached.Until)
                {
                    dav.Directory = cached.Directory;
                    directoryUntil = cached.Until;
                }
                var calendars = await dav.Calendars(ct);
                var ids = selected.Select(r => r.Id).ToHashSet(StringComparer.Ordinal);
                selected = calendars.Where(r => ids.Contains(r.Id)).ToArray();
                unavailable = selected.Length != ids.Count;
            }
            foreach (var resource in selected)
            {
                try
                {
                    if (dav != null)
                    {
                        all.AddRange(await dav.Events(resource, choice.Id, from, ct));
                        continue;
                    }
                    try { all.AddRange(await reader.Read(choice, resource, access.Token, from, ct)); }
                    catch (ReconnectException) when (!replayed)
                    {
                        replayed = true;
                        access = await Renew(choice, true, ct);
                        all.AddRange(await reader.Read(choice, resource, access.Token, from, ct));
                    }
                }
                catch (ReselectException) { unavailable = true; }
            }
            if (ct.IsCancellationRequested || choice != Current || !session.Settings.LinkEnabled) return;
            if (unavailable && all.Count == 0) throw new ReselectException();
            davCache = !unavailable && dav?.Directory is { } directory ? (choice.Id, directoryUntil, directory) : null;
            LastSuccess = Clock.UtcNow;
            expires = Clock.Elapsed.Add(TimeSpan.FromMinutes(10));
            waits.Remove(choice.Id);
            failures = 0;
            resourceIssue = unavailable;
            message = unavailable ? "部分资源不可用，请重新选择" : $"已刷新 · {all.Count} 项";
            session.Publish(all, expires);
        }
        catch (Exception ex)
        {
            if (ct.IsCancellationRequested) return;
            davCache = null;
            if (ex is MissingClientException or ReconnectException or FileNotFoundException or DirectoryNotFoundException or
                System.Security.Cryptography.CryptographicException)
            {
                revoked = true;
                message = ex is MissingClientException ? ex.Message : "授权不可用，请重新连接";
                session.ClearEvents();
                session.Tick();
                return;
            }
            if (ex is ReselectException)
            {
                resourceIssue = true;
                message = "请检查访问权限并重新选择日历";
                session.ClearEvents();
                session.Tick();
                return;
            }
            session.RetainCurrentOnly();
            if (ex is JsonException or InvalidOperationException)
                message = "响应不完整，请检查日历";
            else
            {
                var requested = (ex as RetryException)?.Delay;
                var seconds = requested is { TotalSeconds: > 0 } delay ? delay.TotalSeconds :
                    Math.Min(300, 30 * Math.Pow(2, Math.Min(failures++, 4)) + Random.Shared.NextDouble() * 5);
                waits[choice.Id] = Clock.Elapsed.Add(TimeSpan.FromSeconds(seconds));
                message = $"暂时无法刷新，等待 {Math.Ceiling(seconds)} 秒后重试";
            }
            session.Tick();
        }
        finally
        {
            if (pending == request)
            {
                var interval = TimeSpan.FromMinutes(choice.Source == Source.CalDAV ? 1 : 5);
                next = Retry > Clock.Elapsed ? Retry : Clock.Elapsed.Add(interval);
                pending = null;
            }
        }
    }

    public Connection? Current => session.Settings.Calendars?.Active;
    public string[] Names => Current?.Resources.Select(r => r.Name).Distinct().ToArray() ?? [];

    private Connection[] Saved => session.Settings.Calendars?.Saved ?? [];
    public Connection? Find(Source source) => Saved.FirstOrDefault(c => c.Source == source);

    private readonly Dictionary<Guid, Task<Access>> renewals = [];

    private async Task<Access> Renew(Connection choice, bool force, CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        if (renewals.TryGetValue(choice.Id, out var running))
            return await running.WaitAsync(ct);
        var task = Rotate(choice, force, ct);
        renewals.Add(choice.Id, task);
        try { return await task; }
        finally { renewals.Remove(choice.Id); }
    }

    private async Task<Access> Rotate(Connection choice, bool force, CancellationToken ct)
    {
        var data = vault.Load(choice.Id);
        var access = await acquire!(choice.Source, data, force, ct);
        // 只轮换原连接仍然匹配的凭据。迟到结果不得发布日程或复活连接。
        if (Find(choice.Source)?.Id != choice.Id) throw new OperationCanceledException();
        if (!data.SequenceEqual(access.Cache) && vault.Load(choice.Id).SequenceEqual(data))
            vault.Save(choice.Id, access.Cache);
        ct.ThrowIfCancellationRequested();
        return access;
    }

    // 与断开或替换一起持久化旧 ID。删除可重复执行，下次保存连接时再移除已完成的 ID。
    private readonly HashSet<Guid> pendingCleanup = [.. session.Settings.Calendars?.PendingCleanup ?? []];

    public void RetryCleanup()
    {
        pendingCleanup.Clear();
        pendingCleanup.UnionWith(session.Settings.Calendars?.PendingCleanup ?? []);
        foreach (var id in pendingCleanup.ToArray())
        {
            if (Saved.Any(c => c.Id == id)) continue;
            try
            {
                vault.Delete(id);
                pendingCleanup.Remove(id);
            }
            catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
            {
                // 下次启动或用户重试时继续清理，保留状态提示。
            }
        }
    }

    private void SaveConnections(Source? selected, Connection[] saved, bool enabled, Guid? retired)
    {
        var cleanup = new HashSet<Guid>(pendingCleanup);
        if (retired.HasValue) cleanup.Add(retired.Value);
        session.Save(session.Settings with
        {
            Calendars = new(selected, saved, PendingCleanup: [.. cleanup]),
            LinkEnabled = enabled
        });
        RetryCleanup();
    }

    public void Commit(Connection choice, byte[]? cache = null)
    {
        var old = Find(choice.Source);
        if (!choice.IsValid || (cache == null ? old?.Id != choice.Id : Saved.Any(c => c.Id == choice.Id)))
            throw new InvalidDataException();
        var reselecting = choice.SameSelection(Current);
        var saved = Saved.Where(c => c.Source != choice.Source).Append(choice).ToArray();
        if (cache != null) vault.Save(choice.Id, cache);
        try
        {
            SaveConnections(choice.Source, saved, session.Settings.LinkEnabled,
                old?.Id != choice.Id ? old?.Id : null);
        }
        catch
        {
            if (cache != null) vault.Delete(choice.Id);
            throw;
        }
        if (old != null && old.Id != choice.Id) waits.Remove(old.Id);
        if (started && reselecting)
        {
            davCache = null;
            revoked = false;
            Wake();
        }
    }

    public void Disconnect(Source source)
    {
        if (Find(source) is not { } choice) return;
        var active = Current?.Source == source;
        SaveConnections(active ? null : Current?.Source, Saved.Where(c => c.Source != source).ToArray(),
            !active && session.Settings.LinkEnabled, choice.Id);
        waits.Remove(choice.Id);
    }
}
