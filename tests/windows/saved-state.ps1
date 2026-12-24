param([Parameter(Mandatory)][string] $Executable)

# A settings file that cannot be read must survive, and a Wi-Fi cut must end when the adapter is connected again.
$ErrorActionPreference = 'Stop'
$state = Join-Path $env:LOCALAPPDATA 'BlessedLine/state.json'
$kept = "$state.unreadable"
$path = (Resolve-Path $Executable).Path
New-Item (Split-Path $state) -ItemType Directory -Force | Out-Null

function Wait-Until([scriptblock] $condition, [string] $failure) {
    for ($attempt = 0; $attempt -lt 50; $attempt++) {
        Start-Sleep -Milliseconds 500
        if ($process.HasExited) { throw 'BlessedLine exited early.' }
        if (& $condition) { return }
    }
    throw $failure
}

# The app replaces the file while it runs, so a read may fail for a moment.
function Read-State { try { Get-Content $state -Raw | ConvertFrom-Json } catch { $null } }

function Test-App([string[]] $arguments, [scriptblock] $check) {
    $start = @{ FilePath = $path; PassThru = $true }
    if ($arguments) { $start.ArgumentList = $arguments }
    $process = Start-Process @start
    try { & $check } finally { if (!$process.HasExited) { $process.Kill(); $process.WaitForExit() } }
}

$broken = '{ "Counter": { "UsedBytes": 123456789, '
Remove-Item $kept -ErrorAction SilentlyContinue
[IO.File]::WriteAllText($state, $broken)
Test-App @() {
    Wait-Until { $null -ne (Read-State) } 'The app did not save new settings.'
    if (!(Test-Path $kept) -or [IO.File]::ReadAllText($kept) -ne $broken) { throw 'The unreadable settings were lost.' }
}
Remove-Item $kept
Write-Host 'Unreadable settings were kept next to the new ones.'

# The runner has no Wi-Fi; its connected adapter stands in for one that came back.
$adapter = [Net.NetworkInformation.NetworkInterface]::GetAllNetworkInterfaces() | Where-Object {
    $_.OperationalStatus -eq 'Up' -and $_.GetIPProperties().GatewayAddresses.Count } | Select-Object -First 1
if (!$adapter) { throw 'No connected adapter to test with.' }
$counter = [guid]::NewGuid()
foreach ($connected in $true, $false) {
    foreach ($arguments in @('--tray'), @()) {
        $cut = if ($connected) { [guid]$adapter.Id } else { [guid]::NewGuid() }
        @{ Language = 'tr'; AutoMeasureApplications = $false; AdapterId = $adapter.Id
           Counter = @{ Id = $counter; Name = 'Wi-Fi testi'; UsedBytes = 600000000; LimitBytes = 500000000; LimitDelivered = $true; WarningDelivered = $true }
           WifiRecovery = @{ Adapter = $cut; Counter = $counter; EnabledPhys = @() } } | ConvertTo-Json | Set-Content $state
        Test-App $arguments {
            if ($connected) {
                Wait-Until { $saved = Read-State; $saved -and !$saved.WifiRecovery } 'The app still believes Wi-Fi is off.'
                curl.exe --silent --max-time 10 --output NUL https://github.com
                Wait-Until { $saved = Read-State; $saved -and $saved.Counter.UsedBytes -gt 600000000 } 'Counting did not continue.'
            } else {
                Start-Sleep -Seconds 8
                if (!(Read-State).WifiRecovery) { throw 'The cut was forgotten although the adapter is not connected.' }
            }
        }
        Write-Host "Wi-Fi cut checked, adapter connected=$connected, arguments='$arguments'."
    }
}
