using System.IO;
using System.Security.Cryptography;

namespace Ytiv.Desktop.Cloud;

public sealed record Draft(Source Source, Connection? Previous, Resource[] Available, Access Access)
{
    public bool Renamed => Previous?.Resources.Any(old =>
        Available.Any(item => item.Id == old.Id && item.Name != old.Name)) == true;
}

public sealed partial class CloudManager
{
    public async Task<Draft> Prepare(Source source, Func<CancellationToken, Task<Access>> login,
        CancellationToken ct, bool replace = false)
    {
        ct.ThrowIfCancellationRequested();
        var previous = replace ? null : Find(source);
        if (previous != null)
        {
            var remaining = waits.GetValueOrDefault(previous.Id) - Clock.Elapsed;
            if (remaining > TimeSpan.Zero) throw new RetryException(remaining);
            try
            {
                var existing = await Renew(previous, false, ct);
                Resource[] available;
                try { available = await reader!.Catalog(source, existing, ct); }
                catch (ReconnectException) when (source == Source.Google)
                {
                    existing = await Renew(previous, true, ct);
                    available = await reader!.Catalog(source, existing, ct);
                }
                ct.ThrowIfCancellationRequested();
                return new(source, previous, available, existing);
            }
            catch (RetryException error)
            {
                waits[previous.Id] = Clock.Elapsed.Add(error.Delay ?? TimeSpan.FromSeconds(30));
                throw;
            }
            catch (Exception ex) when (ex is ReconnectException or FileNotFoundException or
                DirectoryNotFoundException or CryptographicException)
            {
                ct.ThrowIfCancellationRequested();
            }
        }
        var access = await login(ct);
        var items = await reader!.Catalog(source, access, ct);
        ct.ThrowIfCancellationRequested();
        return new(source, null, items, access);
    }

    public void Apply(Draft draft, Resource[] selected, CancellationToken ct)
    {
        if (selected.Length == 0 || selected.Any(item => !draft.Available.Contains(item)))
            throw new ReselectException();
        ct.ThrowIfCancellationRequested();
        if (draft.Previous != null && Find(draft.Source)?.Id != draft.Previous.Id)
            throw new ReconnectException();
        Commit(new(draft.Source, draft.Previous?.Id ?? Guid.NewGuid(), selected),
            draft.Previous == null ? draft.Access.Cache : null);
    }
}
