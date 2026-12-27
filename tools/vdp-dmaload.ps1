<#
Load a program into the host by DMA through the card (SPEC §3.4): the same
as tools/vdp-dmaload.py, for Windows, with nothing to install (Windows
PowerShell 5.1 or PowerShell 7). Talks to the card's second USB serial port.

usage (from the repo folder):
  powershell -ExecutionPolicy Bypass -File tools\vdp-dmaload.ps1 build\dmacheck.hex -Port COM7
options: -RamKB 32 (RAM size, repeating across 64 K), -Fill 0 (byte for RAM
outside the program), -ClockKhz 0 (the host's 1802 clock; 0 asks the card, which measures it;
firmware before SPEC v0.3 needs 1790 for the Elf II), -Timeout 60
(seconds to wait for RESET/RUN). Close the web loader first: one program
at a time can hold the port.
#>
param(
    [Parameter(Mandatory = $true, Position = 0)][string]$Hex,
    [string]$Port = 'COM7',
    [int]$RamKB = 32,
    [int]$Fill = 0,
    [int]$ClockKhz = 0,
    [int]$Timeout = 60
)
$ErrorActionPreference = 'Stop'

$size = $RamKB * 1024
if ($size -lt 1024 -or $size -gt 65536 -or ($size -band ($size - 1))) {
    throw '-RamKB must be a power of two from 1 to 64'
}

# the program: Intel HEX data records
$prog = New-Object 'byte[]' 65536
$used = New-Object 'bool[]' 65536
foreach ($raw in Get-Content -LiteralPath $Hex) {
    $line = $raw.Trim()
    if (-not $line.StartsWith(':')) { continue }
    $n = ($line.Length - 1) / 2
    $b = New-Object 'byte[]' $n
    $sum = 0
    for ($i = 0; $i -lt $n; $i++) {
        $b[$i] = [Convert]::ToByte($line.Substring(1 + 2 * $i, 2), 16)
        $sum += $b[$i]
    }
    if ($sum -band 0xFF) { throw "$Hex : bad checksum: $line" }
    if ($b[3] -eq 1) { break }
    if ($b[3] -ne 0) { continue }
    $addr = $b[1] * 256 + $b[2]
    for ($i = 0; $i -lt $b[0]; $i++) {
        $a = ($addr + $i) -band 0xFFFF
        if ($a -ge $size) { throw ('the program reaches {0:X4}, past {1} KB of RAM' -f $a, $RamKB) }
        $prog[$a] = $b[4 + $i]
        $used[$a] = $true
    }
}

# the 64 KB stream: each program byte at its address in every copy of the RAM
$stream = New-Object 'byte[]' 65536
for ($a = 0; $a -lt 65536; $a++) {
    $r = $a % $size
    $stream[$a] = if ($used[$r]) { $prog[$r] } else { [byte]$Fill }
}

$p = New-Object System.IO.Ports.SerialPort $Port, 115200
$p.ReadTimeout = 3000
$p.NewLine = "`n"
$p.DtrEnable = $true
$p.Open()
try {
    function Send([byte[]]$bytes) { $p.Write($bytes, 0, $bytes.Length) }
    function Line { $p.ReadLine().Trim() }
    function Cmd([byte[]]$bytes, [string]$what) {
        Send $bytes
        $r = $p.ReadByte()
        if ($r -ne 0x4B) { throw ("{0}: the card answered '{1}', not K" -f $what, [char]$r) }
    }
    $p.DiscardInBuffer()
    Send ([byte[]][char[]]'I')
    $ident = Line
    if (-not $ident.StartsWith('cosmac-loader')) { throw "$Port : no cosmac-loader there ($ident)" }
    Send ([byte[]][char[]]'S')
    if ((Line) -eq '') { throw "$Port : this loader has no DMA loading (firmware too old?)" }

    Cmd ([byte[]](0x46, $Fill)) 'fill'
    $sent = 0
    for ($at = 0; $at -lt 65536; $at += 64) {
        $same = $true
        for ($i = 0; $i -lt 64; $i++) { if ($stream[$at + $i] -ne $Fill) { $same = $false; break } }
        if ($same) { continue }
        $c = New-Object 'byte[]' 68
        $c[0] = 0x4D; $c[1] = $at -band 0xFF; $c[2] = $at -shr 8; $c[3] = 64
        [Array]::Copy($stream, $at, $c, 4, 64)
        Cmd $c ('write {0:X4}' -f $at)
        $sent += 64
    }
    Cmd ([byte[]](0x41, ($ClockKhz -band 0xFF), ($ClockKhz -shr 8), [Math]::Min($Timeout, 255))) 'arm'
    Write-Host "$sent bytes sent; armed. Now take the Elf through RESET to RUN"
    Write-Host '(RUN down, LOAD down, then RUN up).'
    $last = ''
    while ($true) {
        Start-Sleep -Milliseconds 200
        Send ([byte[]][char[]]'S')
        $s = Line
        if ($s -ne $last) { Write-Host "card: $s"; $last = $s }
        if ($s.StartsWith('done')) { exit 0 }
        if ($s.StartsWith('aborted') -or $s -eq 'idle') { exit 1 }
    }
} finally {
    $p.Close()
}
