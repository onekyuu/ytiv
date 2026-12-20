using System.Windows;
using System.Windows.Controls;
using Ytiv.Desktop.Applications;

namespace Ytiv.Desktop;

public partial class MainWindow
{
    private ForegroundGuard? guard;
    public void AttachGuard(ForegroundGuard value)
    {
        guard = value;
        guard.Notice += Blocked;
        session.Changed += UpdateBlock;
        Closed += (_, _) =>
        {
            value.Notice -= Blocked;
            session.Changed -= UpdateBlock;
        };
        Blocked();
    }

    private bool pendingBlock;
    private bool dismissed;

    private void Blocked()
    {
        if (guard?.Blocked != null && guard.Warning.Length == 0)
        {
            dismissed = false;
            pendingBlock = !IsEnabled;
            if (!pendingBlock) Reveal();
        }
        UpdateBlock();
    }

    private void Continue(object sender, RoutedEventArgs e)
    {
        dismissed = true;
        UpdateBlock();
    }

    private void UpdateBlock()
    {
        Coverage.Text = guard?.Warning;
        Coverage.Visibility = string.IsNullOrEmpty(Coverage.Text) ? Visibility.Collapsed : Visibility.Visible;
        var target = guard?.Blocked;
        BlockActions.Visibility = Visibility.Collapsed;
        if (target == null || dismissed || session.Decision.Current is not { } focus) return;
        var granted = session.HasGrant(target);
        var fallback = browser?.Restricts(target.Value) == true;
        if (!granted && !Restricted(target)) return;
        BlockActions.Visibility = Visibility.Visible;
        var name = AppPresentation.Name(target.Value);
        var reason = focus.Profile.ApplicationMode == Core.ListMode.Allow ? "不在应用白名单中" : "在应用黑名单中";
        if (fallback) reason = "Chrome 超过 10 秒未同步";
        if (granted) reason = "已临时放行";
        BlockInfo.Text = $"{name} · {reason}\n「{focus.Profile.Name}」结束于 {focus.Event.End.ToLocalTime():HH:mm}";
        ReturnApp.Visibility = granted ? Visibility.Visible : Visibility.Collapsed;
        AllowApp.Visibility = granted ? Visibility.Collapsed : Visibility.Visible;
        RepairChrome.Visibility = fallback ? Visibility.Visible : Visibility.Collapsed;
    }

    private void AllowBlocked(object sender, RoutedEventArgs e)
    {
        if (guard?.Blocked is { } target) OpenRelease(target);
    }

    private void ReturnBlocked(object sender, RoutedEventArgs e)
    {
        if (guard?.ReturnToWindow() != true) Message.Text = "无法恢复原窗口，请从任务栏手动返回。";
    }
}
