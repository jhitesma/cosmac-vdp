<#
The bench agent: lets the dev container drive the card on its own. Start it
once on Windows and leave it running; it watches build\bench\ in the repo
(a folder both sides see) for job files, runs them against the card and
writes what the card said beside them. Leave the Elf with RUN down (the
card resets on /CLEAR's edge, not while it is held) unless a test says
otherwise. Ctrl+C stops it. Nothing else may hold the console port.

A job, build\bench\NAME.job, is lines (paths relative to the repo):
  flash build/fw/cosmac_vdp.uf2   the card into BOOTSEL (1200 baud), copy the
                                  file to the RP2350 drive, wait for it back
  scene build/scenes/X.scn        load a scene (key U) and wait for its report
  keys sc 2000                    type keys, then record for 2000 ms
  wait 1000                       pause
The record goes to NAME.out, then the job is renamed NAME.done.
build\bench\agent.alive holds the time of the agent's last look.

usage (from the repo folder):
  powershell -ExecutionPolicy Bypass -File tools\bench-agent.ps1 [-Port COM6]
#>
param([string]$Port = 'COM6')
$ErrorActionPreference = 'Stop'

$repo = Split-Path $PSScriptRoot -Parent
$dir = Join-Path $repo 'build\bench'
New-Item -ItemType Directory -Force -Path $dir | Out-Null

function Open-Console {
    $p = New-Object System.IO.Ports.SerialPort $Port, 115200
    $p.DtrEnable = $true
    $p.ReadTimeout = 200
    $p.Open()
    Start-Sleep -Milliseconds 300
    [void]$p.ReadExisting()
    return $p
}

function Wait-Text($p, $sb, $start, $pattern, $seconds) {
    $until = (Get-Date).AddSeconds($seconds)
    while ((Get-Date) -lt $until) {
        $t = $p.ReadExisting(); if ($t) { [void]$sb.Append($t) }
        if ($sb.ToString($start, $sb.Length - $start) -match $pattern) { return $true }
        Start-Sleep -Milliseconds 50
    }
    return $false
}

function Flash($file, $sb) {
    $p = New-Object System.IO.Ports.SerialPort $Port, 1200
    try { $p.Open(); Start-Sleep -Milliseconds 200; $p.Close() } catch { [void]$sb.Append("flash: $Port at 1200 baud: $_`r`n") }
    $drive = $null
    $until = (Get-Date).AddSeconds(20)
    while (-not $drive -and (Get-Date) -lt $until) {
        Start-Sleep -Milliseconds 500
        $drive = (Get-CimInstance Win32_LogicalDisk | Where-Object { $_.VolumeName -eq 'RP2350' } | Select-Object -First 1).DeviceID
    }
    if (-not $drive) { [void]$sb.Append("flash: no RP2350 drive after 20 s`r`n"); return }
    Copy-Item $file "$drive\"
    [void]$sb.Append("flash: copied $file to $drive`r`n")
    $until = (Get-Date).AddSeconds(20)
    while ((Get-Date) -lt $until) {
        Start-Sleep -Milliseconds 500
        if ([System.IO.Ports.SerialPort]::GetPortNames() -contains $Port) { Start-Sleep -Seconds 2; [void]$sb.Append("flash: $Port is back`r`n"); return }
    }
    [void]$sb.Append("flash: $Port not back after 20 s`r`n")
}

Write-Host "bench agent: watching $dir (Ctrl+C stops)"
while ($true) {
    Set-Content -Path (Join-Path $dir 'agent.alive') -Value (Get-Date -Format 'yyyy-MM-dd HH:mm:ss')
    foreach ($job in @(Get-ChildItem (Join-Path $dir '*.job') | Sort-Object Name)) {
        Write-Host "$(Get-Date -Format 'HH:mm:ss') $($job.Name)"
        $sb = New-Object System.Text.StringBuilder
        try {
            foreach ($line in (Get-Content $job.FullName)) {
                $w = $line.Trim() -split '\s+', 3
                if (-not $w[0] -or $w[0].StartsWith('#')) { continue }
                [void]$sb.Append("== $line`r`n")
                switch ($w[0]) {
                    'flash' { Flash (Join-Path $repo $w[1]) $sb }
                    'scene' {
                        $p = Open-Console
                        try {
                            $text = [IO.File]::ReadAllText((Join-Path $repo $w[1]))
                            $start = $sb.Length
                            $p.Write('U')
                            Start-Sleep -Milliseconds 50
                            for ($i = 0; $i -lt $text.Length; $i += 4096) {
                                $p.Write($text.Substring($i, [Math]::Min(4096, $text.Length - $i)))
                                $t = $p.ReadExisting(); if ($t) { [void]$sb.Append($t) }
                            }
                            if (-not (Wait-Text $p $sb $start 'scene done|scene: nothing' 30)) { [void]$sb.Append("(no report in 30 s)`r`n") }
                        } finally { $p.Close() }
                    }
                    'keys' {
                        $p = Open-Console
                        try {
                            foreach ($k in $w[1].ToCharArray()) { $p.Write([string]$k); Start-Sleep -Milliseconds 100 }
                            $ms = if ($w.Count -gt 2) { [int]$w[2] } else { 1000 }
                            $start = $sb.Length
                            [void](Wait-Text $p $sb $start '(?!)' ($ms / 1000))
                        } finally { $p.Close() }
                    }
                    'wait' { Start-Sleep -Milliseconds ([int]$w[1]) }
                    default { [void]$sb.Append("unknown command`r`n") }
                }
            }
        } catch {
            [void]$sb.Append("agent error: $_`r`n")
        }
        [IO.File]::WriteAllText([IO.Path]::ChangeExtension($job.FullName, '.out'), $sb.ToString())
        Move-Item -Force $job.FullName ([IO.Path]::ChangeExtension($job.FullName, '.done'))
    }
    Start-Sleep -Milliseconds 500
}
