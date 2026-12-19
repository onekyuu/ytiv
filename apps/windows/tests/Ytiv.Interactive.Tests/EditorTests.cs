using System.Windows;
using System.Windows.Controls;
using Ytiv.TestPad;

namespace Ytiv.Interactive.Tests;

public sealed class InteractiveFactAttribute : FactAttribute
{
    public InteractiveFactAttribute()
    {
        if (Environment.GetEnvironmentVariable("YTIV_INTERACTIVE_TESTS") != "1")
            Skip = "需显式启用 YTIV_INTERACTIVE_TESTS=1";
    }
}

public class EditorTests
{
    [InteractiveFact]
    public Task TestPadKeepsUnsavedTextAcrossHideAndShow() => OnDesktop(CheckEditor);

    public static async Task OnDesktop(Action check)
    {
        var result = new TaskCompletionSource(TaskCreationOptions.RunContinuationsAsynchronously);
        var thread = new Thread(() =>
        {
            try
            {
                check();
                result.SetResult();
            }
            catch (Exception error)
            {
                result.SetException(error);
            }
        }) { IsBackground = true };
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        await result.Task.WaitAsync(TimeSpan.FromSeconds(10));
    }

    private static void CheckEditor()
    {
        var window = new EditorWindow { ShowActivated = false, ShowInTaskbar = false };
        try
        {
            window.Show();
            var editor = Assert.IsType<TextBox>(window.Content);
            editor.Text = "合成文本";
            window.Hide();
            window.Show();
            Assert.True(window.IsVisible);
            Assert.Equal("合成文本", Assert.IsType<TextBox>(window.Content).Text);
        }
        finally
        {
            window.Close();
        }
    }
}
