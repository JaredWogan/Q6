<#
  Q6.ps1: the Q6 launcher. A small web server on 127.0.0.1 (only this PC, with a secret token per
  start) serves the window in ui\ and answers it; the window is Microsoft Edge in app mode (its own
  window, no tabs or address bar). Long tasks run in Q6.Job.ps1. Q6 ends when its window has been
  closed for a few seconds.
    Q6.vbs  -> powershell -File app\Q6.ps1          (what the shortcut runs)
    -NoWindow   only the server (prints its address)   -Port   a fixed port
#>
param([string]$Root, [int]$Port = 0, [switch]$NoWindow)
$here = $PSScriptRoot
if (-not $Root) { $Root = Split-Path -Parent $here }
. (Join-Path $here 'Q6.Engine.ps1')
Initialize-Q6 $Root
. (Join-Path $here 'Q6.Settings.ps1')
. (Join-Path $here 'Q6.Launch.ps1')
. (Join-Path $here 'Q6.Discord.ps1')
$ErrorActionPreference = 'Stop'

$serverFile = Join-Path $P.Run 'server.json'
function Open-Window([string]$url) {
    if ($NoWindow) { Write-Host "Q6: $url"; return }
    $edge = @("${env:ProgramFiles(x86)}\Microsoft\Edge\Application\msedge.exe", "$env:ProgramFiles\Microsoft\Edge\Application\msedge.exe", "$env:LOCALAPPDATA\Microsoft\Edge\Application\msedge.exe") | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | Select-Object -First 1
    if ($edge) {
        $prof = Join-Path $P.Run 'window'
        $w = [int](Get-Opt $Cfg.app 'winW' 1280); $h = [int](Get-Opt $Cfg.app 'winH' 820)
        Start-Process -FilePath $edge -ArgumentList @("--app=$url", "--user-data-dir=`"$prof`"", "--window-size=$w,$h", '--no-first-run', '--no-default-browser-check', '--disable-features=Translate,msEdgeSidebarV2', '--disable-sync') | Out-Null
    } else { Start-Process $url | Out-Null }
}

# one Q6 at a time: a second start opens another window on the first
$mutex = New-Object System.Threading.Mutex($false, 'Local\Q6-Launcher')
$owned = $false
try { $owned = $mutex.WaitOne(0) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
if (-not $owned) {
    # the other Q6 gets the window, if it answers; one that doesn't (stuck, or from an older install
    # that kept its files elsewhere) is ended and this one takes over
    $s = Read-Json $serverFile $null
    $alive = $false
    if ($s) {
        try { $rq = [Net.WebRequest]::Create("http://127.0.0.1:$($s.port)/favicon.png"); $rq.Timeout = 4000; $rs = $rq.GetResponse(); $rs.Close(); $alive = $true } catch {}
    }
    if ($alive) { Open-Window "http://127.0.0.1:$($s.port)/?t=$($s.token)"; exit 0 }
    Log 'Another Q6 holds the lock but does not answer: ending it'
    if ($IsWin) {
        try {
            Get-CimInstance Win32_Process -Filter "Name='powershell.exe' or Name='pwsh.exe'" -ErrorAction Stop |
                Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine -match '[\\/]Q6\.ps1\b' } |
                ForEach-Object { Log "  ended PowerShell $($_.ProcessId): $($_.CommandLine)"; Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
        } catch { Log "  could not list processes: $($_.Exception.Message)" }
    }
    try { $owned = $mutex.WaitOne(8000) } catch [System.Threading.AbandonedMutexException] { $owned = $true }
    if (-not $owned) {
        Log 'Q6 could not start: another Q6 is still running'
        try { Add-Type -AssemblyName System.Windows.Forms; [void][System.Windows.Forms.MessageBox]::Show("Another copy of Q6 is still running and isn't answering.`r`n`r`nRestart Windows, or end 'Windows PowerShell' in Task Manager, then open Q6 again.", 'Q6') } catch {}
        exit 1
    }
}

$listener = New-Object System.Net.Sockets.TcpListener([System.Net.IPAddress]::Loopback, $Port)
$listener.Start()
$Port = ([System.Net.IPEndPoint]$listener.LocalEndpoint).Port
$token = -join ((1..32) | ForEach-Object { '{0:x}' -f (Get-Random -Maximum 16) })
Write-Json $serverFile ([ordered]@{ port = $Port; token = $token; pid = $PID })
Log "Q6 $Q6Version started on 127.0.0.1:$Port"

$mime = @{ '.html' = 'text/html; charset=utf-8'; '.css' = 'text/css; charset=utf-8'; '.js' = 'text/javascript; charset=utf-8'; '.svg' = 'image/svg+xml'; '.png' = 'image/png'; '.ico' = 'image/x-icon'; '.woff2' = 'font/woff2'; '.otf' = 'font/otf'; '.json' = 'application/json' }

function Send($stream, [int]$code, [string]$type, [byte[]]$body, [hashtable]$extra) {
    $reason = @{ 200 = 'OK'; 204 = 'No Content'; 400 = 'Bad Request'; 403 = 'Forbidden'; 404 = 'Not Found'; 409 = 'Conflict'; 500 = 'Internal Server Error' }[$code]
    $h = "HTTP/1.1 $code $reason`r`nContent-Type: $type`r`nContent-Length: $($body.Length)`r`nCache-Control: no-store`r`nX-Content-Type-Options: nosniff`r`nConnection: close`r`n"
    if ($extra) { foreach ($k in $extra.Keys) { $h += "${k}: $($extra[$k])`r`n" } }
    $hb = [Text.Encoding]::ASCII.GetBytes($h + "`r`n")
    $stream.Write($hb, 0, $hb.Length); if ($body.Length) { $stream.Write($body, 0, $body.Length) }
}
function SendJson($stream, $obj, [int]$code = 200) { Send $stream $code 'application/json; charset=utf-8' ($utf8.GetBytes(($obj | ConvertTo-Json -Depth 12 -Compress))) $null }

# --- jobs ----------------------------------------------------------------------------------------
function Get-Job {
    $j = Read-Json (Join-Path $P.Run 'job.json') $null
    if ($j -and $j.state -eq 'running' -and -not (Test-Path -LiteralPath (Join-Path $P.Run 'job.lock'))) { $j.state = 'failed'; $j.error = 'The task stopped unexpectedly (see LOGS\q6.log).' }
    $j
}
function Start-Q6Job([string]$type, [string]$title, $data) {
    $lock = Join-Path $P.Run 'job.lock'
    if (Test-Path -LiteralPath $lock) {
        $pidL = (Get-Content -LiteralPath $lock -TotalCount 1)
        if ($pidL -and (Get-Process -Id $pidL -ErrorAction SilentlyContinue)) { throw 'Another task is still running.' }
    }
    $id = [guid]::NewGuid().ToString('N').Substring(0, 8)
    $spec = Join-Path $P.Run "job-$id.json"
    $o = [ordered]@{ id = $id; type = $type; title = $title }; if ($data) { foreach ($k in $data.Keys) { $o[$k] = $data[$k] } }
    Write-Json $spec $o
    Write-Json (Join-Path $P.Run 'job.json') ([ordered]@{ id = $id; type = $type; title = $title; state = 'running'; step = 'Starting ...'; pct = 0; log = @() })
    $ps = if ($IsWin) { Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe' } else { (Get-Process -Id $PID).Path }
    $a = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$(Join-Path $here 'Q6.Job.ps1')`"", '-Root', "`"$Root`"", '-Spec', "`"$spec`"")
    $pt = if ($IsWin) { Start-Process -FilePath $ps -ArgumentList $a -WindowStyle Hidden -PassThru } else { Start-Process -FilePath $ps -ArgumentList $a -PassThru }
    [IO.File]::WriteAllText($lock, "$($pt.Id)")
    [ordered]@{ id = $id }
}

# --- the API -------------------------------------------------------------------------------------
function Get-State {
    $b = Get-ActiveBuild
    $inst = [ordered]@{}
    foreach ($k in $Builds.Keys) { $st = Get-BuildState $k; $inst[$k] = [ordered]@{ installed = (Test-BuildInstalled $k); version = (Get-Opt $st.parts $k $null); name = $Builds[$k].Name; long = $Builds[$k].Long; blurb = $Builds[$k].Blurb; mark = $Builds[$k].Mark; nvidiaOnly = ($k -eq 'bogdy') } }
    $running = $(if (Test-GameRunning) { 1 } else { 0 })
    $cache = Get-ReleaseCache
    $upd = 0
    if ($inst[$b].installed) { try { $rows = Get-PartRows $b; $upd = @($rows | Where-Object { $_.update -and $_.enabled }).Count } catch {} }
    $ign = Find-Ignition
    [ordered]@{
        version = $Q6Version; root = $Root; build = $b; builds = $inst; gameDir = (Get-GameDir); suggestedGameDir = $(if (-not (Get-GameDir)) { Get-SuggestedGameDir })
        setupDone = [bool](Get-Opt $Cfg.app 'setupDone' $false); ignition = $ign
        running = ($running -gt 0); progress = (Read-Progress); job = (Get-Job); updates = $upd; checked = $cache['_checked']
        autoUpdate = [bool](Get-Opt $Cfg.app 'autoUpdate' $true); saveProfile = (Get-Opt $Cfg.app 'saveProfile' 'Main')
        paths = $P; pathOverrides = $Cfg.paths; shortcut = [ordered]@{ desktop = (Test-Q6Shortcut 'desktop'); start = (Test-Q6Shortcut 'start') }; shortcutAsked = [bool](Get-Opt $Cfg.app 'shortcutAsked' $false)
        lastPlay = (Get-Opt $Cfg.app 'lastPlay' $null); discord = (Get-DiscordState); playtime = (Get-Playtime); updateRepo = (Get-Opt $Cfg.app 'updateRepo' 'JaredWogan/Q6')
    }
}
function Get-SettingsPayload([string]$b) {
    try { Use-ShippedDefaults $b } catch { Log "  shipped defaults: $($_.Exception.Message)" }
    try { Sync-NativeSettings } catch { Log "  native launcher sync: $($_.Exception.Message)" }
    if ($b -eq 'vodka') {
        $st = Get-BuildState 'vodka'
        Use-Build 'vodka'
        $weather = (Get-WeatherModOn) -and -not (Test-PartOff 'weather')
        $vals = [ordered]@{}; foreach ($g in Get-VodkaSchema) { foreach ($i in $g.items) { $vals[$i.key] = Get-Opt $st.settings $i.key $i.default } }
        $locks = [ordered]@{}; if ($weather) { $locks.weatherFix = 'Off while VarIable Weather is on' }
        return [ordered]@{ build = 'vodka'; groups = @(Get-VodkaSchema); values = $vals; locks = $locks; shared = @(Get-SharedKeys 'vodka'); source = 'Q6 (passed to vodka at Play)' }
    }
    if ($b -eq 'bogdy') { return Get-BogdySettingsPayload }
    if (-not (Test-BuildInstalled 'lmb')) { return [ordered]@{ build = 'lmb'; groups = @(); values = @{}; locks = @{}; missing = $true } }
    Use-Build 'lmb'
    $weather = (Get-WeatherModOn) -and -not (Test-PartOff 'weather')
    # the first time LMB's settings are shown, the settings both builds share are matched to vodka's
    $stL = Get-BuildState 'lmb'
    if (-not (Get-Opt $stL.settings '_matched' $null) -and (Test-BuildInstalled 'vodka')) {
        try { [void](Sync-AllShared 'vodka' @('lmb')) } catch { Log "  settings match: $($_.Exception.Message)" }
        $stL = Get-BuildState 'lmb'; $stL.settings['_matched'] = '1'; Save-BuildState 'lmb' $stL
    }
    $raw = Get-LmbSchemaCached
    $gameRows = @(); try { $gameRows = Get-GameTabRows 'lmb' } catch { Log "  game settings rows: $($_.Exception.Message)" }
    $groups = Convert-LmbGroups $raw $gameRows
    $extra = Get-LmbExtraGroup $raw; if ($extra) { $groups = @($groups) + @($extra) }
    $notice = $null; $source = 'LMB''s options.ini (read from its own launcher)'
    if (Test-LmbV7) {
        # LMB 0.7: only what its lmb.toml has (the game's rows, add-ons and console always), plus its new keys
        $tf = Read-TomlFlat (Get-LmbTomlFile)
        $source = 'LMB 0.7''s lmb.toml'
        if (-not $tf.Count) { $groups = @(); $notice = 'LMB 0.7 moves its settings into one file (lmb.toml) the first time it starts. Press Play once: LMB''s own window opens for its one-time setup. After that its settings show here.' }
        else {
            $shown = @{}
            $groups = @(foreach ($g in $groups) {
                $its = @($g.items | Where-Object { $_.key -match '^(game:|_own:|_console$)' -or (Find-TomlKey $tf $_.key) })
                foreach ($i in $its) { $shown[($i.key -replace '^game:', '')] = $true }
                if ($its.Count) { [ordered]@{ page = $g.page; title = $g.title; items = $its } }
            })
            $new = @(foreach ($e in $tf.GetEnumerator()) {
                if ($e.Key -notmatch '^(display|graphics|controls|ui)\.([^.]+)$') { continue }
                $k = $matches[2]; if ($shown.ContainsKey($k) -or $LmbHidden -contains $k) { continue }
                [ordered]@{ key = $k; label = (Get-Culture).TextInfo.ToTitleCase(($k -replace '_', ' ')); type = 'line'; default = [string]$e.Value; hint = "New in LMB 0.7 ($($e.Key) in lmb.toml)." }
            })
            if ($new.Count) { $groups = @($groups) + @([ordered]@{ page = 'Advanced'; title = 'New in LMB 0.7'; items = $new }) }
        }
    }
    $v = Get-LmbValues
    $vals = [ordered]@{}; foreach ($g in $groups) { foreach ($i in $g.items) { $vals[$i.key] = Get-Opt $v $i.key $i.default } }
    $locks = [ordered]@{}; if ($weather) { $locks.weather_fix = 'Off while VarIable Weather is on' }
    [ordered]@{ build = 'lmb'; groups = $groups; values = $vals; locks = $locks; shared = @(Get-SharedKeys 'lmb'); source = $source; notice = $notice; monitor = (Get-MonitorSize) }
}

function Get-BogdySettingsPayload {
    if (-not (Test-BuildInstalled 'bogdy')) { return [ordered]@{ build = 'bogdy'; groups = @(); values = @{}; locks = @{}; missing = $true } }
    Use-Build 'bogdy'
    $weather = (Get-WeatherModOn) -and -not (Test-PartOff 'weather')
    $st = Get-BuildState 'bogdy'
    # Q6's launch settings first, then the game's own (Bogdy's settings.ini rows) on the same six tabs
    $byTab = [ordered]@{}; foreach ($t in $LmbTabOrder) { $byTab[$t] = [ordered]@{} }
    foreach ($g in Get-BogdySchema) { $byTab[$g.page][$g.title] = New-Object System.Collections.ArrayList; foreach ($i in $g.items) { [void]$byTab[$g.page][$g.title].Add($i) } }
    $rows = @(); try { $rows = Get-GameTabRows 'bogdy' } catch { Log "  game settings rows: $($_.Exception.Message)" }
    foreach ($r in $rows) {
        if ($r.item.key -eq 'game:skip_intro') { continue }      # the launch switch above sets it
        if (-not $byTab[$r.tab].Contains($r.group)) { $byTab[$r.tab][$r.group] = New-Object System.Collections.ArrayList }
        [void]$byTab[$r.tab][$r.group].Add($r.item)
    }
    $groups = @(foreach ($t in $LmbTabOrder) { foreach ($k in $byTab[$t].Keys) { if ($byTab[$t][$k].Count) { [ordered]@{ page = $t; title = $k; items = $byTab[$t][$k].ToArray() } } } })
    $gv = Get-GameValues
    $vals = [ordered]@{}
    foreach ($g in $groups) { foreach ($i in $g.items) { $vals[$i.key] = $(if ($i.key -like 'game:*') { [string](Get-Opt $gv $i.key.Substring(5) 'default') } else { [string](Get-Opt $st.settings $i.key $i.default) }) } }
    $locks = [ordered]@{}; if ($weather) { $locks['game:weather_fix'] = 'Off while VarIable Weather is on' }
    $notice = $null; if (-not (Get-BogdyTemplateFile)) { $notice = 'Bogdy''s own settings list (default-settings.ini) is missing from its folder: reinstall Bogdy from the Mods page.' }
    [ordered]@{ build = 'bogdy'; groups = $groups; values = $vals; locks = $locks; shared = @(Get-SharedKeys 'bogdy'); source = 'Q6 (passed to Bogdy at Play) and the shared settings.ini'; notice = $notice; monitor = (Get-MonitorSize) }
}

function Show-OpenFile([string]$title, [string]$filter, [string]$start) {
    Add-Type -AssemblyName System.Windows.Forms
    $f = New-Object System.Windows.Forms.Form; $f.TopMost = $true
    $d = New-Object System.Windows.Forms.OpenFileDialog; $d.Title = $title; $d.Filter = $filter
    if ($start -and (Test-Path -LiteralPath $start)) { $d.InitialDirectory = $start }
    $r = $d.ShowDialog($f); $f.Dispose()
    if ($r -eq 'OK') { $d.FileName } else { $null }
}
function Invoke-Api([string]$path, $body) {
    Sync-Q6Config
    $b = Get-ActiveBuild
    switch ($path) {
        '/api/state' { return Get-State }
        '/api/heartbeat' { $script:lastBeat = Get-Date; return @{ ok = $true } }
        '/api/job' { return @{ job = (Get-Job); progress = (Read-Progress); running = [bool](Test-GameRunning) } }
        '/api/build' {
            if (-not $Builds.Contains($body.build)) { throw 'unknown build' }
            if ($body.build -ne $b -and (Get-BackupLimits).switchSaves) { try { [void](Backup-Saves "Before switching to $($Builds[$body.build].Long)" "Saves as they were in $($Builds[$b].Long)") } catch { Log "  switch backup: $($_.Exception.Message)" } }
            $Cfg.build = $body.build; Save-Q6Config; return Get-State
        }
        '/api/mods' { $bb = Get-Opt $body 'build' $b; return @{ build = $bb; rows = (Get-PartRows $bb); installed = (Test-BuildInstalled $bb) } }
        '/api/mod/enable' { Use-Build $b; if ($body.part -eq 'sixm' -and (Get-SixmState) -eq 'off') { Set-SixmEnabled $true }; Set-PartEnabled $body.part ([bool]$body.on); return @{ rows = (Get-PartRows $b) } }
        '/api/mod/pose' { Use-Build $b; Set-EmotesPoseEnabled ([bool]$body.on); return @{ rows = (Get-PartRows $b) } }
        '/api/mod/hold' { $st = Get-BuildState $b; if ($body.tag) { $st.hold[$body.part] = $body.tag } else { $st.hold.Remove($body.part) }; Save-BuildState $b $st; return @{ rows = (Get-PartRows $b) } }
        '/api/mod/skip' { $st = Get-BuildState $b; if ($body.tag) { $st.skip[$body.part] = $body.tag } else { $st.skip.Remove($body.part) }; Save-BuildState $b $st; return @{ rows = (Get-PartRows $b) } }
        '/api/check' { return Start-Q6Job 'check' 'Checking for updates' @{ build = $b } }
        '/api/apply' { return Start-Q6Job 'apply' 'Installing the versions you picked' @{ build = $b; changes = @($body.changes) } }
        '/api/autoupdate' { return Start-Q6Job 'autoupdate' 'Updating everything' @{ build = $b } }
        '/api/installbuild' { if (-not $Builds.Contains($body.build)) { throw 'unknown build' }; return Start-Q6Job 'installbuild' "Installing $($Builds[$body.build].Long)" @{ build = $body.build; tag = $body.tag; copyMods = [bool]$body.copyMods; from = (Get-Opt $body 'from' $null) } }
        '/api/import' { return Start-Q6Job 'import' 'Bringing your Ignition setup into Q6' @{ ignition = $body.ignition; gameDir = $body.gameDir; copyData = [bool]$body.copyData; copyCache = [bool]$body.copyCache } }
        '/api/setup/fresh' { if ($body.gameDir) { if (-not (Test-Path -LiteralPath (Join-Path $body.gameDir $GameExeName))) { throw "That folder has no $GameExeName." }; $Cfg.gameDir = $body.gameDir }; $Cfg.build = Get-Opt $body 'build' 'vodka'; if (-not $Builds.Contains($Cfg.build)) { $Cfg.build = 'vodka' }; $Cfg.app.setupDone = $true; Save-Q6Config; return Start-Q6Job 'installbuild' "Installing $($Builds[$Cfg.build].Long)" @{ build = $Cfg.build; copyMods = $false } }
        '/api/gamedir' {
            $gp = "$($body.path)".Trim().Trim('"')
            if ($gp -like '*.exe' -and (Test-Path -LiteralPath $gp -PathType Leaf)) { $gp = Split-Path -Parent $gp }
            if (-not $gp -or -not (Test-Path -LiteralPath (Join-Path $gp $GameExeName))) { throw "That folder has no $GameExeName. Pick the folder that has it, or use ""Find the exe""." }
            $Cfg.gameDir = $gp; Save-Q6Config; return Get-State
        }
        '/api/settings' { return Get-SettingsPayload (Get-Opt $body 'build' $b) }
        '/api/native/open' { Open-NativeLauncher (Get-Opt $body 'build' $b); return @{ ok = $true } }
        '/api/settings/match' { $from = Get-Opt $body 'from' 'vodka'; if (-not $Builds.Contains($from)) { $from = 'vodka' }; $to = @(Get-OtherBuilds $from -Installed); if ($body.to -and $Builds.Contains($body.to)) { $to = @($body.to) }; $n = Sync-AllShared $from $to; return @{ changed = $n } }
        '/api/settings/set' {
            $bb = Get-Opt $body 'build' $b
            $note = $null
            if ($bb -eq 'vodka') { $st = Get-BuildState 'vodka'; $st.settings[$body.key] = "$($body.value)"; Save-BuildState 'vodka' $st }
            elseif ($bb -eq 'bogdy') { Set-BogdyValue $body.key "$($body.value)" }
            else { $note = Set-LmbValue $body.key "$($body.value)" }
            Sync-SharedSetting $bb $body.key "$($body.value)"
            return @{ ok = $true; note = $(if ($note -is [string]) { $note } else { $null }) }
        }
        '/api/game' { return Get-GameSettings (Get-Opt $body 'build' $b) }
        '/api/game/set' { Set-GameSetting $body.key "$($body.value)" $b; return @{ ok = $true } }
        '/api/play' { $n = Start-Q6Game; $script:iconWatchUntil = (Get-Date).AddMinutes(10); return @{ ok = $true; note = $n } }
        '/api/tools' { return Get-ToolsInfo (Get-Opt $body 'build' $b) }
        '/api/runtimes' { return Start-Q6Job 'runtimes' 'Installing graphics runtimes' @{ build = $b; components = @($body.components) } }
        '/api/warmup' { $wb = $(if ($b -eq 'lmb') { 'vodka' } else { $b }); return Start-Q6Job 'warmup' 'Warming up shaders' @{ build = $wb } }
        '/api/cancel' { $j = Get-Job; if ($j -and $j.cancelPid) { Stop-Process -Id $j.cancelPid -Force -ErrorAction SilentlyContinue }; return @{ ok = $true } }
        '/api/clearcache' { return Start-Q6Job 'clearcache' 'Clearing the shader cache' @{ build = $b; driver = [bool]$body.driver } }
        '/api/undo' { return Start-Q6Job 'undo' 'Undoing the last update' @{ build = $b } }
        '/api/nvheap' {
            $exe = Get-BuildExe $b
            # (Bogdy's nvprofile sets the size it needs itself)
            $na = if ($b -eq 'bogdy') { @('nvprofile') } else { @('nv-profile', '--mb', [string][int]$body.mb) }
            Start-Process -FilePath $exe -ArgumentList $na -Verb RunAs -WindowStyle Hidden | Out-Null
            return @{ ok = $true }
        }
        '/api/saves' { return @{ profiles = (Get-SaveProfiles); active = (Get-Opt $Cfg.app 'saveProfile' 'Main'); folder = (Get-SaveRoot) } }
        '/api/saves/switch' { Switch-SaveProfile $body.name; return @{ profiles = (Get-SaveProfiles) } }
        '/api/saves/new' { New-SaveProfile $body.name $body.from; return @{ profiles = (Get-SaveProfiles) } }
        '/api/saves/backup' { $d = Backup-Saves 'Saves backup' 'Made by hand'; if (-not $d) { throw 'There are no saves to back up yet.' }; return @{ path = $d } }
        '/api/saves/rename' { $old = Get-Opt $body 'old' (Get-Opt $Cfg.app 'saveProfile' 'Main'); Rename-SaveProfile $old "$($body.name)".Trim(); return @{ profiles = (Get-SaveProfiles) } }
        '/api/saves/meta' { Set-ProfileMeta $body.name ([ordered]@{ nickname = (Get-Opt $body 'nickname' ''); note = (Get-Opt $body 'note' '') }); return @{ profiles = (Get-SaveProfiles) } }
        '/api/saves/delete' { Remove-SaveProfile $body.name; return @{ profiles = (Get-SaveProfiles) } }
        '/api/saves/sources' { return @{ sources = (Find-SaveSources) } }
        '/api/saves/import' { $m = Import-Saves $body.path (Get-Opt $body 'name' '') (Get-Opt $body 'nickname' '') (Get-Opt $body 'mode' 'new'); return @{ message = $m; profiles = (Get-SaveProfiles) } }
        '/api/backups' { return Get-BackupsPayload }
        '/api/backups/restore' { $m = Restore-Backup $body.id; return @{ message = $m; data = (Get-BackupsPayload) } }
        '/api/backups/delete' { foreach ($i in @($body.ids)) { Remove-Backup $i }; return Get-BackupsPayload }
        '/api/backups/pin' { Set-BackupMeta (Resolve-BackupDir $body.id) @{ pinned = [bool]$body.pinned }; return Get-BackupsPayload }
        '/api/backups/limits' {
            if ($body.Contains('keep')) { $Cfg.app.backupKeep = [math]::Max(0, [int]$body.keep) }
            if ($body.Contains('maxGB')) { $Cfg.app.backupMaxGB = [math]::Max(0, [double]$body.maxGB) }
            if ($body.Contains('auto')) { $Cfg.app.backupAuto = [bool]$body.auto }
            if ($body.Contains('switchSaves')) { $Cfg.app.backupOnSwitch = [bool]$body.switchSaves }
            if ($body.Contains('updateSaves')) { $Cfg.app.backupOnUpdate = [bool]$body.updateSaves }
            Save-Q6Config; return Get-BackupsPayload
        }
        '/api/backups/cleanup' { $g = Invoke-BackupCleanup -Force; return @{ removed = @($g).Count; data = (Get-BackupsPayload) } }
        '/api/mod/add' { return Start-Q6Job 'addmod' 'Adding a mod from GitHub' @{ build = $b; url = $body.url; title = $body.title; target = $body.target; asset = $body.asset } }
        '/api/mod/remove' { return Start-Q6Job 'removemod' 'Removing a mod' @{ build = $b; part = $body.part } }
        '/api/mod/targets' { return @{ targets = $CustomTargets } }
        '/api/shortcut' { $l = New-Q6Shortcut (Get-Opt $body 'where' 'desktop'); return @{ path = $l } }
        '/api/prefs' {
            foreach ($k in 'autoUpdate', 'updateRepo', 'winW', 'winH', 'shortcutAsked', 'discord', 'discordAppId') { if ($body.Contains($k)) { $Cfg.app[$k] = $body[$k] } }
            if ($body.Contains('discordAppId')) { $Cfg.app.discordAppId = ("$($body.discordAppId)" -replace '\D', '') }
            Save-Q6Config
            if ($body.Contains('discord') -or $body.Contains('discordAppId')) { Update-Discord -Force }
            return Get-State
        }
        '/api/paths' {
            # where Q6 keeps things (blank = inside the install folder); moving existing folders is up to you
            foreach ($k in 'builds', 'data', 'cache', 'saves', 'backups', 'temp') { if ($body.Contains($k)) { if ("$($body[$k])".Trim()) { $Cfg.paths[$k] = "$($body[$k])".Trim() } else { $Cfg.paths.Remove($k) } } }
            Save-Q6Config; Initialize-Q6 $Root; return Get-State
        }
        '/api/open' {
            if ($body.what -eq 'logs') { try { [void](Sync-BuildLogs) } catch {} }
            $t = switch ($body.what) { 'root' { $Root } 'logs' { $P.Logs } 'saves' { Get-SaveRoot } 'build' { Get-BuildRoot $b } 'game' { Get-GameDir } 'backups' { $P.Backups } 'backup' { Resolve-BackupDir $body.id } 'profiles' { $P.Saves } default { $null } }
            if ($body.what -eq 'url' -and "$($body.url)" -match '^https://(github\.com|git\.victorybogdy\.com|victorybogdy\.com)/[\w.\-]+(/[\w.\-]+)?(/[\w./\-]*)?$') { Start-Process $body.url | Out-Null; return @{ ok = $true } }
            if ($t -and (Test-Path -LiteralPath $t)) { Start-Process explorer.exe -ArgumentList "`"$t`"" | Out-Null }
            return @{ ok = $true }
        }
        '/api/pickfile' { return @{ path = (Show-OpenFile (Get-Opt $body 'title' 'Pick a file') 'Zip files (*.zip)|*.zip|All files (*.*)|*.*' (Get-Opt $body 'start' '')) } }
        '/api/pickfolder' {
            Add-Type -AssemblyName System.Windows.Forms
            $f = New-Object System.Windows.Forms.Form; $f.TopMost = $true
            $d = New-Object System.Windows.Forms.FolderBrowserDialog; $d.Description = Get-Opt $body 'title' 'Pick a folder'
            if ($body.start -and (Test-Path -LiteralPath $body.start)) { $d.SelectedPath = $body.start }
            $r = $d.ShowDialog($f); $f.Dispose()
            return @{ path = $(if ($r -eq 'OK') { $d.SelectedPath }) }
        }
        '/api/q6update' { return Start-Q6Job 'selfupdate' 'Updating Q6' $null }
        '/api/pickexe' {
            # the game's exe itself, for when its folder isn't found (or has another layout)
            Add-Type -AssemblyName System.Windows.Forms
            $f = New-Object System.Windows.Forms.Form; $f.TopMost = $true
            $d = New-Object System.Windows.Forms.OpenFileDialog
            $d.Title = 'Find the game: game_scarlett_master.exe'; $d.Filter = 'The game (game_scarlett_master.exe)|game_scarlett_master.exe|Programs (*.exe)|*.exe'
            if ($body.start -and (Test-Path -LiteralPath $body.start)) { $d.InitialDirectory = $body.start }
            $r = $d.ShowDialog($f); $f.Dispose()
            if ($r -ne 'OK') { return @{ path = $null } }
            return @{ path = (Split-Path -Parent $d.FileName); exe = $d.FileName }
        }
        '/api/restart' { $script:restart = $true; return @{ ok = $true } }
        '/api/quit' { $script:quit = $true; return @{ ok = $true } }
        '/api/log' { Log ("  " + ([string]$body.msg -replace '[\r\n]+', ' ')); return @{ ok = $true } }
        default { throw "no such call: $path" }
    }
}

# --- the loop ------------------------------------------------------------------------------------
$script:lastBeat = Get-Date
$script:seenBeat = $false
$script:lastWinCheck = [DateTime]::MinValue; $script:winAlive = $true
function Test-WindowAlive {
    if (-not $IsWin) { return $false }
    $prof = Join-Path $P.Run 'window'
    try { [bool](Get-CimInstance Win32_Process -Filter "Name='msedge.exe'" -ErrorAction Stop | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($prof) } | Select-Object -First 1) } catch { $false }
}
$script:quit = $false; $script:restart = $false
$script:lastGameCheck = [DateTime]::MinValue; $script:gameWasRunning = $false
$script:lastAutoCheck = Get-Date      # the window's own check at start comes first
try { Import-IgnitionPlaytime } catch { Log "  playtime import: $($_.Exception.Message)" }
# Q6's TEMP folder is only for a running task: anything left there (a task that was stopped) goes at start
try {
    $lk = Join-Path $P.Run 'job.lock'; $busy = $false
    if (Test-Path -LiteralPath $lk) { $pidL = Get-Content -LiteralPath $lk -TotalCount 1; $busy = [bool]($pidL -and (Get-Process -Id $pidL -ErrorAction SilentlyContinue)) }
    if (-not $busy -and (Test-Path -LiteralPath $P.Temp)) {
        $old = @(Get-ChildItem -LiteralPath $P.Temp -Force -ErrorAction SilentlyContinue)
        foreach ($d in $old) { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue }
        if ($old.Count) { Log "  TEMP emptied ($($old.Count) leftover item(s))" }
    }
} catch { Log "  TEMP cleanup: $($_.Exception.Message)" }
$script:iconWatchUntil = [DateTime]::MinValue; $script:lastIconCheck = [DateTime]::MinValue
$started = Get-Date
Open-Window "http://127.0.0.1:$Port/?t=$token"
Log "  window opened (Edge profile: $(Join-Path $P.Run 'window'))"
try {
    # Edge opens spare connections that may stay silent: each one waits in $conns until it sends a
    # request, so a silent one never holds up the others (this server answers one at a time)
    $conns = New-Object System.Collections.ArrayList
    while (-not $quit -and -not $restart) {
        while ($listener.Pending()) { [void]$conns.Add(@{ c = $listener.AcceptTcpClient(); t = Get-Date }) }
        $client = $null
        foreach ($e in @($conns)) {
            $ready = $false; try { $ready = $e.c.Client.Poll(0, [System.Net.Sockets.SelectMode]::SelectRead) } catch { $ready = $true }
            if ($ready) {
                $conns.Remove($e)
                if ($e.c.Available -gt 0) { $client = $e.c; break }
                try { $e.c.Close() } catch {}      # closed by the window without a request
            } elseif (((Get-Date) - $e.t).TotalSeconds -gt 30) { $conns.Remove($e); try { $e.c.Close() } catch {} }
        }
        if (-not $client) {
            Start-Sleep -Milliseconds 15
            # right after Play, the game's window gets the game icon as soon as it appears
            if ((Get-Date) -lt $script:iconWatchUntil -and ((Get-Date) - $script:lastIconCheck).TotalSeconds -ge 1.5) {
                $script:lastIconCheck = Get-Date
                try { [void](Set-GameWindowIcon) } catch { Log "  game icon: $($_.Exception.Message)"; $script:iconWatchUntil = Get-Date }
            }
            # when the game closes, its logs (and the mods') are copied into LOGS
            if (((Get-Date) - $script:lastGameCheck).TotalSeconds -ge 10) {
                $script:lastGameCheck = Get-Date
                $now = $false; try { $now = [bool](Test-GameRunning) } catch {}
                if ($now) { try { [void](Set-GameWindowIcon) } catch {} }      # a window it made later (or a game started elsewhere)
                if ($script:gameWasRunning -and -not $now) { try { $c = Sync-BuildLogs; Log "  game closed: $c log(s) copied into LOGS" } catch {} }
                $script:gameWasRunning = $now
                $sw = [Diagnostics.Stopwatch]::StartNew()
                try { Update-Playtime } catch { Log "  playtime: $($_.Exception.Message)" }
                if ($sw.ElapsedMilliseconds -gt 2000) { Log "  slow: playtime took $($sw.ElapsedMilliseconds) ms" }
                $sw.Restart()
                Update-Discord      # Discord Rich Presence: what Q6 is doing (if it is on and Discord runs)
                if ($sw.ElapsedMilliseconds -gt 2000) { Log "  slow: Discord took $($sw.ElapsedMilliseconds) ms" }
            }
            # updates: checked again every 15 minutes while Q6 is open (quietly; the Play page shows what it finds)
            if (((Get-Date) - $script:lastAutoCheck).TotalMinutes -ge 1) {
                $script:lastAutoCheck = Get-Date
                try {
                    $ck = $null; try { $ck = [datetime]::Parse((Get-ReleaseCache)['_checked']) } catch {}
                    $busy = $false; $lk = Join-Path $P.Run 'job.lock'
                    if (Test-Path -LiteralPath $lk) { $pidL = Get-Content -LiteralPath $lk -TotalCount 1; $busy = [bool]($pidL -and (Get-Process -Id $pidL -ErrorAction SilentlyContinue)) }
                    if ([bool](Get-Opt $Cfg.app 'autoUpdate' $true) -and [bool](Get-Opt $Cfg.app 'setupDone' $false) -and -not $busy -and (-not $ck -or ((Get-Date) - $ck).TotalMinutes -ge 15)) {
                        [void](Start-Q6Job 'check' 'Checking for updates' @{ build = [string]$Cfg.build }); Log '  update check (every 15 minutes)'
                    }
                } catch { Log "  update check: $($_.Exception.Message)" }
            }
            # the window is gone (no heartbeat for 12 s after it first spoke, or none within 90 s of the start)
            $quiet = ((Get-Date) - $lastBeat).TotalSeconds
            if (-not $NoWindow -and (($seenBeat -and $quiet -gt 12) -or (-not $seenBeat -and ((Get-Date) - $started).TotalSeconds -gt 90))) {
                # a minimized window may beat rarely (Edge slows hidden pages): it counts while its process lives
                if (((Get-Date) - $script:lastWinCheck).TotalSeconds -ge 5) {
                    $script:lastWinCheck = Get-Date
                    $script:winAlive = Test-WindowAlive
                }
                if (-not $winAlive -and -not (Test-Path -LiteralPath (Join-Path $P.Run 'job.lock'))) { break }
            }
            continue
        }
        try {
            $client.ReceiveTimeout = 5000; $client.SendTimeout = 10000
            $stream = $client.GetStream()
            # the request: line, headers, body (Content-Length)
            $buf = New-Object byte[] 65536; $ms = New-Object IO.MemoryStream; $hdrEnd = -1
            while ($hdrEnd -lt 0) {
                $n = $stream.Read($buf, 0, $buf.Length); if ($n -le 0) { break }
                $ms.Write($buf, 0, $n)
                $all = $ms.ToArray(); $txt = [Text.Encoding]::ASCII.GetString($all)
                $hdrEnd = $txt.IndexOf("`r`n`r`n")
                if ($ms.Length -gt 1MB) { break }
            }
            if ($hdrEnd -lt 0) { continue }
            $all = $ms.ToArray()
            $head = [Text.Encoding]::ASCII.GetString($all, 0, $hdrEnd)
            $lines = $head -split "`r`n"
            $req = $lines[0] -split ' '
            $method = $req[0]; $target = $req[1]
            $hdr = @{}; foreach ($l in $lines | Select-Object -Skip 1) { $i = $l.IndexOf(':'); if ($i -gt 0) { $hdr[$l.Substring(0, $i).Trim().ToLower()] = $l.Substring($i + 1).Trim() } }
            $len = [int](Get-Opt $hdr 'content-length' 0)
            $bodyBytes = New-Object IO.MemoryStream
            $have = $all.Length - ($hdrEnd + 4); if ($have -gt 0) { $bodyBytes.Write($all, $hdrEnd + 4, $have) }
            while ($bodyBytes.Length -lt $len) { $n = $stream.Read($buf, 0, $buf.Length); if ($n -le 0) { break }; $bodyBytes.Write($buf, 0, $n) }
            $path = ($target -split '\?')[0]
            # only this window: the address it was given (no other site can reach these calls)
            if ($hdr['host'] -ne "127.0.0.1:$Port" -and $hdr['host'] -ne "localhost:$Port") { Send $stream 403 'text/plain' ([Text.Encoding]::ASCII.GetBytes('forbidden')) $null; continue }
            if ($path.StartsWith('/api/')) {
                if ($method -ne 'POST' -or $hdr['x-q6-token'] -ne $token) { Send $stream 403 'text/plain' ([Text.Encoding]::ASCII.GetBytes('forbidden')) $null; continue }
                if ($path -eq '/api/heartbeat' -or $path -eq '/api/state') { if (-not $seenBeat) { Log '  the window is connected' }; $script:lastBeat = Get-Date; $script:seenBeat = $true }
                $body = [ordered]@{}
                if ($bodyBytes.Length) { try { $body = ConvertTo-HT ($utf8.GetString($bodyBytes.ToArray()) | ConvertFrom-Json) } catch {} ; if (-not $body) { $body = [ordered]@{} } }
                $t0 = Get-Date
                try { $res = Invoke-Api $path $body; SendJson $stream $res; $took = ((Get-Date) - $t0).TotalSeconds; if ($took -gt 1.5) { Log ("  slow: $path took {0:n1} s" -f $took) } }
                catch { Log "  api $path failed: $($_.Exception.Message)"; SendJson $stream @{ error = $_.Exception.Message } 400 }
                continue
            }
            if ($method -ne 'GET') { Send $stream 400 'text/plain' ([byte[]]@()) $null; continue }
            if ($path -eq '/' ) { $path = '/index.html' }
            $file = if ($path -like '/assets/*') { Join-Path $P.Launcher ($path.TrimStart('/') -replace '/', '\') } else { Join-Path $P.Ui ($path.TrimStart('/') -replace '/', '\') }
            if (-not $IsWin) { $file = $file -replace '\\', '/' }
            $full = [IO.Path]::GetFullPath($file)
            if (($full.StartsWith($P.Ui) -or $full.StartsWith($P.Assets)) -and (Test-Path -LiteralPath $full -PathType Leaf)) {
                $ext = [IO.Path]::GetExtension($full).ToLower()
                $t = if ($mime.Contains($ext)) { $mime[$ext] } else { 'application/octet-stream' }
                Send $stream 200 $t ([IO.File]::ReadAllBytes($full)) @{ 'Content-Security-Policy' = "default-src 'self'; img-src 'self' data:; style-src 'self' 'unsafe-inline'; connect-src 'self'" }
            } else { Send $stream 404 'text/plain' ([Text.Encoding]::ASCII.GetBytes('not found')) $null }
        } catch { Log "  request failed: $($_.Exception.Message)" }
        finally { try { $client.Close() } catch {} }
    }
} finally {
    $listener.Stop()
    Remove-Item -LiteralPath $serverFile -Force -ErrorAction SilentlyContinue
    $mutex.ReleaseMutex()
    Log 'Q6 closed'
}
if ($restart) {
    $ps = if ($IsWin) { Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe' } else { (Get-Process -Id $PID).Path }
    Start-Process -FilePath $ps -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-WindowStyle', 'Hidden', '-File', "`"$PSCommandPath`"", '-Root', "`"$Root`"") -WindowStyle Hidden | Out-Null
}
