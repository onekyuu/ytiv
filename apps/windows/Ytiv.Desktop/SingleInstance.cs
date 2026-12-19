namespace Ytiv.Desktop;

public sealed class SingleInstance : IDisposable
{
    private readonly Mutex mutex;
    private readonly EventWaitHandle activation;
    private readonly RegisteredWaitHandle? registration;
    private volatile bool disposed;

    public bool IsPrimary { get; }

    public SingleInstance(string name, Action activate)
    {
        var scope = new NamedWaitHandleOptions { CurrentUserOnly = true, CurrentSessionOnly = true };
        activation = new EventWaitHandle(false, EventResetMode.AutoReset, name + ".Open", scope);
        mutex = new Mutex(false, name + ".Owner", scope, out bool created);
        IsPrimary = created;
        if (!IsPrimary)
        {
            activation.Set();
            return;
        }
        registration = ThreadPool.RegisterWaitForSingleObject(activation, (_, _) =>
        {
            if (!disposed)
                activate();
        }, null, Timeout.Infinite, false);
    }

    public void Dispose()
    {
        disposed = true;
        registration?.Unregister(null);
        activation.Dispose();
        mutex.Dispose();
    }
}
