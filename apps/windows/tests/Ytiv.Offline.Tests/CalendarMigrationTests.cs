using Ytiv.Desktop;
using Ytiv.Desktop.Cloud;

namespace Ytiv.Offline.Tests;

public class CalendarMigrationTests
{
    [Theory]
    [InlineData(0)]
    [InlineData(1)]
    [InlineData(2)]
    public void OnlyGoogleSurvivesUpgrade(int selected)
    {
        var folder = Directory.CreateTempSubdirectory();
        try
        {
            var store = new SettingsStore(folder.FullName);
            var google = Guid.NewGuid();
            var retired = new[] { Guid.NewGuid(), Guid.NewGuid() };
            File.WriteAllText(store.FilePath, $$$"""
                {"Profiles":[{"Id":"work","Name":"专注","Calendars":["学习"]}],
                 "Version":1,"LinkEnabled":true,"TemporaryAccessMinutes":7,
                 "Calendars":{"Selected":{{{selected}}},"Saved":[
                   {"Source":0,"Id":"{{{google}}}","Resources":[{"Id":"g","Name":"Google"}]},
                   {"Source":1,"Id":"{{{retired[0]}}}","Resources":[{"Id":"o","Name":"Other"}]},
                   {"Source":2,"Id":"{{{retired[1]}}}","Resources":[{"Id":"n","Name":"Other"}],
                    "Database":"db","Mapping":{"Title":"title","Date":"date"}}],"Version":1}
                }
                """);
            var settings = store.Load();
            Assert.Equal(google, Assert.Single(settings.Calendars!.Saved).Id);
            Assert.Equal(selected == 0, settings.LinkEnabled);
            Assert.Equal(selected == 0 ? Source.Google : (Source?)null, settings.Calendars.Selected);
            Assert.Equal(retired, settings.Calendars.PendingCleanup);
            Assert.Equal(7, settings.TemporaryAccessMinutes);
            Assert.Equal("学习", Assert.Single(Assert.Single(settings.Profiles).Calendars));
            Assert.DoesNotContain("Database", File.ReadAllText(store.FilePath));
            Assert.Equal(google, Assert.Single(store.Load().Calendars!.Saved).Id);
            store.Save(settings);
            Assert.Equal(retired, store.Load().Calendars!.PendingCleanup);
            Assert.Equal<Source>([Source.Google, Source.CalDAV], Enum.GetValues<Source>());
            Assert.Equal(3, (int)Source.CalDAV);
        }
        finally { folder.Delete(true); }
    }

    [Fact]
    public void UnknownSourceDoesNotOverwriteSettings()
    {
        var folder = Directory.CreateTempSubdirectory();
        try
        {
            var store = new SettingsStore(folder.FullName);
            const string json = """
                {"Profiles":[],"Version":1,"Calendars":{"Selected":99,"Saved":[],"Version":1}}
                """;
            File.WriteAllText(store.FilePath, json);
            Assert.Throws<InvalidDataException>(() => store.Load());
            Assert.Equal(json, File.ReadAllText(store.FilePath));
        }
        finally { folder.Delete(true); }
    }
}
