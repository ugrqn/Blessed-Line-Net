using System.IO.Compression;

namespace BlessedLine.Core;

/// <summary>One zip file with the settings and the usage history.</summary>
public static class BackupArchive
{
    public const string StateFile = "state.json";
    public const string HistoryFile = "usage.db";
    private const long MaximumStateBytes = 16L * 1024 * 1024;
    private const long MaximumHistoryBytes = 64L * 1024 * 1024;

    /// <summary>Writes the backup next to its target first, so a failure never leaves half a file under that name.</summary>
    public static void Write(string target, byte[] state, UsageHistory history)
    {
        var directory = Path.GetDirectoryName(Path.GetFullPath(target))!;
        var archive = Path.Combine(directory, Path.GetRandomFileName());
        var copy = Path.Combine(Path.GetTempPath(), Path.GetRandomFileName());
        try
        {
            using (var zip = ZipFile.Open(archive, ZipArchiveMode.Create))
            {
                using (var stream = zip.CreateEntry(StateFile).Open()) stream.Write(state);
                if (history.CopyTo(copy)) zip.CreateEntryFromFile(copy, HistoryFile);
            }
            File.Move(archive, target, overwrite: true);
        }
        finally
        {
            File.Delete(archive);
            File.Delete(copy);
        }
    }

    /// <summary>
    /// Unpacks the two known files into an empty folder and checks the history. Returns the settings.
    /// Throws <see cref="InvalidDataException"/> when the file is not a usable backup.
    /// </summary>
    public static byte[] Extract(string archive, string folder)
    {
        if (Directory.Exists(folder)) Directory.Delete(folder, recursive: true);
        Directory.CreateDirectory(folder);
        using var zip = ZipFile.OpenRead(archive);
        var state = zip.GetEntry(StateFile) ?? throw new InvalidDataException("The backup has no settings.");
        using var memory = new MemoryStream();
        Copy(state, memory, MaximumStateBytes);
        if (zip.GetEntry(HistoryFile) is { } history)
        {
            var target = Path.Combine(folder, HistoryFile);
            using (var file = new FileStream(target, FileMode.CreateNew, FileAccess.Write)) Copy(history, file, MaximumHistoryBytes);
            if (!UsageHistory.IsUsable(target)) throw new InvalidDataException("The usage history in the backup is damaged.");
        }
        return memory.ToArray();
    }

    // The size stated in a zip can be wrong, so count what really comes out.
    private static void Copy(ZipArchiveEntry entry, Stream target, long limit)
    {
        using var source = entry.Open();
        var buffer = new byte[81920];
        long total = 0;
        for (int count; (count = source.Read(buffer)) > 0;)
        {
            if ((total += count) > limit) throw new InvalidDataException("The backup is too large.");
            target.Write(buffer, 0, count);
        }
    }

    /// <summary>
    /// Puts unpacked files in place and keeps the replaced ones as *.before-restore. On failure the old files return.
    /// Only call while nothing uses the folder's settings or history. The caller removes the staged folder.
    /// </summary>
    public static void Apply(string staged, string folder)
    {
        var moved = new List<string>();
        try
        {
            foreach (var name in new[] { StateFile, HistoryFile })
            {
                var source = Path.Combine(staged, name);
                if (!File.Exists(source)) continue;
                var target = Path.Combine(folder, name);
                if (File.Exists(target))
                {
                    File.Move(target, Kept(target), overwrite: true);
                    // Only now is the kept file the current one; before, it could be left from an earlier restore.
                    moved.Add(target);
                }
                else File.Delete(Kept(target));
                // Leftover journal files belong to the old database.
                foreach (var suffix in new[] { "-wal", "-shm" }) File.Delete(target + suffix);
                File.Move(source, target);
            }
        }
        catch
        {
            foreach (var target in moved) File.Move(Kept(target), target, overwrite: true);
            throw;
        }
    }

    private static string Kept(string target) => target + ".before-restore";
}
