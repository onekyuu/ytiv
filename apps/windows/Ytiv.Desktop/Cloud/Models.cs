using System.Text.Json;

namespace Ytiv.Desktop.Cloud;

public sealed class ReconnectException() : Exception("授权不可用，请重新连接。");
public sealed class ReselectException() : Exception("请检查共享权限并重新选择资源或属性。");
public sealed class RetryException(TimeSpan? delay = null) : Exception("暂时无法刷新。")
{
    public TimeSpan? Delay => delay;
}

public sealed record Access(string Token, byte[] Cache)
{
    public override string ToString() => "[protected]";
}

internal static class Fields
{
    public static bool Flag(this JsonElement e, string name) =>
        e.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.True;
    public static string Required(this JsonElement e, string name) =>
        e.Text(name) is { Length: > 0 } s ? s : throw new JsonException();
    public static JsonElement Field(this JsonElement e, string name) =>
        e.TryGetProperty(name, out var value) ? value : throw new JsonException();

    public static string? Text(this JsonElement e, string name) =>
        e.ValueKind == JsonValueKind.Object && e.TryGetProperty(name, out var value) && value.ValueKind == JsonValueKind.String
            ? value.GetString() : null;
}

public enum Source { Google, Outlook, Notion }
public sealed record Resource(string Id, string Name);
public sealed record Connection(Source Source, Guid Id, Resource[] Resources, string Database = "", BindingIds? Mapping = null)
{
    // 日历显示名和勾选顺序不决定调度会话的身份。
    public bool SameSelection(Connection? other) =>
        ReferenceEquals(this, other) || other != null && Source == other.Source && Id == other.Id &&
        Database == other.Database && Mapping == other.Mapping &&
        Resources.Select(r => r.Id).ToHashSet(StringComparer.Ordinal).SetEquals(other.Resources.Select(r => r.Id));

    public bool IsValid => Enum.IsDefined(Source) && Id != Guid.Empty && Resources is { Length: > 0 } &&
        Resources.All(r => r != null && !string.IsNullOrWhiteSpace(r.Id) && r.Name != null) &&
        Resources.DistinctBy(r => r.Id).Count() == Resources.Length &&
        (Source != Source.Notion || (Resources.Length == 1 && !string.IsNullOrWhiteSpace(Database) &&
            Mapping is { Title.Length: > 0, Date.Length: > 0 }));
}
public sealed record CalendarSettings(Source? Selected, Connection[] Saved, int Version = 1,
    Guid[]? PendingCleanup = null)
{
    public Connection? Active => Saved.FirstOrDefault(c => c.Source == Selected);
    public bool IsValid => Version == 1 && Saved != null && Saved.All(c => c is { IsValid: true }) &&
        Saved.DistinctBy(c => c.Source).Count() == Saved.Length && Saved.DistinctBy(c => c.Id).Count() == Saved.Length &&
        (Selected == null || Active != null) &&
        (PendingCleanup == null || PendingCleanup.All(id => id != Guid.Empty && Saved.All(c => c.Id != id)));
}
public sealed record BindingIds(string Title, string Date, string? Memo);
public sealed record Column(string Id, string Name, string Type);
