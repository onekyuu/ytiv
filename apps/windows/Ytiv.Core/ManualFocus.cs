namespace Ytiv.Core;

public sealed partial class FocusSchedule
{
    public FocusSession? Manual { get; private set; }

    public bool ManualStarted { get; private set; }
    public string? ManualNotice { get; private set; }
    public bool IsManual => Manual != null && Manual.Event.Id == current?.Event.Id;

    public string? Plan(FocusProfile profile, DateTimeOffset start, int minutes, DateTimeOffset now,
        IReadOnlyList<FocusEvent> events, IReadOnlyList<FocusProfile> profiles)
    {
        if (Manual != null) return "已有手动专注或预约。";
        var selected = profiles.FirstOrDefault(p => p.IsEnabled && p.Id == profile.Id && p.IsReadable);
        if (selected == null) return "请选择已启用的模式。";
        if (start < now) return "请选择未来的开始时间。";
        if (minutes <= 0 || minutes > (DateTimeOffset.MaxValue - start.ToUniversalTime()).TotalMinutes)
            return "请输入有效的正整数分钟数。";
        var end = start.ToUniversalTime().AddMinutes(minutes);
        var enabled = profiles.Where(p => p.IsEnabled && p.IsReadable).ToArray();
        foreach (var item in events)
        {
            if (item.IsAllDay || item.IsCancelled || skipped.Contains(item.Id) ||
                item.Start >= item.End || item.End <= now || item.Start >= end) continue;
            if (Match(item, enabled, item.Start <= now ? snapshots.GetValueOrDefault(item.Id) : null) == null)
                continue;
            if (item.Start <= now) return "日历专注进行中，结束后可新建手动专注。";
            if (start < item.End) return "该时段与已有日历专注冲突，请调整开始时间或时长";
        }
        Manual = new(new("manual-" + Guid.NewGuid(), start, end, Title: "手动专注"), selected);
        ManualNotice = null;
        return null;
    }

    public void CancelReservation()
    {
        if (!ManualStarted) Manual = null;
    }

    public void ResetCalendar()
    {
        snapshots.Clear();
        skipped.Clear();
        if (!IsManual) Select(null, null);
    }

    private void UpdateManual(FocusProfile[] enabled, DateTimeOffset now)
    {
        if (Manual == null) return;
        if (Manual.Event.End <= now || skipped.Remove(Manual.Event.Id))
        {
            Manual = null;
            ManualStarted = false;
        }
        else if (!ManualStarted)
        {
            var profile = enabled.FirstOrDefault(p => p.Id == Manual.Profile.Id);
            if (profile == null)
            {
                Manual = null;
                ManualNotice = "预约模式已停用或删除，已取消手动专注。";
            }
            else Manual = Manual with { Profile = profile };
        }
    }
}
