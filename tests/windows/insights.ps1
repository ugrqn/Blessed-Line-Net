param([Parameter(Mandatory)][string] $Executable)

$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$exe = (Resolve-Path $Executable).Path
$directory = Join-Path $env:LOCALAPPDATA 'BlessedLine'
$state = Join-Path $directory 'state.json'
New-Item $directory -ItemType Directory -Force | Out-Null
@{ Language = 'tr'; AutoMeasureApplications = $false; StartWithWindows = $false
   Counter = @{ Name = 'Eski sayaç'; UsedBytes = 500000000; LimitBytes = 1000000000 } } |
    ConvertTo-Json | Set-Content $state
$ui = [System.Windows.Automation.AutomationElement]
$scope = [System.Windows.Automation.TreeScope]
$invoke = [System.Windows.Automation.InvokePattern]::Pattern
$value = [System.Windows.Automation.ValuePattern]::Pattern
$select = [System.Windows.Automation.SelectionItemPattern]::Pattern

function Find([string] $id) {
    $condition = [System.Windows.Automation.AndCondition]::new(
        [System.Windows.Automation.PropertyCondition]::new($ui::AutomationIdProperty, $id),
        [System.Windows.Automation.PropertyCondition]::new($ui::ProcessIdProperty, $script:app.Id))
    $ui::RootElement.FindFirst($scope::Descendants, $condition)
}

function Wait-Visible([string] $id) {
    for ($i=0; $i -lt 42; $i++) {
        $element = Find $id
        if ($element -and !$element.Current.IsOffscreen) { return $element }
        Start-Sleep -Milliseconds 200
    }
    throw "Control $id did not appear."
}

function Invoke-Control([string] $id) { (Wait-Visible $id).GetCurrentPattern($invoke).Invoke() }
function Stop-App {
    if ($script:app -and !$script:app.HasExited) { $script:app.Kill(); $script:app.WaitForExit() }
}

$script:app = Start-Process $exe -PassThru
try {
    Invoke-Control 'InsightsButton'
    $null = Wait-Visible 'Timeline'
    $page = Wait-Visible 'AppsPage'
    $page.GetCurrentPattern($select).Select()
    $null = Wait-Visible 'Rankings'
    $group = Wait-Visible 'GroupAppsBox'
    $group.GetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern).Toggle()
    (Wait-Visible 'PingPage').GetCurrentPattern($select).Select()
    $null = Wait-Visible 'PingHost'
    $null = Wait-Visible 'PingStats'

    $condition = [System.Windows.Automation.PropertyCondition]::new($ui::ProcessIdProperty, $script:app.Id)
    $owner = $ui::RootElement.FindAll($scope::Children, $condition)
    foreach ($window in $owner) {
        if ($window.Current.Name -eq 'Kullanım') {
            $window.GetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern).Close()
            break
        }
    }
    Invoke-Control 'EditQuotaButton'
    $remove = Wait-Visible 'DeleteCounterButton'
    # Invoke can wait for the modal dialog. A keyboard action posts the click and leaves the test free to confirm.
    $remove.SetFocus()
    $keys = New-Object -ComObject WScript.Shell
    $keys.SendKeys('{SPACE}')
    $confirmation = Wait-Visible '6'
    $confirmation.GetCurrentPattern($invoke).Invoke()
    $null = Wait-Visible 'AddFirstCounterButton'
    Start-Sleep -Milliseconds 300
    $saved = Get-Content $state -Raw | ConvertFrom-Json
    if ($null -ne $saved.Counter -or @($saved.SavedCounters).Count -ne 0) { throw 'Deleted counter is still saved.' }
    Write-Host 'New history, ranking and ping tabs opened. The last counter was removed.'
} finally { Stop-App }

$script:app = Start-Process $exe -PassThru
try {
    $null = Wait-Visible 'AddFirstCounterButton'
    Write-Host 'The empty counter screen survived restart.'
} finally { Stop-App }
