param(
    [string]$Targets = 'Codex.exe,codex-plus-plus.exe',
    [switch]$NoStart
)
# 给 Codex 版桌宠启用“跟随 Codex 启停”：
#   登录后自动运行 agent-watch.ps1；检测到 Targets 中任一进程在跑才拉起桌宠，全部退出后自动停掉桌宠。
#   同时把签到守护（pet-checkin-daemon）归到桌宠生命周期里：桌宠在它才在，桌宠停它也停。
# 说明：本脚本会把 HKCU\...\Run 里的 CodexPet / CodexPetCheckin 替换成 CodexPetWatch。
$ErrorActionPreference = 'Stop'

$launcherDir = Split-Path -Parent $MyInvocation.MyCommand.Path
$petRoot = Join-Path $env:USERPROFILE '.codex\integrations\codex-pet'
$startScript = Join-Path $launcherDir 'start-pet.ps1'
$watchScript = Join-Path $launcherDir 'agent-watch.ps1'
$checkinScript = Join-Path $launcherDir 'start-checkin-daemon.ps1'
$dataDir = Join-Path $petRoot 'data'
$pauseFile = Join-Path $dataDir 'agent-paused'
$logFile = Join-Path $dataDir 'agent-watch.log'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

if (-not (Test-Path -LiteralPath (Join-Path $petRoot 'lib\standalone.js'))) { throw "找不到桌宠程序：$petRoot\lib\standalone.js" }
if (-not (Test-Path -LiteralPath $watchScript)) { throw "找不到守护脚本：$watchScript" }
if (-not (Test-Path -LiteralPath $startScript)) { throw "找不到启动脚本：$startScript" }
New-Item -ItemType Directory -Path $dataDir -Force | Out-Null

# 先停掉同一个桌宠目录下的旧守护进程，避免重复
foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue)) {
    if ($p.ProcessId -ne $PID -and $p.CommandLine -and $p.CommandLine -match 'agent-watch\.ps1' -and $p.CommandLine.IndexOf($petRoot, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
}
Remove-Item -LiteralPath $pauseFile -Force -ErrorAction SilentlyContinue

$extraPart = ''
if (Test-Path -LiteralPath $checkinScript) { $extraPart = ' -ExtraProcessPattern "pet-checkin-daemon" -ExtraStartScript "' + $checkinScript + '"' }
$watchCmd = 'powershell.exe -NoProfile -WindowStyle Hidden -ExecutionPolicy Bypass -File "' + $watchScript + '" -AppRoot "' + $petRoot + '" -StartScript "' + $startScript + '" -Targets "' + $Targets + '" -PauseFile "' + $pauseFile + '" -LogFile "' + $logFile + '"' + $extraPart
Set-ItemProperty -Path $runKey -Name 'CodexPetWatch' -Value $watchCmd
Remove-ItemProperty -Path $runKey -Name 'CodexPet' -ErrorAction SilentlyContinue
Remove-ItemProperty -Path $runKey -Name 'CodexPetCheckin' -ErrorAction SilentlyContinue

if (-not $NoStart) {
    $psExe = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    if (-not (Test-Path -LiteralPath $psExe)) { $psExe = 'powershell.exe' }
    $wArgs = @('-NoProfile', '-WindowStyle', 'Hidden', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $watchScript + '"'),
        '-AppRoot', ('"' + $petRoot + '"'), '-StartScript', ('"' + $startScript + '"'), '-Targets', ('"' + $Targets + '"'),
        '-PauseFile', ('"' + $pauseFile + '"'), '-LogFile', ('"' + $logFile + '"'))
    if ($extraPart) {
        $wArgs += @('-ExtraProcessPattern', '"pet-checkin-daemon"', '-ExtraStartScript', ('"' + $checkinScript + '"'))
    }
    Start-Process -FilePath $psExe -ArgumentList $wArgs -WindowStyle Hidden | Out-Null
}

Write-Output ("已启用跟随：{0}" -f $Targets)
Write-Output ("已写入自启项 CodexPetWatch（{0}），并移除旧自启项 CodexPet / CodexPetCheckin" -f $runKey)
