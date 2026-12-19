using System.Windows;
using System.Windows.Input;
using Ytiv.Core;

namespace Ytiv.Desktop;

public partial class ReleaseWindow : Window
{
    private readonly DesktopSession session;
    private readonly AccessTarget? target;
    private readonly FocusSession original;
    private bool holding;

    public ReleaseWindow(DesktopSession session, AccessTarget? target)
    {
        this.session = session;
        this.target = target;
        original = session.Decision.Current ?? throw new InvalidOperationException();
        InitializeComponent();
        Heading.Text = target == null ? "提前结束本次专注" : $"临时放行 · {target.Value}";
        Progress.Text = target == null ? "等待 60 秒后仍需手动确认，仅跳过当前实例。" :
            $"连续按住鼠标或空格键，放行 {session.Settings.TemporaryAccessMinutes} 分钟。";
        Hold.Visibility = target == null ? Visibility.Collapsed : Visibility.Visible;
        BeginEnd.Visibility = ConfirmEnd.Visibility = target == null ? Visibility.Visible : Visibility.Collapsed;
        session.Changed += UpdateProgress;
        Deactivated += Interrupt;
        Closed += (_, _) =>
        {
            session.Changed -= UpdateProgress;
            session.CancelRequest();
            Reason.Clear();
        };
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
        if (holding || target == null)
            return;
        holding = session.BeginHold(target, Reason.Text);
        Progress.Text = holding ? "还需 30 秒" : "请先填写理由。";
    }

    private void Interrupt(object? sender, EventArgs e)
    {
        if (!holding)
            return;
        holding = false;
        session.CancelRequest();
        if (Hold.IsMouseCaptured)
            Hold.ReleaseMouseCapture();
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
        if (target == null)
        {
            ConfirmEnd.IsEnabled = session.EndRequested && session.SecondsLeft == 0;
            BeginEnd.IsEnabled = Reason.IsEnabled = !session.EndRequested;
            if (session.EndRequested)
                Progress.Text = ConfirmEnd.IsEnabled ? "等待已结束，请手动确认。" : $"还需 {session.SecondsLeft} 秒";
            return;
        }
        if (!holding)
            return;
        if (session.PendingHold != null)
            Progress.Text = $"还需 {session.SecondsLeft} 秒";
        else if (session.HasGrant(target))
        {
            holding = false;
            Close();
        }
        else
            Interrupt(this, EventArgs.Empty);
    }

    private void Cancel(object sender, RoutedEventArgs e) => Close();

    private void PointerPress(object sender, MouseButtonEventArgs e)
    {
        e.Handled = true;
        Hold.Focus();
        if (!Hold.CaptureMouse())
            return;
        StartHold();
        if (!holding)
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
