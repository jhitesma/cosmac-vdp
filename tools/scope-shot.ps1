<#
Save a screenshot of a Rigol DS1000Z scope over the LAN (SCPI on port 5555,
nothing to install), into build\scope\NAME.png in the repo.

usage (from the repo folder):
  powershell -ExecutionPolicy Bypass -File tools\scope-shot.ps1 NAME [-Ip 192.168.1.182]
#>
param(
    [Parameter(Position = 0)][string]$Name = ('shot-' + (Get-Date -Format 'HHmmss')),
    [string]$Ip = '192.168.1.182',
    [int]$Port = 5555
)
$ErrorActionPreference = 'Stop'

$dir = Join-Path (Split-Path $PSScriptRoot -Parent) 'build\scope'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

$c = New-Object System.Net.Sockets.TcpClient
$c.ReceiveTimeout = 10000
$c.Connect($Ip, $Port)
$s = $c.GetStream()
function Send([string]$t) { $b = [Text.Encoding]::ASCII.GetBytes($t + "`n"); $s.Write($b, 0, $b.Length) }
function ReadN([int]$n) {
    $buf = New-Object 'byte[]' $n
    $got = 0
    while ($got -lt $n) {
        $r = $s.Read($buf, $got, $n - $got)
        if ($r -le 0) { throw 'the scope closed the connection' }
        $got += $r
    }
    return ,$buf
}
try {
    Send '*IDN?'
    $idn = ''
    while ($true) { $ch = $s.ReadByte(); if ($ch -eq 10) { break }; $idn += [char]$ch }
    Write-Host "scope: $idn"
    Send ':DISPlay:DATA? ON,OFF,PNG'
    $hdr = ReadN 2                                  # "#9"
    if ($hdr[0] -ne 0x23) { throw 'no data block from the scope' }
    $digits = [int][string][char]$hdr[1]
    $len = [int][Text.Encoding]::ASCII.GetString((ReadN $digits))
    $img = ReadN $len
    $ext = if ($img[0] -eq 0x89) { 'png' } else { 'bmp' }  # older firmware sends BMP
    $path = Join-Path $dir "$Name.$ext"
    [IO.File]::WriteAllBytes($path, $img)
    Write-Host "saved $path ($len bytes)"
} finally {
    $c.Close()
}
