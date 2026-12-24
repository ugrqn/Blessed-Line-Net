param([Parameter(Mandatory)][string] $Executable)

# Saves a backup through the real dialogs, changes the data and brings the backup back.
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
# The file dialogs and the question are classic Windows controls, which UI Automation shows as plain panes here.
Add-Type @'
using System;
using System.Runtime.InteropServices;
using System.Text;
public static class BackupDialogs
{
    private delegate bool Visit(IntPtr window, IntPtr state);
    [DllImport("user32.dll")] private static extern bool EnumWindows(Visit visit, IntPtr state);
    [DllImport("user32.dll")] private static extern bool EnumChildWindows(IntPtr parent, Visit visit, IntPtr state);
    [DllImport("user32.dll")] private static extern uint GetWindowThreadProcessId(IntPtr window, out int process);
    [DllImport("user32.dll")] private static extern bool IsWindowVisible(IntPtr window);
    [DllImport("user32.dll")] private static extern int GetDlgCtrlID(IntPtr window);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern int GetClassName(IntPtr window, StringBuilder name, int size);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr first, string text);
    [DllImport("user32.dll", CharSet = CharSet.Unicode)] private static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr first, StringBuilder text);
    [DllImport("user32.dll")] private static extern bool PostMessage(IntPtr window, uint message, IntPtr first, IntPtr second);

    private static string Class(IntPtr window)
    {
        var name = new StringBuilder(64); GetClassName(window, name, 64);
        return name.ToString();
    }

    // Looks through the open dialogs of the process; an empty kind lists every control instead.
    public static IntPtr Find(int process, string kind, int id, StringBuilder seen)
    {
        var found = IntPtr.Zero;
        EnumWindows((window, _) =>
        {
            int owner; GetWindowThreadProcessId(window, out owner);
            if (owner != process || !IsWindowVisible(window) || Class(window) != "#32770") return true;
            EnumChildWindows(window, (child, __) =>
            {
                if (seen != null) seen.AppendLine(Class(child) + " " + GetDlgCtrlID(child));
                if (GetDlgCtrlID(child) == id && Class(child) == kind) found = child;
                return found == IntPtr.Zero;
            }, IntPtr.Zero);
            return found == IntPtr.Zero;
        }, IntPtr.Zero);
        return found;
    }

    public static void Write(IntPtr edit, string text) { SendMessage(edit, 0x000C, IntPtr.Zero, text); }
    public static string Read(IntPtr edit) { var text = new StringBuilder(1024); SendMessage(edit, 0x000D, (IntPtr)1024, text); return text.ToString(); }
    public static void Click(IntPtr button) { PostMessage(button, 0x00F5, IntPtr.Zero, IntPtr.Zero); }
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

function Show-Progress($process) {
    $feedback = Find-Control $process 'Feedback' ([System.Windows.Automation.ControlType]::Text)
    Write-Host "The app says: $($feedback.Current.Name)"
    $seen = [Text.StringBuilder]::new()
    $null = [BackupDialogs]::Find($process.Id, '', -1, $seen)
    Write-Host "Controls in open dialogs:`n$seen"
}

function Find-InDialog($process, [string] $kind, [int] $id) {
    try {
        Wait-For {
            $control = [BackupDialogs]::Find($process.Id, $kind, $id, $null)
            if ($control -ne [IntPtr]::Zero) { $control }
        } "$kind $id did not appear in a dialog."
    } catch {
        Show-Progress $process
        throw
    }
}

function Choose-File($process, [int] $editId) {
    $edit = Find-InDialog $process 'Edit' $editId
    # The dialog fills in its own suggestion while it opens, on a slow machine even seconds later.
    $settled = 0
    for ($attempt = 0; $attempt -lt 20 -and $settled -lt 4; $attempt++) {
        if ([BackupDialogs]::Read($edit) -eq $backup) { $settled++ } else { $settled = 0; [BackupDialogs]::Write($edit, $backup) }
        Start-Sleep -Milliseconds 500
    }
    if ($settled -lt 4) { throw "The dialog did not take the file name: $([BackupDialogs]::Read($edit))" }
    [BackupDialogs]::Click((Find-InDialog $process 'Button' 1))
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
    Choose-File $process 1001
    $suggested = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "BlessedLine-$(Get-Date -Format yyyy-MM-dd).zip"
    try { $backup = Wait-For { $backup, $suggested | Where-Object { Test-Path $_ } | Select-Object -First 1 } 'No backup was written.' }
    catch { Show-Progress $process; throw }
    Write-Host "Backup written to $(Split-Path $backup -Leaf)."
    Start-Sleep -Seconds 1
    $process.Kill(); $process.WaitForExit()

    $process = Start-With 5000000000 'C:\Test\current.exe'
    Press $process 'SettingsButton'
    Press $process 'RestoreBackupButton'
    Choose-File $process 1148
    # The file dialog closes before the question opens.
    [BackupDialogs]::Click((Find-InDialog $process 'Button' 6))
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
