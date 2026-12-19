using System.IO;
using System.Security.Cryptography;

namespace Ytiv.Desktop.Cloud;

public sealed record Draft(Source Source, Connection? Previous, string Database, Resource[] Available, Access Access)
{
    public bool Renamed => Previous?.Resources.Any(old =>
        Available.Any(item => item.Id == old.Id && item.Name != old.Name)) == true;
}

public sealed partial class CloudManager
{
    public async Task<Draft> Prepare(Source source, string database, Func<CancellationToken, Task<Access>> login,
        CancellationToken ct)
    {
        ct.ThrowIfCancellationRequested();
        var previous = Find(source);
        if (previous != null)
        {
            var remaining = waits.GetValueOrDefault(previous.Id) - Clock.Elapsed;
            if (remaining > TimeSpan.Zero) throw new RetryException(remaining);
            try
            {
                var existing = await Renew(previous, false, ct);
                Resource[] available;
                try { available = await reader!.Catalog(source, existing.Token, database, ct); }
                catch (ReconnectException) when (source != Source.Notion)
                {
                    existing = await Renew(previous, true, ct);
                    available = await reader!.Catalog(source, existing.Token, database, ct);
                }
                ct.ThrowIfCancellationRequested();
                return new(source, previous, database, available, existing);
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
        var items = await reader!.Catalog(source, access.Token, database, ct);
        ct.ThrowIfCancellationRequested();
        return new(source, null, database, items, access);
    }

    public Task<Column[]> Columns(Draft draft, Resource resource, CancellationToken ct) =>
        reader!.FieldsFor(resource, draft.Access.Token, ct);

    public async Task Apply(Draft draft, Resource[] selected, BindingIds? mapping, CancellationToken ct)
    {
        if (selected.Length == 0 || selected.Any(item => !draft.Available.Contains(item)))
            throw new ReselectException();
        if (draft.Source == Source.Notion)
        {
            if (mapping == null || selected.Length != 1) throw new ReselectException();
            await reader!.Validate(selected[0], draft.Access.Token, mapping, ct);
        }
        ct.ThrowIfCancellationRequested();
        if (draft.Previous != null && Find(draft.Source)?.Id != draft.Previous.Id)
            throw new ReconnectException();
        Commit(new(draft.Source, draft.Previous?.Id ?? Guid.NewGuid(), selected, draft.Database, mapping),
            draft.Previous == null ? draft.Access.Cache : null);
    }
}
