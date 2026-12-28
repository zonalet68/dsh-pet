param(
    [int]$Port = 3080,
    [string]$Version = '0.4.14',
    [string]$PetName = '蓝毛小女仆',
    [switch]$NoAutoStart,
    [switch]$NoStart
)
# 一键安装桌宠（dsh-pet 独立模式）。
# 安装目录：%LOCALAPPDATA%\DoubaoDesktopPet（可用 -Root 环境变量 DOUBAO_PET_ROOT 覆盖）
$ErrorActionPreference = 'Stop'

$root = $env:DOUBAO_PET_ROOT
if (-not $root) { $root = Join-Path $env:LOCALAPPDATA 'DoubaoDesktopPet' }
$app = Join-Path $root 'node_modules\dsh-pet'
$dataDir = Join-Path $app 'data'
$cfgFile = Join-Path $dataDir 'main-config.jsonc'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Step([string]$text) { Write-Output ("[{0}] {1}" -f (Get-Date -Format 'HH:mm:ss'), $text) }

Step '检查 Node.js'
$nodeCmd = Get-Command node -ErrorAction SilentlyContinue
if (-not $nodeCmd) { throw '未找到 Node.js。请先安装 Node.js 22 或更高版本（https://nodejs.org ），再重新运行安装。' }
$nodeVersion = (& node -v).TrimStart('v')
$nodeMajor = [int]($nodeVersion.Split('.')[0])
if ($nodeMajor -lt 20) { throw "Node.js 版本过低（$nodeVersion），需要 20 以上，建议 22。" }
if (-not (Get-Command npm -ErrorAction SilentlyContinue)) { throw '未找到 npm，请检查 Node.js 安装是否完整。' }
Write-Output ("    node {0}  npm {1}" -f $nodeVersion, (& npm -v))

Step ("安装 dsh-pet@{0} 到 {1}" -f $Version, $root)
New-Item -ItemType Directory -Path $root -Force | Out-Null
& npm install ("dsh-pet@{0}" -f $Version) --prefix "$root" --legacy-peer-deps --no-audit --no-fund --loglevel=error
if ($LASTEXITCODE -ne 0) { throw "npm 安装失败（exit $LASTEXITCODE）。检查网络或换用 npmmirror 源后重试。" }
if (-not (Test-Path -LiteralPath (Join-Path $app 'lib\standalone.js'))) { throw "安装后找不到 lib\standalone.js：$app" }

Step '初始化配置'
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
$template = @'
{
  "pets": [
    {
      "id": "main",
      "name": "__PET_NAME__",
      "size": 462,
      "balanceEnabled": true,
      "whisperEnabled": false,
      "workStatusEnabled": false,
      "fixedEnabled": false,
      "display": "desktop",
      "position": { "corner": "top-right", "marginX": 24, "marginY": 100 }
    }
  ],
  "notificationsEnabled": true,
  "notifyWhenFocused": false,
  "clickSoundEnabled": true,
  "nameTooltipEnabled": true,
  "automationSilent": false,
  "menu": [],
  "whisperImageEnabled": true,
  "chatImageEnabled": true,
  "chatAnimationEnabled": true,
  "confineToScreen": false,
  "voiceEnabled": false,
  "voiceName": "edge/zh-CN-XiaoyiNeural",
  "voiceVolume": 1,
  "voiceWhisperEnabled": false,
  "voiceTodoEnabled": false,
  "voiceNotifyEnabled": true,
  "speechProvider": "dsh",
  "balanceProvider": "__BALANCE_PROVIDER__",
  "memory": { "provider": "native", "powercontext": { "endpoint": "http://127.0.0.1:8000", "token": "", "optimizeQuery": false } },
  "environmentCity": "",
  "trayEnabled": true,
  "physics": { "gravity": 1400, "restitution": 0.78, "groundFriction": 2.5, "ceilingBounce": true, "throwPower": 1, "petCollision": true, "hapticEnabled": true, "tiltGravity": true, "shakeThrow": true, "dragSpring": true, "flightTilt": true, "impactAnimEnabled": true },
  "animationWeights": { "idle": 10, "turn": 5, "move": 5 },
  "font": { "family": "candy", "size": 21, "followPet": true },
  "whisperModel": { "provider": "", "model": "" },
  "chatModel": { "provider": "", "model": "" },
  "chatMemoryRounds": 10,
  "chatImageLimit": 20,
  "notePanelScale": 1
}
'@

# 余额来源：本机有什么就用什么，都没有就留空（右键“查询列表”可随时改）
$provider = ''
$bridgeCfg = Join-Path $env:USERPROFILE '.codex\data\trae-codex-bridge\config.json'
$qianwenCli = Join-Path $env:APPDATA 'npm\node_modules\@qianwenai\qianwen-cli\dist\bin\qianwen.js'
if (Test-Path -LiteralPath $bridgeCfg) {
    try {
        $cfg = Get-Content -LiteralPath $bridgeCfg -Raw | ConvertFrom-Json
        $bridgePort = [int]$cfg.port
        $probe = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/healthz" -f $bridgePort) -TimeoutSec 2
        if ($probe) { $provider = 'trae-cn' }
    } catch { }
}
if ((-not $provider) -and (Test-Path -LiteralPath $qianwenCli)) { $provider = 'qianwen-cloud' }

if (-not (Test-Path -LiteralPath $cfgFile)) {
    $json = $template.Replace('__PET_NAME__', $PetName).Replace('__BALANCE_PROVIDER__', $provider)
    Set-Content -LiteralPath $cfgFile -Value $json -Encoding UTF8
    Write-Output ("    新配置已写入，余额来源：{0}" -f $(if ($provider) { $provider } else { '未检测到（可右键查询列表手动选）' }))
} else {
    Write-Output '    已有配置，保留不动'
}
Set-Content -LiteralPath (Join-Path $dataDir '.enabled') -Value '' -Encoding ASCII

Step '打余额补丁（可选两家，缺依赖自动跳过）'
& node (Join-Path $PSScriptRoot 'patch-providers.mjs') --root "$app"
if ($LASTEXITCODE -ne 0) { throw "补丁失败（exit $LASTEXITCODE）" }

Step '安装启动器'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'start-pet.ps1') -Destination (Join-Path $root 'start-pet.ps1') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'petctl.ps1') -Destination (Join-Path $root 'petctl.ps1') -Force
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'uninstall.ps1') -Destination (Join-Path $root 'uninstall.ps1') -Force

if (-not $NoAutoStart) {
    Step '注册开机自启（DoubaoDesktopPet）'
    $cmd = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + (Join-Path $root 'start-pet.ps1') + '"' + ''
    Set-ItemProperty -Path $runKey -Name 'DoubaoDesktopPet' -Value $cmd
    Write-Output '    已注册；不想要开机自启可运行 uninstall 或删掉该自启项'
}

if ($NoStart) {
    Write-Output 'installed (not started)'
    Write-Output ("安装目录: {0}" -f $root)
    exit 0
}

Step '启动并自检'
& (Join-Path $root 'start-pet.ps1') -Port $Port | Out-Null
$ok = $false
for ($i = 0; $i -lt 40; $i++) {
    Start-Sleep -Milliseconds 1000
    try {
        $health = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/health" -f $Port) -TimeoutSec 2
        if ($health.name -eq 'dsh-pet-standalone') { $ok = $true; break }
    } catch { }
}
if (-not $ok) {
    $errLog = Join-Path $dataDir 'launcher.err.log'
    $tail = ''
    if (Test-Path $errLog) { $tail = (Get-Content -LiteralPath $errLog -Tail 8) -join "`n" }
    throw ("桌宠启动后没响应 /health。日志尾部：`n" + $tail)
}

Write-Output 'installed'
Write-Output ("安装目录: {0}" -f $root)
Write-Output ("端口: {0}   余额来源: {1}" -f $Port, $(if ($provider) { $provider } else { '未设置' }))
Write-Output ("状态: {0}  uptime={1}s pid={2}" -f $health.name, $health.uptimeSec, $health.pid)
