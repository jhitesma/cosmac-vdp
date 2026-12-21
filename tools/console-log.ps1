<#
Record the card's console (its first USB serial port) to a file for a while,
typing keys at the start and end: by default m (bus monitor on) at the
start, then m and s (monitor off, status) at the end. Saved in
build\console\NAME.txt in the repo. Close any other terminal on the port
first: one program at a time can hold it. -Every N -Key k also types k
every N seconds (each marked in the log with the time since the start),
e.g. the draw cost of each scene of a demo as it runs.

usage (from the repo folder):
  powershell -ExecutionPolicy Bypass -File tools\console-log.ps1 NAME [-Seconds 20] [-Port COM6]
  [-Start m] [-End ms] [-Every 0 -Key k]
#>
param(
    [Parameter(Position = 0)][string]$Name = ('log-' + (Get-Date -Format 'HHmmss')),
    [int]$Seconds = 20,
    [string]$Port = 'COM6',
    [string]$Start = 'm',
    [string]$End = 'ms',
    [int]$Every = 0,
    [string]$Key = 'k'
)
$ErrorActionPreference = 'Stop'

$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'build\console'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
$path = Join-Path $dir "$Name.txt"

$p = New-Object System.IO.Ports.SerialPort $Port, 115200
$p.DtrEnable = $true
$p.ReadTimeout = 200
$p.Open()
$out = New-Object System.Text.StringBuilder
function Drain { $t = $p.ReadExisting(); if ($t) { [void]$out.Append($t) } }
try {
    Start-Sleep -Milliseconds 300
    Drain
    foreach ($k in $Start.ToCharArray()) { $p.Write([string]$k); Start-Sleep -Milliseconds 100 }
    Write-Host "recording $Port for $Seconds s: do the test now"
    $t0 = Get-Date
    $until = $t0.AddSeconds($Seconds)
    $next = if ($Every -gt 0) { $t0.AddSeconds($Every) } else { $until.AddDays(1) }
    while ((Get-Date) -lt $until) {
        Drain
        if ((Get-Date) -ge $next) {
            [void]$out.Append("[at $([int]((Get-Date) - $t0).TotalSeconds) s]`r`n")
            $p.Write($Key)
            $next = $next.AddSeconds($Every)
        }
        Start-Sleep -Milliseconds 20
    }
    foreach ($k in $End.ToCharArray()) { $p.Write([string]$k); Start-Sleep -Milliseconds 300; Drain }
    Start-Sleep -Milliseconds 500
    Drain
} finally {
    $p.Close()
    [IO.File]::WriteAllText($path, $out.ToString())
    Write-Host "saved $path ($($out.Length) characters)"
}
