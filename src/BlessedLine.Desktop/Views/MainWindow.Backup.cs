using System.Diagnostics;
using System.IO;
using System.Text.Json;
using System.Windows;
using Microsoft.Win32;

namespace BlessedLine.Desktop;

public partial class MainWindow
{
    private const string BackupFilter = "BlessedLine (*.zip)|*.zip";

    private async void SaveBackup(object sender, RoutedEventArgs e)
    {
        SettingsPopup.IsOpen = false;
        var dialog = new SaveFileDialog { FileName = $"BlessedLine-{DateTime.Now:yyyy-MM-dd}", DefaultExt = ".zip", Filter = BackupFilter };
        if (dialog.ShowDialog(this) != true) return;
        BackupButton.IsEnabled = RestoreBackupButton.IsEnabled = false;
        try
        {
            Save();
            _usage.Flush();
            var (state, target) = (JsonSerializer.SerializeToUtf8Bytes(_settings), dialog.FileName);
            await Task.Run(() => BackupRestore.Save(target, state, _usage.History));
            Feedback.Text = T("BackupSaved");
        }
        catch (Exception ex) when (IsBackupFailure(ex))
        {
            Debug.WriteLine(ex);
            Feedback.Text = T("BackupFailed", ex.Message);
        }
        finally { BackupButton.IsEnabled = RestoreBackupButton.IsEnabled = true; }
    }

    private async void RestoreBackup(object sender, RoutedEventArgs e)
    {
        SettingsPopup.IsOpen = false;
        // The way back to the current network is part of the settings that would be replaced.
        if (_settings.WifiRecovery is not null) { Feedback.Text = T("WifiOff"); return; }
        var dialog = new OpenFileDialog { Filter = BackupFilter };
        if (dialog.ShowDialog(this) != true) return;
        BackupButton.IsEnabled = RestoreBackupButton.IsEnabled = false;
        try
        {
            Save();
            var file = dialog.FileName;
            var restored = await Task.Run(() => BackupRestore.Prepare(file));
            if (!_quit && MessageBox.Show(this, T("BackupConfirm"), "BlessedLine", MessageBoxButton.YesNo, MessageBoxImage.Question) == MessageBoxResult.Yes)
            {
                BackupRestore.Schedule(restored, _settings);
                Quit();
                return;
            }
            BackupRestore.Discard();
        }
        catch (Exception ex) when (IsBackupFailure(ex))
        {
            Debug.WriteLine(ex);
            BackupRestore.Discard();
            Feedback.Text = ex is InvalidDataException ? T("BackupInvalid") : T("BackupFailed", ex.Message);
        }
        finally { BackupButton.IsEnabled = RestoreBackupButton.IsEnabled = true; }
    }

    private static bool IsBackupFailure(Exception ex) => ex is IOException or InvalidDataException or UnauthorizedAccessException or
        NotSupportedException or DllNotFoundException or EntryPointNotFoundException;
}
