<#
  Q6.Job.ps1: one long task (downloads, installs, copying, shader warm-up), started by Q6.ps1 in its
  own hidden PowerShell so the window stays quick. Writes its progress to .run\job.json, which the
  window shows. One job at a time (.run\job.lock).
#>
param([Parameter(Mandatory)][string]$Root, [Parameter(Mandatory)][string]$Spec)
$here = $PSScriptRoot
. (Join-Path $here 'Q6.Engine.ps1')
Initialize-Q6 $Root
. (Join-Path $here 'Q6.Settings.ps1')
. (Join-Path $here 'Q6.Launch.ps1')

$job = Read-Json $Spec ([ordered]@{})
$script:JobLog = New-Object System.Collections.ArrayList
$jobFile = Join-Path $P.Run 'job.json'
$script:J = [ordered]@{ id = $job.id; type = $job.type; title = $job.title; state = 'running'; step = 'Starting ...'; pct = $null; log = @(); started = (Get-Date).ToString('s'); ended = $null; result = $null; error = $null; notes = @() }
$script:lastWrite = [DateTime]::MinValue
function Write-Job([switch]$Force) {
    if (-not $Force -and ((Get-Date) - $lastWrite).TotalMilliseconds -lt 250) { return }
    $J.log = @($JobLog | Select-Object -Last 60)
    try { Write-Json $jobFile $J } catch {}
    $script:lastWrite = Get-Date
}
function Set-JobStep([string]$text, $pct = $null) { $J.step = $text; if ($null -ne $pct) { $J.pct = [math]::Round([double]$pct, 1) }; Write-Job }
function Set-JobPct($pct) { $J.pct = [math]::Round([double]$pct, 1); Write-Job }
function Add-Note([string]$n) { $J.notes = @($J.notes) + $n }
Write-Job -Force
Log "=== job $($job.type): $($job.title)"

function Copy-WithProgress([string]$src, [string]$dst, [string[]]$xd, [string[]]$xf, [string]$label, [double]$from, [double]$span) {
    # robocopy (fast, keeps going over locked files), its progress from the files it has listed
    if (-not (Test-Path -LiteralPath $src)) { return }
    Set-JobStep "$label ..." $from
    $total = @(Get-ChildItem -LiteralPath $src -Recurse -File -Force -ErrorAction SilentlyContinue | Where-Object { $f = $_.FullName; -not ($xd | Where-Object { $f -like "$src\$_\*" }) }).Count
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    $log = Join-Path $P.Run 'robocopy.log'
    $a = @((Q $src), (Q $dst), '/E', '/R:1', '/W:1', '/MT:8', '/NJH', '/NJS', '/NDL', '/NC', '/NS', '/NP', '/XJ', ('/UNILOG:' + (Q $log)))
    if ($xd) { $a += '/XD'; $a += @($xd | ForEach-Object { Q (Join-Path $src $_) }) }
    if ($xf) { $a += '/XF'; $a += @($xf | ForEach-Object { Q $_ }) }
    $pt = Start-Process -FilePath 'robocopy.exe' -ArgumentList $a -WindowStyle Hidden -PassThru
    while (-not $pt.HasExited) {
        Start-Sleep -Milliseconds 500
        $n = 0; try { $n = @(Get-Content -LiteralPath $log -ErrorAction SilentlyContinue).Count } catch {}
        if ($total) { Set-JobStep "$label ($n of $total files) ..." ($from + $span * [math]::Min(1, $n / $total)) }
    }
    if ($pt.ExitCode -ge 8) { throw "Copying $src failed (robocopy $($pt.ExitCode)); see $log" }
    Log "  copied $src -> $dst ($total files)"
}
function Get-RelFromCache([string]$k, [string]$tag) {
    $c = Get-ReleaseCache
    if (-not $c.Contains($k) -or -not @($c[$k].list).Count) { $c = Update-ReleaseCache @($k) }
    $l = @($c[$k].list)
    $r = if ($tag) { $l | Where-Object { $_.Tag -eq $tag } | Select-Object -First 1 } else { $st = $l | Where-Object { -not $_.Pre } | Select-Object -First 1; if ($st) { $st } else { $l | Select-Object -First 1 } }   # no tag: the newest stable one
    if (-not $r) {
        $why = if ($c.Contains($k) -and $c[$k].error) { ": $($c[$k].error)" } else { '' }
        throw "$($parts[$k].Name): no release$(if ($tag) { " $tag" }) found$why"
    }
    ConvertTo-Rel $r
}
function Get-ModFilesFrom([string]$fromBuild) {
    # what makes up the mods in a build: copied as they are (settings, music, outfits too)
    $r = Get-BuildRoot $fromBuild
    @('mods', 'bin\mods', 'bin\mods-off', 'bin\plugins', 'bin\scripts', 'bin\menyooStuff', 'bin\profiles', 'q6-off') | Where-Object { Test-Path -LiteralPath (Join-Path $r $_) }
}

function Backup-SavesFirst([string]$what) {
    # a copy of the saves before anything is updated or installed (Backups > settings can turn it off)
    if (-not (Get-BackupLimits).updateSaves) { return }
    Set-JobStep 'Backing up your saves first ...'
    try { $d = Backup-Saves "Before $what" 'Made by Q6 before the update'; if ($d) { Log "  saves backed up: $d" } } catch { Log "  saves backup: $($_.Exception.Message)" }
}

try {
    switch ($job.type) {
        'check' {
            # the build in use (its own name in the progress box), then its mods
            $keys = @($(if ($Builds.Contains($job.build)) { $job.build } else { $Builds.Keys })) + $ModOrder
            $n = 0
            foreach ($k in $keys) { Set-JobStep "Checking $($parts[$k].Name) ..." (100 * $n / $keys.Count); [void](Update-ReleaseCache @($k)); $n++ }
            $J.result = 'checked'
        }
        'apply' {
            Use-Build $job.build
            $ch = @($job.changes); $i = 0
            if ($ch.Count) { Backup-SavesFirst "updating $($Builds[$job.build].Long)" }
            foreach ($c in $ch) {
                $J.pct = 100 * $i / [math]::Max(1, $ch.Count)
                try { Install-PartVersion $c.part (Get-RelFromCache $c.part $c.tag) }
                catch {
                    $em = $_.Exception.Message
                    if ($em -match '(?i)virus|unwanted software') { $em = 'Windows Security blocked a file in it. If you trust it, restore it in Windows Security > Protection history and try again.' }
                    Add-Note "$($parts[$c.part].Name): $em"; Log "  FAILED $($c.part): $($_.Exception.Message)"
                }
                $i++
            }
            Set-JobStep 'Applying the compatibility patches ...' 95
            Finish-Install
            foreach ($n in $bindNotes) { Add-Note $n }
            $J.result = 'applied'
        }
        'autoupdate' {
            Use-Build $job.build
            $c = Update-ReleaseCache (@($job.build) + $ModOrder)
            $rows = Get-PartRows $job.build
            $todo = @($rows | Where-Object { $_.update -and $_.enabled })
            $i = 0
            if ($todo.Count) { Backup-SavesFirst "updating $($Builds[$job.build].Long)" }
            foreach ($r in $todo) { Set-JobPct (100 * $i / [math]::Max(1, $todo.Count)); try { Install-PartVersion $r.key (Get-RelFromCache $r.key $r.newest); Add-Note "$($r.title) $($r.version) -> $($r.newest)" } catch { Add-Note "$($r.title): $($_.Exception.Message)" }; $i++ }
            Use-Build $job.build; Finish-Install
            $J.result = $(if ($todo.Count) { 'updated' } else { 'current' })
        }
        'installbuild' {
            $b = $job.build
            Use-Build $b
            # the mods come from the build picked to copy from (else the first other one installed)
            $other = Get-Opt $job 'from' $null
            if (-not $other -or -not (Test-BuildInstalled $other)) { $other = @(Get-OtherBuilds $b -Installed) | Select-Object -First 1 }
            Backup-SavesFirst "installing $($Builds[$b].Long) $($job.tag)"
            Set-JobStep "Downloading $($Builds[$b].Long) ..." 2
            Install-PartVersion $b (Get-RelFromCache $b $job.tag)
            # the graphics runtimes it needs and doesn't ship (DLSS, Streamline, ...): from another build that
            # has the same files, else from their makers
            $rtNeed = @(Get-RuntimeNeeds $b)
            if ($rtNeed.Count) {
                foreach ($o in Get-OtherBuilds $b -Installed) { [void](Copy-RuntimesFrom $b $o) }
                $rtNeed = @(Get-RuntimeNeeds $b)
                if ($rtNeed.Count) { Set-JobStep 'Getting the graphics runtimes (DLSS, Streamline, ...) ...' 40; foreach ($n in (Install-Runtimes $b $rtNeed)) { if ($n -match 'not installed') { Add-Note $n } } }
            }
            if ($job.copyMods -and $other -and (Test-BuildInstalled $other)) {
                $span = 40 / [math]::Max(1, @(Get-ModFilesFrom $other).Count); $at = 55
                foreach ($d in Get-ModFilesFrom $other) { Copy-WithProgress (Join-Path (Get-BuildRoot $other) $d) (Join-Path (Get-BuildRoot $b) $d) @() @() "Copying your mods ($d)" $at $span; $at += $span }
                foreach ($f in 'bin\xinput1_4.dll', 'bin\vise_core.dll', 'bin\vise-bundle.json', 'bin\vise.ini', 'bin\version.dll') { $s = Join-Path (Get-BuildRoot $other) $f; if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination (Join-Path (Get-BuildRoot $b) $f) -Force } }
                $od = Join-Path (Get-BuildBin $other) 'dxgi.dll'
                if ((Test-Path -LiteralPath $od) -and [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($od)).Contains('MenyooDX12ProxyMarker')) { Copy-Item -LiteralPath $od -Destination (Join-Path $bin 'dxgi.dll') -Force }
                $os = Get-BuildState $other; $ns = Get-BuildState $b
                foreach ($k in $ModOrder) { if ($os.parts.Contains($k)) { $ns.parts[$k] = $os.parts[$k] }; if ($os.off.Contains($k)) { $ns.off[$k] = $os.off[$k] }; if ($os.hold.Contains($k)) { $ns.hold[$k] = $os.hold[$k] }; if ($os.custom -and $os.custom.Contains($k)) { $ns.custom[$k] = $os.custom[$k] } }
                Save-BuildState $b $ns
                Use-Build $b
            }
            Set-JobStep 'Applying the compatibility patches ...' 96
            Finish-Install
            foreach ($n in $bindNotes) { Add-Note $n }
            $J.result = 'installed'
        }
        'import' {
            # Ignition -> builds\vodka, its saves -> the save folder, its shader cache -> cache\vodka.
            # Ignition itself isn't changed: everything is copied.
            $ignSrc = $job.ignition
            if (-not $ignSrc -or -not (Test-Path -LiteralPath (Join-Path $ignSrc 'bin'))) { throw 'Ignition''s folder was not found.' }
            if ($job.gameDir) { $Cfg.gameDir = $job.gameDir; Save-Q6Config }
            $vr = Get-BuildRoot 'vodka'
            Copy-WithProgress (Join-Path $ignSrc 'bin') (Join-Path $vr 'bin') @('mods-off-all', 'logs', 'cache', 'data') @('*.log', 'extra-env.txt', 'launcher-config.json') 'Copying vodka and your mods from Ignition' 2 38
            Copy-WithProgress (Join-Path $ignSrc 'mods') (Join-Path $vr 'mods') @() @() 'Copying Kerosene' 40 3
            foreach ($f in 'bindings.ini', 'controls.ini', 'installed-mods.json') { $s = Join-Path $ignSrc $f; if (Test-Path -LiteralPath $s) { Copy-Item -LiteralPath $s -Destination (Join-Path $(if ($f -eq 'bindings.ini') { $P.Data } else { $vr }) $f) -Force } }
            if ($job.copyData) { Copy-WithProgress (Join-Path $ignSrc 'data') $P.Data @('temp') @() 'Copying your saves and achievements' 43 17 }
            if ($job.copyCache) { Copy-WithProgress (Join-Path $ignSrc 'cache') (Join-Path $P.Cache 'vodka') @() @() 'Copying the shader cache (saves a long first start)' 60 35 }
            # what IgnitionSync knew: installed versions, Hold, Skip; SixM / emotes on-off stay as they were
            Use-Build 'vodka'
            $sync = Join-Path (Split-Path -Parent $ignSrc) 'IgnitionSync'
            $u = Read-Ini (Join-Path $sync 'updates.ini'); $m = Read-Ini (Join-Path $sync 'mods.ini')
            foreach ($k in @('vodka') + $ModOrder) {
                if ($u.Contains($k)) { $state[$k] = $u[$k] }
                if ($u.Contains("${k}_skip")) { $BState.skip[$k] = $u["${k}_skip"] }
                if ($m.Contains($k) -and $m[$k] -match '^[A-Za-z-]*\d+\.\d') { $BState.hold[$k] = $m[$k] }
            }
            if ((Get-SixmState) -eq 'off') { Set-SixmEnabled $true; $BState.off.Remove('sixm'); Save-CurState; Set-PartEnabled 'sixm' $false }
            $BState.settings = Import-VodkaSettings
            Save-CurState
            Set-JobStep 'Applying the compatibility patches ...' 97
            Finish-Install
            $Cfg.build = 'vodka'; $Cfg.app.setupDone = $true; $Cfg.app.importedFrom = $ignSrc; Save-Q6Config
            $J.result = 'imported'
        }
        'runtimes' {
            Use-Build $job.build
            if (-not (Test-BuildInstalled $job.build)) { throw "Install $($Builds[$job.build].Long) first." }
            $comp = @($job.components); if (-not $comp.Count) { $comp = @(Get-RuntimeNeeds $job.build) }
            if (-not $comp.Count) { Add-Note 'Every runtime this build needs is there and verified.'; $J.result = 'runtimes'; break }
            foreach ($o in Get-OtherBuilds $job.build -Installed) { [void](Copy-RuntimesFrom $job.build $o) }
            foreach ($n in (Install-Runtimes $job.build $comp)) { Add-Note $n }
            $J.result = 'runtimes'
        }
        'warmup' {
            if ($job.build -eq 'bogdy') {
                # Bogdy's launcher's PREPARE: victory-suspect.exe prepare with the start's variables;
                # it prints "PROGRESS done/total" (translating) and "prepare done / total made" (pipelines)
                Use-Build 'bogdy'
                $game = Get-GameDir; if (-not $game) { throw 'Pick the game folder first.' }
                $exe = Get-BuildExe 'bogdy'
                $L = Get-BogdyLaunch $BState.settings $bin $false $game
                $L.Env.LARP_DATA_DIR = $P.Data      # (as at Play)
                New-Item -ItemType Directory -Force -Path $L.Env.BOGDY_CACHE_DIR | Out-Null
                foreach ($k in @([Environment]::GetEnvironmentVariables().Keys)) { if ("$k" -match '^(BOGDY|VICTORY)_' -and -not $L.Env.Contains("$k")) { $L.Env["$k"] = '' } }
                $log = Join-Path $P.Logs 'warmup-bogdy.log'
                Log "  $exe prepare"
                $pt = Start-Hidden $exe 'prepare' $log $L.Env $bin
                $J.cancelPid = $pt.Id
                while (-not $pt.HasExited) {
                    Start-Sleep -Milliseconds 700
                    $tail = @(Get-Content -LiteralPath $log -Tail 8 -ErrorAction SilentlyContinue)
                    [array]::Reverse($tail)
                    foreach ($l in $tail) {
                        if ($l -match '^\s*PROGRESS\s+(\d+)\s*/\s*(\d+)') { $a = [double]$matches[1]; $z = [double]$matches[2]; if ($z -gt 0) { Set-JobStep ("Translating shaders: {0:N0} of {1:N0}" -f $a, $z) (50 * $a / $z) }; break }
                        if ($l -match '^\s*prepare\s+(\d+)\s*/\s*(\d+)\s*made') { $a = [double]$matches[1]; $z = [double]$matches[2]; if ($z -gt 0) { Set-JobStep ("Making pipelines: {0:N0} of {1:N0}" -f $a, $z) (50 + 50 * $a / $z) }; break }
                        if ($l -match 'scanning for shaders') { Set-JobStep 'Finding the game''s shaders ...'; break }
                    }
                }
                if ($pt.ExitCode) { throw "Bogdy's shader warm-up stopped (exit $($pt.ExitCode)); see $log" }
                $J.result = 'warmed'
                break
            }
            Use-Build 'vodka'
            $game = Get-GameDir; if (-not $game) { throw 'Pick the game folder first.' }
            $exe = Join-Path $bin 'vodka.exe'
            $cache = Join-Path $P.Cache 'vodka'; New-Item -ItemType Directory -Force -Path $cache | Out-Null
            $pf = Get-ProgressFile; Remove-Item -LiteralPath $pf -Force -ErrorAction SilentlyContinue
            $mode = Get-Opt $BState.settings 'prepareMode' 'full'
            $log = Join-Path $P.Logs 'warmup.log'
            $L = Get-VodkaLaunch $BState.settings $bin $false
            $vars = @{ LARP_CACHE_DIR = $cache; LARP_DATA_DIR = $P.Data; LARP_PRECOMPILE_PROGRESS = $pf }; foreach ($k in $L.Env.Keys) { $vars[$k] = $L.Env[$k] }
            $line = 'prepare-shaders ' + (Q $game) + ' --prepare-mode ' + $mode
            Log "  $exe $line"
            $pt = Start-Hidden $exe $line $log $vars $bin
            $J.cancelPid = $pt.Id
            while (-not $pt.HasExited) {
                Start-Sleep -Milliseconds 700
                $pr = Read-Progress
                if ($pr -and $pr.total) { Set-JobStep ("Warming up shaders: {0:N0} of {1:N0}{2}" -f $pr.done, $pr.total, $(if ($pr.left) { ", about $([math]::Ceiling([double]$pr.left / 60)) min left" })) (100 * $pr.done / $pr.total) }
                else {
                    $tail = @(Get-Content -LiteralPath $log -Tail 5 -ErrorAction SilentlyContinue) -join ' '
                    $m = [regex]::Matches($tail, '(\d[\d,]*)\s*(?:/|of)\s*(\d[\d,]*)')
                    if ($m.Count) { $a = [double]($m[$m.Count - 1].Groups[1].Value -replace ','); $t = [double]($m[$m.Count - 1].Groups[2].Value -replace ','); if ($t -gt 0) { Set-JobStep "Warming up shaders: $a of $t" (100 * $a / $t) } }
                    elseif ($tail) { Set-JobStep ("Warming up shaders: " + ($tail -replace '\x1b\[[0-9;]*m', '').Substring(0, [math]::Min(140, $tail.Length))) }
                }
            }
            if ($pt.ExitCode) { throw "vodka's shader warm-up stopped (exit $($pt.ExitCode)); see $log" }
            $J.result = 'warmed'
        }
        'clearcache' {
            $b = $job.build
            $dirs = if ($b -eq 'bogdy') { @((Join-Path $P.Cache 'bogdy')) } elseif ($b -eq 'vodka') { @((Join-Path $P.Cache 'vodka\shaders'), (Join-Path $P.Cache 'vodka\pipelines')) } else { @((Join-Path (Get-BuildRoot 'lmb') 'cache-v06'), (Join-Path $env:LOCALAPPDATA 'larp-epoch3-frontier\cache-v06'), (Join-Path $P.Cache 'lmb')) }
            if ($job.driver) { $dirs += @(Get-DriverCaches | ForEach-Object { $_.Path }) }
            $i = 0
            foreach ($d in $dirs) {
                Set-JobStep "Deleting $d ..." (100 * $i / $dirs.Count); $i++
                if (Test-Path -LiteralPath $d) { Get-ChildItem -LiteralPath $d -Force | Remove-Item -Recurse -Force -ErrorAction SilentlyContinue }
            }
            Add-Note 'The next start builds the shaders again (slow once).'
            $J.result = 'cleared'
        }
        'addmod' {
            Use-Build $job.build
            $k = Add-CustomMod $job.url $job.title $job.target $job.asset
            $J.result = $k
            Set-JobStep "Finding $($parts[$k].Name)'s releases ..." 15
            [void](Update-ReleaseCache @($k))
            Use-Build $job.build
            try {
                Install-PartVersion $k (Get-RelFromCache $k $null)
                Set-JobStep 'Applying the compatibility patches ...' 90
                Finish-Install
                Add-Note "$($parts[$k].Name) $($state[$k]) is in. Q6 offers its updates like any other mod."
                $where = @(Get-CustomFiles $k | Select-Object -First 4) -join ', '
                if ($where) { Add-Note "Put in: $where" }
            } catch {
                Add-Note "$($parts[$k].Name) is on the Mods page, but installing it failed: $($_.Exception.Message)"
                throw
            }
        }
        'removemod' {
            Set-JobStep 'Moving its files into a backup ...' 30
            Add-Note (Remove-Part $job.build $job.part)
            $J.result = 'removed'
        }
        'undo' { Add-Note (Undo-LastUpdate $job.build); $J.result = 'undone' }
        'selfupdate' {
            $repo = Get-Opt $Cfg.app 'updateRepo' 'JaredWogan/Q6'
            $all = @(Get-Releases $repo '^Q6(-Setup)?\.zip$' $null 10)
            if (-not $all.Count) { throw "No Q6 release (Q6-Setup.zip) in $repo yet." }
            $rel = $all[0]
            if ((Ver $rel.Tag) -le (Ver $Q6Version)) { Add-Note "Q6 $Q6Version is the newest."; $J.result = 'current'; break }
            Use-Build (Get-ActiveBuild)
            Set-JobStep "Downloading Q6 $($rel.Tag) ..." 20
            $dir = Expand-Asset (Get-Asset $rel 'q6') 'q6'
            $src = Split-Path -Parent (Find-Root $dir 'Q6.vbs')
            foreach ($d in 'app', 'ui', 'assets') {
                $from = Join-Path $src $d
                if (Test-Path -LiteralPath $from) { New-Item -ItemType Directory -Force -Path (Join-Path $P.Launcher $d) | Out-Null; Copy-Item -Path (Join-Path $from '*') -Destination (Join-Path $P.Launcher $d) -Recurse -Force }
            }
            foreach ($f in 'Q6.exe', 'Q6.exe.config', 'Q6.vbs', 'README.txt', 'Q6 (with console).bat') { if (Test-Path -LiteralPath (Join-Path $src $f)) { Copy-Item -LiteralPath (Join-Path $src $f) -Destination $P.Launcher -Force } }
            Remove-Item -LiteralPath $tmpRoot -Recurse -Force -ErrorAction SilentlyContinue
            Add-Note "Q6 updated to $($rel.Tag). It restarts to use it."
            $J.result = 'restart'
        }
        default { throw "unknown job $($job.type)" }
    }
    $J.state = 'done'; $J.pct = 100; $J.step = 'Done'
} catch {
    $J.state = 'failed'; $J.error = $_.Exception.Message
    Log "  job FAILED: $($_.Exception.Message)`n$($_.ScriptStackTrace)"
} finally {
    # every download and unpacked folder of this task (each build switch made its own q6-<time> folder)
    foreach ($d in @(Get-ChildItem -LiteralPath $P.Temp -Directory -Filter 'q6-*' -ErrorAction SilentlyContinue)) { Remove-Item -LiteralPath $d.FullName -Recurse -Force -ErrorAction SilentlyContinue }
    $J.ended = (Get-Date).ToString('s')
    Write-Job -Force
    Remove-Item -LiteralPath (Join-Path $P.Run 'job.lock') -Force -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $Spec -Force -ErrorAction SilentlyContinue
}
