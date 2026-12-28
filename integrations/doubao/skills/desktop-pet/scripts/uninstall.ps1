param([switch]$Yes)
# 卸载桌宠：停进程、删开机自启、删安装目录。
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $MyInvocation.MyCommand.Path
& (Join-Path $root 'petctl.ps1') uninstall -Yes:$Yes
