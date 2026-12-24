using System.IO.Compression;
using System.Text;
using BlessedLine.Core;
using Xunit;

namespace BlessedLine.Core.Tests;

public sealed class BackupArchiveTests : IDisposable
{
    private static readonly DateTimeOffset Now = new(2026, 12, 21, 12, 0, 0, TimeSpan.FromHours(3));
    private readonly DirectoryInfo _root = Directory.CreateTempSubdirectory("blessed-backup-");
    public void Dispose() => _root.Delete(recursive: true);

    private string At(params string[] parts) => Path.Combine([_root.FullName, .. parts]);
    private string Folder(string name) => Directory.CreateDirectory(At(name)).FullName;

    private static UsageHistory History(string file, long down)
    {
        var history = new UsageHistory(file);
        history.Write([new(UsagePoint.LocalDay(Now), Now.ToUnixTimeSeconds() / 60, "a:chrome", down, 1, UsageQuality.Complete)], Now);
        return history;
    }

    private static long Download(string file) =>
        new UsageHistory(file).Read(0, int.MaxValue, "a:").Sum(point => point.Download);

    private string Zip(params (string Name, byte[] Content)[] entries)
    {
        var file = At(Path.GetRandomFileName());
        using var zip = ZipFile.Open(file, ZipArchiveMode.Create);
        foreach (var (name, content) in entries)
            using (var stream = zip.CreateEntry(name).Open()) stream.Write(content);
        return file;
    }

    [Fact]
    public void RestoresSettingsAndHistoryAndKeepsTheOldOnes()
    {
        var old = Folder("old-pc");
        var state = Encoding.UTF8.GetBytes("{\"Language\":\"tr\"}");
        BackupArchive.Write(At("backup.zip"), state, History(Path.Combine(old, "usage.db"), 500));

        var current = Folder("new-pc");
        File.WriteAllText(Path.Combine(current, "state.json"), "current");
        History(Path.Combine(current, "usage.db"), 7);

        Assert.Equal(state, BackupArchive.Extract(At("backup.zip"), At("staged")));
        File.WriteAllBytes(At("staged", "state.json"), state);
        BackupArchive.Apply(At("staged"), current);

        Assert.Equal(state, File.ReadAllBytes(Path.Combine(current, "state.json")));
        Assert.Equal(500, Download(Path.Combine(current, "usage.db")));
        Assert.Equal("current", File.ReadAllText(Path.Combine(current, "state.json.before-restore")));
        Assert.Equal(7, Download(Path.Combine(current, "usage.db.before-restore")));
    }

    [Fact]
    public void WorksWithoutHistoryAndLeavesTheCurrentOne()
    {
        BackupArchive.Write(At("backup.zip"), [1], new UsageHistory(At("missing.db")));
        var current = Folder("pc");
        History(Path.Combine(current, "usage.db"), 7);
        BackupArchive.Extract(At("backup.zip"), At("staged"));
        File.WriteAllBytes(At("staged", "state.json"), [2]);
        BackupArchive.Apply(At("staged"), current);
        Assert.Equal(7, Download(Path.Combine(current, "usage.db")));
        Assert.False(File.Exists(Path.Combine(current, "state.json.before-restore")));
    }

    [Fact]
    public void RejectsFilesThatAreNotBackups()
    {
        File.WriteAllText(At("text.zip"), "not a zip");
        Assert.Throws<InvalidDataException>(() => BackupArchive.Extract(At("text.zip"), At("staged")));
        Assert.Throws<InvalidDataException>(() => BackupArchive.Extract(Zip(("other.txt", [1])), At("staged")));
        Assert.Throws<InvalidDataException>(() => BackupArchive.Extract(Zip(("state.json", [1]), ("usage.db", new byte[5000])), At("staged")));
        Assert.Throws<InvalidDataException>(() => BackupArchive.Extract(Zip(("state.json", new byte[17 * 1024 * 1024])), At("staged")));
    }

    [Fact]
    public void WritesOnlyTheTwoKnownFiles()
    {
        BackupArchive.Extract(Zip(("state.json", [1]), ("../escape.txt", [1]), ("extra.exe", [1])), At("staged"));
        Assert.Empty(Directory.GetFiles(At("staged")));
        Assert.False(File.Exists(At("escape.txt")));
    }

    [Fact]
    public void PutsTheOldFilesBackWhenRestoringFails()
    {
        var current = Folder("pc");
        File.WriteAllText(Path.Combine(current, "state.json"), "current");
        History(Path.Combine(current, "usage.db"), 7);
        Folder("staged");
        File.WriteAllText(At("staged", "state.json"), "restored");
        History(At("staged", "usage.db"), 500);
        // A folder with the name of the kept file stops the second swap on every operating system.
        Directory.CreateDirectory(Path.Combine(current, "usage.db.before-restore"));
        Assert.ThrowsAny<Exception>(() => BackupArchive.Apply(At("staged"), current));
        Assert.Equal("current", File.ReadAllText(Path.Combine(current, "state.json")));
        Assert.Equal(7, Download(Path.Combine(current, "usage.db")));
    }

    [Fact]
    public void NeverPutsAnEarlierKeptFileInPlaceOfTheCurrentOne()
    {
        // Only Windows refuses to replace a read-only file.
        if (!OperatingSystem.IsWindows()) return;
        var current = Folder("pc");
        File.WriteAllText(Path.Combine(current, "state.json"), "current");
        var kept = Path.Combine(current, "state.json.before-restore");
        File.WriteAllText(kept, "from an earlier restore");
        File.SetAttributes(kept, FileAttributes.ReadOnly);
        Folder("staged");
        File.WriteAllText(At("staged", "state.json"), "restored");
        try
        {
            Assert.ThrowsAny<Exception>(() => BackupArchive.Apply(At("staged"), current));
            Assert.Equal("current", File.ReadAllText(Path.Combine(current, "state.json")));
        }
        finally { foreach (var file in Directory.GetFiles(current)) File.SetAttributes(file, FileAttributes.Normal); }
    }

    [Fact]
    public void ReplacesAnOlderBackupOfTheSameName()
    {
        File.WriteAllText(At("backup.zip"), "older");
        BackupArchive.Write(At("backup.zip"), [1, 2], History(At("usage.db"), 3));
        Assert.Equal(new byte[] { 1, 2 }, BackupArchive.Extract(At("backup.zip"), At("staged")));
        Assert.Equal(["backup.zip"], Directory.GetFiles(_root.FullName).Select(Path.GetFileName).Where(name => !name!.StartsWith("usage.db")));
    }
}
