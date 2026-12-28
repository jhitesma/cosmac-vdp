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
  snap NAME [DEVICE]              one frame from the HDMI capture device to
                                  build\bench\NAME.png (needs ffmpeg, e.g.
                                  winget install Gyan.FFmpeg; the device is
                                  DEVICE, -Capture, or the first video one;
                                  close any viewer first: a capture device
                                  opens in one program at a time)
  obs NAME [SOURCE]               a frame of an OBS source (default
                                  -ObsSource, 'HDMI->USB') to NAME.png, by
                                  OBS's WebSocket server (Tools > WebSocket
                                  Server Settings; -ObsPassword if it has one)
  devices                         list the capture devices ffmpeg sees
  formats [DEVICE]                the sizes and formats a device offers
  snap NAME DEVICE | OPTIONS      ffmpeg input options too, e.g.
                                  | -video_size 1920x1080 -vcodec mjpeg
The record goes to NAME.out, then the job is renamed NAME.done.
build\bench\agent.alive holds the time of the agent's last look.

usage (from the repo folder):
  powershell -ExecutionPolicy Bypass -File tools\bench-agent.ps1 [-Port COM6]
#>
param([string]$Port = 'COM6', [string]$Capture = '', [string]$ObsSource = 'HDMI->USB', [string]$ObsPassword = '', [int]$ObsPort = 4455)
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

function Find-Ffmpeg {
    $c = Get-Command ffmpeg -ErrorAction SilentlyContinue
    if ($c) { return $c.Source }
    $w = Get-ChildItem "$env:LOCALAPPDATA\Microsoft\WinGet\Packages" -Recurse -Filter ffmpeg.exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($w) { return $w.FullName }
    return $null
}

function Capture-Devices($ff) {
    $ErrorActionPreference = 'Continue'
    $t = & $ff -hide_banner -list_devices true -f dshow -i dummy 2>&1 | Out-String
    return $t
}

function Snap($name, $want, $sb, $opt = '') {
    $ff = Find-Ffmpeg
    if (-not $ff) { [void]$sb.Append("snap: no ffmpeg (winget install Gyan.FFmpeg)`r`n"); return }
    $want = if ($want) { $want } else { $Capture }
    # names in the video section of the list (newer ffmpeg tags them "(video)",
    # older ones list them under "DirectShow video devices")
    $list = Capture-Devices $ff
    $vid = $list
    $i = $list.IndexOf('DirectShow audio devices')
    if ($i -ge 0) { $vid = $list.Substring(0, $i) }
    $names = @([regex]::Matches($vid, '\]\s+"([^"@]+)"(\s*\(video\))?') | ForEach-Object { $_.Groups[1].Value })
    $names += @([regex]::Matches($list, '"([^"@]+)" \(video\)') | ForEach-Object { $_.Groups[1].Value })
    $names = @($names | Select-Object -Unique)
    $dev = if ($want) { $names | Where-Object { $_ -ieq $want } | Select-Object -First 1 } else { $names | Select-Object -First 1 }
    if (-not $dev -and $want) { $dev = $want }      # try the name as given
    if (-not $dev) { [void]$sb.Append("snap: no video device (have: $($names -join ', '))`r`n"); return }
    $out = Join-Path $dir "$name.png"
    if (Test-Path $out) { Remove-Item $out }
    # a capture device in use elsewhere can hang ffmpeg: 15 s at most
    $pr = Start-Process -FilePath $ff -NoNewWindow -PassThru -RedirectStandardError (Join-Path $dir "$name.ffmpeg.txt") `
        -ArgumentList (@('-hide_banner', '-nostdin', '-loglevel', 'verbose', '-y', '-f', 'dshow', '-rtbufsize', '64M') + @($opt -split '\s+' | Where-Object { $_ }) + @('-i', "video=`"$dev`"", '-frames:v', '1', '-update', '1', "`"$out`""))
    if (-not $pr.WaitForExit(15000)) {
        try { $pr.Kill() } catch {}
        [void]$sb.Append("snap: $dev timed out after 15 s (in use by another program?)`r`n"); return
    }
    if (Test-Path $out) { [void]$sb.Append("snap: $dev to $out`r`n") }
    else { [void]$sb.Append("snap: $dev failed: $(Get-Content -Raw (Join-Path $dir "$name.ffmpeg.txt"))`r`n") }
}

function Ws-Send($ws, $obj) {
    $b = [Text.Encoding]::UTF8.GetBytes(($obj | ConvertTo-Json -Depth 8 -Compress))
    $ws.SendAsync([ArraySegment[byte]]::new($b), [Net.WebSockets.WebSocketMessageType]::Text, $true, [Threading.CancellationToken]::None).Wait(5000) | Out-Null
}

function Ws-Recv($ws, $ms) {
    $buf = New-Object byte[] 65536
    $all = New-Object IO.MemoryStream
    do {
        $t = $ws.ReceiveAsync([ArraySegment[byte]]::new($buf), [Threading.CancellationToken]::None)
        if (-not $t.Wait($ms)) { throw "OBS: no answer in $ms ms" }
        $all.Write($buf, 0, $t.Result.Count)
    } while (-not $t.Result.EndOfMessage)
    return ([Text.Encoding]::UTF8.GetString($all.ToArray()) | ConvertFrom-Json)
}

function Sha64($text) {
    $h = [Security.Cryptography.SHA256]::Create().ComputeHash([Text.Encoding]::UTF8.GetBytes($text))
    return [Convert]::ToBase64String($h)
}

# A frame of OBS's source (obs-websocket 5, built into OBS 28 and later):
# OBS keeps the capture device, so it can stay open to watch
function Obs-Snap($name, $src, $sb) {
    if (-not $src) { $src = $ObsSource }
    $ws = New-Object Net.WebSockets.ClientWebSocket
    try {
        if (-not $ws.ConnectAsync([Uri]"ws://127.0.0.1:$ObsPort", [Threading.CancellationToken]::None).Wait(5000)) { throw "OBS: no WebSocket server on port $ObsPort" }
        $hello = Ws-Recv $ws 5000
        $id = @{ op = 1; d = @{ rpcVersion = 1 } }
        if ($hello.d.authentication) {
            if (-not $ObsPassword) { throw "OBS wants a password (-ObsPassword)" }
            $secret = Sha64 ($ObsPassword + $hello.d.authentication.salt)
            $id.d.authentication = Sha64 ($secret + $hello.d.authentication.challenge)
        }
        Ws-Send $ws $id
        $ok = Ws-Recv $ws 5000
        if ($ok.op -ne 2) { throw "OBS: not identified ($($ok | ConvertTo-Json -Compress))" }
        Ws-Send $ws @{ op = 6; d = @{ requestType = 'GetSourceScreenshot'; requestId = 'snap'; requestData = @{ sourceName = $src; imageFormat = 'png' } } }
        $r = Ws-Recv $ws 15000
        if (-not $r.d.requestStatus.result) { throw "OBS: $($r.d.requestStatus.code) $($r.d.requestStatus.comment)" }
        $data = $r.d.responseData.imageData
        $out = Join-Path $dir "$name.png"
        [IO.File]::WriteAllBytes($out, [Convert]::FromBase64String($data.Substring($data.IndexOf(',') + 1)))
        [void]$sb.Append("obs: $src to $out`r`n")
    } catch {
        [void]$sb.Append("obs: $_`r`n")
    } finally { $ws.Dispose() }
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
                    'snap' {
                        $rest = if ($w.Count -gt 2) { $w[2] } else { '' }
                        $opt = ''
                        if ($rest.Contains('|')) { $opt = $rest.Substring($rest.IndexOf('|') + 1).Trim(); $rest = $rest.Substring(0, $rest.IndexOf('|')).Trim() }
                        Snap $w[1] $rest $sb $opt
                    }
                    'obs' { Obs-Snap $w[1] $(if ($w.Count -gt 2) { $w[2] } else { '' }) $sb }
                    'formats' {
                        $ff = Find-Ffmpeg
                        $ErrorActionPreference = 'Continue'
                        $dev = if ($w.Count -gt 1) { ($w[1..($w.Count - 1)] -join ' ') } else { $Capture }
                        $pr = Start-Process -FilePath $ff -NoNewWindow -PassThru -RedirectStandardError (Join-Path $dir 'formats.txt') `
                            -ArgumentList @('-hide_banner', '-list_options', 'true', '-f', 'dshow', '-i', "video=`"$dev`"")
                        if (-not $pr.WaitForExit(15000)) { try { $pr.Kill() } catch {}; [void]$sb.Append("formats: timed out`r`n") }
                        [void]$sb.Append((Get-Content -Raw (Join-Path $dir 'formats.txt')))
                    }
                    'devices' {
                        $ff = Find-Ffmpeg
                        if ($ff) { [void]$sb.Append((Capture-Devices $ff)) } else { [void]$sb.Append("no ffmpeg`r`n") }
                    }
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
