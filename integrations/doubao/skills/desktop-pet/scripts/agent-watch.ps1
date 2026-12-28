param(
    [Parameter(Mandatory = $true)][string]$AppRoot,
    [Parameter(Mandatory = $true)][string]$StartScript,
    [string]$Targets = 'DoubaoWork.exe',
    [int]$IntervalSec = 2,
    [string]$PauseFile = '',
    [string]$LogFile = '',
    [string]$ExtraProcessPattern = '',
    [string]$ExtraStartScript = '',
    [int]$MaxSeconds = 0,
    [switch]$Once
)
# Watch the host agent process (DoubaoWork.exe / Codex.exe ...).
# Start the desktop pet when the agent is running, stop it when the agent exits.
# User-requested stop is respected through PauseFile (petctl stop writes it, start removes it).
$ErrorActionPreference = 'Continue'

$AppRoot = (Resolve-Path -LiteralPath $AppRoot).Path
$dataDir = Join-Path $AppRoot 'data'
$runtimeFile = Join-Path $dataDir 'standalone-runtime.json'
if (-not $LogFile) { $LogFile = Join-Path $dataDir 'agent-watch.log' }
$LogDir = Split-Path -Parent $LogFile
if ($LogDir -and -not (Test-Path -LiteralPath $LogDir)) { New-Item -ItemType Directory -Path $LogDir -Force | Out-Null }
$targetNames = @($Targets -split ',' | ForEach-Object { ($_.Trim() -replace '\.exe$', '') } | Where-Object { $_ })
$lastStartAttempt = [datetime]::MinValue
$lastExtraAttempt = [datetime]::MinValue
$lastPort = 0

function Write-Log([string]$msg) {
    $line = '[{0}] {1}' -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $msg
    try { Add-Content -LiteralPath $LogFile -Value $line -Encoding UTF8 } catch { }
}

function Get-HealthInfo {
    if (-not (Test-Path -LiteralPath $runtimeFile)) { return $null }
    try {
        $rt = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
        if (-not $rt.port) { return $null }
        $h = Invoke-RestMethod -Uri ("http://127.0.0.1:{0}/health" -f $rt.port) -TimeoutSec 2
        if ($h.name -eq 'dsh-pet-standalone') { return $h }
    } catch { }
    return $null
}

function Test-OwnHealth($h) {
    if (-not $h) { return $false }
    if (-not $h.pluginRoot) { return $true }
    return ([string]$h.pluginRoot).TrimEnd('\') -ieq $AppRoot.TrimEnd('\')
}

function Get-OwnProcs {
    $out = @()
    foreach ($p in @(Get-CimInstance Win32_Process -Filter "Name='node.exe' OR Name='electron.exe'" -ErrorAction SilentlyContinue)) {
        if ($p.CommandLine -and $p.CommandLine.IndexOf($AppRoot, [StringComparison]::OrdinalIgnoreCase) -ge 0) { $out += $p }
    }
    return $out
}

function Stop-OwnPet {
    try {
        if (Test-Path -LiteralPath $runtimeFile) {
            $rt = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
            if ($rt.port -and $rt.token) {
                $base = "http://127.0.0.1:$($rt.port)"
                Invoke-RestMethod -Method Post -Uri "$base/shutdown" -Headers @{ 'x-dsh-pet-token' = $rt.token } -TimeoutSec 5 | Out-Null
                Start-Sleep -Seconds 2
            }
        }
    } catch { }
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
    $killed = 0
    foreach ($p in $procs) {
        if ($skip.ContainsKey([int]$p.ProcessId)) { continue }
        if (-not $p.CommandLine) { continue }
        if ($p.Name -match '^(node|electron)\.exe$' -and $p.CommandLine.IndexOf($AppRoot, [StringComparison]::OrdinalIgnoreCase) -ge 0) {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
            $killed++
        } elseif ($ExtraProcessPattern -and $p.Name -eq 'node.exe' -and $p.CommandLine -match $ExtraProcessPattern) {
            Stop-Process -Id $p.ProcessId -Force -ErrorAction SilentlyContinue
        }
    }
    return $killed
}

if (-not $Once) {
    $dups = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue | Where-Object {
        $_.ProcessId -ne $PID -and $_.CommandLine -and
        $_.CommandLine -match 'agent-watch\.ps1' -and
        $_.CommandLine.IndexOf($AppRoot, [StringComparison]::OrdinalIgnoreCase) -ge 0
    })
    if ($dups.Count -gt 0) { Write-Log ("watcher already running (pid={0}), exit" -f $dups[0].ProcessId); exit 0 }
}
Write-Log ("watch start pid={0} targets={1} appRoot={2}" -f $PID, ($targetNames -join ','), $AppRoot)

$deadline = if ($MaxSeconds -gt 0) { (Get-Date).AddSeconds($MaxSeconds) } else { [datetime]::MaxValue }

while ($true) {
    if ((Get-Date) -gt $deadline) { Write-Log 'watch timeout, exit'; break }

    $agentAlive = $false
    foreach ($n in $targetNames) {
        if (@(Get-Process -Name $n -ErrorAction SilentlyContinue).Count -gt 0) { $agentAlive = $true; break }
    }
    $paused = [bool]($PauseFile -and (Test-Path -LiteralPath $PauseFile))
    # 桌宠优雅退出后会删掉 runtime 文件，这里记住最后一次已知端口，重新拉起时显式传 -Port
    if (Test-Path -LiteralPath $runtimeFile) {
        try {
            $rtNow = Get-Content -LiteralPath $runtimeFile -Raw | ConvertFrom-Json
            if ($rtNow.port) { $lastPort = [int]$rtNow.port }
        } catch { }
    }
    $health = Get-HealthInfo
    $ownHealth = Test-OwnHealth $health
    $foreignHealth = [bool]($health -and -not $ownHealth)
    $ownProcs = @(Get-OwnProcs)
    $wantRun = $agentAlive -and (-not $paused)

    if ($wantRun) {
        if (-not $ownHealth -and -not $foreignHealth -and $ownProcs.Count -eq 0) {
            if (((Get-Date) - $lastStartAttempt).TotalSeconds -ge 10) {
                $lastStartAttempt = Get-Date
                Write-Log ("agent up, starting pet (port={0})" -f $lastPort)
                try {
                    $startArgs = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $StartScript + '"'))
                    if ($lastPort -gt 0) { $startArgs += @('-Port', [string]$lastPort) }
                    # 用 Start-Process 异步拉起，不能用管道调用：子进程里的桌宠会继承管道句柄导致守护卡住
                    Start-Process -FilePath 'powershell.exe' -ArgumentList $startArgs -WindowStyle Hidden | Out-Null
                } catch { Write-Log ("start failed: " + $_.Exception.Message) }
            }
        } elseif ($ownHealth -or $ownProcs.Count -gt 0) {
            if ($ExtraProcessPattern -and $ExtraStartScript) {
                $extraAlive = @(Get-CimInstance Win32_Process -Filter "Name='node.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.CommandLine -and $_.CommandLine -match $ExtraProcessPattern }).Count -gt 0
                if (-not $extraAlive -and ((Get-Date) - $lastExtraAttempt).TotalSeconds -ge 10) {
                    $lastExtraAttempt = Get-Date
                    Write-Log 'starting extra process'
                    try {
                        Start-Process -FilePath 'powershell.exe' -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $ExtraStartScript + '"')) -WindowStyle Hidden | Out-Null
                    } catch { }
                }
            }
        }
    } else {
        if ($ownHealth -or $ownProcs.Count -gt 0) {
            Write-Log ("agent down or paused (alive={0} paused={1}), stopping pet" -f $agentAlive, $paused)
            $k = Stop-OwnPet
            Write-Log ("stop done, killed={0}" -f $k)
        }
    }

    if ($Once) { break }
    Start-Sleep -Seconds $IntervalSec
}
