using System.Globalization;
using System.Windows;
using Ytiv.Core;

namespace Ytiv.Desktop;

public partial class ManualFocusWindow : DesktopWindow
{
    private readonly DesktopSession session;

    public ManualFocusWindow(DesktopSession session)
    {
        this.session = session;
        InitializeComponent();
        Mode.ItemsSource = session.Settings.Profiles.Where(p => p.IsEnabled).ToArray();
        Mode.SelectedIndex = 0;
        var later = session.Clock.UtcNow.LocalDateTime.AddMinutes(5);
        Day.SelectedDate = later.Date;
        StartTime.Text = later.ToString("HH:mm", CultureInfo.InvariantCulture);
        Scheduled.Checked += Edited;
        Scheduled.Unchecked += Edited;
        Day.SelectedDateChanged += Edited;
        StartTime.TextChanged += Edited;
        Minutes.TextChanged += Edited;
        session.Changed += Preview;
        Closed += (_, _) => session.Changed -= Preview;
        Preview();
    }

    private void Edited(object? sender, RoutedEventArgs e)
    {
        Issue.Text = "";
        Preview();
    }

    private string? Read(out DateTimeOffset? start, out int minutes)
    {
        start = null;
        if (!int.TryParse(Minutes.Text, out minutes) || minutes <= 0) return "请输入正整数分钟数。";
        if (Scheduled.IsChecked == true)
        {
            if (Day.SelectedDate is not { } date || !TimeOnly.TryParseExact(StartTime.Text, "HH:mm",
                CultureInfo.InvariantCulture, DateTimeStyles.None, out var time))
                return "请选择日期并输入 24 小时制时间，例如 14:30。";
            var local = DateTime.SpecifyKind(date.Date + time.ToTimeSpan(), DateTimeKind.Unspecified);
            if (TimeZoneInfo.Local.IsInvalidTime(local) || TimeZoneInfo.Local.IsAmbiguousTime(local))
                return "该时刻因夏令时无法确定，请选择其他时间。";
            try { start = new DateTimeOffset(local); }
            catch (ArgumentException) { return "请选择有效的开始时间。"; }
            if (start < session.Clock.UtcNow) return "请选择未来的开始时间。";
        }
        return null;
    }

    private void Preview()
    {
        var later = Scheduled.IsChecked == true;
        When.Visibility = later ? Visibility.Visible : Visibility.Collapsed;
        ConfirmManual.Content = later ? "确认预约" : "立即开始";
        var problem = Read(out var start, out var minutes);
        if (problem != null) { EndPreview.Text = problem; return; }
        try { EndPreview.Text = $"预计结束    {(start ?? session.Clock.UtcNow).ToUniversalTime().AddMinutes(minutes).ToLocalTime():yyyy-MM-dd HH:mm}"; }
        catch (ArgumentOutOfRangeException) { EndPreview.Text = "结束时间超出范围。"; }
    }

    private void Confirm(object sender, RoutedEventArgs e)
    {
        var problem = Read(out var start, out var minutes);
        problem ??= Mode.SelectedItem is FocusProfile profile
            ? session.PlanManual(profile, start, minutes) : "请选择已启用的模式。";
        if (problem == null) Close();
        else Issue.Text = problem;
    }
}
