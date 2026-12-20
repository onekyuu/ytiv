using System.ComponentModel;
using System.Windows.Threading;
using Forms = System.Windows.Forms;

namespace Ytiv.Desktop;

public sealed class Tray : IDisposable
{
    private readonly MainWindow window;
    private readonly DesktopSession session;
    private readonly DispatcherTimer timer = new() { Interval = TimeSpan.FromSeconds(1) };
    public Forms.ContextMenuStrip Menu { get; } = new();
    private readonly Forms.NotifyIcon icon = new();
    private readonly Forms.ToolStripMenuItem status = new();

    public Tray(MainWindow window, DesktopSession session, Action exit)
    {
        using var resource = System.Windows.Application.GetResourceStream(
            new Uri("/Ytiv.Desktop;component/Ytiv.ico", UriKind.Relative)).Stream;
        icon.Icon = new System.Drawing.Icon(resource, Forms.SystemInformation.SmallIconSize);
        this.window = window;
        this.session = session;
        status.Click += (_, _) => Open();
        Menu.Items.Add(status);
        Menu.Items.Add("打开 Ytiv(&O)", null, (_, _) => Open());
        Menu.Items.Add("退出(&X)", null, (_, _) => exit());
        icon.ContextMenuStrip = Menu;
        icon.BalloonTipClicked += (_, _) => Open();
        icon.DoubleClick += (_, _) => Open();
        session.Changed += Update;
        session.FocusEnded += Remind;
        Update();
        icon.Visible = true;
        window.Closing += Hide;
        timer.Tick += Tick;
        timer.Start();
    }

    private void Remind(string ended, string? next)
    {
        var notice = FocusNotification.ForCompletion(session.Settings, ended, next);
        if (notice != null) window.NotificationIssue = window.SendNotification(notice) ?? "";
    }

    public void Notify(string message) =>
        icon.ShowBalloonTip(4000, session.Status, message, Forms.ToolTipIcon.Info);

    public string Status => status.Text ?? "";
    public void Open() => window.OpenStatus();
    private void Tick(object? sender, EventArgs args) => session.Tick();

    private void Update()
    {
        status.Text = session.Status.Replace("&", "&&");
        var text = $"Ytiv · {session.Status}";
        icon.Text = text.Length > 63 ? text[..63] : text;
    }

    private void Hide(object? sender, CancelEventArgs args)
    {
        args.Cancel = true;
        window.Hide();
    }

    public void Dispose()
    {
        timer.Stop();
        timer.Tick -= Tick;
        window.Closing -= Hide;
        session.Changed -= Update;
        session.FocusEnded -= Remind;
        icon.Visible = false;
        icon.Icon?.Dispose();
        icon.Dispose();
        Menu.Dispose();
    }
}
