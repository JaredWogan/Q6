<#
  Q6.Custom.ps1: mods you add from a GitHub link, and taking any mod out.
    - q6.json "customMods" holds each added mod (its repo, which release file, where it goes). Both
      builds see it; each build installs it on its own (its q6-state.json "custom" lists the files).
    - An added mod is a part like the others: versions, updates, Hold, Skip, on / off.
    - Removing a mod moves its files into a backup (Backups page can put them back).
#>

# where a file goes when the mod doesn't say: VISE plugins (.asi) in bin\plugins, plain dll mods in
# bin\mods (what vodka and LMB load), Luau scripts in bin\scripts
$script:CustomTargets = [ordered]@{
    auto = 'Work it out from the files'; plugins = 'bin\plugins (VISE plugins, .asi)'; mods = 'bin\mods (dll mods the build loads)'
    scripts = 'bin\scripts (VISE scripts, .luau)'; root = 'The build folder (the zip has bin\ or mods\ inside)'
}

function ConvertTo-RepoName([string]$url) {
    # https://github.com/owner/repo(/anything) or owner/repo  ->  owner/repo
    $u = $url.Trim().Trim('"').TrimEnd('/')
    $u = $u -replace '\.git$', ''
    if ($u -match '^(?:https?://)?(?:www\.)?github\.com/([\w.\-]+)/([\w.\-]+)') { return "$($matches[1])/$($matches[2])" }
    if ($u -match '^([\w.\-]+)/([\w.\-]+)$') { return "$($matches[1])/$($matches[2])" }
    throw 'That isn''t a GitHub link. Paste one like https://github.com/owner/mod-name.'
}
function Get-CustomKey([string]$repo) { 'c-' + (($repo.ToLowerInvariant() -replace '[^a-z0-9]+', '-').Trim('-')) }
function Get-CustomMods { $m = Get-Opt $Cfg 'customMods' $null; if (-not $m) { $m = [ordered]@{}; $Cfg.customMods = $m }; $m }

function Get-AssetPattern([string]$name) {
    # a file name -> a pattern that also matches the next version's (digits and dots become [\d.]+)
    $e = [regex]::Escape($name)
    '^' + [regex]::Replace($e, '\d+(\\\.\d+)*', '[\d.]+') + '$'
}
function Select-ModAsset($assets) {
    # the release file that is the mod: a zip first, then an .asi or .dll; never source code or symbols
    $ok = @($assets | Where-Object { $_.name -notmatch '(?i)(source|src|symbols|pdb|debug|sha256|checksums?)' })
    foreach ($re in '(?i)\.zip$', '(?i)\.asi$', '(?i)\.dll$', '(?i)\.luau?$') {
        $a = $ok | Where-Object { $_.name -match $re } | Select-Object -First 1
        if ($a) { return $a }
    }
    $null
}

function Add-CustomMod([string]$url, [string]$title, [string]$target, [string]$asset) {
    $repo = ConvertTo-RepoName $url
    $key = Get-CustomKey $repo
    $mods = Get-CustomMods
    if ($mods.Contains($key)) { throw "$repo is already on the Mods page." }
    foreach ($k in $parts.Keys) { if ($parts[$k].Repo -and $parts[$k].Repo -ieq $repo) { throw "$repo is $($parts[$k].Name), which Q6 already looks after." } }
    Show-Status "Looking at $repo on GitHub ..."
    $info = $null; try { $info = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo" -Headers $gh -TimeoutSec 20 } catch {
        $code = try { [int]$_.Exception.Response.StatusCode } catch { 0 }
        if ($code -eq 404) { throw "GitHub has no public repo called $repo." }
    }
    if (-not $asset) {
        $rels = $null
        try { $rels = @(Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=10" -Headers $gh -TimeoutSec 20) } catch { $rels = @(Get-ReleasesFromPages $repo 5) }
        $pick = $null
        foreach ($r in $rels) { if ($r.draft) { continue }; $pick = Select-ModAsset $r.assets; if ($pick) { break } }
        if (-not $pick) { throw "$repo has no release with a mod file (.zip, .asi or .dll). Q6 installs and updates mods from their GitHub releases." }
        $asset = Get-AssetPattern $pick.name
    } else { try { [void][regex]::new($asset) } catch { throw 'The file pattern isn''t valid.' } }
    if (-not $target -or -not $CustomTargets.Contains($target)) { $target = 'auto' }
    $name = if ($title) { $title.Trim() } else { ((Split-Path -Leaf $repo) -replace '[-_]+', ' ').Trim() }
    $desc = if ($info -and $info.description) { [string]$info.description } else { "Added from github.com/$repo." }
    $mods[$key] = [ordered]@{ repo = $repo; title = $name; desc = $desc; asset = $asset; target = $target; added = (Get-Date).ToString('s') }
    Save-Q6Config
    Register-CustomMods
    Log "custom mod added: $repo ($asset, $target)"
    $key
}

function Register-CustomMods {
    # each added mod becomes a part (beside vise, kerosene, ...) and a row on the Mods page
    $mods = Get-CustomMods
    foreach ($k in @($parts.Keys | Where-Object { $_ -like 'c-*' })) { if (-not $mods.Contains($k)) { $parts.Remove($k); $PartInfo.Remove($k) } }
    $order = New-Object System.Collections.ArrayList
    foreach ($k in $ModOrder) { if ($k -notlike 'c-*') { [void]$order.Add($k) } }
    foreach ($k in $mods.Keys) {
        $m = $mods[$k]
        $key = $k
        $parts[$k] = @{
            Name = $m.title; Repo = $m.repo; Asset = $m.asset; Sums = $null; Mod = $true; NoVise = $true; Custom = $true
            Present = [scriptblock]::Create("Test-CustomPresent '$key'")
            Local   = [scriptblock]::Create("`$state['$key']")
            Apply   = [scriptblock]::Create("param(`$rel) Install-CustomFiles '$key' `$rel")
        }
        $PartInfo[$k] = @{ Title = $m.title; Kind = 'Added'; Desc = $m.desc; Patches = @(); Files = @(); Custom = $true; Target = $m.target }
        [void]$order.Add($k)
    }
    $script:ModOrder = @($order)
}

function Get-CustomFiles([string]$k) {
    # the files the current build's copy of an added mod put in (relative to the build folder)
    if (-not $BState.Contains('custom') -or -not $BState.custom) { $BState.custom = [ordered]@{} }
    if ($BState.custom.Contains($k)) { @($BState.custom[$k]) } else { @() }
}
function Test-CustomPresent([string]$k) {
    foreach ($r in Get-CustomFiles $k) { if (Test-Path -LiteralPath (Join-Path $ign $r)) { return $true } }
    $false
}

function Get-CustomPlan([string]$src, [string]$target) {
    # where each file of the download goes: @{ from = full path; to = path relative to the build folder }
    $skip = '(?i)(^|\\)(readme[^\\]*|license[^\\]*|changelog[^\\]*|[^\\]*\.md|\.git[^\\]*)$'
    # a zip that wraps everything in one folder: look inside it
    while ($true) {
        $kids = @(Get-ChildItem -LiteralPath $src -Force)
        $dirs = @($kids | Where-Object { $_.PSIsContainer }); $files = @($kids | Where-Object { -not $_.PSIsContainer -and $_.Name -notmatch $skip })
        if ($dirs.Count -eq 1 -and -not $files.Count -and $dirs[0].Name -notmatch '^(?i)(bin|mods|plugins|scripts)$') { $src = $dirs[0].FullName } else { break }
    }
    $src = $src.TrimEnd('\')
    $all = @(Get-ChildItem -LiteralPath $src -Recurse -File -Force | Where-Object { $_.FullName.Substring($src.Length + 1) -notmatch $skip })
    $rel = { param($f) $f.FullName.Substring($src.Length + 1) }
    $top = @(Get-ChildItem -LiteralPath $src -Directory -Force | ForEach-Object { $_.Name.ToLowerInvariant() })
    $mode = $target
    if ($mode -eq 'auto') {
        if ($top -contains 'bin' -or $top -contains 'mods') { $mode = 'root' }
        elseif ($top -contains 'plugins' -or $top -contains 'scripts') { $mode = 'bin' }
    }
    $plan = @()
    switch ($mode) {
        'root' { foreach ($f in $all) { $plan += @{ from = $f.FullName; to = (& $rel $f) } } }
        'bin' { foreach ($f in $all) { $plan += @{ from = $f.FullName; to = 'bin\' + (& $rel $f) } } }
        { $_ -in 'plugins', 'mods', 'scripts' } { foreach ($f in $all) { $plan += @{ from = $f.FullName; to = "bin\$mode\" + (& $rel $f) } } }
        default {
            # by kind: the loading file decides the folder, everything beside it goes with it
            $main = $all | Where-Object { $_.Extension -match '(?i)^\.asi$' } | Select-Object -First 1
            $dest = 'bin\plugins'
            if (-not $main) { $main = $all | Where-Object { $_.Extension -match '(?i)^\.dll$' } | Select-Object -First 1; $dest = 'bin\mods' }
            if (-not $main) { $main = $all | Where-Object { $_.Extension -match '(?i)^\.luau?$' } | Select-Object -First 1; $dest = 'bin\scripts' }
            if (-not $main) { throw 'The download has no .asi, .dll or .luau file, so Q6 can''t tell where it goes. Remove it and add it again with a folder picked under "Where it goes".' }
            $base = $main.DirectoryName.TrimEnd('\')
            foreach ($f in $all) {
                $r = if ($f.FullName.StartsWith($base + '\')) { $f.FullName.Substring($base.Length + 1) } else { & $rel $f }
                $plan += @{ from = $f.FullName; to = "$dest\$r" }
            }
        }
    }
    ,$plan
}

function Install-CustomFiles([string]$k, $rel) {
    $m = (Get-CustomMods)[$k]
    $file = Get-Asset $rel $k
    if ($file -match '(?i)\.zip$') { $src = Expand-Asset $file $k }
    else { $src = Join-Path $tmpRoot "$k-files"; New-Item -ItemType Directory -Force -Path $src | Out-Null; Copy-Item -LiteralPath $file -Destination $src -Force }
    $plan = Get-CustomPlan $src $m.target
    if (-not $plan.Count) { throw 'The download is empty.' }
    $needVise = [bool]($plan | Where-Object { $_.to -match '^bin\\(plugins|scripts)\\' })
    if ($needVise -and -not (Test-Path -LiteralPath (Join-Path $bin 'vise-bundle.json'))) {
        Show-Status 'Installing VISE first (this mod is a VISE plugin) ...'
        $vrel = Get-Latest $parts['vise'].Repo $parts['vise'].Asset $parts['vise'].Sums
        & $parts['vise'].Apply $vrel; $state['vise'] = $vrel.Tag
    }
    # settings files of an earlier install stay as you set them
    $old = @(Get-CustomFiles $k)
    $new = @()
    foreach ($x in $plan) {
        $dst = Join-Path $ign $x.to
        if (($x.to -match '(?i)\.(ini|cfg|toml|ya?ml)$') -and (Test-Path -LiteralPath $dst) -and ($old -contains $x.to)) { $new += $x.to; continue }
        Put-File $x.from $dst; $new += $x.to
    }
    # files the old version had and this one doesn't: out (kept in the update's backup)
    foreach ($r in $old) { if ($new -notcontains $r) { $f = Join-Path $ign $r; if (Test-Path -LiteralPath $f) { Backup-File $f; Remove-Item -LiteralPath $f -Force } } }
    $BState.custom[$k] = @($new)
    $PartInfo[$k].Files = @($new | Where-Object { $_ -match '(?i)\.(asi|dll|luau?)$' })
    Save-BuildState $CurBuild $BState
}

# --- taking a mod out -------------------------------------------------------------------------------
# the files each built-in mod is made of (wildcards allowed), relative to the build folder
$script:RemoveSets = @{
    vise = @('bin\xinput1_4.dll', 'bin\vise_core.dll', 'bin\vise-bundle.json', 'bin\vise.ini', 'bin\plugins\vise-*', 'bin\plugins\locales')
    kerosene = @('mods\Kerosene*')
    menyoo = @('bin\menyooStuff')        # its dll is added by Get-PartFiles (version.dll or dxgi.dll, whichever is Menyoo's)
    radio = @('bin\plugins\gta6-custom-radio.asi', 'bin\plugins\gta6-custom-radio')
    weather = @('bin\mods\VarIableWeather.dll', 'bin\mods\VarIableWeather.ini')
    achievements = @('bin\mods\Achievements.dll')
    sixm = @('bin\mods\sixm.dll', 'bin\mods\sixm_host.dll', 'bin\mods-off\sixm')
    pandamart = @('bin\mods\phonemod*.dll', 'bin\mods\catalog')        # pandamart.ini (your prices) and phonemod-saves stay
    emotes = @('bin\plugins\vi-emotes*', 'bin\plugins\.disabled\vi-emotes*', 'bin\scripts\vi_emotes*', 'bin\scripts\vi-emotes*', 'bin\scripts\.disabled\vi_emotes*')
}
function Move-ToBackup([string]$full, [string]$bk) {
    $r = $full.Substring($ign.Length).TrimStart('\')
    $dst = Join-Path $bk $r
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
    try { Move-Item -LiteralPath $full -Destination $dst -Force -ErrorAction Stop }
    catch { Copy-Item -LiteralPath $full -Destination $dst -Recurse -Force; Remove-Item -LiteralPath $full -Recurse -Force }   # another drive
}
function Remove-Part([string]$b, [string]$k) {
    Use-Build $b
    if (-not $parts.Contains($k)) { throw "No mod called $k." }
    if ($parts[$k].Core) { throw 'A build can''t be removed here.' }
    $title = $PartInfo[$k].Title
    if (Test-PartOff $k) { Set-PartEnabled $k $true }
    if ($k -eq 'emotes' -and (Get-EmotesPoseState) -eq 'off') { try { Set-EmotesPoseEnabled $true } catch {} }
    $bk = Join-Path $P.Backups "$b\$stamp-removed-$k"
    $items = @()
    if ($parts[$k].Custom) { $items = @(Get-CustomFiles $k) }
    else { $items = @($RemoveSets[$k]) + @(Get-PartFiles $k) }
    $n = 0
    foreach ($pat in ($items | Select-Object -Unique)) {
        foreach ($it in @(Get-Item -Path (Join-Path $ign $pat) -Force -ErrorAction SilentlyContinue)) { Move-ToBackup $it.FullName $bk; $n++ }
    }
    if (-not $n) {
        if ($parts[$k].Custom) {
            $BState.custom.Remove($k); $state.Remove($k); Save-CurState
            $other = if ($b -eq 'vodka') { 'lmb' } else { 'vodka' }; $os = Get-BuildState $other
            if (-not ($os.custom -and $os.custom.Contains($k))) { (Get-CustomMods).Remove($k); Save-Q6Config; Register-CustomMods }
            return "$title is off the Mods page."
        }
        throw "$title has no files in $($Builds[$b].Long) to take out."
    }
    $ver = $state[$k]
    $meta = [ordered]@{ kind = 'removed'; build = $b; part = $k; title = "$title removed"; detail = "From $($Builds[$b].Long)$(if ($ver) { ", version $ver" })"; version = $ver; created = (Get-Date).ToString('s') }
    if ($parts[$k].Custom) { $meta.customDef = (Get-CustomMods)[$k]; $meta.files = @(Get-CustomFiles $k) }
    $meta.bytes = [int64](Get-ChildItem -LiteralPath $bk -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    Write-Json (Join-Path $bk 'q6-backup.json') $meta
    foreach ($t in 'hold', 'skip', 'off') { $BState[$t].Remove($k) }
    $state.Remove($k)
    if ($parts[$k].Custom) { $BState.custom.Remove($k) }
    Save-CurState
    # an added mod no build has any more leaves the Mods page
    if ($parts[$k].Custom) {
        $other = if ($b -eq 'vodka') { 'lmb' } else { 'vodka' }
        $os = Get-BuildState $other
        if (-not ($os.Contains('custom') -and $os.custom -and $os.custom.Contains($k))) { (Get-CustomMods).Remove($k); Save-Q6Config; Register-CustomMods }
    }
    try { Apply-Binds } catch {}
    try { [void](Invoke-BackupCleanup) } catch {}
    Log "removed $k from $b ($n item(s) -> $bk)"
    "$title is out of $($Builds[$b].Long). Its files are on the Backups page if you want it back."
}
