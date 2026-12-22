using System.Collections.Immutable;

namespace Ytiv.Core;

public enum ListMode { Unrestricted, Block, Allow }

public sealed record FocusProfile(string Id, string Name)
{
    public bool IsEnabled { get; init; } = true;
    public ImmutableArray<string> Tags { get; init; } = [];
    public ImmutableArray<string> Calendars { get; init; } = [];

    public ImmutableArray<string> AppIds { get; init; } = [];
    public ListMode ApplicationMode { get; init; }
    public ListMode WebsiteMode { get; init; }
    public ImmutableArray<string> Domains { get; init; } = [];
    public ImmutableArray<string> AllowedPages { get; init; } = [];

    internal static bool IsTagSeparator(char c) =>
        char.IsWhiteSpace(c) || "，、。；：！？（）【】「」『』,;!?()[]".Contains(c);

    public bool IsValid => IsReadable && Tags.All(tag => !tag.Any(IsTagSeparator));

    // 旧配置允许标签带分隔标点。保留其他可用标签和日历名，编辑时再要求纠正。
    public bool IsReadable =>
        !string.IsNullOrWhiteSpace(Id) && !string.IsNullOrWhiteSpace(Name) &&
        Unique(Calendars) && !Tags.IsDefault && !Tags.Any(string.IsNullOrWhiteSpace) &&
        Tags.DistinctBy(tag => tag.Normalize(), StringComparer.OrdinalIgnoreCase).Count() == Tags.Length &&
        Enum.IsDefined(ApplicationMode) && Enum.IsDefined(WebsiteMode) &&
        Unique(AppIds) && Unique(Domains) && Unique(AllowedPages) &&
        AllowedPages.All(page => AllowedPage.Normalize(page) == page) &&
        Domains.All(IsCanonicalDomain) &&
        Tags.All(tag => tag.Length > 1 && tag[0] == '#' &&
            !tag.Skip(1).Any(c => c == '#' || char.IsWhiteSpace(c)));

    private static bool Unique(ImmutableArray<string> values) =>
        !values.IsDefault && !values.Any(string.IsNullOrWhiteSpace) &&
        values.Distinct(StringComparer.Ordinal).Count() == values.Length;

    public bool Permits(string appId, string? host = null) =>
        PermitsListed(ApplicationMode, AppIds.Contains(appId)) &&
        (host == null || PermitsWebsite(host));

    private static bool PermitsListed(ListMode mode, bool listed) => mode switch
    {
        ListMode.Unrestricted => true,
        ListMode.Block => !listed,
        ListMode.Allow => listed,
        _ => throw new ArgumentOutOfRangeException(nameof(mode))
    };

    public bool PermitsWebsite(string host)
    {
        string normalized = host.EndsWith('.') ? host[..^1] : host;
        return PermitsListed(WebsiteMode, Domains.Any(domain =>
            normalized.Equals(domain, StringComparison.OrdinalIgnoreCase) ||
            normalized.EndsWith("." + domain, StringComparison.OrdinalIgnoreCase)));
    }

    public static bool IsCanonicalDomain(string domain) =>
        domain.Length <= 253 && domain.Contains('.') &&
        domain.Split('.').All(label => label.Length is >= 1 and <= 63 &&
            label[0] != '-' && label[^1] != '-' &&
            label.All(c => char.IsAsciiLetterLower(c) || char.IsAsciiDigit(c) || c == '-'));
}
