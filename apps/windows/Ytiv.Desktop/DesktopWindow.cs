using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using Microsoft.Win32;
using Wpf.Ui.Appearance;
using Wpf.Ui.Markup;

namespace Ytiv.Desktop;

public class DesktopWindow : Wpf.Ui.Controls.FluentWindow
{
    private ApplicationTheme currentTheme = SystemTheme();

    public DesktopWindow()
    {
        ExtendsContentIntoTitleBar = true;
        WindowStartupLocation = WindowStartupLocation.CenterOwner;
        ShowInTaskbar = false;
        UseLayoutRounding = true;
        FontFamily = new FontFamily("Segoe UI Variable Text, Segoe UI, Microsoft YaHei UI");
        FontSize = 14;
        TextOptions.SetTextFormattingMode(this, TextFormattingMode.Display);
        Resources.MergedDictionaries.Add(ThemeResources(currentTheme));
        Resources.MergedDictionaries.Add(new ControlsDictionary());
        Resources.MergedDictionaries.Add(new ResourceDictionary
        {
            Source = new Uri("/Ytiv.Desktop;component/Forms.xaml", UriKind.Relative)
        });
        AddHandler(GotFocusEvent, new RoutedEventHandler(InputFocusChanged), true);
        AddHandler(LostFocusEvent, new RoutedEventHandler(InputFocusChanged), true);
        Closed += (_, _) => SystemEvents.UserPreferenceChanged -= PreferencesChanged;
    }

    private static void InputFocusChanged(object sender, RoutedEventArgs args)
    {
        // WPF UI 4.3.0 在模板触发器中写死了底边厚度，保留原有焦点画刷。
        if (args.OriginalSource is not Control input || input is not (TextBox or PasswordBox) ||
            input.Template?.FindName("AccentBorder", input) is not Border border) return;
        if (input.IsFocused) border.BorderThickness = new Thickness(1);
        else border.ClearValue(Border.BorderThicknessProperty);
    }

    protected override void OnSourceInitialized(EventArgs e)
    {
        base.OnSourceInitialized(e);
        ApplyAccent(currentTheme);
        SetResourceReference(BackgroundProperty, "ApplicationBackgroundBrush");
        SetResourceReference(ForegroundProperty, "TextFillColorPrimaryBrush");
        SystemEvents.UserPreferenceChanged += PreferencesChanged;
    }

    private static ResourceDictionary ThemeResources(ApplicationTheme theme)
    {
        if (theme != ApplicationTheme.HighContrast) return new ThemesDictionary { Theme = theme };
        // 4.3.0 的 HC 字典缺少部分色值，使用系统画刷覆盖最接近的完整主题。
        var resources = new ThemesDictionary
        {
            Theme = SystemColors.WindowColor.G < 128 ? ApplicationTheme.Dark : ApplicationTheme.Light
        };
        foreach (var key in new[] { "ApplicationBackgroundBrush", "LayerFillColorDefaultBrush",
            "CardBackgroundFillColorDefaultBrush", "ControlAltFillColorSecondaryBrush", "TextControlBackground", "ButtonBackground" })
            resources[key] = SystemColors.WindowBrush;
        foreach (var key in new[] { "TextFillColorPrimaryBrush", "TextFillColorSecondaryBrush",
            "CardStrokeColorDefaultBrush", "ButtonForeground", "SystemFillColorCriticalBrush", "SystemFillColorCautionBrush" })
            resources[key] = SystemColors.WindowTextBrush;
        return resources;
    }

    private void ApplyAccent(ApplicationTheme theme)
    {
        var accent = theme switch
        {
            ApplicationTheme.HighContrast => SystemColors.HighlightBrush,
            ApplicationTheme.Dark => new SolidColorBrush(Color.FromRgb(92, 222, 204)),
            _ => new SolidColorBrush(Color.FromRgb(0, 110, 102))
        };
        Resources["Accent"] = accent;
        Resources["SelectionFill"] = new SolidColorBrush(accent.Color) { Opacity = 0.13 };
        Resources["AccentButtonBackground"] = accent;
        Resources["AccentButtonBackgroundPointerOver"] = new SolidColorBrush(accent.Color) { Opacity = 0.9 };
        Resources["AccentButtonBackgroundPressed"] = new SolidColorBrush(accent.Color) { Opacity = 0.8 };
        Resources["AccentButtonForeground"] = theme == ApplicationTheme.HighContrast ?
            SystemColors.HighlightTextBrush : theme == ApplicationTheme.Dark ? Brushes.Black : Brushes.White;
        Resources["AccentFillColorDefaultBrush"] = accent;
        Resources["SystemAccentColorPrimary"] = accent.Color;
    }

    private static ApplicationTheme SystemTheme()
    {
        if (SystemParameters.HighContrast) return ApplicationTheme.HighContrast;
        return Registry.GetValue(@"HKEY_CURRENT_USER\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize",
            "AppsUseLightTheme", 1) is 0 ? ApplicationTheme.Dark : ApplicationTheme.Light;
    }

    private void PreferencesChanged(object sender, UserPreferenceChangedEventArgs e) =>
        Dispatcher.InvokeAsync(() => ApplyTheme(SystemTheme()));

    public void ApplyTheme(ApplicationTheme theme)
    {
        if (theme == currentTheme && theme != ApplicationTheme.HighContrast) return;
        currentTheme = theme;
        Resources.MergedDictionaries[0] = ThemeResources(theme);
        ApplyAccent(theme);
    }

    protected void Present(DesktopWindow dialog, object? origin = null)
    {
        dialog.Owner = this;
        dialog.ShowActivated = ShowActivated;
        dialog.MaxHeight = SystemParameters.WorkArea.Height;
        dialog.MaxWidth = SystemParameters.WorkArea.Width;
        IsEnabled = false;
        dialog.Closed += (_, _) =>
        {
            IsEnabled = true;
            if (origin is System.Windows.Controls.Control control && control.IsVisible) control.Focus();
        };
        dialog.Show();
    }

    protected void Dismiss(object sender, RoutedEventArgs e) => Close();

    protected override void OnPreviewKeyDown(KeyEventArgs e)
    {
        base.OnPreviewKeyDown(e);
        if (e.Key == Key.Escape && Owner != null && IsEnabled && !e.Handled)
        {
            e.Handled = true;
            Close();
        }
    }
}
