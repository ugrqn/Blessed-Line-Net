param([Parameter(Mandatory)][string] $Executable)

# Saves a backup through the real dialogs, changes the data and brings the backup back.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class BackupDialogs
{
    private delegate bool Visit(IntPtr window, IntPtr state);
    [DllImport("user32.dll")] private static extern bool EnumWindows(Visit visit, IntPtr state);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr window, StringBuilder name, int size);
    // File dialogs and message boxes share this window class.
    public static IntPtr Find(int process)
    {
        var found = IntPtr.Zero;
        EnumWindows((window, _) =>
        {
            int owner; GetWindowThreadProcessId(window, out owner);
            var name = new StringBuilder(64); GetClassName(window, name, 64);
            if (owner == process && IsWindowVisible(window) && name.ToString() == "#32770") found = window;
            return found == IntPtr.Zero;
        }, IntPtr.Zero);
        return found;
    }
}
'@
$ui = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]::Descendants
$folder = Join-Path $env:LOCALAPPDATA 'BlessedLine'
$state = Join-Path $folder 'state.json'
$path = (Resolve-Path $Executable).Path
$backup = Join-Path ([IO.Path]::GetTempPath()) "blessed-backup-$PID.zip"
$counter = [guid]::NewGuid()
New-Item $folder -ItemType Directory -Force | Out-Null

function Wait-For([scriptblock] $find, [string] $failure) {
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        $found = & $find
        if ($found) { return $found }
        Start-Sleep -Milliseconds 250
    }
    throw $failure
}

function Find-Control($process, [string] $id, [System.Windows.Automation.ControlType] $type) {
    $ui::RootElement.FindFirst($scope, [System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new($ui::ProcessIdProperty, $process.Id),
        [System.Windows.Automation.PropertyCondition]::new($ui::AutomationIdProperty, $id),
        [System.Windows.Automation.PropertyCondition]::new($ui::ControlTypeProperty, $type)))
}

function Press($process, [string] $id) {
    $button = Wait-For { Find-Control $process $id ([System.Windows.Automation.ControlType]::Button) } "Button $id did not appear."
    $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}

function Find-InDialog($process, [string] $id, [System.Windows.Automation.ControlType] $type) {
    $window = [BackupDialogs]::Find($process.Id)
    if ($window -eq [IntPtr]::Zero) { return }
    $ui::FromHandle($window).FindFirst($scope, [System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new($ui::AutomationIdProperty, $id),
        [System.Windows.Automation.PropertyCondition]::new($ui::ControlTypeProperty, $type)))
}

function Write-Dialog($process) {
    $window = [BackupDialogs]::Find($process.Id)
    if ($window -eq [IntPtr]::Zero) { Write-Host 'No dialog is open.'; return }
    foreach ($item in $ui::FromHandle($window).FindAll($scope, [System.Windows.Automation.Condition]::TrueCondition)) {
        Write-Host "$($item.Current.ControlType.ProgrammaticName) id='$($item.Current.AutomationId)' name='$($item.Current.Name)'"
    }
}

function Press-InDialog($process, [string] $id) {
    try { $button = Wait-For { Find-InDialog $process $id ([System.Windows.Automation.ControlType]::Button) } "Dialog button $id did not appear." }
    catch { Write-Dialog $process; throw }
    $button.GetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern).Invoke()
}

function Choose-File($process, [string] $editId) {
    try { $edit = Wait-For { Find-InDialog $process $editId ([System.Windows.Automation.ControlType]::Edit) } 'The file dialog did not appear.' }
    catch { Write-Dialog $process; throw }
    $edit.GetCurrentPattern([System.Windows.Automation.ValuePattern]::Pattern).SetValue($backup)
    Press-InDialog $process '1'
}

function Start-With([long] $used, [string] $blocked) {
    @{ Language = 'tr'; AutoMeasureApplications = $false; AppRules = @{ $blocked = @{ UploadKbps = 100 } }
       Counter = @{ Id = $counter; Name = 'Yedek testi'; UsedBytes = $used; LimitBytes = 900000000000 } } |
        ConvertTo-Json -Depth 5 | Set-Content $state
    Start-Process -FilePath $path -PassThru
}

$process = Start-With 700000000000 'C:\Test\old.exe'
try {
    Press $process 'SettingsButton'
    Press $process 'BackupButton'
    Choose-File $process '1001'
    Wait-For { Test-Path $backup } 'No backup was written.' | Out-Null
    Start-Sleep -Seconds 1
    $process.Kill(); $process.WaitForExit()

    $process = Start-With 5000000000 'C:\Test\current.exe'
    Press $process 'SettingsButton'
    Press $process 'RestoreBackupButton'
    Choose-File $process '1148'
    # The file dialog closes before the question opens.
    Press-InDialog $process '6'
    if (!$process.WaitForExit(20000)) { throw 'The app did not close to restore.' }
    $process = Wait-For { Get-Process BlessedLine -ErrorAction SilentlyContinue | Select-Object -First 1 } 'The app did not start again.'
    Start-Sleep -Seconds 3

    $saved = Get-Content $state -Raw | ConvertFrom-Json
    if ($saved.Counter.UsedBytes -lt 700000000000) { throw "The counter was not restored: $($saved.Counter.UsedBytes)" }
    $rules = @($saved.AppRules.PSObject.Properties.Name)
    if ($rules.Count -ne 1 -or $rules[0] -ne 'C:\Test\current.exe') { throw "The rules of this PC were not kept: $rules" }
    $kept = Get-Content "$state.before-restore" -Raw | ConvertFrom-Json
    if ($kept.Counter.UsedBytes -ge 700000000000) { throw 'The previous settings were not kept.' }
    if (Test-Path (Join-Path $folder 'restore')) { throw 'The unpacked backup was left behind.' }
    Write-Host 'Backup and restore passed through the real dialogs.'
} finally {
    if ($process -and !$process.HasExited) { $process.Kill(); $process.WaitForExit() }
    Remove-Item $backup, "$state.before-restore", (Join-Path $folder 'usage.db.before-restore') -ErrorAction SilentlyContinue
}
