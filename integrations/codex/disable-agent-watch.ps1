# 关闭“跟随 Codex 启停”：停掉守护进程并删除自启项 CodexPetWatch。
# 不会删除桌宠本体或数据；如果桌宠正在运行，它会保持到本次退出。
$ErrorActionPreference = 'Continue'

$petRoot = Join-Path $env:USERPROFILE '.codex\integrations\codex-pet'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue)) {
    if ($p.ProcessId -ne $PID -and $p.CommandLine -and $p.CommandLine -match 'agent-watch\.ps1' -and $p.CommandLine.IndexOf($petRoot, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
        Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
    }
}
Remove-ItemProperty -Path $runKey -Name 'CodexPetWatch' -ErrorAction SilentlyContinue
Write-Output '已关闭跟随并移除自启项 CodexPetWatch（桌宠程序与配置未改动）'
