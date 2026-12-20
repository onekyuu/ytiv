using System.Xml.Linq;
using Windows.Data.Xml.Dom;
using Windows.UI.Notifications;

namespace Ytiv.Desktop;

public sealed record FocusNotification(string Title, string Body, bool Sound)
{
    public static FocusNotification? ForCompletion(DesktopSettings settings, string ended, string? next)
    {
        if (!settings.EndNotifications || (next != null && !settings.SwitchNotifications))
            return null;
        if (next == null)
            return new("专注结束", $"「{ended}」已完成，休息一下吧。", settings.NotificationSound);
        var body = ended == next ? $"上一项已完成，继续「{next}」。" : $"「{ended}」已结束，已进入「{next}」。";
        return new("专注切换", body, settings.NotificationSound);
    }

    public string ToXml()
    {
        var binding = new XElement("binding", new XAttribute("template", "ToastGeneric"),
            new XElement("text", Title), new XElement("text", Body));
        var toast = new XElement("toast", new XElement("visual", binding));
        if (!Sound) toast.Add(new XElement("audio", new XAttribute("silent", "true")));
        return toast.ToString(SaveOptions.DisableFormatting);
    }

    public string? Show()
    {
        try
        {
            // Matches the Start menu shortcut installed by Ytiv.iss.
            var notifier = ToastNotificationManager.CreateToastNotifier("Ytiv.Desktop");
            if (notifier.Setting != NotificationSetting.Enabled)
                return "请在「设置 → 系统 → 通知」中允许 Ytiv 发送通知。";
            var content = new XmlDocument();
            content.LoadXml(ToXml());
            notifier.Show(new ToastNotification(content));
            return null;
        }
        catch (Exception)
        {
            // System notification failures must never interrupt the desktop timer.
            return "无法发送通知，请检查 Ytiv 安装和系统通知设置。";
        }
    }
}
