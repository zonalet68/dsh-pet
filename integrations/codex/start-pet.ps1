param(
    [int]$Port = 0
)
# PowerShell 5.1 compatible launcher. Starts dsh-pet standalone hidden and returns.
# Idempotent: exits early when the pet service already answers on its port.
$ErrorActionPreference = 'Stop'

$petRoot = Join-Path $env:USERPROFILE '.codex\integrations\codex-pet'
$entry = Join-Path $petRoot 'lib\standalone.js'
$dataDir = Join-Path $petRoot 'data'
$runtimeFile = Join-Path $dataDir 'standalone-runtime.json'

if (-not (Test-Path -LiteralPath $entry)) { throw "Pet entry not found: $entry" }

# Reuse the recorded port when present; fall back to -Port or the default 3080.
$port = 3080
if ($Port -gt 0) { $port = $Port }
if (Test-Path -LiteralPath $runtimeFile) {
    try {
        $rt = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
        if ($rt.port) { $port = [int]$rt.port }
    } catch { }
}

try {
    $health = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/health" -f $port) -TimeoutSec 2
    if ($health.name -eq 'dsh-pet-standalone') {
        Write-Output 'already-running'
        exit 0
    }
} catch { }

New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
$outLog = Join-Path $dataDir 'launcher.out.log'
$errLog = Join-Path $dataDir 'launcher.err.log'
$process = Start-Process -FilePath 'node.exe' -ArgumentList @("`"$entry`"", '--port', "$port") -WindowStyle Hidden -RedirectStandardOutput $outLog -RedirectStandardError $errLog -PassThru
Write-Output $process.Id
