<#
  Q6.Discord.ps1: Discord Rich Presence for Q6 (dot-sourced by Q6.ps1).
  Talks to the Discord app on this PC through its local pipe (discord-ipc-0 to 9). Each message is
  a frame: opcode (int32), length (int32), then UTF-8 JSON. Q6 says hello (opcode 0) with its
  Discord Application ID, then sets its activity (opcode 1, SET_ACTIVITY).
  What it shows names only Q6: "Playing Q6 Launcher" with a timer (game time while a build runs).
  Nothing here may hold up the server: every step has a short timeout and errors are swallowed.
  Discord removes the presence by itself when Q6 closes (the pipe closes with it).
#>

$script:Dc = @{ pipe = $null; read = $null; buf = (New-Object byte[] 8192); acc = (New-Object System.Collections.Generic.List[byte])
    lastTry = [DateTime]::MinValue; sent = ''; id = ''; ready = $false; launcherStart = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds(); warned = $false }

$DiscordAppIdDefault = '1583195797951094927'      # the Q6 Launcher application (public ID, not a secret)
function Get-DiscordAppId { $v = "$(Get-Opt $Cfg.app 'discordAppId' '')".Trim(); if ($v) { $v } else { $DiscordAppIdDefault } }
function Test-DiscordOn { [bool](Get-Opt $Cfg.app 'discord' $true) -and ((Get-DiscordAppId) -match '^\d{15,22}$') }

function Close-Discord {
    if ($Dc.pipe) { try { $Dc.pipe.Dispose() } catch {} }
    $Dc.pipe = $null; $Dc.read = $null; $Dc.acc.Clear(); $Dc.sent = ''; $Dc.ready = $false
}

function Send-DiscordFrame([int]$op, $obj) {
    $json = $obj | ConvertTo-Json -Compress -Depth 8
    $body = [Text.Encoding]::UTF8.GetBytes($json)
    $frame = New-Object byte[] (8 + $body.Length)
    [BitConverter]::GetBytes($op).CopyTo($frame, 0)
    [BitConverter]::GetBytes($body.Length).CopyTo($frame, 4)
    $body.CopyTo($frame, 8)
    $t = $Dc.pipe.WriteAsync($frame, 0, $frame.Length)
    if (-not $t.Wait(1000)) { throw 'Discord did not take the message in time' }
    $Dc.pipe.Flush()
}

function Receive-Discord {
    # reads what Discord sent back without waiting; a closed pipe or a CLOSE frame ends the link
    if (-not $Dc.pipe) { return }
    for ($n = 0; $n -lt 20; $n++) {
        if (-not $Dc.read) { $Dc.read = $Dc.pipe.ReadAsync($Dc.buf, 0, $Dc.buf.Length) }
        if (-not $Dc.read.IsCompleted) { break }
        $got = 0; try { $got = $Dc.read.Result } catch {}
        $Dc.read = $null
        if ($got -le 0) { Log '  discord: Discord closed the link'; Close-Discord; return }
        for ($i = 0; $i -lt $got; $i++) { $Dc.acc.Add($Dc.buf[$i]) }
    }
    while ($Dc.acc.Count -ge 8) {
        $a = $Dc.acc.ToArray()
        $op = [BitConverter]::ToInt32($a, 0); $len = [BitConverter]::ToInt32($a, 4)
        if ($len -lt 0 -or $len -gt 1MB) { Close-Discord; return }
        if ($a.Length -lt 8 + $len) { break }
        $txt = [Text.Encoding]::UTF8.GetString($a, 8, $len)
        $Dc.acc.RemoveRange(0, 8 + $len)
        $msg = $null; try { $msg = $txt | ConvertFrom-Json } catch {}
        if ($op -eq 2) {
            # CLOSE: most often a wrong Application ID
            $why = if ($msg -and $msg.message) { $msg.message } else { 'no reason given' }
            Log "  discord: Discord refused the link ($why)"; Close-Discord; $Dc.lastTry = Get-Date; return
        }
        if ($op -eq 3) { try { Send-DiscordFrame 4 $msg } catch {} ; continue }      # PING: answer PONG
        if ($msg -and $msg.evt -eq 'READY') { $Dc.ready = $true; Log '  discord: connected' }
        elseif ($msg -and $msg.evt -eq 'ERROR') { Log "  discord: $($msg.data.message)" }
    }
}

function Connect-Discord {
    $id = Get-DiscordAppId
    for ($i = 0; $i -le 9; $i++) {
        $name = "discord-ipc-$i"
        if ($IsWin -and -not (Test-Path -LiteralPath "\\.\pipe\$name")) { continue }
        $p = New-Object System.IO.Pipes.NamedPipeClientStream('.', $name, [System.IO.Pipes.PipeDirection]::InOut, [System.IO.Pipes.PipeOptions]::Asynchronous)
        try { $p.Connect(150) } catch { $p.Dispose(); continue }
        $Dc.pipe = $p; $Dc.acc.Clear(); $Dc.read = $null; $Dc.sent = ''; $Dc.ready = $false; $Dc.id = $id
        try { Send-DiscordFrame 0 ([ordered]@{ v = 1; client_id = $id }) } catch { Close-Discord; continue }
        return $true
    }
    $false
}

function Get-DiscordActivity {
    # the presence: "Playing Q6 Launcher" with a timer (from the game's start while a build runs); never the game or build name
    $repo = Get-Opt $Cfg.app 'updateRepo' 'JaredWogan/Q6'
    $act = [ordered]@{}
    $playing = $null
    foreach ($b in 'vodka', 'lmb') {
        $ps = @(); try { $ps = @(Get-GameProcess $b) } catch {}
        if ($ps.Count) { $playing = @{ b = $b; p = $ps[0] }; break }
    }
    if ($playing) {
        $start = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
        try { $start = ([DateTimeOffset]$playing.p.StartTime).ToUnixTimeSeconds() } catch {}
        $act.details = 'Playing Q6 Launcher'
        $act.timestamps = [ordered]@{ start = [int64]$start }
    } else {
        $act.details = 'Playing Q6 Launcher'
        $act.timestamps = [ordered]@{ start = [int64]$Dc.launcherStart }
    }
    $img = "$(Get-Opt $Cfg.app 'discordImage' 'q6')".Trim()
    if ($img) { $act.assets = [ordered]@{ large_image = $img; large_text = "Q6 $Q6Version" } }
    if ($repo -match '^[\w.-]+/[\w.-]+$') { $act.buttons = @(@{ label = 'Get Q6'; url = "https://github.com/$repo" }) }
    $act
}

function Update-Discord([switch]$Force) {
    try {
        if (-not (Test-DiscordOn)) { if ($Dc.pipe) { Close-Discord; Log '  discord: off' }; return }
        if ($Dc.pipe -and $Dc.id -ne (Get-DiscordAppId)) { Close-Discord }      # the Application ID changed
        if (-not $Dc.pipe) {
            # Discord may not be running: try again every 30 s
            if (-not $Force -and ((Get-Date) - $Dc.lastTry).TotalSeconds -lt 30) { return }
            $Dc.lastTry = Get-Date
            if (-not (Connect-Discord)) { return }
            # Discord answers the hello with READY; wait a moment for it
            for ($i = 0; $i -lt 10 -and $Dc.pipe -and -not $Dc.ready; $i++) { Start-Sleep -Milliseconds 50; Receive-Discord }
        }
        Receive-Discord
        if (-not $Dc.pipe -or -not $Dc.ready) { return }
        $act = Get-DiscordActivity
        $key = $act | ConvertTo-Json -Compress -Depth 8
        if ($key -eq $Dc.sent -and -not $Force) { return }
        Send-DiscordFrame 1 ([ordered]@{ cmd = 'SET_ACTIVITY'; args = [ordered]@{ pid = $PID; activity = $act }; nonce = [guid]::NewGuid().ToString() })
        $Dc.sent = $key
    } catch {
        if (-not $Dc.warned) { Log "  discord: $($_.Exception.Message)"; $Dc.warned = $true }
        Close-Discord
    }
}

function Get-DiscordState { [ordered]@{ on = [bool](Get-Opt $Cfg.app 'discord' $true); appId = "$(Get-Opt $Cfg.app 'discordAppId' '')".Trim(); defaultId = $DiscordAppIdDefault; connected = [bool]($Dc.pipe -and $Dc.ready) } }
