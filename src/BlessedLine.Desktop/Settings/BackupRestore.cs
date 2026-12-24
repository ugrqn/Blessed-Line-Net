using System.Diagnostics;
using System.IO;
using System.Text.Json;
using BlessedLine.Core;

namespace BlessedLine.Desktop;

/// <summary>
/// Saves the settings and usage history to one file and brings them back. The files are swapped after the window
/// and counters have closed, because both write to them until then.
/// </summary>
internal static class BackupRestore
{
    internal const string RestoredArgument = "--restored";
    internal const string FailedArgument = "--restore-failed";
    private static readonly string Folder =
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "BlessedLine");
    private static readonly string Staged = Path.Combine(Folder, "restore");
    private static (WindowStateData Restored, WindowStateData Current)? _pending;

    internal static void Save(string target, byte[] state, UsageHistory history) => BackupArchive.Write(target, state, history);

    /// <summary>Unpacks and checks a backup. Nothing changes until <see cref="Schedule"/> and a restart.</summary>
    internal static WindowStateData Prepare(string archive)
    {
        Directory.CreateDirectory(Folder);
        WindowStateData? restored;
        try { restored = JsonSerializer.Deserialize<WindowStateData>(BackupArchive.Extract(archive, Staged)); }
        catch (JsonException ex) { throw new InvalidDataException("The settings in the backup are damaged.", ex); }
        if (restored is null || (restored.SavedCounters is null && restored.Counter is null))
            throw new InvalidDataException("The backup has no counters.");
        return restored;
    }

    /// <summary>
    /// What describes this PC stays: its firewall and QoS rules exist in Windows, not in the backup, and adapters,
    /// Wi-Fi cutoff, startup and window place differ between computers. Wi-Fi that could not be turned on again
    /// while closing stays recorded, so the user can still restore it.
    /// </summary>
    internal static void KeepThisComputer(WindowStateData restored, WindowStateData current)
    {
        restored.AppRules = current.AppRules;
        restored.AdapterId = current.AdapterId;
        restored.ArmedWifi = null;
        restored.WifiRecovery = current.WifiRecovery;
        restored.StartWithWindows = current.StartWithWindows;
        restored.LastUpdateCheck = current.LastUpdateCheck;
        restored.MainWindowLeft = current.MainWindowLeft;
        restored.MainWindowTop = current.MainWindowTop;
        restored.MainWindowWidth = current.MainWindowWidth;
        restored.MainWindowHeight = current.MainWindowHeight;
    }

    internal static void Schedule(WindowStateData restored, WindowStateData current) => _pending = (restored, current);

    internal static void Discard()
    {
        try { if (Directory.Exists(Staged)) Directory.Delete(Staged, recursive: true); }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException) { Debug.WriteLine(ex); }
    }

    /// <summary>Called once the application has ended: swaps the files and starts it again.</summary>
    internal static void Run()
    {
        if (_pending is not { } pending) return;
        var argument = RestoredArgument;
        try
        {
            // Not earlier: application rules can still change while the user is asked and the app closes.
            KeepThisComputer(pending.Restored, pending.Current);
            File.WriteAllBytes(Path.Combine(Staged, BackupArchive.StateFile), JsonSerializer.SerializeToUtf8Bytes(pending.Restored));
            BackupArchive.Apply(Staged, Folder);
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException)
        {
            Debug.WriteLine(ex);
            argument = FailedArgument;
        }
        Discard();
        Process.Start(Environment.ProcessPath!, argument)?.Dispose();
    }
}
