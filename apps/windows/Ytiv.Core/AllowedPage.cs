using System.Text.RegularExpressions;

namespace Ytiv.Core;

public static class AllowedPage
{
    public static string? Normalize(string input)
    {
        if (string.IsNullOrEmpty(input) || input.Any(char.IsWhiteSpace) || input.Contains('\\') ||
            !Uri.TryCreate(input, UriKind.Absolute, out var url) || url.Scheme is not ("https" or "http") ||
            url.UserInfo.Length > 0 || !FocusProfile.IsCanonicalDomain(url.Host)) return null;
        var path = url.AbsolutePath;
        if (path.Length > 1 && path.EndsWith('/')) path = path[..^1];
        if (url.IsDefaultPort && url.Host is ("bilibili.com" or "www.bilibili.com" or "m.bilibili.com") &&
            Regex.IsMatch(path, "^/video/BV[A-Za-z0-9]+$"))
            return "https://www.bilibili.com" + path;
        var parameters = url.Query.Length == 0 ? [] : url.Query[1..].Split('&', StringSplitOptions.RemoveEmptyEntries);
        if (url.IsDefaultPort)
        {
            string? video = null;
            if (url.Host is ("youtube.com" or "www.youtube.com" or "m.youtube.com") && path == "/watch")
            {
                var ids = parameters.Select(p => p.Split('=', 2))
                    .Where(p => Uri.UnescapeDataString(p[0]) == "v").ToArray();
                if (ids.Length != 1 || ids[0].Length != 2) return null;
                video = Uri.UnescapeDataString(ids[0][1]);
            }
            else if (url.Host == "youtu.be" && path != "/") video = path[1..];
            if (video != null)
                return Regex.IsMatch(video, @"^[A-Za-z0-9_-]+\z") ? "https://www.youtube.com/watch?v=" + video : null;
        }
        var query = string.Join("&", parameters.Where(KeepParameter));
        return url.GetLeftPart(UriPartial.Authority) + path + (query.Length == 0 ? "" : "?" + query);
    }

    private static bool KeepParameter(string item)
    {
        var key = item.Split('=', 2)[0].ToLowerInvariant();
        return !key.StartsWith("utm_", StringComparison.Ordinal) &&
            key is not ("trackid" or "spm_id_from" or "fbclid" or "gclid");
    }
}
