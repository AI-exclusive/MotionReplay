param(
    [Parameter(Position = 0)]
    [ValidateSet('devices', 'set', 'play', 'clear')]
    [string]$Command = 'devices',
    [double]$Lat,
    [double]$Lon,
    [string]$Gpx,
    [string]$Python = 'C:\\Users\\38127\\.dsh\\dsh-runtimes\\dsh-primary-runtime\\dependencies\\python\\python.exe',
    [string]$PyMobilePath = '',
    [string]$WorkHome = ''
)

# Windows 本机通过 pymobiledevice3 (DVT LocationSimulation) 模拟整机定位。
# 实测环境：Windows 11 + pymobiledevice3 11.77.0 + iPhone iOS 26.6.2（USB、已信任、开发者模式）。
# 用法：
#   .\tools\win_simulate_location.ps1 devices
#   .\tools\win_simulate_location.ps1 set -Lat 31.2304 -Lon 121.4737     # 保持窗口开启；回车退出
#   .\tools\win_simulate_location.ps1 play -Gpx ..\out\route.gpx         # 按 trkpt/time 回放；保持窗口开启
#   .\tools\win_simulate_location.ps1 clear                              # 清除并恢复真实定位

$ErrorActionPreference = 'Stop'
$repoRoot = Split-Path -Parent $PSScriptRoot
$workspaceRoot = Split-Path -Parent (Split-Path -Parent $repoRoot)

if ([string]::IsNullOrWhiteSpace($PyMobilePath)) {
    $candidates = @(
        (Join-Path $workspaceRoot '.tmp\pymobiledevice3'),
        (Join-Path $repoRoot '.tools\pymobiledevice3')
    )
    $PyMobilePath = $candidates | Where-Object { Test-Path $_ } | Select-Object -First 1
}
if ([string]::IsNullOrWhiteSpace($WorkHome)) {
    $WorkHome = Join-Path $workspaceRoot '.tmp\home'
    if (-not (Test-Path $WorkHome)) { New-Item -ItemType Directory -Force -Path $WorkHome | Out-Null }
}

if ([string]::IsNullOrWhiteSpace($PyMobilePath) -or -not (Test-Path (Join-Path $PyMobilePath 'pymobiledevice3'))) {
    Write-Error "找不到 pymobiledevice3。请先安装：`n  python -m pip install --target <路径> pymobiledevice3`n或设置 -PyMobilePath 指向已安装目录。"
}
if (-not (Test-Path $Python)) {
    Write-Error "找不到 Python：$Python （可用 -Python 指定）"
}

$env:USERPROFILE = $WorkHome
$env:PYTHONPATH = $PyMobilePath
$env:PYTHONIOENCODING = 'utf-8'

switch ($Command) {
    'devices' {
        & $Python -m pymobiledevice3 usbmux list
    }
    'set' {
        if (-not $PSBoundParameters.ContainsKey('Lat') -or -not $PSBoundParameters.ContainsKey('Lon')) {
            Write-Error "set 需要 -Lat 和 -Lon，例如：set -Lat 31.2304 -Lon 121.4737"
        }
        & $Python -m pymobiledevice3 developer dvt simulate-location set -- $Lat $Lon
    }
    'play' {
        if ([string]::IsNullOrWhiteSpace($Gpx)) {
            Write-Error "play 需要 -Gpx，例如：play -Gpx ..\out\route.gpx"
        }
        $gpxPath = (Resolve-Path -Path $Gpx).Path
        & $Python -m pymobiledevice3 developer dvt simulate-location play $gpxPath
    }
    'clear' {
        & $Python -m pymobiledevice3 developer dvt simulate-location clear
    }
}
