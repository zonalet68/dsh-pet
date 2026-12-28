param(
    [Parameter(Position = 0)][string]$Verb = 'status',
    [Parameter(Position = 1)][string]$Value = '',
    [int]$Port = 3080,
    [switch]$Yes
)
# 桌宠控制台：status | start | stop | restart | providers | balance | provider <id> | config | uninstall
$ErrorActionPreference = 'Stop'

$root = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not (Test-Path (Join-Path $root 'node_modules\dsh-pet'))) { $root = Join-Path $env:LOCALAPPDATA 'DoubaoDesktopPet' }
$app = Join-Path $root 'node_modules\dsh-pet'
$dataDir = Join-Path $app 'data'
$runtimeFile = Join-Path $dataDir 'standalone-runtime.json'
$cfgFile = Join-Path $dataDir 'main-config.jsonc'
$pauseFile = Join-Path $dataDir 'agent-paused'
$runKey = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'

function Get-Runtime() {
    if (-not (Test-Path -LiteralPath $runtimeFile)) { return $null }
    try { return (Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json) } catch { return $null }
}

function Get-Health([int]$p) {
    try {
        $h = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/health" -f $p) -TimeoutSec 2
        if ($h.name -eq 'dsh-pet-standalone') { return $h }
    } catch { }
    return $null
}

function Invoke-Pet([string]$method, [string]$path, [int]$p) {
    $rt = Get-Runtime
    if (-not $rt) { throw '桌宠还没跑起来（没有 runtime 文件）。先运行 start。' }
    $base = "http://127.0.0.1:$($rt.port)/dsh-pet-7340"
    $headers = @{ 'x-dsh-pet-token' = $rt.token }
    if ($method -eq 'POST') {
        return Invoke-RestMethod -Method Post -Uri ($base + $path) -Headers $headers -TimeoutSec 60
    }
    return Invoke-RestMethod -Method Get -Uri ($base + $path) -Headers $headers -TimeoutSec 60
}

function Get-BalanceProviderFromConfig() {
    if (-not (Test-Path -LiteralPath $cfgFile)) { return '' }
    $text = Get-Content -LiteralPath $cfgFile -Raw
    $m = [regex]::Match($text, '"balanceProvider"\s*:\s*"([^"]*)"')
    if ($m.Success) { return $m.Groups[1].Value }
    return ''
}

switch ($Verb) {
    'status' {
        $rt = Get-Runtime
        $health = if ($rt) { Get-Health $rt.port } else { Get-Health $Port }
        if (-not $health) { Write-Output '桌宠：未运行'; exit 0 }
        Write-Output ("桌宠：运行中  pid={0}  port={1}  uptime={2}s" -f $health.pid, $health.port, $health.uptimeSec)
        Write-Output ("程序目录：{0}" -f $health.pluginRoot)
        $bp = Get-BalanceProviderFromConfig
        Write-Output ("配置的余额来源：{0}" -f $(if ($bp) { $bp } else { '跟随/未设置' }))
        $watchCount = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue | Where-Object {
            $_.CommandLine -and $_.CommandLine -match 'agent-watch\.ps1' -and $_.CommandLine.IndexOf($app, [StringComparison]::OrdinalIgnoreCase) -ge 0
        }).Count
        $pausedMark = Test-Path -LiteralPath $pauseFile
        if ($watchCount -gt 0) {
            Write-Output ("跟随 Agent 启停：已启用{0}" -f $(if ($pausedMark) { '（已手动暂停，start 可恢复）' } else { '' }))
        } else {
            Write-Output '跟随 Agent 启停：未启用'
        }
        break
    }
    'start' {
        Remove-Item -LiteralPath $pauseFile -Force -ErrorAction SilentlyContinue
        & (Join-Path $root 'start-pet.ps1') -Port $Port | Out-Null
        $health = $null
        for ($i = 0; $i -lt 40; $i++) {
            Start-Sleep -Milliseconds 1000
            $health = Get-Health $Port
            if ($health) { break }
        }
        if ($health) {
            Write-Output ("桌宠：已启动  pid={0}  port={1}" -f $health.pid, $health.port)
        } else {
            Write-Output '桌宠：启动没成功，看 launcher.err.log'
            $errLog = Join-Path $dataDir 'launcher.err.log'
            if (Test-Path $errLog) { Get-Content -LiteralPath $errLog -Tail 8 }
        }
        break
    }
    'stop' {
        # 写暂停标记：跟随 Agent 的守护进程看到它就不会再把桌宠拉起来；start 会清掉
        New-Item -ItemType Directory -Path $dataDir -Force | Out-Null
        Set-Content -LiteralPath $pauseFile -Value '' -Encoding ASCII
        $rt = Get-Runtime
        if ($rt) {
            $base = "http://127.0.0.1:$($rt.port)"
            try { Invoke-RestMethod -Method Post -Uri "$base/shutdown" -Headers @{ 'x-dsh-pet-token' = $rt.token } -TimeoutSec 5 | Out-Null } catch { }
        }
        Start-Sleep -Seconds 2
        # 只清理桌宠自己的 node/electron 进程；跳过本进程及其祖先进程，避免把正在执行本脚本的终端一起杀掉
        $procs = @(Get-CimInstance Win32_Process)
        $parentOf = @{}
        foreach ($p in $procs) { $parentOf[[int]$p.ProcessId] = [int]$p.ParentProcessId }
        $skip = @{}
        $cur = [int]$PID
        while ($cur -and -not $skip.ContainsKey($cur)) {
            $skip[$cur] = $true
            if (-not $parentOf.ContainsKey($cur)) { break }
            $cur = $parentOf[$cur]
        }
        foreach ($p in $procs) {
            if ($skip.ContainsKey([int]$p.ProcessId)) { continue }
            if (-not $p.CommandLine) { continue }
            if ($p.CommandLine.IndexOf($root, [StringComparison]::OrdinalIgnoreCase) -lt 0) { continue }
            if ($p.Name -match '^(node|electron)\.exe$') {
                Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
            }
        }
        Write-Output '桌宠：已停止'
        break
    }
    'restart' {
        & (Join-Path $root 'petctl.ps1') stop | Out-Null
        Start-Sleep -Seconds 1
        & (Join-Path $root 'petctl.ps1') start -Port $Port
        break
    }
    'providers' {
        $r = Invoke-Pet 'GET' '/balance/providers' 0
        $r | ConvertTo-Json -Depth 6
        break
    }
    'balance' {
        $q = ''
        if ($Value) { $q = '?provider=' + [uri]::EscapeDataString($Value) }
        Invoke-Pet 'POST' ('/balance' + $q) 0 | Out-Null
        Start-Sleep -Milliseconds 800
        $state = Invoke-Pet 'GET' '/state' 0
        $b = $null
        try { $b = $state.sections.balance.data } catch { }
        if ($b) {
            Write-Output ("provider: {0}   ok: {1}   shape: {2}" -f $b.provider, $b.ok, $b.shape)
            if ($b.error) { Write-Output ("error: {0}" -f $b.error) }
            if ($b.shape -eq 'custom' -and $b.data.views) {
                $page = 0
                foreach ($view in $b.data.views) {
                    $page++
                    Write-Output ("-- 第 {0} 页 --" -f $page)
                    foreach ($row in $view.children) {
                        $label = ''
                        $value = ''
                        if ($row.children -and $row.children.Count -ge 2) {
                            $label = $row.children[0].text
                            $value = $row.children[1].text
                        } elseif ($row.text) { $label = $row.text }
                        if ($label) { Write-Output ("{0}: {1}" -f $label, $value) }
                    }
                }
            } elseif ($b.data) {
                $b.data | ConvertTo-Json -Depth 6
            }
        } else {
            $state | ConvertTo-Json -Depth 4
        }
        break
    }
    'provider' {
        if (-not $Value) { throw '用法：petctl.ps1 provider <trae-cn|qianwen-cloud|deepseek-official|...>（留空字符串表示跟随）' }
        if (-not (Test-Path -LiteralPath $cfgFile)) { throw "配置文件不存在：$cfgFile" }
        $text = Get-Content -LiteralPath $cfgFile -Raw
        if ($text -match '"balanceProvider"\s*:\s*"[^"]*"') {
            $text = [regex]::Replace($text, '"balanceProvider"\s*:\s*"[^"]*"', ('"balanceProvider": "' + $Value + '"'))
        } else {
            throw '配置里没有 balanceProvider 字段，请用桌宠右键菜单切换'
        }
        Set-Content -LiteralPath $cfgFile -Value $text -Encoding UTF8 -NoNewline
        Write-Output ("余额来源已设为：{0}" -f $Value)
        break
    }
    'config' {
        Get-Content -LiteralPath $cfgFile -Raw
        break
    }
    'uninstall' {
        if (-not $Yes) { throw '卸载会删除桌宠程序与配置。确认后加 -Yes 再运行：petctl.ps1 uninstall -Yes' }
        # 先停掉跟随 Agent 的守护进程，再停桌宠、删自启项、删目录
        foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue)) {
            if ($p.ProcessId -ne $PID -and $p.CommandLine -and $p.CommandLine -match 'agent-watch\.ps1' -and $p.CommandLine.IndexOf($app, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
                Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
            }
        }
        & (Join-Path $root 'petctl.ps1') stop | Out-Null
        Remove-ItemProperty -Path $runKey -Name 'DoubaoDesktopPet' -ErrorAction SilentlyContinue
        Remove-ItemProperty -Path $runKey -Name 'DoubaoDesktopPetWatch' -ErrorAction SilentlyContinue
        for ($i = 0; $i -lt 5; $i++) {
            Start-Sleep -Milliseconds 1500
            try { Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction Stop; break } catch { }
        }
        if (Test-Path -LiteralPath $root) {
            Write-Output ("桌面进程和自启已清理，但目录还被占用，重启后手动删除：{0}" -f $root)
        } else {
            Write-Output '已卸载（程序目录与开机自启均已清理）'
        }
        break
    }
    default {
        Write-Output '用法：petctl.ps1 status|start|stop|restart|providers|balance [provider]|provider <id>|config|uninstall -Yes'
    }
}
