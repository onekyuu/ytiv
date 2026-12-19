using System.Net.Http.Json;
using System.Text.Json;
using Ytiv.Core;

namespace Ytiv.Desktop.Cloud;

public sealed partial class CalendarReader
{
    private const string Notion = "https://api.notion.com/v1/";

    public async Task<Column[]> FieldsFor(Resource selected, string token, CancellationToken ct = default)
    {
        var schema = await Send(Source.Notion, token, Notion + "data_sources/" + Escape(selected.Id), ct);
        return schema.Field("properties").EnumerateObject()
            .Select(p => new Column(p.Value.Required("id"), p.Name, p.Value.Required("type"))).ToArray();
    }

    public async Task Validate(Resource selected, string token, BindingIds mapping, CancellationToken ct = default)
    {
        var fields = await FieldsFor(selected, token, ct);
        bool Has(string id, string type) => fields.Any(f => f.Id == id && f.Type == type);
        if (!Has(mapping.Title, "title") || !Has(mapping.Date, "date") ||
            mapping.Memo != null && !Has(mapping.Memo, "rich_text")) throw new ReselectException();
    }

    private async Task<FocusEvent[]> Query(Connection c, Resource resource, string token, CancellationToken ct)
    {
        var map = c.Mapping ?? throw new ReselectException();
        await Validate(resource, token, map, ct);
        var columns = new[] { map.Title, map.Date, map.Memo }.OfType<string>();
        var url = Notion + $"data_sources/{Escape(resource.Id)}/query?" +
            string.Join("&", columns.Select(id => "filter_properties=" + Escape(Uri.UnescapeDataString(id))));
        var body = new Dictionary<string, object>
        {
            ["result_type"] = "page", ["page_size"] = 100,
            ["filter"] = new { property = map.Date, date = new { is_not_empty = true } }
        };
        var results = new List<FocusEvent>();
        var cursors = new HashSet<string>();
        while (true)
        {
            var data = await Send(Source.Notion, token, url, ct, JsonContent.Create(body));
            if (data.TryGetProperty("request_status", out var status) && status.Text("type") == "incomplete")
                throw new JsonException();
            foreach (var page in data.Field("results").EnumerateArray())
            {
                if (page.Flag("in_trash") || page.Text("object") != "page") continue;
                var fields = page.Field("properties").EnumerateObject().Select(p => p.Value);
                JsonElement Field(string id) => fields.FirstOrDefault(p => p.Text("id") == id);
                string Plain(string id, string type)
                {
                    var value = Field(id);
                    return value.Text("type") != type ? "" :
                        string.Concat(value.Field(type).EnumerateArray().Select(t => t.Text("plain_text")));
                }
                var column = Field(map.Date);
                if (column.Text("type") != "date") throw new ReselectException();
                var date = column.Field("date");
                if (date.Text("start") is not { } a || date.Text("end") is not { } b ||
                    !a.Contains('T') || !b.Contains('T')) continue;
                if (Parse(a, date.Text("time_zone")) is not { } start ||
                    Parse(b, date.Text("time_zone")) is not { } end) continue;
                if (end > start)
                    results.Add(new(Key(c, resource, [page.Required("id")]), start, end, resource.Name,
                        Plain(map.Title, "title"), map.Memo == null ? "" : Plain(map.Memo, "rich_text")));
            }
            if (!data.Field("has_more").GetBoolean()) return results.ToArray();
            var cursor = data.Required("next_cursor");
            if (!cursors.Add(cursor)) throw new JsonException();
            body["start_cursor"] = cursor;
        }
    }
}
