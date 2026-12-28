# PowerShell 5.1 compatible launcher for the pet check-in daemon. Idempotent.
$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$entry = Join-Path $root "pet-checkin-daemon.mjs"
$existing = Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -match "pet-checkin-daemon" }
if ($existing) { Write-Output "already-running"; exit 0 }
$dataDir = Join-Path $env:USERPROFILE ".codex\integrations\codex-pet\data"
$p = Start-Process -FilePath "node.exe" -ArgumentList @("`"$entry`"") -WindowStyle Hidden -RedirectStandardOutput (Join-Path $dataDir "checkin-daemon.out.log") -RedirectStandardError (Join-Path $dataDir "checkin-daemon.err.log") -PassThru
Write-Output $p.Id
