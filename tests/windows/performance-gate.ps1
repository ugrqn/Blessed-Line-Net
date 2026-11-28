param(
    [Parameter(Mandatory)][string] $Executable,
    [string] $ReferenceArchive
)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class PerformanceDesktop
{
    [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr window);
    [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr window, IntPtr after, int x, int y, int cx, int cy, uint flags);
}
'@
$app = (Resolve-Path $Executable).Path
$stateDir = Join-Path $env:LOCALAPPDATA 'BlessedLine'
New-Item $stateDir -ItemType Directory -Force | Out-Null
$state = Join-Path $stateDir 'state.json'
$ui = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]
$invoke = [System.Windows.Automation.InvokePattern]::Pattern

function Seed([bool] $measurement) {
    @{ Language = 'tr'; StartWithWindows = $true; AutoMeasureApplications = $measurement
       Counter = @{ Name = 'Performans testi'; UsedBytes = 100000000; LimitBytes = 1000000000 } } |
        ConvertTo-Json | Set-Content $state
}

function ById($parent, [string] $id) {
    $parent.FindFirst($scope::Descendants,
        [System.Windows.Automation.PropertyCondition]::new($ui::AutomationIdProperty, $id))
}

function Wait-Control($process, [string] $id) {
    $condition = [System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new($ui::AutomationIdProperty, $id),
        [System.Windows.Automation.PropertyCondition]::new($ui::ProcessIdProperty, $process.Id))
    for ($i=0; $i -lt 45; $i++) {
        $element = $ui::RootElement.FindFirst($scope::Descendants, $condition)
        if ($element -and !$element.Current.IsOffscreen) { return $element }
        if ($process.HasExited) { throw "BlessedLine exited while opening $id." }
        Start-Sleep -Milliseconds 150
    }
    throw "Could not find the visible $id control."
}

function Measure-Live($process, $helper, [string] $scenario) {
    $peak = 0
    for ($i=0; $i -lt 60; $i++) {
        $process.Refresh(); $helper.Refresh()
        if ($process.HasExited -or $helper.HasExited) { throw "Measurement stopped during $scenario." }
        $peak = [Math]::Max($peak, $process.WorkingSet64 + $helper.WorkingSet64)
        Start-Sleep -Milliseconds 100
    }
    Write-Host ("{0} peak {1:N2} MiB" -f $scenario, ($peak / 1MB))
    if ($peak -gt 100MB) { throw "$scenario exceeded 100 MiB." }
}

function Stop-App($process) {
    if ($process -and !$process.HasExited) { $process.Kill(); $process.WaitForExit() }
}

function Startup([string] $path, [string] $label) {
    Seed $false
    $clock = [Diagnostics.Stopwatch]::StartNew()
    $stderr = Join-Path $env:RUNNER_TEMP "blessed-startup-$label.log"
    $process = Start-Process $path -PassThru -RedirectStandardError $stderr
    try {
        $peak = 0
        for ($i=0; $i -lt 140; $i++) {
            $process.Refresh()
            if ($process.HasExited) {
                if (Test-Path $stderr) { Get-Content $stderr | Write-Host }
                Get-WinEvent -FilterHashtable @{LogName='Application'; ProviderName='.NET Runtime'; StartTime=(Get-Date).AddMinutes(-1)} -ErrorAction SilentlyContinue |
                    Where-Object Message -like '*BlessedLine.exe*' | Select-Object -First 2 -ExpandProperty Message | Write-Host
                throw "$label exited during startup with code $($process.ExitCode)."
            }
            $peak = [Math]::Max($peak, $process.WorkingSet64)
            if ($process.MainWindowHandle -ne 0) {
                $page = $ui::FromHandle($process.MainWindowHandle)
                if (ById $page 'MiniButton') { break }
            }
            Start-Sleep -Milliseconds 100
        }
        if ($i -eq 140) { throw "$label window did not open." }
        Write-Host ("{0} startup {1} ms, peak {2:N2} MiB" -f $label, $clock.ElapsedMilliseconds, ($peak / 1MB))
        if ($label -eq 'Current' -and $peak -gt 100MB) { throw 'Startup exceeded 100 MiB.' }
    } finally { Stop-App $process }
}

function Idle([string] $path, [string] $label) {
    Seed $false
    $process = Start-Process $path -ArgumentList '--tray' -PassThru
    try {
        Start-Sleep -Seconds 3
        $process.Refresh()
        if ($process.HasExited -or $process.MainWindowHandle -ne 0) { throw "$label did not remain in the tray." }
        $cpu = $process.TotalProcessorTime
        $clock = [Diagnostics.Stopwatch]::StartNew()
        $peak = 0
        for ($i=0; $i -lt 60; $i++) {
            $process.Refresh()
            $peak = [Math]::Max($peak, $process.WorkingSet64)
            Start-Sleep -Milliseconds 100
        }
        $process.Refresh()
        $percentage = 100 * ($process.TotalProcessorTime - $cpu).TotalSeconds / $clock.Elapsed.TotalSeconds / [Environment]::ProcessorCount
        Write-Host ("{0} idle CPU {1:N2} percent, peak {2:N2} MiB" -f $label, $percentage, ($peak / 1MB))
        if ($label -eq 'Current' -and $peak -gt 100MB) { throw 'Tray exceeded 100 MiB.' }
    } finally { Stop-App $process }
}

if ($ReferenceArchive) {
    $reference = Join-Path $env:RUNNER_TEMP 'blessed-perf-reference'
    & 7z x $ReferenceArchive "-o$reference" -y | Out-Null
    if ($LASTEXITCODE -ne 0) { throw 'Reference could not be extracted.' }
    $old = Join-Path $reference 'BlessedLine/BlessedLine.exe'
    Startup $old 'Previous'
    Idle $old 'Previous'
}

Startup $app 'Current'
Idle $app 'Current'
Seed $true
$process = Start-Process $app -ArgumentList '--isolated-measurement' -PassThru
$download = $null
try {
    $helper = $null
    $insights = $null
    for ($i=0; $i -lt 90; $i++) {
        Start-Sleep -Milliseconds 200
        $process.Refresh()
        if ($process.MainWindowHandle -eq 0) { continue }
        $window = $ui::FromHandle($process.MainWindowHandle)
        $insights = ById $window 'InsightsButton'
        $status = ById $window 'DetailStatus'
        if ($insights -and $status.Current.Name -like 'Uygulama ölçümü açık*') {
            $peer = Get-CimInstance Win32_Process -Filter "Name='BlessedLine.exe'" |
                Where-Object { $_.CommandLine -match '--traffic' -and $_.CommandLine -match " $($process.Id)$" } | Select-Object -First 1
            if ($peer) { $helper = Get-Process -Id $peer.ProcessId; break }
        }
    }
    if (!$insights -or !$helper) { throw 'Live measurement helper did not start.' }
    $null = $insights.GetCurrentPattern($invoke).Invoke()
    $timelineCondition = [System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new($ui::ProcessIdProperty, $process.Id),
        [System.Windows.Automation.PropertyCondition]::new($ui::AutomationIdProperty, 'Timeline'))
    $walker = [System.Windows.Automation.TreeWalker]::RawViewWalker
    $history = $null
    for ($i=0; $i -lt 60 -and !$history; $i++) {
        if ($process.HasExited) { throw "Application exited while opening history with code $($process.ExitCode)." }
        Start-Sleep -Milliseconds 150
        $timeline = $ui::RootElement.FindFirst($scope::Descendants, $timelineCondition)
        if ($timeline -and !$timeline.Current.IsOffscreen) {
            $history = $timeline
            while ($history -and $history.Current.ControlType -ne [System.Windows.Automation.ControlType]::Window) {
                $history = $walker.GetParent($history)
            }
        }
        if (!$history -and $i -eq 20) { $insights.GetCurrentPattern($invoke).Invoke() }
    }
    if (!$history) { throw 'History window did not open.' }
    $uri = 'https://raw.githubusercontent.com/microsoft/win32metadata/main/generation/WinSDK/RecompiledIdlHeaders/um/fwpmu.h'
    $download = Start-Process curl.exe -ArgumentList @('--silent','--fail','--limit-rate','8k','--max-time','35','--output','NUL',$uri) -WindowStyle Hidden -PassThru
    Measure-Live $process $helper 'Live capture plus open history'
    Stop-App $download
    $apps = ById $history 'AppsPage'
    $apps.GetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern).Select()
    $database = Join-Path $stateDir 'usage.db'
    $verify = @'
import sqlite3, sys, time
for attempt in range(20):
    with sqlite3.connect(sys.argv[1]) as db:
        count = db.execute("select coalesce(sum(download),0) from usage where category='a:curl'").fetchone()[0]
    if count > 0:
        print("History kept the download after curl exited:", count, "bytes")
        break
    time.sleep(.2)
else:
    raise SystemExit("No attributed download in the Windows usage database")
'@
    $verify | python - $database
    if ($LASTEXITCODE -ne 0) { throw 'The Windows history database did not retain the measured download.' }
    $history.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close()
    $download = Start-Process curl.exe -ArgumentList @('--silent','--fail','--limit-rate','8k','--max-time','35','--output','NUL',$uri) -WindowStyle Hidden -PassThru
    $settings = Wait-Control $process 'SettingsButton'
    $owner = $settings
    while ($owner.Current.ControlType -ne [System.Windows.Automation.ControlType]::Window) { $owner = $walker.GetParent($owner) }
    $handle = [IntPtr]$owner.Current.NativeWindowHandle
    $null = [PerformanceDesktop]::SetWindowPos($handle, [IntPtr](-1), 0, 0, 0, 0, 0x43)
    $null = [PerformanceDesktop]::SetForegroundWindow($handle)
    Start-Sleep -Milliseconds 400
    $settings.GetCurrentPattern($invoke).Invoke()
    $viewport = Wait-Control $process 'SettingsViewport'
    $scrollPattern = [System.Windows.Automation.ScrollPattern]::Pattern
    $scroll = $null
    if ($viewport.TryGetCurrentPattern($scrollPattern, [ref]$scroll) -and $scroll.Current.VerticallyScrollable) {
        $scroll.SetScrollPercent(-1, 100)
    }
    (Wait-Control $process 'PresentationOptions').GetCurrentPattern([System.Windows.Automation.ExpandCollapsePattern]::Pattern).Expand()
    Measure-Live $process $helper 'Live capture plus appearance settings'
    (Wait-Control $process 'MiniButton').GetCurrentPattern($invoke).Invoke()
    $indicator = Wait-Control $process 'MiniDownloadLabel'
    for ($i=0; $i -lt 30 -and $indicator.Current.HelpText -ne 'İndirme etkin'; $i++) {
        Start-Sleep -Milliseconds 200
    }
    if ($indicator.Current.HelpText -ne 'İndirme etkin') { throw 'The mini arrow did not respond to the live download.' }
    Write-Host 'Mini panel signalled a live download.'
    Measure-Live $process $helper 'Live capture plus mini panel'
} finally {
    Stop-App $download
    Stop-App $process
}
