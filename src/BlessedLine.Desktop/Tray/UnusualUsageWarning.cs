using System.Diagnostics;
using System.IO;
using System.Windows.Threading;
using BlessedLine.Core;

namespace BlessedLine.Desktop;

/// <summary>Looks every few minutes for applications using far more data than they usually do.</summary>
internal sealed class UnusualUsageWarning : IDisposable
{
    private static readonly TimeSpan Silence = TimeSpan.FromDays(1);
    private readonly DispatcherTimer _timer = new() { Interval = TimeSpan.FromMinutes(1) };
    private readonly Dictionary<string, DateTimeOffset> _reported = new();
    private readonly WindowStateData _settings;
    private readonly UsageMonitor _usage;
    private readonly TrayMenu _tray;
    private bool _busy;

    internal UnusualUsageWarning(WindowStateData settings, UsageMonitor usage, TrayMenu tray)
    {
        (_settings, _usage, _tray) = (settings, usage, tray);
        _timer.Tick += Check;
        _timer.Start();
    }

    private async void Check(object? sender, EventArgs args)
    {
        _timer.Interval = TimeSpan.FromMinutes(5);
        if (_busy || !_settings.UnusualUsageWarnings) return;
        _busy = true;
        try
        {
            _usage.Flush(force: !_usage.StorageFailed);
            var now = DateTimeOffset.Now;
            var found = await Task.Run(() => _usage.History.Unusual(now));
            // One message at a time: Windows shows only the latest. The next one follows at the next look.
            if (!_timer.IsEnabled || found.Find(item => !_reported.TryGetValue(item.Application, out var last) || now - last >= Silence)
                is not { Application: { } name } usage) return;
            _reported[name] = now;
            _tray.Notify(TextCatalog.Format("UnusualUsage", ApplicationName.FromProcess(name),
                TextCatalog.Bytes(usage.Download), TextCatalog.Bytes(usage.Upload)));
        }
        catch (Exception ex) when (ex is IOException or UnauthorizedAccessException or DllNotFoundException or EntryPointNotFoundException)
        {
            Debug.WriteLine(ex);
        }
        finally { _busy = false; }
    }

    public void Dispose() => _timer.Stop();
}
