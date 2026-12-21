<#
The scene bench (Q-27, Q-28): send scenes made by tools/scene-snap.mjs
(build\scenes\*.scn) to the card's console one at a time (key U) and
record what each line of each costs to draw on the card (the k report),
in build\scenes\NAME.txt. The Elf can stay connected with RUN down (the
card resets on /CLEAR's edge, not while it is held); it must not be
running a program, which would change the card under the measurement.
Close any other terminal on the port first.

usage (from the repo folder):
  powershell -ExecutionPolicy Bypass -File tools\scene-bench.ps1 [NAME] [-Scenes build\scenes\*.scn] [-Port COM6]
#>
param(
    [Parameter(Position = 0)][string]$Name = ('bench-' + (Get-Date -Format 'HHmmss')),
    [string]$Scenes = '',
    [string]$Port = 'COM6'
)
$ErrorActionPreference = 'Stop'

$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'build\scenes'
if (-not $Scenes) { $Scenes = Join-Path $dir '*.scn' }
$files = @(Get-ChildItem $Scenes | Sort-Object Name)
if (-not $files) { throw "no scenes at $Scenes (make them with tools/scene-snap.mjs)" }
$path = Join-Path $dir "$Name.txt"

$p = New-Object System.IO.Ports.SerialPort $Port, 115200
$p.DtrEnable = $true
$p.ReadTimeout = 200
$p.Open()
$out = New-Object System.Text.StringBuilder
function Drain { $t = $p.ReadExisting(); if ($t) { [void]$out.Append($t) }; return $t }
try {
    Start-Sleep -Milliseconds 300
    [void](Drain)
    $out.Clear() | Out-Null
    foreach ($f in $files) {
        Write-Host "$($f.Name) ..." -NoNewline
        [void]$out.Append("== $($f.Name)`r`n")
        $start = $out.Length
        $text = [IO.File]::ReadAllText($f.FullName)
        $p.Write('U')
        Start-Sleep -Milliseconds 50
        for ($i = 0; $i -lt $text.Length; $i += 4096) {
            $p.Write($text.Substring($i, [Math]::Min(4096, $text.Length - $i)))
            [void](Drain)
        }
        $until = (Get-Date).AddSeconds(30)
        while ((Get-Date) -lt $until -and $out.ToString($start, $out.Length - $start) -notmatch 'scene done|scene: nothing') {
            Start-Sleep -Milliseconds 50
            [void](Drain)
        }
        Write-Host ' done'
    }
} finally {
    $p.Close()
    [IO.File]::WriteAllText($path, $out.ToString())
    Write-Host "saved $path"
}
