using Wpf.Ui.Appearance;
using Ytiv.Desktop;
using Ytiv.Core;
using Ytiv.Desktop.Applications;
using System.Windows.Controls;
using static Ytiv.Interactive.Tests.DesktopTests;
using System.IO;
using System.Windows;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using static Ytiv.Interactive.Tests.ReleaseTests;

namespace Ytiv.Interactive.Tests;

public class PreviewTests
{
    internal static void Capture(Window window, string name)
    {
        if (Environment.GetEnvironmentVariable("YTIV_UI_SHOTS") is not { Length: > 0 } folder) return;
        window.UpdateLayout();
        var dpi = VisualTreeHelper.GetDpi(window);
        var image = new RenderTargetBitmap((int)Math.Ceiling(window.ActualWidth * dpi.DpiScaleX),
            (int)Math.Ceiling(window.ActualHeight * dpi.DpiScaleY), dpi.PixelsPerInchX, dpi.PixelsPerInchY,
            PixelFormats.Pbgra32);
        image.Render(window);
        var encoder = new PngBitmapEncoder();
        encoder.Frames.Add(BitmapFrame.Create(image));
        using var output = File.Create(Path.Combine(folder, name + ".png"));
        encoder.Save(output);
    }

    [InteractiveFact]
    public Task ThemeKeepsOpenDraft() => WithSession((main, session, _, _) =>
    {
        Click(main, "EndSession");
        var dialog = Assert.Single(main.OwnedWindows.Cast<Window>());
        var reason = Control<TextBox>(dialog, "Reason");
        reason.Text = "test";
        System.Windows.Input.FocusManager.SetFocusedElement(dialog, reason);
        foreach (var theme in new[] { ApplicationTheme.Dark, ApplicationTheme.Light })
        {
            foreach (var window in new Window[] { main, dialog })
            {
                Assert.IsAssignableFrom<DesktopWindow>(window).ApplyTheme(theme);
                window.UpdateLayout();
                Assert.True((theme == ApplicationTheme.Dark) == (((SolidColorBrush)window.Background).Color.R < 128),
                    $"{window.Title} {theme} {window.Background} {window.TryFindResource("ApplicationBackgroundBrush")}");
            }
            Assert.Equal("test", reason.Text);
            Assert.Same(reason, System.Windows.Input.FocusManager.GetFocusedElement(dialog));
            Assert.False(session.EndRequested);
        }
    });

    [InteractiveFact]
    public Task FocusPreview() => WithSession((main, session, clock, store) =>
    {
        var profile = new FocusProfile("practice", "面试练习")
        {
            Calendars = ["日语学习"], Tags = ["#jp"], ApplicationMode = ListMode.Block,
            AppIds = [@"exe:C:\SYNTHETIC\PAD.EXE"], WebsiteMode = ListMode.Block, Domains = ["example.org"]
        };
        session.Save(new([profile, new("deep", "深度工作"), new("read", "阅读学习") { IsEnabled = false }],
            LinkEnabled: true, Calendars: Calendars(), GuideDismissed: true));
        main.Close();
        var window = new MainWindow(session, new LoginStartup(new RunEntry(), @"C:\Synthetic\Ytiv.exe"))
            { ShowActivated = false, ShowInTaskbar = false };
        var folder = Path.GetDirectoryName(store.FilePath)!;
        window.Attach(new(session, new(folder)), (_, _) => throw new InvalidOperationException());
        window.AttachIntegration(new(folder, folder, new Registration()));
        try
        {
            window.Show();
            void Shot(Window page, string name, int width, int height)
            {
                var view = Assert.IsAssignableFrom<DesktopWindow>(page);
                foreach (var (theme, dpi) in new[] { (ApplicationTheme.Dark, 144), (ApplicationTheme.Light, 96) })
                {
                    view.ApplyTheme(theme);
                    AccessibilityTests.Dpi(view, dpi, width, height);
                    view.Dispatcher.Invoke(() => { }, System.Windows.Threading.DispatcherPriority.ContextIdle);
                    Capture(view, name + "-" + theme);
                }
            }
            void Dialog(string button, string name, int width, int height)
            {
                var page = Child(window, button);
                Shot(page, name, width, height);
                page.Close();
            }

            Shot(window, "idle", 840, 570);
            Dialog("CreateProfile", "create", 570, 660);
            session.Publish([new("event", clock.UtcNow, clock.UtcNow.AddSeconds(1476), Title: "模拟问答 #jp")]);
            Shot(window, "focus", 840, 570);
            Dialog("RequestAccess", "release", 486, 465);
            Dialog("EndSession", "end", 486, 395);
            Control<ListBox>(window, "Profiles").SelectedIndex = 0;
            Shot(window, "detail", 840, 570);
            var editor = Child(window, "EditProfile");
            Shot(editor, "editor", 570, 660);
            var calendars = Child(editor, "PickCalendars");
            Shot(calendars, "calendars", 490, 440);
            calendars.Close();
            Control<TextBox>(editor, "Domains").BringIntoView();
            Shot(editor, "rules", 570, 660);
            editor.Close();
            var settings = Child(window, "Settings");
            Shot(settings, "settings", 555, 640);
            var source = Child(settings, "ChooseSource");
            Control<ComboBox>(source, "Provider").SelectedItem = Ytiv.Desktop.Cloud.Source.Notion;
            Shot(source, "source", 600, 535);
            source.Close();
            var chrome = Child(settings, "ChromeSetup");
            Shot(chrome, "chrome", 550, 535);
            chrome.Close();
            Control<Button>(settings, "ShowGuide").BringIntoView();
            Shot(settings, "preferences", 555, 640);
            var guide = Child(settings, "ShowGuide");
            Shot(guide, "welcome", 510, 420);
            guide.Close();
            settings.Close();
            var pad = new PadWindows();
            using var guard = new ForegroundGuard(session, pad);
            window.AttachGuard(guard);
            pad.ForegroundPad();
            Shot(window, "blocked", 840, 570);
            var list = Control<ListBox>(window, "Profiles");
            list.SelectedIndex = 0;
            for (var i = 0; i < 12; i++) Click(window, "CopyProfile");
            AccessibilityTests.Dpi(window, 144, 620, 440);
            list.ScrollIntoView(list.SelectedItem);
            // 刚从启用的原模式切到停用副本，等待开关动画结束后再取图。
            WindowTests.Pump();
            Shot(window, "minimum", 620, 440);
            window.ApplyTheme(ApplicationTheme.HighContrast);
            Capture(window, "contrast");
        }
        finally { window.Close(); }
    }, timeoutSeconds: 60);

    [InteractiveFact]
    public Task AccentIsReadableInEveryTheme() => WithSession((main, _, _, _) =>
    {
        foreach (var theme in new[] { ApplicationTheme.Light, ApplicationTheme.Dark, ApplicationTheme.HighContrast })
        {
            main.ApplyTheme(theme);
            main.UpdateLayout();
            var status = Control<Button>(main, "CurrentStatus");
            var fill = Assert.IsType<SolidColorBrush>(status.Background).Color;
            Assert.True(fill.A > 200);
            var text = Assert.IsType<SolidColorBrush>(status.Foreground).Color;
            Assert.True(Math.Max(Math.Abs(fill.R - text.R), Math.Abs(fill.G - text.G)) > 90);
        }
    });

    [InteractiveFact]
    public Task TaskbarUsesYtivIcon() => WithSession((main, _, _, _) =>
    {
        var frame = Assert.IsAssignableFrom<BitmapFrame>(main.Icon);
        Assert.Contains(frame.Decoder!.Frames, image => image.PixelWidth == 32);
        Assert.Contains(frame.Decoder.Frames, image => image.PixelWidth == 256);
    });

    [InteractiveFact]
    public Task FocusUsesEvenInputBorder() => WithSession((main, _, _, _) =>
    {
        static void Check(Control input)
        {
            input.Focus();
            input.UpdateLayout();
            Assert.True(input.IsKeyboardFocusWithin);
            var border = Assert.IsType<Border>(input.Template.FindName("AccentBorder", input));
            Assert.Equal(new Thickness(1), border.BorderThickness);
            Assert.IsType<SolidColorBrush>(border.BorderBrush);
        }

        var editor = Child(main, "CreateProfile");
        var name = Control<TextBox>(editor, "ProfileName");
        Check(name);
        Check(Control<TextBox>(editor, "Tags"));
        var previous = Assert.IsType<Border>(name.Template.FindName("AccentBorder", name));
        var inactive = Control<TextBox>(editor, "Domains");
        var normal = Assert.IsType<Border>(inactive.Template.FindName("AccentBorder", inactive));
        Assert.Equal(normal.BorderThickness, previous.BorderThickness);
        Assert.Equal(normal.BorderBrush, previous.BorderBrush);
        editor.Close();

        var source = Child(Child(main, "Settings"), "ChooseSource");
        Control<ComboBox>(source, "Provider").SelectedItem = Ytiv.Desktop.Cloud.Source.Notion;
        source.UpdateLayout();
        Check(Control<TextBox>(source, "DatabaseId"));
        Check(Control<PasswordBox>(source, "NotionToken"));
    });
}
