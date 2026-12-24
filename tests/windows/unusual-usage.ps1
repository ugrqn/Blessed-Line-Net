param([Parameter(Mandatory)][string] $Executable)

# Two applications stand out in the history. The one reported an hour ago must stay silent, also after this fresh start.
$ErrorActionPreference = 'Stop'
$folder = Join-Path $env:LOCALAPPDATA 'BlessedLine'
$state = Join-Path $folder 'state.json'
$history = Join-Path $folder 'usage.db'
$path = (Resolve-Path $Executable).Path
New-Item $folder -ItemType Directory -Force | Out-Null
$aside = "$history.aside"
Remove-Item $aside -ErrorAction SilentlyContinue
if (Test-Path $history) { Move-Item $history $aside }

$process = $null
try {
    @'
import sqlite3, sys, time
db = sqlite3.connect(sys.argv[1])
db.execute("""CREATE TABLE usage(resolution INTEGER, day INTEGER, minute INTEGER, category TEXT,
    download INTEGER, upload INTEGER, quality INTEGER, PRIMARY KEY(resolution,day,minute,category)) WITHOUT ROWID""")
def add(seconds_ago, name, size):
    at = time.time() - seconds_ago
    db.execute("INSERT INTO usage VALUES(0,?,?,?,?,0,0)", (int(time.strftime("%Y%m%d", time.localtime(at))), int(at // 60), "a:" + name, size))
for day in (1, 2, 3, 4):
    add(day * 86400, "chrome", 10_000_000)
add(120, "steam", 900_000_000)
add(120, "newtool", 700_000_000)
db.commit()
db.close()
'@ | python - $history
    if ($LASTEXITCODE -ne 0) { throw 'Could not prepare the history.' }

    $before = [DateTimeOffset]::Now.AddHours(-1).ToString('o')
    @{ Language = 'tr'; AutoMeasureApplications = $false; UnusualReported = @{ steam = $before }
       Counter = @{ Name = 'Olağandışı kullanım testi'; UsedBytes = 0; LimitBytes = 900000000000 } } | ConvertTo-Json | Set-Content $state
    $process = Start-Process -FilePath $path -ArgumentList '--tray' -PassThru
    # The first look comes one minute after the start.
    $reported = $null
    for ($second = 0; $second -lt 90 -and !$reported.newtool; $second++) {
        Start-Sleep -Seconds 1
        if ($process.HasExited) { throw 'BlessedLine exited early.' }
        # The app replaces the file while it runs, so a read may fail for a moment.
        try { $reported = (Get-Content $state -Raw | ConvertFrom-Json).UnusualReported } catch { }
    }
    if (!$reported.newtool) { throw 'The unusual usage was not reported.' }
    if ([DateTimeOffset]$reported.steam -gt [DateTimeOffset]::Now.AddMinutes(-30)) { throw 'An application was reported twice within a day.' }
    Write-Host "Unusual usage was reported once: newtool at $($reported.newtool)."
} finally {
    if ($process -and !$process.HasExited) { $process.Kill(); $process.WaitForExit() }
    Remove-Item $history, "$history-wal", "$history-shm" -ErrorAction SilentlyContinue
    if (Test-Path $aside) { Move-Item $aside $history }
}
