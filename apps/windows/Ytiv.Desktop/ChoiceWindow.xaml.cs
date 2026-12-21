using System.Windows;
using System.Windows.Controls;
using System.Windows.Automation;
using Ytiv.Desktop.Applications;

namespace Ytiv.Desktop;

public partial class ChoiceWindow : DesktopWindow
{
    private readonly List<string> previous = [];
    internal List<string>? Selection { get; private set; }
    internal Dictionary<string, string> Names { get; } = [];

    internal ChoiceWindow(IEnumerable<string> names, List<string> selected)
    {
        InitializeComponent();
        Heading.Text = Title;
        foreach (var name in names.Where(n => !string.IsNullOrWhiteSpace(n)).Distinct().Order())
            Add(name, name, selected.Contains(name));
        Hint.Text = Choices.Children.Count == 0 ? "当前来源没有可选日历。请在「设置与连接」中检查日历来源。" :
            "可多选。按名称匹配，同名日历会一起生效。";
        previous = selected;
    }

    internal ChoiceWindow(bool single, Func<AppChoice[]> load)
    {
        InitializeComponent();
        Heading.Text = Title = single ? "选择应用" : "添加应用";
        Done.IsEnabled = false;
        Hint.Text = "正在读取本机应用…";
        Loaded += async (_, _) =>
        {
            try
            {
                var items = await Task.Run(load);
                if (!IsVisible) return;
                foreach (var item in items)
                {
                    Names[item.Id] = item.Name;
                    Add(item.Id, item.ToString(), false, single);
                }
                Hint.Text = items.Length == 0 ? "没有可识别的应用，请浏览 EXE 或手填标识。" : "请核对同名应用的路径或标识。";
            }
            catch (Exception)
            {
                Hint.Text = "无法读取应用目录，请浏览 EXE 或手填标识。";
            }
        };
    }

    private void Add(string id, string label, bool selected, bool single = false)
    {
        CheckBox option = new() { Tag = id, Content = label, IsChecked = selected, Margin = new(0, 4, 8, 4), ToolTip = label };
        AutomationProperties.SetName(option, label);
        if (Names.Count > 0)
        {
            var row = new DockPanel();
            row.Children.Add(AppPresentation.Icon(id));
            row.Children.Add(new TextBlock { Text = label, TextWrapping = TextWrapping.Wrap });
            option.Content = row;
            option.Click += (_, _) =>
            {
                if (single && option.IsChecked == true)
                    foreach (var other in Choices.Children.OfType<CheckBox>().Where(c => c != option))
                        other.IsChecked = false;
                Done.IsEnabled = Choices.Children.OfType<CheckBox>().Any(c => c.IsChecked == true);
            };
        }
        Choices.Children.Add(option);
    }

    private void Finish(object sender, RoutedEventArgs e)
    {
        Selection = [.. previous];
        foreach (var option in Choices.Children.OfType<CheckBox>())
        {
            var id = (string)option.Tag;
            if (option.IsChecked != true) Selection.Remove(id);
            else if (!Selection.Contains(id)) Selection.Add(id);
        }
        Close();
    }
}
