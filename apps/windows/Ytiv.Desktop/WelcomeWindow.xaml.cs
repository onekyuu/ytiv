using System.Windows;

namespace Ytiv.Desktop;

internal enum WelcomeAction { Later, Calendar, Chrome }

public partial class WelcomeWindow : DesktopWindow
{
    internal WelcomeAction Action { get; private set; }
    internal WelcomeWindow() => InitializeComponent();

    private void Choose(object sender, RoutedEventArgs e)
    {
        Action = sender == GuideCalendar ? WelcomeAction.Calendar : WelcomeAction.Chrome;
        Close();
    }
}
