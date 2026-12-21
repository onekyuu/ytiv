using System.Collections.Immutable;
using System.IO;
using System.Text.Json;
using System.Text.Json.Serialization;
using Ytiv.Core;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Desktop;

public sealed record DesktopSettings(ImmutableArray<FocusProfile> Profiles,
    int TemporaryAccessMinutes = 3, bool LinkEnabled = false, [property: JsonRequired] int Version = 1,
    CalendarSettings? Calendars = null, bool GuideDismissed = false,
    bool EndNotifications = true, bool NotificationSound = true, bool SwitchNotifications = true);

public sealed class SettingsStore(string directory)
{
    public string FilePath { get; } = Path.Combine(directory, "settings.json");
    private static readonly JsonSerializerOptions Options = new()
    {
        IgnoreReadOnlyProperties = true,
        WriteIndented = true
    };

    public static SettingsStore ForCurrentUser() =>
        new(Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "Ytiv"));

    private DesktopSettings Read(string path, bool migrate = false)
    {
        DesktopSettings? data;
        try
        {
            data = JsonSerializer.Deserialize<DesktopSettings>(File.ReadAllBytes(path), Options);
        }
        catch (JsonException)
        {
            throw new InvalidDataException("无法读取模式配置。");
        }
        bool migrated = false;
        // Version 1 stored Outlook and Notion as 1 and 2. Unknown values must still fail validation.
        if (migrate && data?.Calendars is { Version: 1, Saved: not null } calendars)
        {
            static bool Retired(Source? source) => (int?)source is 1 or 2;
            var retired = calendars.Saved.Where(c => Retired(c?.Source)).Select(c => c.Id).ToArray();
            var pause = Retired(calendars.Selected);
            if (pause || retired.Length != 0)
            {
                migrated = true;
                data = data with
                {
                    LinkEnabled = !pause && data.LinkEnabled,
                    Calendars = calendars with
                    {
                        Selected = pause ? null : calendars.Selected,
                        Saved = [.. calendars.Saved.Where(c => !Retired(c?.Source))],
                        PendingCleanup = [.. calendars.PendingCleanup ?? [], .. retired]
                    }
                };
            }
        }
        if (data is not { Version: 1, TemporaryAccessMinutes: > 0 } || data.Profiles.IsDefault ||
            data.Calendars is { IsValid: false } ||
            data.Profiles.Any(p => p is not { IsReadable: true }) ||
            data.Profiles.DistinctBy(p => p.Id).Count() != data.Profiles.Length)
            throw new InvalidDataException();
        if (migrated && path == FilePath) Write(data, FilePath + ".bak");
        return data;
    }

    public DesktopSettings Load() => File.Exists(FilePath) ? Read(FilePath, migrate: true) : new([]);

    public void Save(DesktopSettings settings)
    {
        var original = Load();
        if (settings.Profiles.IsDefault || settings.Profiles.Any(profile =>
            profile is not { IsReadable: true } || !profile.IsValid &&
            !original.Profiles.Any(old => old.Id == profile.Id && old.Tags.SequenceEqual(profile.Tags))))
            throw new InvalidDataException();
        Write(settings, FilePath + ".bak");
    }

    internal DesktopSettings? Backup() => File.Exists(FilePath + ".bak") ? Read(FilePath + ".bak", migrate: true) : null;

    public DesktopSettings Recover(bool useBackup)
    {
        DesktopSettings replacement = useBackup ? Read(FilePath + ".bak", migrate: true) : new([]);
        Write(replacement, $"{FilePath}.{Guid.NewGuid():N}.damaged");
        return replacement;
    }

    private void Write(DesktopSettings settings, string backup)
    {
        Directory.CreateDirectory(directory);
        var temp = Path.Combine(directory, $"{Guid.NewGuid():N}.tmp");
        try
        {
            using (var stream = new FileStream(temp, FileMode.CreateNew, FileAccess.Write, FileShare.None))
            {
                JsonSerializer.Serialize(stream, settings, Options);
                stream.Flush(flushToDisk: true);
            }
            Read(temp);
            if (File.Exists(FilePath))
                File.Replace(temp, FilePath, backup);
            else
                File.Move(temp, FilePath);
        }
        finally
        {
            File.Delete(temp);
        }
    }
}
