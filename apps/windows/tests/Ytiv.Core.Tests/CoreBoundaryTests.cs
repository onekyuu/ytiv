using System.Reflection;
using System.Runtime.Versioning;

namespace Ytiv.Core.Tests;

public class CoreBoundaryTests
{
    [Fact]
    public void CoreLoadsWithoutDesktopOrNetworkDependencies()
    {
        var core = Assembly.Load("Ytiv.Core");
        Assert.Null(core.GetCustomAttribute<TargetPlatformAttribute>());
        Assert.DoesNotContain(core.GetReferencedAssemblies(), reference =>
            reference.Name is "PresentationCore" or "PresentationFramework" or "WindowsBase"
                or "System.Windows.Forms" or "Microsoft.Win32.Registry"
            || reference.Name!.StartsWith("System.Net.", StringComparison.Ordinal));
    }
}
