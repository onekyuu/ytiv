using System.Windows;
using System.Windows.Controls;

namespace Ytiv.TestPad;

public sealed class EditorWindow : Window
{
    public EditorWindow()
    {
        Title = "Ytiv 测试编辑器 · 内容仅保留在内存中";
        Width = 480;
        Height = 320;
        Content = new TextBox
        {
            AcceptsReturn = true,
            TextWrapping = TextWrapping.Wrap,
            VerticalScrollBarVisibility = ScrollBarVisibility.Auto,
            Padding = new Thickness(12)
        };
    }

    [STAThread]
    public static void Main() => new Application().Run(new EditorWindow());
}
