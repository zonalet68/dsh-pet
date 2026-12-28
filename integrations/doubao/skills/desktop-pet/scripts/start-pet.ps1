param(
    [int]$Port = 3080
)
# 启动桌宠（dsh-pet 独立模式），幂等：服务已在跑就直接返回。
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
$app = Join-Path $root 'node_modules\dsh-pet'
$entry = Join-Path $app 'lib\standalone.js'
$dataDir = Join-Path $app 'data'
$runtimeFile = Join-Path $dataDir 'standalone-runtime.json'

if (-not (Test-Path -LiteralPath $entry)) { throw "桌宠入口不存在: $entry（请先运行 install.ps1）" }

if (Test-Path -LiteralPath $runtimeFile) {
    try {
        $rt = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
        if ($rt.port) { $Port = [int]$rt.port }
    } catch { }
}

try {
    $health = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/health" -f $Port) -TimeoutSec 2
    if ($health.name -eq 'dsh-pet-standalone') {
        Write-Output 'already-running'
        exit 0
    }
} catch { }

New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
$nodeExe = 'C:\Program Files\nodejs\node.exe'
if (-not (Test-Path -LiteralPath $nodeExe)) { $nodeExe = 'node.exe' }
$outLog = Join-Path $dataDir 'launcher.out.log'
$errLog = Join-Path $dataDir 'launcher.err.log'
# 用 WMI + cmd 拉起独立进程：不继承当前终端句柄，调用方可以立即返回
$cmdLine = 'cmd.exe /c ""' + $nodeExe + '" "' + $entry + '" --port ' + $Port + ' 1>"' + $outLog + '" 2>"' + $errLog + '" <nul"'
$created = Invoke-CimMethod -ClassName Win32_Process -MethodName Create -Arguments @{ CommandLine = $cmdLine }
if ($created.ReturnValue -ne 0) { throw "启动桌宠失败（WMI 返回 $($created.ReturnValue)）" }
Start-Sleep -Milliseconds 800
$proc = Get-CimInstance Win32_Process -Filter "Name='node.exe'" | Where-Object { $_.CommandLine -like "*$entry*" } | Select-Object -First 1
if ($proc) { Write-Output $proc.ProcessId } else { Write-Output $created.ProcessId }
