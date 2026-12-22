using System.Windows;
using System.Windows.Input;
using Ytiv.Core;

namespace Ytiv.Desktop;

public partial class ReleaseWindow : DesktopWindow
{
    private readonly DesktopSession session;
    private readonly AccessTarget? locked;
    private readonly FocusSession original;
    private readonly bool end;
    private readonly Func<AccessTarget, bool> restricted;
    private AccessTarget? holding;
    private string website = "";
    private string application = "";

    internal ReleaseWindow(DesktopSession session, AccessTarget? target, bool end, Func<AccessTarget, bool> restricted)
    {
        this.session = session;
        this.end = end;
        this.restricted = restricted;
        locked = target;
        original = session.Decision.Current ?? throw new InvalidOperationException();
        InitializeComponent();
        Heading.Text = end ? "提前结束本次专注" : "临时放行";
        if (locked != null) Heading.Text += $" · {locked.Value}";
        EventTitle.Text = end ? original.Event.Title : original.Profile.Name;
        Impact.Text = end ? (session.IsManual ? "只结束本次手动专注，不改变日历设置。" :
            "只跳过本次日程，不修改日历。其他匹配日程或仍有效的手动专注会接替。") :
            $"仅放行一个目标，最多 {session.Settings.TemporaryAccessMinutes} 分钟。";
        Hold.Visibility = end ? Visibility.Collapsed : Visibility.Visible;
        TargetPicker.Visibility = end || locked != null ? Visibility.Collapsed : Visibility.Visible;
        if (original.Profile is { WebsiteMode: ListMode.Block, Domains.Length: 1 })
            website = original.Profile.Domains[0];
        TargetType.ItemsSource = new[] { "网站", "应用" };
        TargetType.SelectionChanged += (_, _) =>
        {
            if (TargetType.SelectedIndex < 0) { TargetType.SelectedIndex = 0; return; }
            var site = TargetType.SelectedIndex == 0;
            TargetId.PlaceholderText = site ? "准确主机名，例如 example.org" : "应用标识";
            ChooseApp.Visibility = site ? Visibility.Collapsed : Visibility.Visible;
            TargetId.Text = site ? website : application;
            ValidateInput();
        };
        TargetType.SelectedIndex = 0;
        TargetId.TextChanged += (_, _) =>
        {
            if (TargetType.SelectedIndex == 0) website = TargetId.Text;
            else application = TargetId.Text;
            ValidateInput();
        };
        Reason.TextChanged += (_, _) => ValidateInput();
        session.Changed += UpdateProgress;
        Deactivated += Interrupt;
        Closed += (_, _) =>
        {
            session.Changed -= UpdateProgress;
            session.CancelRequest();
            Reason.Clear();
        };
        UpdateProgress();
    }

    private void PickApplication(object sender, RoutedEventArgs e)
    {
        var picker = new ChoiceWindow(true, Applications.AppCatalog.Installed);
        Present(picker, sender);
        picker.Closed += (_, _) =>
        {
            if (picker.Selection is [var id]) TargetId.Text = id;
        };
    }

    private AccessTarget Target => locked ?? (TargetType.SelectedIndex == 0
        ? new(TargetKind.Website, website.Trim().TrimEnd('.').ToLowerInvariant())
        : new AccessTarget(TargetKind.Application, application.Trim()));

    private void ValidateInput()
    {
        var reason = !string.IsNullOrWhiteSpace(Reason.Text);
        BeginEnd.IsEnabled = reason;
        if (end || holding != null) return;
        var target = Target;
        Hold.IsEnabled = reason && restricted(target);
        Progress.Text = "请保持窗口在前台。松开鼠标或空格键后重新计时。";
        if (target.Value.Length == 0) return;
        if (target.Kind == TargetKind.Website && !FocusProfile.IsCanonicalDomain(target.Value))
            Progress.Text = "请填写不含协议或路径的完整域名。";
        else if (!restricted(target))
            Progress.Text = "此目标已被允许，无需临时放行。";
    }

    private void KeyPress(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Space)
            return;
        e.Handled = true;
        if (!e.IsRepeat)
            StartHold();
    }

    private void KeyRelease(object sender, KeyEventArgs e)
    {
        if (e.Key != Key.Space)
            return;
        e.Handled = true;
        session.Tick();
        Interrupt(sender, e);
    }

    private void StartHold()
    {
        var target = Target;
        if (holding != null || !Hold.IsEnabled || !restricted(target)) return;
        if (!session.BeginHold(target, Reason.Text)) return;
        holding = target;
        Inputs.IsEnabled = false;
        UpdateProgress();
    }

    private void Interrupt(object? sender, EventArgs e)
    {
        if (holding == null) return;
        holding = null;
        session.CancelRequest();
        if (Hold.IsMouseCaptured) Hold.ReleaseMouseCapture();
        Inputs.IsEnabled = true;
        Bar.Value = 0;
        Bar.Visibility = Visibility.Collapsed;
        Hold.Content = "长按 30 秒放行";
        Progress.Text = "长按已中断，请重新按住 30 秒。";
    }

    private void UpdateProgress()
    {
        var current = session.Decision.Current;
        if (current?.Event.Id != original.Event.Id || current.Profile.Id != original.Profile.Id)
        {
            Close();
            return;
        }
        var waiting = end && session.EndRequested;
        BeginEnd.Visibility = end && !waiting ? Visibility.Visible : Visibility.Collapsed;
        ConfirmEnd.Visibility = waiting ? Visibility.Visible : Visibility.Collapsed;
        Inputs.Visibility = waiting ? Visibility.Collapsed : Visibility.Visible;
        Bar.Visibility = waiting || holding != null ? Visibility.Visible : Visibility.Collapsed;
        var left = session.SecondsLeft;
        if (waiting)
        {
            ConfirmEnd.IsEnabled = left == 0;
            Bar.Maximum = 60;
            Bar.Value = 60 - left;
            Progress.Text = left == 0 ? "等待已结束，请手动确认。" : $"还需等待 {left} 秒";
            return;
        }
        if (holding == null)
        {
            if (end) Progress.Text = "";
            ValidateInput();
            return;
        }
        if (session.PendingHold == holding)
        {
            Bar.Maximum = 30;
            Bar.Value = 30 - left;
            Hold.Content = $"继续按住 · {left} 秒";
            Progress.Text = $"还需 {left} 秒";
        }
        else if (session.HasGrant(holding))
        {
            holding = null;
            Close();
        }
        else Interrupt(this, EventArgs.Empty);
    }

    private void PointerPress(object sender, MouseButtonEventArgs e)
    {
        e.Handled = true;
        Hold.Focus();
        if (!Hold.CaptureMouse())
            return;
        StartHold();
        if (holding == null)
            Hold.ReleaseMouseCapture();
    }

    private void PointerRelease(object sender, MouseButtonEventArgs e)
    {
        e.Handled = true;
        session.Tick();
        Interrupt(sender, e);
    }

    private void RequestEnd(object sender, RoutedEventArgs e)
    {
        if (!session.RequestEnd(Reason.Text))
        {
            Progress.Text = "请先填写理由。";
            return;
        }
        Reason.Clear();
        UpdateProgress();
    }

    private void FinishEnd(object sender, RoutedEventArgs e) => session.ConfirmEnd();
}
