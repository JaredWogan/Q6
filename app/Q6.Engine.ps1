<#
  Q6.Engine.ps1: what the Q6 server (Q6.ps1) and its jobs (Q6.Job.ps1) share.
    - where everything is (the install folder, with overrides from q6.json "paths")
    - q6.json (Q6's own settings) and each build's q6-state.json (installed versions, Hold, Skip, mods off)
    - the builds as parts (vodka, Larp More Better and Bogdy), next to the mods of Q6.Ported.ps1
    - turning a mod off / on, installing a version of a part, the release cache
  Works in Windows PowerShell 5.1 (what Windows has) and PowerShell 7.
#>
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
try { [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12 } catch {}
$utf8 = New-Object System.Text.UTF8Encoding($false)
$script:IsWin = [Environment]::OSVersion.Platform -eq 'Win32NT'
$script:TitleId = '7952987A'
$script:GameExeName = 'game_scarlett_master.exe'

# --- JSON helpers (5.1 has no ConvertFrom-Json -AsHashtable) -------------------------------------
function ConvertTo-HT($o) {
    if ($null -eq $o) { return $null }
    if ($o -is [System.Collections.IDictionary]) { $h = [ordered]@{}; foreach ($k in $o.Keys) { $h[$k] = ConvertTo-HT $o[$k] }; return $h }
    if ($o -is [pscustomobject]) { $h = [ordered]@{}; foreach ($pt in $o.PSObject.Properties) { $h[$pt.Name] = ConvertTo-HT $pt.Value }; return $h }
    if ($o -is [string]) { return $o }
    if ($o -is [System.Collections.IEnumerable]) { $a = New-Object System.Collections.ArrayList; foreach ($x in $o) { [void]$a.Add((ConvertTo-HT $x)) }; return ,($a.ToArray()) }
    $o
}
function Read-Json([string]$path, $default) {
    if (-not (Test-Path -LiteralPath $path)) { return $default }
    try { $t = [IO.File]::ReadAllText($path); if (-not $t.Trim()) { return $default }; return (ConvertTo-HT ($t | ConvertFrom-Json)) } catch { return $default }
}
function Write-Json([string]$path, $obj) {
    $dir = Split-Path -Parent $path
    if ($dir -and -not (Test-Path -LiteralPath $dir)) { New-Item -ItemType Directory -Force -Path $dir | Out-Null }
    $tmp = "$path.tmp"
    [IO.File]::WriteAllText($tmp, ($obj | ConvertTo-Json -Depth 20), $utf8)
    Move-Item -LiteralPath $tmp -Destination $path -Force
}
function Get-Opt($h, $k, $d) { if ($h -and $h.Contains($k) -and $null -ne $h[$k] -and "$($h[$k])" -ne '') { $h[$k] } else { $d } }

# --- where things are ----------------------------------------------------------------------------
function Initialize-Q6([string]$root) {
    # the layout: <install>\LAUNCHER (Q6 itself: app, ui, assets, Q6.exe, q6.json), BUILDS (vodka, LMB, Bogdy),
    # SAVES (the saves and in-game settings every build shares), LOGS (every log), BACKUPS, CACHE, TEMP
    $script:Launcher = Split-Path -Parent $PSScriptRoot
    if ((Split-Path -Leaf $Launcher) -ieq 'LAUNCHER') { $root = Split-Path -Parent $Launcher }
    elseif (-not $root) { $root = $Launcher }
    $script:Root = (Resolve-Path -LiteralPath $root).Path.TrimEnd('\', '/')
    $script:CfgFile = Join-Path $Launcher 'q6.json'
    $oldCfg = Join-Path $Root 'q6.json'
    if (-not (Test-Path -LiteralPath $CfgFile) -and $Launcher -ne $Root -and (Test-Path -LiteralPath $oldCfg)) { try { Move-Item -LiteralPath $oldCfg -Destination $CfgFile } catch {} }
    $script:Cfg = Read-Json $CfgFile ([ordered]@{}); $script:cfgStamp = Get-CfgStamp
    foreach ($k in 'paths', 'builds', 'app') { if (-not $Cfg.Contains($k) -or -not $Cfg[$k]) { $Cfg[$k] = [ordered]@{} } }
    Move-OldLayout
    $po = $Cfg.paths
    $script:P = [ordered]@{
        Builds   = (Resolve-Q6Path (Get-Opt $po 'builds' 'BUILDS'))
        Data     = (Resolve-Q6Path (Get-Opt $po 'data' 'SAVES'))
        Cache    = (Resolve-Q6Path (Get-Opt $po 'cache' 'CACHE'))
        Saves    = (Resolve-Q6Path (Get-Opt $po 'saves' 'SAVES\Profiles'))
        Backups  = (Resolve-Q6Path (Get-Opt $po 'backups' 'BACKUPS'))
        Temp     = (Resolve-Q6Path (Get-Opt $po 'temp' 'TEMP'))
        Logs     = (Join-Path $Root 'LOGS')
        Launcher = $Launcher
        Run      = (Join-Path $Launcher '.run')
        App      = (Join-Path $Launcher 'app')
        Ui       = (Join-Path $Launcher 'ui')
        Assets   = (Join-Path $Launcher 'assets')
    }
    foreach ($k in 'Logs', 'Run', 'Builds', 'Data') { if (-not (Test-Path -LiteralPath $P[$k])) { New-Item -ItemType Directory -Force -Path $P[$k] | Out-Null } }
    $script:logFile = Join-Path $P.Logs 'q6.log'
    # a plain string: in Windows PowerShell a line from Get-Content carries its file's provider objects,
    # which ConvertTo-Json would walk for minutes (this held up the window's first answer)
    $script:Q6Version = "$(Get-Content -LiteralPath (Join-Path $P.App 'version.txt') -TotalCount 1 -ErrorAction SilentlyContinue)".Trim()
    if (-not $Q6Version) { $script:Q6Version = '0.0.0' }
    if ((Test-Path variable:script:parts) -and (Get-Command Register-CustomMods -ErrorAction SilentlyContinue)) { Register-CustomMods }
}
function Rename-Folder([string]$from, [string]$to) {
    # works when only the letter case changes too (builds -> BUILDS)
    $tmp = Join-Path (Split-Path -Parent $from) ('q6-move-' + [guid]::NewGuid().ToString('N').Substring(0, 6))
    Move-Item -LiteralPath $from -Destination $tmp
    $parent = Split-Path -Parent $to; if (-not (Test-Path -LiteralPath $parent)) { New-Item -ItemType Directory -Force -Path $parent | Out-Null }
    Move-Item -LiteralPath $tmp -Destination $to
}
function Move-OldLayout {
    # an install from Q6 0.3 or older kept everything loose in the install folder: move it into place
    # (old folder, new folder, the q6.json path override that keeps it where it is)
    $moves = @(@('logs', 'LOGS', ''), @('builds', 'BUILDS', 'builds'), @('data', 'SAVES', 'data'), @('save-profiles', 'SAVES\Profiles', 'saves'), @('backups', 'BACKUPS', 'backups'), @('cache', 'CACHE', 'cache'))
    foreach ($m in $moves) {
        if ($m[2] -and $Cfg.paths.Contains($m[2])) { continue }
        $old = Get-ChildItem -LiteralPath $Root -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq $m[0] } | Select-Object -First 1
        if (-not $old -or $old.Name -ceq $m[1]) { continue }
        $to = Join-Path $Root $m[1]
        try {
            if ($old.Name -ieq (Split-Path -Leaf $m[1]) -and $m[1] -notmatch '\\') { Rename-Folder $old.FullName $to }
            elseif (-not (Test-Path -LiteralPath $to)) { Rename-Folder $old.FullName $to }
            else {
                # the new folder is there already: move what's inside, keeping anything it already has
                foreach ($i in Get-ChildItem -LiteralPath $old.FullName -Force) { $d = Join-Path $to $i.Name; if (-not (Test-Path -LiteralPath $d)) { Move-Item -LiteralPath $i.FullName -Destination $d } }
                if (-not (Get-ChildItem -LiteralPath $old.FullName -Force)) { Remove-Item -LiteralPath $old.FullName -Force }
            }
        } catch {}
    }
    $bk = Join-Path $Root 'BACKUPS'
    if (-not $Cfg.paths.Contains('backups') -and (Test-Path -LiteralPath $bk)) {
        foreach ($d in Get-ChildItem -LiteralPath $bk -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -ieq 'saves' -and $_.Name -cne 'SAVES' }) { try { Rename-Folder $d.FullName (Join-Path $bk 'SAVES') } catch {} }
    }
    $b = Join-Path $Root 'bindings.ini'; $nb = Join-Path $Root 'SAVES\bindings.ini'
    if (-not $Cfg.paths.Contains('data') -and (Test-Path -LiteralPath $b) -and -not (Test-Path -LiteralPath $nb)) { try { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $nb) | Out-Null; Move-Item -LiteralPath $b -Destination $nb } catch {} }
}
function Resolve-Q6Path([string]$v) {
    $v = [Environment]::ExpandEnvironmentVariables($v)
    if ([IO.Path]::IsPathRooted($v)) { $v.TrimEnd('\', '/') } else { Join-Path $Root $v }
}
function Get-CfgStamp { try { (Get-Item -LiteralPath $CfgFile -ErrorAction Stop).LastWriteTimeUtc.Ticks } catch { 0 } }
function Save-Q6Config { Write-Json $CfgFile $Cfg; $script:cfgStamp = Get-CfgStamp }
function Sync-Q6Config {
    # a job (its own PowerShell) may have changed q6.json, for example when setup finishes: read it again
    $s = Get-CfgStamp
    if ($s -eq $script:cfgStamp) { return }
    $c = Read-Json $CfgFile $null
    if ($c) {
        foreach ($k in 'paths', 'builds', 'app') { if (-not $c.Contains($k) -or -not $c[$k]) { $c[$k] = [ordered]@{} } }
        # a job's q6.json holds the playtime it read when it started: the time counted since then stays
        $old = Get-Opt $Cfg.app 'playtime' $null; $new = Get-Opt $c.app 'playtime' $null
        if ($old -is [System.Collections.IDictionary]) {
            if (-not ($new -is [System.Collections.IDictionary])) { $c.app['playtime'] = $old }
            else { foreach ($k in @($old.Keys)) { if ($k -notin 'pid', 'until' -and [int64]$old[$k] -gt [int64](Get-Opt $new $k 0)) { $new[$k] = $old[$k] } }; foreach ($k in 'pid', 'until') { $new[$k] = $old[$k] } }
            foreach ($k in 'playtimeSaved') { if ($Cfg.app.Contains($k)) { $c.app[$k] = $Cfg.app[$k] } }
        }
        $script:Cfg = $c
    }
    $script:cfgStamp = $s
}
function Log($m) {
    $line = "[{0}] {1}" -f (Get-Date -Format 'yyyy-MM-dd HH:mm:ss'), $m
    try { Add-Content -LiteralPath $logFile -Value $line -Encoding UTF8 } catch {}
    # (an empty list counts as false in PowerShell: test for the list itself)
    if ($null -ne $script:JobLog) { [void]$script:JobLog.Add($m); if ($script:JobLog.Count -gt 400) { $script:JobLog.RemoveAt(0) } }
}
function Show-Status($text) { Log "  $text"; if (Get-Command Set-JobStep -ErrorAction SilentlyContinue) { Set-JobStep $text } }

function Get-GameDir {
    $g = Get-Opt $Cfg 'gameDir' ''
    if ($g -and (Test-Path -LiteralPath (Join-Path $g $GameExeName))) { return $g }
    $null
}
function Find-GameDir {
    # the game folder: Q6's own setting, Ignition's game-dir.txt / vodka's launcher config, then the fixed drives
    $g = Get-GameDir; if ($g) { return $g }
    $cands = New-Object System.Collections.ArrayList
    $ign = Find-Ignition
    if ($ign) { $f = Join-Path $ign 'game-dir.txt'; if (Test-Path -LiteralPath $f) { [void]$cands.Add((Get-Content -LiteralPath $f -TotalCount 1).Trim()) }; foreach ($s in @(Get-ChildItem -LiteralPath (Split-Path -Parent $ign) -Directory -ErrorAction SilentlyContinue)) { [void]$cands.Add($s.FullName) } }
    if ($env:APPDATA) { $vc = Join-Path $env:APPDATA 'app.skuza.vodka\launcher-config.json'; $j = Read-Json $vc $null; if ($j -and $j.paths) { [void]$cands.Add([string]$j.paths.gameDir) } }
    foreach ($s in @(Get-ChildItem -LiteralPath (Split-Path -Parent $Root) -Directory -ErrorAction SilentlyContinue)) { [void]$cands.Add($s.FullName) }
    foreach ($c in $cands) { if ($c -and (Test-Path -LiteralPath (Join-Path $c $GameExeName))) { return $c } }
    if ($IsWin) {
        # a quick look two folders deep on each fixed drive (not inside Windows, Users or ProgramData):
        # D:\MyGame, D:\Games\MyGame, D:\XboxGames\MyGame\Content and the like
        $skip = '^(Windows|Users|ProgramData|\$Recycle\.Bin|System Volume Information|Recovery|PerfLogs|\$WinREAgent|Config\.Msi)$'
        foreach ($drv in [IO.DriveInfo]::GetDrives() | Where-Object { $_.DriveType -eq 'Fixed' -and $_.IsReady }) {
            $top = @(Get-ChildItem -LiteralPath $drv.RootDirectory.FullName -Directory -Force -ErrorAction SilentlyContinue | Where-Object { $_.Name -notmatch $skip })
            foreach ($d in $top) { if (Test-Path -LiteralPath (Join-Path $d.FullName $GameExeName)) { return $d.FullName } }
            foreach ($d in $top) {
                foreach ($e in @(Get-ChildItem -LiteralPath $d.FullName -Directory -ErrorAction SilentlyContinue | Select-Object -First 200)) {
                    foreach ($c in @($e.FullName, (Join-Path $e.FullName 'Content'))) { if (Test-Path -LiteralPath (Join-Path $c $GameExeName)) { return $c } }
                }
            }
        }
    }
    $null
}
function Get-SuggestedGameDir {
    # worked out once per start: the window asks for it on every refresh
    if (-not $script:suggestDone) { $script:suggestDone = $true; $t = Get-Date; $script:suggested = Find-GameDir; Log ("  game folder search: {0} ({1:n1} s)" -f $(if ($suggested) { $suggested } else { 'not found' }), ((Get-Date) - $t).TotalSeconds) }
    $script:suggested
}
function Find-Ignition {
    # an existing Ignition install to import from (never changed by Q6)
    $c = @((Join-Path (Split-Path -Parent $Root) 'Ignition'))
    $sync = Join-Path (Split-Path -Parent $Root) 'IgnitionSync\ignition-path.txt'
    if (Test-Path -LiteralPath $sync) { $c = @((Get-Content -LiteralPath $sync -TotalCount 1).Trim()) + $c }
    foreach ($d in $c) { if ($d -and (Test-Path -LiteralPath (Join-Path $d 'bin')) -and ((Test-Path -LiteralPath (Join-Path $d 'Launcher.exe')) -or (Test-Path -LiteralPath (Join-Path $d 'Ignition.exe')))) { return $d.TrimEnd('\') } }
    $null
}

# --- the builds ----------------------------------------------------------------------------------
$script:Builds = [ordered]@{
    vodka = [ordered]@{ Key = 'vodka'; Name = 'vodka'; Long = 'vodka'; Mark = 'V'; Repo = 'skuza-oss/vodka'; Asset = '^vodka-win64\.zip$'; Sums = '^SHA256SUMS\.txt$'; Exe = 'vodka.exe'
                        Blurb = 'skuza''s fork: the vodka launcher''s fixes, MFG Unlocker, DualSense, shader replacements.' }
    lmb   = [ordered]@{ Key = 'lmb'; Name = 'LMB'; Long = 'Larp More Better'; Mark = 'L'; Repo = 'larp-more-better/larp-more-better'; Asset = '^(?!.*(?i:source|symbol|pdb|debug|dropin))(larp-more-better-v|LarpMoreBetter-v?)\d[\w.-]*\.zip$'; Sums = '^SHA256SUMS\.txt$'; Exe = 'larp.exe'
                        Blurb = 'The Frontier lineage: native shader translation, HDR, the Skodar frame generator, per-CPU builds.' }
    # VIctory Suspect, the NVIDIA edition of VIctory Bogdy (a vodka descendant): its releases are on its
    # own Gitea (a three-part Repo is host/owner/name, read through Gitea's API), its program victory-suspect.exe
    bogdy = [ordered]@{ Key = 'bogdy'; Name = 'Bogdy'; Long = 'Bogdy (VIctory Suspect)'; Mark = 'B'; Repo = 'git.victorybogdy.com/victory-bogdy/victory-suspect'; Asset = '^VIctory-Suspect-v\d[\d.]*\.zip$'; Sums = '^SHA256SUMS\.txt$'; Exe = 'victory-suspect.exe'
                        Blurb = 'VIctory Bogdy for NVIDIA cards only: DLSS, DLAA, Ray Reconstruction, Reflex and DLSS frame generation.' }
}
function Get-BuildRoot([string]$b) { Join-Path $P.Builds $b }
function Get-BuildBin([string]$b) { Join-Path (Get-BuildRoot $b) 'bin' }
function Get-BuildExe([string]$b) {
    # the build's own program (vodka: vodka.exe, or larp.exe in older ones)
    $bin = Get-BuildBin $b
    if ($b -eq 'vodka' -and -not (Test-Path -LiteralPath (Join-Path $bin 'vodka.exe'))) { return Join-Path $bin 'larp.exe' }
    Join-Path $bin $Builds[$b].Exe
}
function Test-BuildInstalled([string]$b) {
    $bin = Get-BuildBin $b
    if ($b -eq 'vodka') { return (Test-Path -LiteralPath (Join-Path $bin 'vodka.exe')) -or (Test-Path -LiteralPath (Join-Path $bin 'larp.exe')) }
    if ($b -eq 'bogdy') { return Test-Path -LiteralPath (Join-Path $bin 'victory-suspect.exe') }
    # 0.6: bin\launch.ps1 starts it; 0.7: its own larp-launcher.exe beside bin
    (Test-Path -LiteralPath (Join-Path $bin 'larp.exe')) -and ((Test-Path -LiteralPath (Join-Path $bin 'launch.ps1')) -or (Test-Path -LiteralPath (Join-Path (Split-Path -Parent $bin) 'larp-launcher.exe')))
}
function Get-OtherBuilds([string]$b, [switch]$Installed) {
    # every build but $b (the ones installed, with -Installed)
    @($Builds.Keys | Where-Object { $_ -ne $b -and (-not $Installed -or (Test-BuildInstalled $_)) })
}
function Get-ActiveBuild { $b = Get-Opt $Cfg 'build' 'vodka'; if ($Builds.Contains($b)) { $b } else { 'vodka' } }
function Get-BuildState([string]$b) {
    $s = Read-Json (Join-Path (Get-BuildRoot $b) 'q6-state.json') ([ordered]@{})
    foreach ($k in 'parts', 'hold', 'skip', 'off', 'settings', 'custom') { if (-not $s.Contains($k) -or -not $s[$k]) { $s[$k] = [ordered]@{} } }
    $s
}
function Save-BuildState([string]$b, $s) { Write-Json (Join-Path (Get-BuildRoot $b) 'q6-state.json') $s }

# Use-Build: points the ported code at one build's folder ($ign is what IgnitionSync called the folder
# that holds bin\ and mods\; under Q6 it is builds\<build>).
function Sync-ViseProfiles([string]$bin) {
    # VISE (the loader of Custom Radio, VI Emotes and the other plugins) needs the game's profiles in bin\profiles:
    # without them it waits for ever and no plugin starts. LMB's package has none, and a fresh install may have
    # no vodka to borrow them from: any profile missing is filled in from vodka's, else from VISE's own release
    # (Q6 ships only VISE's example profile).
    if (-not (Test-Path -LiteralPath (Join-Path $bin 'vise_core.dll'))) { return }
    $prof = Join-Path $bin 'profiles'
    $added = 0
    foreach ($src in @((Join-Path (Get-BuildBin 'vodka') 'profiles'), (Join-Path $P.App 'templates\vise-profiles'))) {
        if ($src -eq $prof -or -not (Test-Path -LiteralPath $src)) { continue }
        foreach ($f in Get-ChildItem -LiteralPath $src -Filter '*.json' -File -ErrorAction SilentlyContinue) {
            $d = Join-Path $prof $f.Name
            if (Test-Path -LiteralPath $d) { continue }
            New-Item -ItemType Directory -Force -Path $prof | Out-Null
            Copy-Item -LiteralPath $f.FullName -Destination $d -Force; $added++
        }
    }
    $need = @('1.0.2.1.json', 'natives.1.0.2.1.json' | Where-Object { -not (Test-Path -LiteralPath (Join-Path $prof $_)) })
    if ($need.Count) {
        $tag = 'main'; try { $v = (Get-Content -LiteralPath (Join-Path $bin 'vise-bundle.json') -Raw | ConvertFrom-Json).version; if ($v) { $tag = 'v' + ("$v" -replace '^v', '') } } catch {}
        New-Item -ItemType Directory -Force -Path $prof | Out-Null
        foreach ($n in $need) {
            foreach ($t in @($tag, 'main' | Select-Object -Unique)) {
                $tmp = Join-Path $prof "$n.q6tmp"
                try {
                    Invoke-WebRequest -Uri "https://raw.githubusercontent.com/letilav0/VISE/$t/profiles/$n" -OutFile $tmp -UseBasicParsing -TimeoutSec 30
                    $null = Get-Content -LiteralPath $tmp -Raw | ConvertFrom-Json   # a whole JSON file, not an error page
                    Move-Item -LiteralPath $tmp -Destination (Join-Path $prof $n) -Force; $added++; break
                } catch { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue; Log "  VISE: $n from VISE $t not fetched: $($_.Exception.Message)" }
            }
        }
    }
    if ($added) { Log "  VISE: $added game profile(s) added to $prof (plugins like Custom Radio need them)" }
}
function Use-Build([string]$b) {
    $script:CurBuild = $b
    $script:ign = Get-BuildRoot $b
    $script:bin = Join-Path $ign 'bin'
    $script:modsDir = Join-Path $ign 'mods'
    $script:plugins = Join-Path $bin 'plugins'
    $script:binMods = Join-Path $bin 'mods'
    $script:sixmOffDir = Join-Path $bin 'mods-off\sixm'
    $script:sixmProtocol = 11
    $script:BState = Get-BuildState $b
    $script:state = $BState.parts
    $script:stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
    $script:bkRoot = Join-Path $P.Backups "$b\$stamp"
    $script:tmpRoot = Join-Path $P.Temp "q6-$stamp"
    $script:added = New-Object System.Collections.ArrayList
    $script:bindNotes = New-Object System.Collections.ArrayList
    $script:changes = New-Object System.Collections.ArrayList
    $script:LauncherExe = $null
    if (-not $BState.Contains('custom') -or -not $BState.custom) { $BState.custom = [ordered]@{} }
    Register-CustomMods
    New-Item -ItemType Directory -Force -Path $bin | Out-Null
}
function Save-CurState { $BState.parts = $state; Save-BuildState $CurBuild $BState }

$script:sixmProtocol = 11      # set before the parts are defined: SixM's file name is built from it
. (Join-Path $PSScriptRoot 'Q6.Ported.ps1')

# vodka's Weather Fix under Q6 is Q6's own setting (no vodka launcher config to edit): the launch keeps
# it off while VarIable Weather is on, and the settings page says so.
function Disable-VodkaWeatherFix { [void]$bindNotes.Add('VarIable Weather is in: the build''s own weather fix stays off while it is on') }

# the builds as parts, beside the mods
$parts['vodka'] = @{
    Name = 'vodka'; Repo = $Builds.vodka.Repo; Asset = $Builds.vodka.Asset; Sums = $Builds.vodka.Sums; Core = 'vodka'
    Present = { Test-BuildInstalled 'vodka' }
    Local   = { $state['vodka'] }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'vodka') 'vodka'
        [void](Need-File $dir 'vodka.exe' 'vodka.exe')
        Copy-Tree $dir $bin $null
        Sync-ShaderReplace (Join-Path $dir 'shader-replace') (Join-Path $bin 'shader-replace') $rel.Tag
    }
}
$parts['lmb'] = @{
    Name = 'Larp More Better'; Repo = $Builds.lmb.Repo; Asset = $Builds.lmb.Asset; Sums = $Builds.lmb.Sums; Core = 'lmb'
    Present = { Test-BuildInstalled 'lmb' }
    Local   = {
        if ($state['lmb']) { return $state['lmb'] }
        $vj = Join-Path $bin 'version.json'
        if (Test-Path -LiteralPath $vj) { try { $vv = (Get-Content -LiteralPath $vj -Raw | ConvertFrom-Json).version; if ($vv) { return "v$vv" } } catch {} }
        $rd = Join-Path $ign 'README.md'
        if (Test-Path -LiteralPath $rd) { $m = [regex]::Match((Get-Content -LiteralPath $rd -TotalCount 3) -join ' ', 'v\d+\.\d+(\.\d+)?'); if ($m.Success) { return $m.Value } }
        $null
    }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'lmb') 'lmb'
        $v06 = Get-ChildItem -LiteralPath $dir -Recurse -Filter 'launch.ps1' -Force | Where-Object { $_.Directory.Name -eq 'bin' } | Select-Object -First 1
        if ($v06) { $root = Split-Path -Parent $v06.DirectoryName }      # 0.6: ...\bin\launch.ps1 -> the package folder
        else {
            # 0.7: larp-launcher.exe beside bin\larp.exe (it reads lmb.toml; no launch scripts)
            $ll = Get-ChildItem -LiteralPath $dir -Recurse -Filter 'larp-launcher.exe' -Force | Where-Object { Test-Path -LiteralPath (Join-Path $_.DirectoryName 'bin\larp.exe') } | Select-Object -First 1
            if (-not $ll) { throw 'Neither bin\launch.ps1 (LMB 0.6) nor larp-launcher.exe with bin\larp.exe (LMB 0.7) is in the download. Windows Security may have removed a file (see Windows Security > Protection history).' }
            $root = $ll.DirectoryName
        }
        $isV7 = -not $v06
        # your files stay: settings, keys, the game folder, saves, caches. Q6's VISE stays when Q6 put one in.
        $viseOurs = Test-Path -LiteralPath (Join-Path $bin 'vise-bundle.json')
        $keep = { param($r)
            $r -match '^(options\.ini|env\.ini|bindings\.ini|controls\.ini|game-dir\.txt|lmb\.toml)$' -or $r -match '^(settings-backup|reports|artwork|screenshots|hdrcalibration)\\' -or $r -match '^(data|cache[^\\]*|logs)\\' -or
            ($viseOurs -and $r -match '^bin\\(xinput1_4\.dll|vise_core\.dll|vise-bundle\.json|vise\.ini|ViceHook\.dll|plugins\\vise-[^\\]+|plugins\\locales\\.*)$') }
        Copy-Tree $root $ign $keep
        if ($isV7) {
            # 0.6's start scripts go (into this update's backup; Undo puts them back): with bin\launch.ps1 there,
            # 0.7's launcher would take the folder for a 0.6 install
            $old = @('bin\launch.ps1', 'bin\launcher.ps1', 'bin\setup.ps1', 'bin\configure.ps1', 'bin\tracks.ps1', 'bin\gamesettings.ps1', 'bin\saves.ps1', 'bin\updater.ps1', 'bin\display.ps1', 'bin\buildview.ps1', 'bin\dlssversions.ps1', 'bin\hdrshots.ps1', 'launcher.cmd', 'configure.cmd', 'high-end-pc.cmd', 'ps5-pro.cmd', 'series-x.cmd', 'series-s.cmd')
            foreach ($r in $old) { $f = Join-Path $ign $r; if ((Test-Path -LiteralPath $f -PathType Leaf) -and -not (Test-Path -LiteralPath (Join-Path $root $r))) { Backup-File $f; Remove-Item -LiteralPath $f -Force } }
        }
        # bin\shader-replace is the release's exactly; a release without one (v0.6.3 on) translates every
        # shader natively, and a folder left from an older one would override that, so it goes
        Sync-ShaderReplace (Join-Path $root 'bin\shader-replace') (Join-Path $bin 'shader-replace') $rel.Tag
    }
}
$parts['bogdy'] = @{
    Name = 'Bogdy (VIctory Suspect)'; Repo = $Builds.bogdy.Repo; Asset = $Builds.bogdy.Asset; Sums = $Builds.bogdy.Sums; Core = 'bogdy'
    Present = { Test-BuildInstalled 'bogdy' }
    Local   = {
        if ($state['bogdy']) { return $state['bogdy'] }
        $bi = Join-Path $bin 'build-info.json'
        if (Test-Path -LiteralPath $bi) { try { $vv = (Get-Content -LiteralPath $bi -Raw | ConvertFrom-Json).version; if ($vv) { return "v$vv" } } catch {} }
        $null
    }
    Apply   = { param($rel)
        # the engine package: victory-suspect.exe with D3D12\, fsr\, shader-replace\, SDL3.dll and
        # default-settings.ini beside it. It goes into bin\ (where vodka's layout keeps the program), so
        # bin\mods, bin\plugins and VISE's loader work as they do for vodka. NVIDIA's own files (dlss\,
        # streamline\) aren't in it: the runtimes (Q6.Runtimes.ps1) bring them, and an update keeps them.
        $dir = Expand-Asset (Get-Asset $rel 'bogdy') 'bogdy'
        $root = Find-Root $dir 'victory-suspect.exe'
        [void](Need-File $root 'default-settings.ini' 'default-settings.ini')
        Copy-Tree $root $bin $null
        Sync-ShaderReplace (Join-Path $root 'shader-replace') (Join-Path $bin 'shader-replace') $rel.Tag
    }
}
function Sync-ShaderReplace([string]$new, [string]$old, [string]$tag) {
    # the shader-replace folder must be exactly the release's pack: vodka's PC check flags any other file
    # ("Restore the entire shader-replace folder from the matching release"), and a file from another
    # version can be refused or break pipelines. Files the release doesn't have are taken out (kept in
    # the update's backup); with no pack in the release the whole folder goes.
    if (-not (Test-Path -LiteralPath $old)) { return }
    $oldFull = (Resolve-Path -LiteralPath $old).Path.TrimEnd('\', '/')
    $ship = @{}
    if (Test-Path -LiteralPath $new) {
        $newFull = (Resolve-Path -LiteralPath $new).Path.TrimEnd('\', '/')
        foreach ($f in Get-ChildItem -LiteralPath $newFull -Recurse -File -Force) { $ship[$f.FullName.Substring($newFull.Length + 1).ToLowerInvariant()] = $true }
        # and every file it ships is the release's own (Copy-Tree already put them; a file that differs is replaced)
        foreach ($k in $ship.Keys) { Put-File (Join-Path $newFull $k) (Join-Path $oldFull $k) }
    }
    $gone = 0
    foreach ($f in @(Get-ChildItem -LiteralPath $oldFull -Recurse -File -Force)) {
        if ($ship.ContainsKey($f.FullName.Substring($oldFull.Length + 1).ToLowerInvariant())) { continue }
        Backup-File $f.FullName; Remove-Item -LiteralPath $f.FullName -Force; $gone++
    }
    foreach ($d in @(Get-ChildItem -LiteralPath $oldFull -Recurse -Directory -Force | Sort-Object { $_.FullName.Length } -Descending)) {
        if (-not (Get-ChildItem -LiteralPath $d.FullName -Force)) { Remove-Item -LiteralPath $d.FullName -Force }
    }
    if (-not $ship.Count -and -not (Get-ChildItem -LiteralPath $oldFull -Force)) { Remove-Item -LiteralPath $oldFull -Force; Log "  shader-replace removed: $tag ships none (native translation)" }
    elseif ($gone) { Log "  shader-replace: $gone file(s) $tag doesn't ship taken out" }
}
function Test-ShaderReplace([string]$b) {
    # compares bin\shader-replace with the SHA256SUMS.txt of the installed release (cached at install)
    $sumF = Join-Path (Get-BuildRoot $b) 'q6-shader-replace.sha256'
    $sr = Join-Path (Get-BuildBin $b) 'shader-replace'
    if (-not (Test-Path -LiteralPath $sumF) -or -not (Test-Path -LiteralPath $sr)) { return $null }
    $want = @{}
    foreach ($l in Get-Content -LiteralPath $sumF) { if ($l -match '^([0-9a-f]{64})\s+\*?(.+)$') { $want[$matches[2].Trim().ToLowerInvariant()] = $matches[1] } }
    $bad = 0; $extra = 0
    $srFull = (Resolve-Path -LiteralPath $sr).Path.TrimEnd('\', '/')
    foreach ($f in Get-ChildItem -LiteralPath $srFull -Recurse -File -Force) {
        $r = $f.FullName.Substring($srFull.Length + 1).ToLowerInvariant()
        if (-not $want.ContainsKey($r)) { $extra++ } elseif ((Get-FileHash -LiteralPath $f.FullName -Algorithm SHA256).Hash.ToLowerInvariant() -ne $want[$r]) { $bad++ }
    }
    @{ Bad = $bad; Extra = $extra; Missing = [Math]::Max(0, $want.Count - (@(Get-ChildItem -LiteralPath $srFull -Recurse -File -Force).Count - $extra)) }
}

# --- what the mods page shows about each part -----------------------------------------------------
$script:PartInfo = [ordered]@{
    vise = @{ Title = 'VISE'; Kind = 'Mod loader'; Desc = 'Loads script and plugin mods (Custom Radio, VI Emotes, Kerosene''s bridge). Needed by most mods below.'
              Patches = @('Its menu opens with Insert and has no controller combo (F4 and RB + D-pad Left are Kerosene''s)', 'Its trainer script stays off (its F4-F11 keys clash with Kerosene)', 'Its own ViceHook.dll is set aside so Kerosene still loads')
              Files = @('bin\xinput1_4.dll') }
    kerosene = @{ Title = 'Kerosene'; Kind = 'Trainer'; Desc = 'Character, body shape and world trainer. Menu: RB + D-pad Left or its menu key.'
              Patches = @('Started through ViceHook beside VISE (its own xinput loader would replace VISE''s, so it''s left out)')
              Files = @('mods\Kerosene.asi') }
    menyoo = @{ Title = 'Menyoo'; Kind = 'Trainer'; Desc = 'The classic trainer: spawner, outfits, teleports, world options. Opens on F1 or RB + D-pad Down.'
              Patches = @('Opens on F1 (F7 is the build''s first person)', 'Object Spooner on Delete (F9 is the build''s performance overlay)', 'v4.1.2 and older go in as version.dll beside ReShade / OptiScaler; newer ones as dxgi.dll')
              Files = @('bin\version.dll', 'bin\dxgi.dll'); FileTest = 'menyoo' }
    radio = @{ Title = 'Custom Radio'; Kind = 'Audio'; Desc = 'Your own music, YouTube and Spotify as a radio station on the wheel.'
              Patches = @('The original by kunaiss, from its own releases', 'A first install plays through the game''s own sound, with Spotify as a source')
              Files = @('bin\plugins\gta6-custom-radio.asi') }
    weather = @{ Title = 'VarIable Weather'; Kind = 'World'; Desc = 'Clouds, rain, thunder and storms in spells, instead of near-constant sun. Story missions keep their own weather.'
              Patches = @('The build''s own weather fix is kept off while it''s on (the two fight)')
              Files = @('bin\mods\VarIableWeather.dll') }
    achievements = @{ Title = 'SumoNoir Achievements'; Kind = 'Progress'; Desc = 'Unlock pop-ups with sound, and F11 (LB + RB + D-pad Up) for your progress and the 100% checklist.'
              Patches = @('Controller combo is LB + RB + D-pad Up (its LB + RB + Down also opened Menyoo)')
              Files = @('bin\mods\Achievements.dll') }
    sixm = @{ Title = 'SixM'; Kind = 'Multiplayer'; Desc = 'Join servers and play together. Server browser: Home or LB + D-pad Down.'
              Patches = @('Server browser on Home / LB + D-pad Down, console End, player list RB + Y (F8 / F9 are the build''s, RB + Down is Menyoo''s)', 'Starts in story mode with your own saves', 'Its server browser doesn''t pop up by itself at start', 'Ride is H only (RB + D-pad Right is in the emote wheel''s combo)')
              Files = @('bin\mods\sixm.dll', 'bin\mods\sixm_host.dll') }
    emotes = @{ Title = 'VI Emotes'; Kind = 'Emotes'; Desc = 'A 115-emote wheel with music, walking emotes and NPCs that dance with you. Hold U, or LT + Y + hold D-pad Left.'
              Patches = @('Wheel on U, or LT + Y + hold D-pad Left on the pad', 'A quick press, Space, Backspace or A / B / X stops an emote', 'Nearby NPCs join, new ones keep joining, busier streets while they dance', 'Its pose engine or Kerosene''s body shape: switch below')
              Files = @('bin\plugins\vi-emotes-pose.asi', 'bin\scripts\vi_emotes.luau') }
    pandamart = @{ Title = 'PandaMart'; Kind = 'Phone'; Desc = 'A shopping app on the phone: buy furniture and place it in homes you own, plus pets, vehicles, a private driver, medical cover and an arms dealer. Open the phone and pick PandaMart (or Y on its home screen).'
              Patches = @('Installed from PandaMart FixedBuckMe, a fork whose BuckMe payouts stay within the game''s own limit and go on to your next account', 'Older PandaMart dlls are taken out on update (two at once hide map markers)', 'Your prices in pandamart.ini stay on update; the photo catalog is replaced', 'Its saves (phonemod-saves) go beside your game saves in Q6\SAVES for every build, switch with your save profile and are in every saves backup', 'On LMB, the build''s spin-lock speed-up stays off while it''s on (it changes the code PandaMart''s businesses check)')
              Files = @('bin\mods\phonemod*.dll') }
}
$script:ModOrder = @('vise', 'kerosene', 'menyoo', 'radio', 'weather', 'achievements', 'sixm', 'emotes', 'pandamart')
. (Join-Path $PSScriptRoot 'Q6.Custom.ps1')
. (Join-Path $PSScriptRoot 'Q6.Backups.ps1')
. (Join-Path $PSScriptRoot 'Q6.Runtimes.ps1')
function Get-PartFiles([string]$k) {
    # the files that make a mod load (moving them out turns it off); Menyoo's dll is whichever is Menyoo's
    $i = $PartInfo[$k]; $out = @()
    if ($i.Custom) { return @(Get-CustomFiles $k | Where-Object { $_ -match '(?i)\.(asi|dll|luau?)$' }) }
    foreach ($r in $i.Files) {
        if ($r.Contains('*')) {
            # a versioned name (phonemod-v6.6.dll): whichever files match now
            $d = Join-Path $ign (Split-Path -Parent $r)
            foreach ($m in @(Get-ChildItem -LiteralPath $d -Filter (Split-Path -Leaf $r) -File -Force -ErrorAction SilentlyContinue)) { $out += Join-Path (Split-Path -Parent $r) $m.Name }
            continue
        }
        $f = Join-Path $ign $r
        if ($i.FileTest -eq 'menyoo' -and (Test-Path -LiteralPath $f) -and -not [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($f)).Contains('MenyooDX12ProxyMarker')) { continue }
        $out += $r
    }
    $out
}
function Get-OffDir { Join-Path $ign 'q6-off' }
function Test-PartOff([string]$k) { [bool]($BState.off.Contains($k) -and $BState.off[$k]) }
function Set-PartEnabled([string]$k, [bool]$on) {
    # off: its loading files move into q6-off\ (same relative paths); on: they go back
    $off = Get-OffDir
    if ($on) {
        if (-not (Test-PartOff $k)) { return }
        foreach ($r in @($BState.off[$k])) {
            $s = Join-Path $off $r; $d = Join-Path $ign $r
            if (Test-Path -LiteralPath $s) { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $d) | Out-Null; if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Force }; Move-Item -LiteralPath $s -Destination $d }
        }
        $BState.off.Remove($k)
    } else {
        if (Test-PartOff $k) { return }
        $moved = @()
        foreach ($r in (Get-PartFiles $k)) {
            $s = Join-Path $ign $r; if (-not (Test-Path -LiteralPath $s)) { continue }
            $d = Join-Path $off $r
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $d) | Out-Null
            if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Force }
            Move-Item -LiteralPath $s -Destination $d; $moved += $r
        }
        $BState.off[$k] = $moved
    }
    Save-BuildState $CurBuild $BState
    Log "  $k turned $(if ($on) { 'on' } else { 'off' }) ($CurBuild)"
}

# --- releases (cached, so the pages open at once; a job refreshes them) ---------------------------
function Get-ReleaseCache {
    $c = Read-Json (Join-Path $P.Run 'releases.json') ([ordered]@{})
    # a part whose source moved (Custom Radio: back to the original repo) drops what was read from the old one
    foreach ($k in @($c.Keys)) {
        if (-not $parts -or -not $parts.Contains($k) -or -not $parts[$k].Repo) { continue }
        $u = "$(@($c[$k].list | Select-Object -First 1 | ForEach-Object { $_.Url }))"
        $repoPath = ($parts[$k].Repo -split '/' | Select-Object -Last 2) -join '/'
        if ($u -and $u -notmatch [regex]::Escape($repoPath)) { $c.Remove($k) }
    }
    # versions again from the tags, newest first: a cache from before 0.5.7 read a bare v7 as 0.0.0
    # and listed it under v4.1 (ties keep their order: the newest published first)
    foreach ($k in @($c.Keys)) {
        if ($k -like '_*' -or $c[$k] -isnot [System.Collections.IDictionary] -or -not $c[$k].Contains('list')) { continue }
        $i = 0
        $c[$k].list = @(@($c[$k].list) | Where-Object { $_ } | ForEach-Object { if ($_ -is [System.Collections.IDictionary] -and $_.Tag) { $_.Version = "$(Ver $_.Tag)" }; [pscustomobject]@{ I = $i++; E = $_ } } |
            Sort-Object -Property @{ Expression = { Ver $_.E.Version }; Descending = $true }, @{ Expression = 'I'; Descending = $false } | ForEach-Object { $_.E })
    }
    $c
}
function Update-ReleaseCache([string[]]$keys) {
    $cache = Get-ReleaseCache
    foreach ($k in $keys) {
        $pt = $parts[$k]
        Show-Status "Checking $($pt.Name) ..."
        try {
            $all = @(Get-Releases $pt.Repo $pt.Asset $pt.Sums 15)
            $cache[$k] = [ordered]@{ checked = (Get-Date).ToString('s'); list = @($all | ForEach-Object { [ordered]@{ Tag = $_.Tag; Version = "$($_.Version)"; Url = $_.Url; Name = $_.Name; Sums = $_.Sums; Digest = $_.Digest; Pre = $_.Pre } }) }
        } catch { Log "  $($pt.Name): check failed: $($_.Exception.Message)"; if ($cache.Contains($k)) { $cache[$k].error = $_.Exception.Message } else { $cache[$k] = [ordered]@{ error = $_.Exception.Message; list = @() } } }
    }
    $cache['_checked'] = (Get-Date).ToString('s')
    Write-Json (Join-Path $P.Run 'releases.json') $cache
    $cache
}
function ConvertTo-Rel($r) { [pscustomobject]@{ Tag = $r.Tag; Version = (Ver $r.Version); Url = $r.Url; Name = $r.Name; Sums = $r.Sums; Digest = $r.Digest; Pre = [bool]$r.Pre } }

# Install-PartVersion: one part at one release, into the current build (Use-Build first). A part that
# was turned off is turned on for the update and off again after it.
function Install-PartVersion([string]$k, $rel) {
    $pt = $parts[$k]
    $wasOff = Test-PartOff $k
    if ($wasOff) { Set-PartEnabled $k $true }
    try {
        if ($pt.Mod -and -not $pt.NoVise -and -not (Test-Path -LiteralPath (Join-Path $bin 'vise-bundle.json')) -and $k -ne 'vise') {
            Show-Status 'Installing VISE first (this mod needs it) ...'
            $vrel = Get-Latest $parts['vise'].Repo $parts['vise'].Asset $parts['vise'].Sums
            & $parts['vise'].Apply $vrel; $state['vise'] = $vrel.Tag
        }
        $present = [bool](& $pt.Present)
        Show-Status "$(if ($present) { 'Switching' } else { 'Installing' }) $($pt.Name) to $($rel.Tag) ..."
        $from = $state[$k]
        & $pt.Apply $rel
        $state[$k] = $rel.Tag
        [void]$changes.Add([ordered]@{ key = $k; name = $pt.Name; from = $from; to = $rel.Tag })
        if ($pt.Core -and $rel.Sums) {
            # the release's checksum list, for the shader-replace check on the Tools page
            try { $s = Invoke-WebRequest -Uri $rel.Sums -Headers @{ 'User-Agent' = $gh['User-Agent'] } -UseBasicParsing -TimeoutSec 30
                  $t = if ($s.Content -is [byte[]]) { [Text.Encoding]::ASCII.GetString($s.Content) } else { [string]$s.Content }
                  $lines = @(($t -split "`r?`n") | Where-Object { $_ -match 'shader-replace[\\/]' } | ForEach-Object { $_ -replace '^([0-9a-fA-F]{64})\s+\*?(?:.*?[\\/])?shader-replace[\\/]', '$1  ' })
                  [IO.File]::WriteAllLines((Join-Path $ign 'q6-shader-replace.sha256'), [string[]]$lines) } catch {}
        }
        Save-CurState
        Log "  $($pt.Name): -> $($rel.Tag) ($CurBuild)"
    } finally { if ($wasOff) { Set-PartEnabled $k $false } }
}
function Finish-Install {
    # after any install: the compatibility patches, the record of what was replaced (for Undo / Backups)
    try { Apply-Binds } catch { Log "  patches: $($_.Exception.Message)" }
    if ($added.Count -or (Test-Path -LiteralPath $bkRoot)) {
        New-Item -ItemType Directory -Force -Path $bkRoot | Out-Null
        if ($added.Count) { [IO.File]::WriteAllLines((Join-Path $bkRoot 'added.txt'), [string[]]@($added | ForEach-Object { $_.Substring($ign.Length).TrimStart('\') })) }
        $title = if ($changes.Count -eq 1) { "Update: $($changes[0].name) $(if ($changes[0].from) { "$($changes[0].from) to " })$($changes[0].to)" } elseif ($changes.Count) { "Update: $($changes.Count) mods" } else { 'Files an update replaced' }
        $detail = (@($changes | ForEach-Object { "$($_.name) $(if ($_.from) { "$($_.from) -> " })$($_.to)" }) -join ', ')
        New-BackupMeta $bkRoot 'update' $title $detail $CurBuild
        $vers = [ordered]@{}; foreach ($c in $changes) { if (-not $vers.Contains($c.key)) { $vers[$c.key] = $c.from } }
        if ($vers.Count) { Set-BackupMeta $bkRoot @{ versions = $vers } }
    }
    Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
    foreach ($n in $bindNotes) { Log "  patch: $n" }
    Save-CurState
    try { [void](Invoke-BackupCleanup) } catch { Log "  cleanup: $($_.Exception.Message)" }
}
function Undo-LastUpdate([string]$b) {
    Use-Build $b
    $last = Get-ChildItem -LiteralPath (Join-Path $P.Backups $b) -Directory -ErrorAction SilentlyContinue | Where-Object { $_.Name -notlike '*-undone' -and $_.Name -notlike '*-removed-*' } | Sort-Object Name | Select-Object -Last 1
    if (-not $last) { return 'There is no update to undo.' }
    Restore-UpdateBackup $last.FullName
}

# --- the mods page's rows ------------------------------------------------------------------------
function Get-PartRows([string]$b) {
    Use-Build $b
    $cache = Get-ReleaseCache
    $rows = New-Object System.Collections.ArrayList
    foreach ($k in @($b) + $ModOrder) {
        $pt = $parts[$k]
        $present = [bool](& $pt.Present) -or (Test-PartOff $k)
        $local = $null; if ($present) { try { $local = & $pt.Local } catch {} }
        $lv = Ver $local
        $list = @(); $err = $null
        if ($cache.Contains($k)) { $list = @($cache[$k].list); $err = $cache[$k].error }
        # newest = the newest stable release (what "update available" counts); experimental releases
        # (GitHub pre-releases) newer than that and than the installed one are only shown
        $newest = $list | Where-Object { -not $_.Pre } | Select-Object -First 1
        if (-not $newest -and -not $present -and $list.Count) { $newest = $list[0] }
        # the installed one by its exact tag when the list has it (v0.7.0-experimental and v0.7.0-hotfix2 are both 0.7.0)
        $instAt = -1; if ($present -and $local) { for ($i = 0; $i -lt $list.Count; $i++) { if ($list[$i].Tag -eq $local) { $instAt = $i; break } } }
        $exp = $null
        for ($i = 0; $i -lt $list.Count; $i++) {
            $e = $list[$i]
            if (-not $e.Pre -or ($newest -and (Ver $e.Version) -lt (Ver $newest.Version))) { continue }
            if ($newest -and (Ver $e.Version) -eq (Ver $newest.Version)) { continue }
            if ($present -and -not ($(if ($instAt -ge 0) { $i -lt $instAt } else { (Ver $e.Version) -gt $lv }))) { continue }
            $exp = $e; break
        }
        $hold = Get-Opt $BState.hold $k $null
        $skip = Get-Opt $BState.skip $k $null
        $upd = $false
        if ($present -and $newest -and (Ver $newest.Version) -gt $lv -and -not $hold) { $upd = -not ($skip -and (Ver $skip) -ge (Ver $newest.Version)) }
        $info = if ($PartInfo.Contains($k)) { $PartInfo[$k] } else { @{ Title = $Builds[$k].Long; Kind = 'Game build'; Desc = $Builds[$k].Blurb; Patches = @() } }
        $versions = @($list | ForEach-Object {
            $v = Ver $_.Version; $m = @()
            if ($newest -and $_.Tag -eq $newest.Tag) { $m += 'newest' }
            if ($present -and $(if ($instAt -ge 0) { $_.Tag -eq $local } else { $v -eq $lv })) { $m += 'installed' }
            if ($_.Pre) { $m += 'experimental' }
            [ordered]@{ tag = $_.Tag; marks = $m } })
        # (plain variables: an empty $(...) went to the page as {} in Windows PowerShell 5.1)
        $newTag = $null; if ($newest) { $newTag = [string]$newest.Tag }
        $expTag = $null; if ($exp) { $expTag = [string]$exp.Tag }
        $extra = [ordered]@{}
        if ($k -eq 'emotes' -and $present) { $extra.poseOn = ((Get-EmotesPoseState) -eq 'on') }
        [void]$rows.Add([ordered]@{
            key = $k; title = $info.Title; kind = $info.Kind; desc = $info.Desc; patches = @($info.Patches); core = [bool]$pt.Core; custom = [bool]$pt.Custom
            repo = $pt.Repo; installed = $present; version = $local; enabled = -not (Test-PartOff $k)
            hold = $hold; skip = $skip; update = $upd; newest = $newTag; experimental = $expTag; versions = $versions; error = $err; extra = $extra })
    }
    ,$rows.ToArray()
}
