using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Interop;
using System.Windows.Media.Imaging;

namespace Ytiv.Desktop;

internal static class AppPresentation
{
    internal static string Name(string id)
    {
        if (id.StartsWith("exe:") && Path.GetFileNameWithoutExtension(id[4..]) is { Length: > 0 } name)
            return name;
        return id;
    }

    internal static FrameworkElement Icon(string id)
    {
        if (id.StartsWith("exe:") && Path.IsPathFullyQualified(id[4..]) && !id[4..].StartsWith(@"\\") && File.Exists(id[4..]))
        {
            try
            {
                using var icon = System.Drawing.Icon.ExtractAssociatedIcon(id[4..]);
                if (icon != null) return new Image
                {
                    Width = 22, Height = 22, Margin = new(0, 0, 10, 0),
                    Source = Imaging.CreateBitmapSourceFromHIcon(icon.Handle, Int32Rect.Empty, BitmapSizeOptions.FromEmptyOptions())
                };
            }
            catch (Exception error) when (error is IOException or ArgumentException or System.ComponentModel.Win32Exception or UnauthorizedAccessException)
            {
                // 不可读的图标仍保留应用标识和移除入口。
            }
        }
        return new Wpf.Ui.Controls.SymbolIcon(Wpf.Ui.Controls.SymbolRegular.Apps24) { Width = 22, Margin = new(0, 0, 10, 0) };
    }
}
