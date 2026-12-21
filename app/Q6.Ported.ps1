# Q6.Ported.ps1: the install, update and compatibility-patch logic of IgnitionSync's Update-All.ps1,
# taken over unchanged where it could be (see DEV\IgnitionSync\Update-All.ps1). Q6.Engine.ps1 sets the
# variables these use ($ign = the build's folder, $bin, $modsDir, $plugins, $binMods, $state, $bkRoot,
# $tmpRoot, $utf8, Log, Show-Status) before calling them.

function Read-Ini($f) {
    $h = [ordered]@{}
    if (Test-Path -LiteralPath $f) { foreach ($l in Get-Content -LiteralPath $f) { if ($l -match '^\s*([A-Za-z_][\w.]*)\s*=\s*(.*?)\s*$') { $h[$matches[1]] = $matches[2] } } }
    $h
}
function Set-IniValue($f, $key, $value) {
    # change one key = value line (or add it), keeping the rest of the file as it is
    $t = if (Test-Path -LiteralPath $f) { [IO.File]::ReadAllText($f) } else { '' }
    $nl = if ($t -match "`r`n") { "`r`n" } else { "`n" }
    $re = '(?m)^(\s*' + [regex]::Escape($key) + '\s*=)[^\r\n]*'
    $new = if ($t -match $re) { [regex]::Replace($t, $re, { param($m) $m.Groups[1].Value + ' ' + $value }, 1) } else { $t.TrimEnd("`r", "`n") + $nl + "$key = $value" + $nl }
    if ($new -ne $t) { [IO.File]::WriteAllText($f, $new, $utf8); return $true }
    $false
}
function Ver($s) {
    # 1.15.2, v1.15.2 and 1.15.2.0 are the same version
    if (-not $s) { return [version]'0.0.0' }
    # (a bare v7 is 7.0.0: [version] needs a dot, so the regex once missed it and v7 sorted as 0.0.0)
    $m = [regex]::Match([string]$s, '\d+(\.\d+){0,3}')
    if (-not $m.Success) { return [version]'0.0.0' }
    $t = $m.Value; if ($t -notmatch '\.') { $t += '.0' }
    $v = [version]$t
    if ($v.Revision -gt 0) { $v } else { New-Object Version($v.Major, $v.Minor, [Math]::Max($v.Build, 0)) }
}


# SixM on / off (the start window's tick box): off moves its dlls out of bin\mods, where vodka loads
# every dll, into bin\mods-off\sixm; on moves them back. Its settings in %LOCALAPPDATA% stay.
$sixmFiles = 'sixm.dll', 'sixm_host.dll'
function Get-SixmState {
    if (Test-Path -LiteralPath (Join-Path $binMods 'sixm.dll')) { 'on' }
    elseif (Test-Path -LiteralPath (Join-Path $sixmOffDir 'sixm.dll')) { 'off' }
    else { $null }
}
function Set-SixmEnabled([bool]$on) {
    $from = if ($on) { $sixmOffDir } else { $binMods }
    $to   = if ($on) { $binMods } else { $sixmOffDir }
    New-Item -ItemType Directory -Force -Path $to | Out-Null
    foreach ($n in $sixmFiles) {
        $s = Join-Path $from $n
        if (-not (Test-Path -LiteralPath $s)) { continue }
        $d = Join-Path $to $n
        if (Test-Path -LiteralPath $d) { Remove-Item -LiteralPath $d -Force }
        Move-Item -LiteralPath $s -Destination $d
    }
    Log "  SixM turned $(if ($on) { 'on' } else { 'off' }) (start window)"
}

# VI Emotes animations on / off (the start window's tick box): its pose plugin and Kerosene's body
# shape hook the same game routine (eval_pose), so only one works. Off moves vi-emotes-pose.asi into
# bin\plugins\.disabled, where VISE doesn't load it (the way VISE's manager turns plugins off).
$emotesAsi = 'vi-emotes-pose.asi'
function Get-EmotesPoseState {
    if (Test-Path -LiteralPath (Join-Path $plugins $emotesAsi)) { 'on' }
    elseif (Test-Path -LiteralPath (Join-Path $plugins ".disabled\$emotesAsi")) { 'off' }
    else { $null }
}
function Set-EmotesPoseEnabled([bool]$on) {
    $offDir = Join-Path $plugins '.disabled'
    $from = if ($on) { Join-Path $offDir $emotesAsi } else { Join-Path $plugins $emotesAsi }
    $to   = if ($on) { Join-Path $plugins $emotesAsi } else { Join-Path $offDir $emotesAsi }
    if (-not (Test-Path -LiteralPath $from)) { return }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null
    if (Test-Path -LiteralPath $to) { Remove-Item -LiteralPath $to -Force }
    Move-Item -LiteralPath $from -Destination $to
    Log "  VI Emotes animations turned $(if ($on) { 'on' } else { 'off (Kerosene body shape)' }) (start window)"
}


# --- GitHub ------------------------------------------------------------------------------------
$gh = @{ 'User-Agent' = 'Q6-launcher'; 'Accept' = 'application/vnd.github+json' }
function Get-ReleasesFromPages($repo, $count = 5) {
    # the releases feed (pre-releases included, no drafts), then each release's file list
    $h = @{ 'User-Agent' = $gh['User-Agent'] }
    $feed = [string](Invoke-WebRequest -Uri "https://github.com/$repo/releases.atom" -Headers $h -UseBasicParsing -TimeoutSec 20).Content
    $tags = @([regex]::Matches($feed, '/releases/tag/([^"<\s]+)') | ForEach-Object { [uri]::UnescapeDataString($_.Groups[1].Value) } | Select-Object -Unique -First $count)
    foreach ($tag in $tags) {
        $page = [string](Invoke-WebRequest -Uri "https://github.com/$repo/releases/expanded_assets/$([uri]::EscapeDataString($tag))" -Headers $h -UseBasicParsing -TimeoutSec 20).Content
        $assets = @([regex]::Matches($page, 'href="(/[^"]+/releases/download/[^"]+)"') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique | ForEach-Object {
            [pscustomobject]@{ name = [uri]::UnescapeDataString(($_ -split '/')[-1]); browser_download_url = "https://github.com$_" } })
        [pscustomobject]@{ tag_name = $tag; draft = $false; assets = $assets }
    }
}
# Windows PowerShell 5.1 speaks only TLS 1.2 here; a site that wants TLS 1.3 (VIctory Bogdy's Gitea)
# fails with "an unexpected error occurred on a send". Windows' own curl.exe speaks what Windows does:
# these try PowerShell first, then curl.exe.
function Get-CurlExe { if ($IsWin) { Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 } else { $null } }
function Get-UrlText([string]$url, [int]$timeout = 30, [string]$accept) {
    $h = @{ 'User-Agent' = $gh['User-Agent'] }; if ($accept) { $h['Accept'] = $accept }
    try {
        $r = Invoke-WebRequest -Uri $url -Headers $h -UseBasicParsing -TimeoutSec $timeout
        if ($r.Content -is [byte[]]) { return [Text.Encoding]::UTF8.GetString($r.Content) }
        return [string]$r.Content
    } catch {
        $curl = Get-CurlExe; if (-not $curl) { throw }
        Log "  $url through curl.exe ($($_.Exception.Message))"
        $tmp = [IO.Path]::GetTempFileName()
        try {
            $ca = @('--location', '--fail', '--silent', '--show-error', '--proto', '=https', '--max-time', "$timeout", '-A', $gh['User-Agent'], '--output', $tmp)
            if ($accept) { $ca += @('-H', "Accept: $accept") }
            & $curl.Source @ca $url
            if ($LASTEXITCODE -ne 0) { throw "$url could not be read (curl exit $LASTEXITCODE)" }
            [IO.File]::ReadAllText($tmp, [Text.Encoding]::UTF8)
        } finally { Remove-Item -LiteralPath $tmp -Force -ErrorAction SilentlyContinue }
    }
}
function Save-Url([string]$url, [string]$file, [int]$timeout = 600) {
    try { Invoke-WebRequest -Uri $url -OutFile $file -Headers @{ 'User-Agent' = $gh['User-Agent'] } -UseBasicParsing -TimeoutSec $timeout }
    catch {
        $curl = Get-CurlExe; if (-not $curl) { throw }
        Log "  $url through curl.exe ($($_.Exception.Message))"
        & $curl.Source --location --fail --silent --show-error --retry 2 --proto '=https' --proto-redir '=https' --max-time "$timeout" -A $gh['User-Agent'] --output $file $url
        if ($LASTEXITCODE -ne 0) { throw "download failed: $url (curl exit $LASTEXITCODE)" }
    }
}
function Get-UnreachableReason([string]$hostName, [string]$err) {
    # A site that can't be opened: an internet provider's filter (Spectrum's Security Shield, made by
    # CUJO, for one) answers a plain http:// request with a redirect to its block page, and garbles https
    # ("an unexpected error occurred on a send", curl exit 35). Said plainly when that's what happened.
    $block = $null
    try {
        $rq = [Net.HttpWebRequest]::Create("http://$hostName/"); $rq.AllowAutoRedirect = $false; $rq.Timeout = 8000; $rq.UserAgent = $gh['User-Agent']
        try { $rs = $rq.GetResponse() } catch [Net.WebException] { $rs = $_.Exception.Response }
        if ($rs) { $loc = [string]$rs.Headers['Location']; $rs.Close(); if ($loc -and $loc -notmatch ('^https?://' + [regex]::Escape($hostName) + '(/|$)')) { $block = ([uri]$loc).Host } }
    } catch {}
    if ($block -and $block -match '(?i)block|cujo|filter|warn|guard|shield|safe') {
        return "Your internet connection is blocking $hostName (it sends it to $block, a provider's security filter, such as Spectrum's Security Shield). Allow $hostName in that filter's settings, then try again."
    }
    "Q6 couldn't connect to $hostName ($err). If other sites work, something on your network (a router or provider security filter, a firewall or VPN) may be blocking it."
}
function Get-Releases($repo, $assetRe, $sumsRe, $pages = 5) {
    # every release (pre-releases too, no drafts) that has the asset, highest version first
    # GitHub's API allows 60 lookups an hour per internet connection. When that's used up (403 / 429)
    # the same facts are read from the public release pages instead, which have no such limit.
    # host/owner/name: a Gitea release list (the same fields as GitHub's: tag_name, draft, prerelease,
    # published_at, assets[].name and .browser_download_url), read without signing in
    if ($repo -match '^([\w-]+(?:\.[\w-]+)+)/([\w.-]+/[\w.-]+)$') {
        $gHost = $matches[1]
        try { $rels = @(Get-UrlText "https://$gHost/api/v1/repos/$($matches[2])/releases?limit=30" 20 'application/json' | ConvertFrom-Json) | ForEach-Object { $_ } }
        catch { throw (Get-UnreachableReason $gHost $_.Exception.Message) }
    }
    else { try { $rels = Invoke-RestMethod -Uri "https://api.github.com/repos/$repo/releases?per_page=30" -Headers $gh -TimeoutSec 20 }
    catch {
        $code = try { [int]$_.Exception.Response.StatusCode } catch { 0 }
        if ($code -ne 403 -and $code -ne 429) { throw }
        Log "  GitHub's lookup limit is used up: reading $repo's release pages instead"
        $rels = Get-ReleasesFromPages $repo $pages
    } }
    $skipped = 0
    $list = foreach ($r in $rels) {
        if ($r.draft) { continue }
        # (when several match, the universal package first)
        $a = $r.assets | Where-Object { $_.name -match $assetRe } | Sort-Object { if ($_.name -match '(?i)universal') { 0 } else { 1 } } | Select-Object -First 1
        if (-not $a) { if ($skipped++ -lt 3) { Log "  $repo $($r.tag_name): no file matching $assetRe (it has: $(@($r.assets | ForEach-Object { $_.name }) -join ', '))" }; continue }
        $s = if ($sumsRe) { $r.assets | Where-Object { $_.name -match $sumsRe } | Select-Object -First 1 } else { $null }
        $dg = if ($a.PSObject.Properties['digest'] -and [string]$a.digest -match '^sha256:([0-9a-fA-F]{64})$') { $matches[1].ToLowerInvariant() } else { $null }
        [pscustomobject]@{ Tag = $r.tag_name; Version = (Ver $r.tag_name); Url = $a.browser_download_url; Name = $a.name; Sums = [string]$(if ($s) { $s.browser_download_url }); Digest = $dg
                           Pre = [bool]($r.PSObject.Properties['prerelease'] -and $r.prerelease)
                           Published = $(if (-not $r.PSObject.Properties['published_at']) { '' } elseif ($r.published_at -is [datetime]) { $r.published_at.ToUniversalTime().ToString('s') } else { [string]$r.published_at }) }
    }
    # same version (v0.7.0-experimental, v0.7.0-hotfix2): the newest published first
    @($list | Sort-Object -Property @{ Expression = 'Version'; Descending = $true }, @{ Expression = 'Published'; Descending = $true })
}
function Get-Latest($repo, $assetRe, $sumsRe, $tag, $all) {
    # the newest release that has the asset (highest version wins), or the one matching $tag
    if (-not $all) { $all = Get-Releases $repo $assetRe $sumsRe $(if ($tag) { 15 } else { 5 }) }
    $best = $all | Where-Object { -not $tag -or $_.Version -eq (Ver $tag) } | Select-Object -First 1
    if (-not $best) { throw "no release of $repo$(if ($tag) { " $tag" }) has a file matching $assetRe" }
    $best
}
function Get-Asset($rel, $part) {
    $dir = Join-Path $tmpRoot $part
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    $file = Join-Path $dir $rel.Name
    Save-Url $rel.Url $file 600
    # (a release with no SHA-256 list once came back from the cache as an empty object, not $null)
    $sumsUrl = if ($rel.Sums -is [string]) { $rel.Sums } else { '' }
    if ($sumsUrl) {
        $text = Get-UrlText $sumsUrl 30
        $line = ($text -split "`r?`n") | Where-Object { $_ -match ('\s\*?' + [regex]::Escape($rel.Name) + '\s*$') } | Select-Object -First 1
        if (-not $line) { throw "$($rel.Name) isn't in the release's SHA-256 list" }
        $expect = ($line -split '\s+')[0].ToLowerInvariant()
        $got = (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($got -ne $expect) { throw "$($rel.Name) doesn't match its SHA-256: not installed" }
    }
    if (-not (Test-Path -LiteralPath $file)) { throw "$($rel.Name) was removed right after downloading (Windows Security?)" }
    # GitHub's own SHA-256 for the file (a release fresh from GitHub, or one read back from the cache)
    $dg = if ($rel -is [System.Collections.IDictionary]) { $rel['Digest'] } elseif ($rel.PSObject.Properties['Digest']) { $rel.Digest } else { $null }
    if ($dg -is [string] -and $dg -and (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash.ToLowerInvariant() -ne $dg.ToLowerInvariant()) {
        throw "$($rel.Name) doesn't match the SHA-256 GitHub lists for it: not installed"
    }
    $file
}
function Expand-Asset($zip, $part) {
    $dir = Join-Path $tmpRoot "$part-files"
    Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
    $dir
}
function Need-File($root, $rel, $what) {
    $pth = Join-Path $root $rel
    if (-not (Test-Path -LiteralPath $pth)) { throw "$what is missing from the download. Windows Security may have removed it (see Windows Security > Protection history)." }
    $pth
}

function Find-Root($dir, $name) {
    # the folder in the download that holds $name (zips often wrap everything in one folder)
    $f = Get-ChildItem -LiteralPath $dir -Recurse -Filter $name -Force | Select-Object -First 1
    if (-not $f) { throw "$name is missing from the download. Windows Security may have removed it (see Windows Security > Protection history)." }
    $f.DirectoryName
}

# --- copying with backups ----------------------------------------------------------------------
$added = New-Object System.Collections.ArrayList
function Backup-File($path) {
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return }
    $rel = $path.Substring($ign.Length).TrimStart('\')
    if ($path -notlike "$ign\*") { $rel = 'outside\' + (Split-Path -Leaf $path) }
    $dst = Join-Path $bkRoot $rel
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
    Copy-Item -LiteralPath $path -Destination $dst -Force
}
function Put-File($src, $dst) {
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
    if (Test-Path -LiteralPath $dst) {
        if ((Get-Item -LiteralPath $dst).Length -eq (Get-Item -LiteralPath $src).Length -and
            (Get-FileHash -LiteralPath $dst).Hash -eq (Get-FileHash -LiteralPath $src).Hash) { return }
        Backup-File $dst
        Remove-Item -LiteralPath $dst -Force      # a new file (also breaks any hard link)
    }
    else { [void]$script:added.Add($dst) }
    Copy-Item -LiteralPath $src -Destination $dst -Force
}
function Copy-Tree($srcDir, $dstDir, [scriptblock]$keep) {
    # copy every file; $keep { param($rel) } returns $true for user files that stay when they exist
    $srcDir = (Resolve-Path -LiteralPath $srcDir).Path.TrimEnd('\')
    foreach ($f in Get-ChildItem -LiteralPath $srcDir -Recurse -File -Force) {
        $rel = $f.FullName.Substring($srcDir.Length + 1)
        $dst = Join-Path $dstDir $rel
        if ($keep -and (Test-Path -LiteralPath $dst) -and (& $keep $rel)) { continue }
        Put-File $f.FullName $dst
    }
}


# --- the mods (VISE and the rest; the builds themselves are in Q6.Engine.ps1) ---------------------
$parts = [ordered]@{}
$parts['vise'] = @{
    Name = 'VISE'; Repo = 'letilav0/VISE'; Asset = '^VISE-Runner-Bundle-[\d.]+-windows-x64\.zip$'; Sums = '^SHA256SUMS\.txt$'
    Present = { Test-Path -LiteralPath (Join-Path $bin 'vise-bundle.json') }
    Local   = { (Get-Content -LiteralPath (Join-Path $bin 'vise-bundle.json') -Raw | ConvertFrom-Json).version }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'vise') 'vise'
        $root = Find-Root $dir 'vise-bundle.json'
        $manifest = Get-Content -LiteralPath (Join-Path $root 'vise-bundle.json') -Raw | ConvertFrom-Json
        $keepList = @($manifest.preserved_user_files | ForEach-Object { $_ -replace '/', '\' })
        foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -File -Force) {
            $rel2 = $f.FullName.Substring($root.Length + 1)
            $dst = Join-Path $bin $rel2
            if (($keepList | Where-Object { $rel2 -eq $_ -or ($_.EndsWith('\') -and $rel2.StartsWith($_)) }) -and (Test-Path -LiteralPath $dst)) { continue }
            if (@($manifest.compat_libraries) -contains $rel2 -and (Test-Path -LiteralPath (Join-Path $ign 'mods\ViceHook.dll'))) { continue }   # see the top
            # a plugin or script you turned off (moved into .disabled\) stays off
            if ($rel2 -match '^(plugins|scripts)\\([^\\]+)$') {
                $off = Join-Path $bin ($matches[1] + '\.disabled\' + $matches[2])
                if (Test-Path -LiteralPath $off) { $dst = $off }
            }
            Put-File $f.FullName $dst
        }
        $li = Join-Path $ign 'launcher.ini'
        if ((Test-Path -LiteralPath $li) -and ((Read-Ini $li).Contains('vise_version'))) { [void](Set-IniValue $li 'vise_version' $manifest.version) }
        Sync-ViseProfiles $bin
    }
}
$parts['kerosene'] = @{
    Name = 'Kerosene'; Repo = 'ACDevkit/Kerosene'; Asset = '-larp\.zip$'; Sums = '-SHA256SUMS\.txt$'; Mod = $true
    Present = { Test-Path -LiteralPath (Join-Path $modsDir 'Kerosene.asi') }
    Local   = {
        if ($state['kerosene']) { return $state['kerosene'] }
        $im = Join-Path $ign 'installed-mods.json'
        if (Test-Path -LiteralPath $im) { try { (Get-Content -LiteralPath $im -Raw | ConvertFrom-Json).kerosene.Version } catch {} }
    }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'kerosene') 'kerosene'
        [void](Need-File $dir 'mods\Kerosene.asi' 'Kerosene.asi')
        # only the mods folder: under Ignition, VISE starts ViceHook through Ignition's bridge plugin,
        # so Kerosene's own xinput1_4.dll loader (which would replace VISE's) is left out
        Copy-Tree (Join-Path $dir 'mods') $modsDir $null
        Ensure-Bridge
        $im = Join-Path $ign 'installed-mods.json'
        if (Test-Path -LiteralPath $im) {
            $t = [IO.File]::ReadAllText($im)
            $t2 = [regex]::Replace($t, '("kerosene"\s*:\s*\{[^{}]*?"Version"\s*:\s*")[^"]*(")', { param($m) $m.Groups[1].Value + ($rel.Tag -replace '^v', '') + $m.Groups[2].Value }, 1)
            if ($t2 -ne $t) { Backup-File $im; [IO.File]::WriteAllText($im, $t2, $utf8) }
        }
    }
}
$parts['menyoo'] = @{
    Name = 'Menyoo'; Repo = 'joeplenty/menyoo-dx12'; Asset = '^Menyoo-DX12-v[\d.]+-Windows-x64\.zip$'; Mod = $true
    Present = { Test-Path -LiteralPath (Join-Path $bin 'menyooStuff\version.txt') }
    Local   = { "$(Get-Content -LiteralPath (Join-Path $bin 'menyooStuff\version.txt') -TotalCount 1)".Trim() }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'menyoo') 'menyoo'
        $root = Find-Root $dir 'Install-Menyoo.cmd'
        $dll = Need-File $root 'bins\trainer\dxgi.dll' "Menyoo's dll (bins\trainer\dxgi.dll)"
        # Menyoo up to v4.1.2 also answers as version.dll (its coexistence mode, so ReShade / OptiScaler
        # keep dxgi.dll). From v4.1.3 on it is only a dxgi.dll: put in as version.dll it breaks every
        # program in bin that loads version.dll (the vodka launcher's WebView2 dies at start, 0xC06D007F).
        # So that build goes in as dxgi.dll, which needs dxgi.dll free (no ReShade / OptiScaler there).
        $isMenyoo = { param($f) (Test-Path -LiteralPath $f) -and [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($f)).Contains('MenyooDX12ProxyMarker') }
        $txt = [Text.Encoding]::ASCII.GetString([IO.File]::ReadAllBytes($dll))
        $asVersion = $txt.Contains('GetFileVersionInfoW') -and $txt.Contains('VerQueryValueW')
        $verDll = Join-Path $bin 'version.dll'; $dxDll = Join-Path $bin 'dxgi.dll'
        if ($asVersion) {
            Put-File $dll $verDll
            if (& $isMenyoo $dxDll) { Backup-File $dxDll; Remove-Item -LiteralPath $dxDll -Force }   # an older install's own copy
        } else {
            if ((Test-Path -LiteralPath $dxDll) -and -not (& $isMenyoo $dxDll)) {
                throw "Menyoo $($rel.Tag) has to be bin\dxgi.dll, and another program's dxgi.dll (ReShade or OptiScaler) is there. Remove that one, or pick Menyoo v4.1.2 (it can sit beside it)."
            }
            Put-File $dll $dxDll
            if (& $isMenyoo $verDll) { Backup-File $verDll; Remove-Item -LiteralPath $verDll -Force }
        }
        # your own files in menyooStuff stay: configs, saved outfits / vehicles / maps, plugins, scripts
        $keep = { param($r) $r -match '\.ini$' -or $r -match '^(names\.json|install_mode\.txt)$' -or $r -match '^(Loadouts|Outfits|Spooner|Vehicles|Maps|Screenshots|plugins|scripts)\\' }
        Copy-Tree (Join-Path $root 'menyooStuff') (Join-Path $bin 'menyooStuff') $keep
        $ex = Join-Path $root 'config\menyooConfig.example.ini'
        $cfg = Join-Path $bin 'menyooStuff\menyooConfig.ini'
        if (-not (Test-Path -LiteralPath $cfg) -and (Test-Path -LiteralPath $ex)) { Copy-Item -LiteralPath $ex -Destination $cfg }
        [IO.File]::WriteAllText((Join-Path $bin 'menyooStuff\install_mode.txt'), "trainer`r`n", [Text.Encoding]::ASCII)
        [IO.File]::WriteAllText((Join-Path $bin 'menyooStuff\version.txt'), "$($rel.Tag)`r`n", [Text.Encoding]::ASCII)
    }
}
$parts['radio'] = @{
    Name = 'Custom Radio'; Repo = 'kunaiss/GTA-6-Custom-Radio-Station'; Asset = '^GTA6-Custom-Radio\.zip$'; Mod = $true
    Present = { Test-Path -LiteralPath (Join-Path $plugins 'gta6-custom-radio.asi') }
    Local   = { $state['radio'] }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'radio') 'radio'
        $src = Find-Root $dir 'gta6-custom-radio.asi'
        $fresh = -not (Test-Path -LiteralPath (Join-Path $plugins 'gta6-custom-radio\radio.ini'))
        $keep = { param($r) $r -match '^gta6-custom-radio\\(radio\.ini|youtube\.txt|state\.ini|music\\.*)$' }
        Copy-Tree $src $plugins $keep
        if ($fresh) {
            # a first install: Custom heard through the game's own sound, with Spotify as a source
            $ri = Join-Path $plugins 'gta6-custom-radio\radio.ini'
            [void](Set-IniValue $ri 'game_sound' '1'); [void](Set-IniValue $ri 'spotify' '1')
        }
    }
}

$parts['weather'] = @{
    Name = 'VarIable Weather'; Repo = 'Adstar123/VarIable-Weather-Everywhere'; Asset = '^VarIable-Weather-Everywhere-[\d.]+\.zip$'; Sums = '^SHA256SUMS\.txt$'; Mod = $true; NoVise = $true; NewMod = $true
    Present = { Test-Path -LiteralPath (Join-Path $binMods 'VarIableWeather.dll') }
    Local   = { $state['weather'] }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'weather') 'weather'
        $src = Find-Root $dir 'VarIableWeather.dll'
        # a plain dll for vodka's mods folder (not a ViceHook / VISE plugin)
        Put-File (Join-Path $src 'VarIableWeather.dll') (Join-Path $binMods 'VarIableWeather.dll')
        $ini = Join-Path $binMods 'VarIableWeather.ini'
        if (-not (Test-Path -LiteralPath $ini)) { Put-File (Need-File $src 'VarIableWeather.ini' 'VarIableWeather.ini') $ini }
        Disable-VodkaWeatherFix
    }
}

$parts['achievements'] = @{
    Name = 'SumoNoir Achievements'; Repo = 'Sumo1433/SumoNoir-Achievements'; Asset = '^Achievements\.dll$'; Mod = $true; NoVise = $true; NewMod = $true
    Present = { Test-Path -LiteralPath (Join-Path $binMods 'Achievements.dll') }
    Local   = { if ($state['achievements']) { $state['achievements'] } else { (Get-Item -LiteralPath (Join-Path $binMods 'Achievements.dll') -ErrorAction SilentlyContinue).VersionInfo.ProductVersion } }
    Apply   = { param($rel)
        # one dll with its names, languages and icons built in (no pack folder: one beside it would take over)
        Put-File (Get-Asset $rel 'achievements') (Join-Path $binMods 'Achievements.dll')
    }
}

$parts['sixm'] = @{
    Name = 'SixM'; Repo = 'traidy2222/sixm'; Asset = "^sixm-mod-p$sixmProtocol\.zip$"; Sums = '^SHA256SUMS\.txt$'; Mod = $true; NoVise = $true; NewMod = $true
    Present = { Test-Path -LiteralPath (Join-Path $binMods 'sixm.dll') }
    Local   = { $state['sixm'] }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'sixm') 'sixm'
        $src = Find-Root $dir 'sixm_host.dll'
        # both straight into the mods folder vodka loads (its README's flat layout): the host
        # (vodka has no SixM mod API of its own) starts the client beside it
        Put-File (Need-File $src 'sixm_host.dll' 'sixm_host.dll') (Join-Path $binMods 'sixm_host.dll')
        Put-File (Need-File $src 'sixm.dll' 'sixm.dll') (Join-Path $binMods 'sixm.dll')
    }
}

$parts['pandamart'] = @{
    Name = 'PandaMart'; Repo = 'JaredWogan/PandaMart-FixedBuckMe'; Asset = '^PandaMart-v[\d.]+\.zip$'; Mod = $true; NoVise = $true; NewMod = $true
    Present = { [bool](Get-ChildItem -LiteralPath $binMods -Filter 'phonemod*.dll' -File -ErrorAction SilentlyContinue | Select-Object -First 1) }
    Local   = { if ($state['pandamart']) { $state['pandamart'] } else { $f = Get-ChildItem -LiteralPath $binMods -Filter 'phonemod-v*.dll' -File -ErrorAction SilentlyContinue | Select-Object -First 1; if ($f -and $f.Name -match 'v([\d.]+)\.dll$') { "v$($Matches[1])" } } }
    Apply   = { param($rel)
        $dir = Expand-Asset (Get-Asset $rel 'pandamart') 'pandamart'
        $dll = Get-ChildItem -LiteralPath $dir -Recurse -Filter 'phonemod*.dll' -File -Force | Select-Object -First 1
        if (-not $dll) { throw 'phonemod dll is missing from the download. Windows Security may have removed it (see Windows Security > Protection history).' }
        $src = $dll.DirectoryName
        # only one PandaMart plugin may load (two hide map markers): older phonemod*.dll / phonemod.asi go to the backup
        foreach ($d in @($binMods, $plugins, $bin)) {
            foreach ($o in @(Get-ChildItem -LiteralPath $d -File -Force -ErrorAction SilentlyContinue | Where-Object { ($_.Name -like 'phonemod*.dll' -or $_.Name -eq 'phonemod.asi') -and $_.Name -ne $dll.Name })) {
                Backup-File $o.FullName; Remove-Item -LiteralPath $o.FullName -Force
            }
        }
        Put-File $dll.FullName (Join-Path $binMods $dll.Name)
        # the photo catalog is replaced; your prices and settings in pandamart.ini stay
        $cat = Join-Path $src 'catalog'
        if (Test-Path -LiteralPath $cat) { Copy-Tree $cat (Join-Path $binMods 'catalog') $null }
        $ini = Join-Path $binMods 'pandamart.ini'
        if (-not (Test-Path -LiteralPath $ini) -and (Test-Path -LiteralPath (Join-Path $src 'pandamart.ini'))) { Put-File (Join-Path $src 'pandamart.ini') $ini }
    }
}

$parts['emotes'] = @{
    Name = 'VI Emotes'; Repo = 'skicarver522/VI-Emotes'; Asset = '^VI-Emotes-v[\d.]+\.zip$'; Mod = $true; NewMod = $true
    Present = { [bool](Get-EmotesPoseState) }
    Local   = { $state['emotes'] }
    Apply   = { param($rel)
        # a VISE plugin (the pose engine) and its Luau script with its emotes, music and wheel images:
        # plugins\ and scripts\ of the zip go into bin\ (VISE's root). No SHA-256 list in its releases:
        # the download is checked against the digest GitHub publishes for it.
        $dir = Expand-Asset (Get-Asset $rel 'emotes') 'emotes'
        $root = Split-Path -Parent (Find-Root $dir 'vi-emotes-pose.asi')
        [void](Need-File $root 'scripts\vi_emotes.luau' 'vi_emotes.luau')
        $wasOff = (Get-EmotesPoseState) -eq 'off'
        if ($wasOff) { Set-EmotesPoseEnabled $true }      # updated in place, then put back off
        Copy-Tree (Join-Path $root 'plugins') $plugins $null
        Copy-Tree (Join-Path $root 'scripts') (Join-Path $bin 'scripts') $null
        if ($wasOff) { Set-EmotesPoseEnabled $false }
        $script:emotesInstalled = $true
    }
}

function Set-EmotesBinds {
    # VI Emotes' own binds clash here: B is larp's jump, D-pad Left is SixM's race join and Custom
    # Radio's scrub button, Page Up / Down switch Custom Radio's source. Its script gets the wheel on U
    # and RB + D-pad Up (RB can be let go once it's open; not with LB held, so LB + RB + D-pad Up stays
    # the achievements list's; Set-EmotesPatch4 then moves it to RB + LT + X), and Page Up / Down are left
    # out of its page keys. Done again after
    # every update of it; a version whose script no longer matches is left as it is (noted).
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('IgnitionSync build:') -or $t.Contains('IgnitionSync 1.1 patch:')) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    # the edits: pairs of (text in its script, what it becomes), base64 so they can sit inside the
    # setup's own copy of this file; the plain text is in DEV\VI-Emotes\vi_emotes.patch.txt
    $edits = @(
        'LS0gICBCIChob2xkKSAgICAgICAgICAgIG9wZW4gdGhlIHdoZWVsLCByZWxlYXNlIEIgdG8gcGxheSB0aGUgaGlnaGxpZ2h0ZWQgZW1vdGUKLS0gICBCICh0YXApICAgICAgICAgICAgIHN0b3AgdGhlIGVtb3RlLCBvciBwbGF5IHRoZSBsYXN0IG9uZSBhZ2FpbgotLSAgIEluIHRoZSB3aGVlbCAgICAgICAgMS04IHBpY2sgYSBzbG90LCAwIGNsZWFycyBpdCAocmVsZWFzZSA9IG5vdGhpbmcgaGFwcGVucyksCi0tICAgICAgICAgICAgICAgICAgICAgICBNT1VTRSBXSEVFTCwgQ09NTUEgLyBQRVJJT0Qgb3IgUEFHRSBVUCAvIFBBR0UgRE9XTiBjaGFuZ2UgcGFnZSwKLS0gICAgICAgICAgICAgICAgICAgICAgIHRoZSBtb3VzZSAod2l0aCB2aXNlLW1uayBtb3VzZSBsb29rKSBvciB0aGUgcmlnaHQgc3RpY2sgYWltcwotLSAgIENvbnRyb2xsZXIgICAgICAgICAgaG9sZCBELXBhZCBMRUZUIHRvIG9wZW4gdGhlIHdoZWVsLCByaWdodCBzdGljayBhaW1zLAotLSAgICAgICAgICAgICAgICAgICAgICAgTEIgLyBSQiAoTDEgLyBSMSkgY2hhbmdlIHBhZ2UsIEIgKENpcmNsZSkgY2FuY2VscywgWSAoVHJpYW5nbGUpIHRvZ2dsZXMgTlBDIHN5bmMsCi0tICAgICAgICAgICAgICAgICAgICAgICByZWxlYXNlIEQtcGFkIExFRlQgdG8gcGxheTsgdGFwIEQtcGFkIExFRlQgc3RvcHMgLyByZXBlYXRzIGxhc3QgZW1vdGU=', 'LS0gICBVIChob2xkKSAgICAgICAgICAgIG9wZW4gdGhlIHdoZWVsLCByZWxlYXNlIFUgdG8gcGxheSB0aGUgaGlnaGxpZ2h0ZWQgZW1vdGUKLS0gICBVICh0YXApICAgICAgICAgICAgIHN0b3AgdGhlIGVtb3RlLCBvciBwbGF5IHRoZSBsYXN0IG9uZSBhZ2FpbgotLSAgIEluIHRoZSB3aGVlbCAgICAgICAgMS04IHBpY2sgYSBzbG90LCAwIGNsZWFycyBpdCAocmVsZWFzZSA9IG5vdGhpbmcgaGFwcGVucyksCi0tICAgICAgICAgICAgICAgICAgICAgICBNT1VTRSBXSEVFTCBvciBDT01NQSAvIFBFUklPRCBjaGFuZ2UgcGFnZSwKLS0gICAgICAgICAgICAgICAgICAgICAgIHRoZSBtb3VzZSAod2l0aCB2aXNlLW1uayBtb3VzZSBsb29rKSBvciB0aGUgcmlnaHQgc3RpY2sgYWltcwotLSAgIENvbnRyb2xsZXIgICAgICAgICAgaG9sZCBSQiArIEQtcGFkIFVQIHRvIG9wZW4gdGhlIHdoZWVsIChSQiBjYW4gdGhlbiBiZSBsZXQgZ28pLCByaWdodCBzdGljayBhaW1zLAotLSAgICAgICAgICAgICAgICAgICAgICAgTEIgLyBSQiAoTDEgLyBSMSkgY2hhbmdlIHBhZ2UsIEIgKENpcmNsZSkgY2FuY2VscywgWSAoVHJpYW5nbGUpIHRvZ2dsZXMgTlBDIHN5bmMsCi0tICAgICAgICAgICAgICAgICAgICAgICByZWxlYXNlIEQtcGFkIFVQIHRvIHBsYXk7IHRhcCBSQiArIEQtcGFkIFVQIHN0b3BzIC8gcmVwZWF0cyBsYXN0IGVtb3RlCi0tCi0tIElnbml0aW9uU3luYyBidWlsZDogdGhlIHN0b2NrIGJpbmRzIChCLCBELXBhZCBMRUZULCBQQUdFIFVQIC8gRE9XTikgY2xhc2ggaW4gdGhpcyBzZXR1cAotLSAobGFycCdzIGp1bXAgaXMgQjsgRC1wYWQgTEVGVCBpcyBTaXhNJ3MgcmFjZSBqb2luIGFuZCBDdXN0b20gUmFkaW8ncyBzY3J1YjsgUEFHRSBVUCAvIERPV04KLS0gc3dpdGNoIEN1c3RvbSBSYWRpbydzIHNvdXJjZSksIHNvIHRoZSB3aGVlbCBpcyBvbiBVIGFuZCBSQiArIEQtcGFkIFVQIGhlcmUuIHBhZF9idXR0b24KLS0gdGFrZXMgIk1PRCtCVVRUT04iIChNT0QgPSBSQiBvciBMQik6IHRoZSBvdGhlciBzaG91bGRlciBtdXN0IGJlIHVwLCBzbyBMQiArIFJCICsgRC1wYWQgVVAKLS0gKHRoZSBhY2hpZXZlbWVudHMgbGlzdCkgZG9lcyBub3Qgb3BlbiB0aGUgd2hlZWwgdG9vLg==',
        'ICAgIHdoZWVsX2tleSA9ICJCIiw=', 'ICAgIHdoZWVsX2tleSA9ICJVIiw=',
        'ICAgIHBhZF9idXR0b24gPSAiRFBBRF9MRUZUIiw=', 'ICAgIHBhZF9idXR0b24gPSAiUkIrRFBBRF9VUCIs',
        'ICAgICAgICBpZiB2ZXJzaW9uIDwgMiB0aGVu', 'ICAgICAgICBpZiBzYXZlZC53aGVlbF9rZXkgPT0gIkIiIHRoZW4KICAgICAgICAgICAgc2V0dGluZ3Mud2hlZWxfa2V5ID0gREVGQVVMVFMud2hlZWxfa2V5ICAgICAgIC0tIEIgaXMgbGFycCdzIGp1bXAgaW4gdGhpcyBzZXR1cAogICAgICAgIGVuZAogICAgICAgIGlmIHNhdmVkLnBhZF9idXR0b24gPT0gIkRQQURfTEVGVCIgdGhlbgogICAgICAgICAgICBzZXR0aW5ncy5wYWRfYnV0dG9uID0gREVGQVVMVFMucGFkX2J1dHRvbiAgICAgLS0gU2l4TSdzIHJhY2Ugam9pbiAvIEN1c3RvbSBSYWRpbydzIHNjcnViCiAgICAgICAgZW5kCiAgICAgICAgaWYgdmVyc2lvbiA8IDIgdGhlbg==',
        'bG9jYWwgZnVuY3Rpb24gcG9sbF9wYWRfZWRnZXMoKQ==', 'LS0gcGFkX2J1dHRvbiBtYXkgYmUgIk1PRCtCVVRUT04iIChNT0QgPSBSQiBvciBMQikuIFRoZSBjb21ibyBvcGVucyB0aGUgaG9sZDsgdGhlIGJ1dHRvbiBhbG9uZQotLSBrZWVwcyBpdCAodGhlIHNob3VsZGVyIGNhbiBiZSBsZXQgZ28pLiBUaGUgb3RoZXIgc2hvdWxkZXIgbXVzdCBiZSB1cCB3aGVuIGl0IHN0YXJ0cy4KbG9jYWwgY29tYm9fbGl2ZSA9IGZhbHNlCmxvY2FsIGZ1bmN0aW9uIHdoZWVsX3BhZF9kb3duKHNwZWM6IHN0cmluZyk6IGJvb2xlYW4KICAgIGxvY2FsIG1vZCwgYnRuID0gc3RyaW5nLm1hdGNoKHNwZWMsICJeKCV1KyklKyhbJXVfXSspJCIpCiAgICBpZiBub3QgbW9kIHRoZW4KICAgICAgICByZXR1cm4gcGFkX2Rvd24oc3BlYykKICAgIGVuZAogICAgaWYgbm90IHBhZF9kb3duKGJ0bikgdGhlbgogICAgICAgIGNvbWJvX2xpdmUgPSBmYWxzZQogICAgICAgIHJldHVybiBmYWxzZQogICAgZW5kCiAgICBpZiBjb21ib19saXZlIHRoZW4KICAgICAgICByZXR1cm4gdHJ1ZQogICAgZW5kCiAgICBsb2NhbCBvdGhlciA9IGlmIG1vZCA9PSAiUkIiIHRoZW4gIkxCIiBlbHNlaWYgbW9kID09ICJMQiIgdGhlbiAiUkIiIGVsc2UgbmlsCiAgICBpZiBwYWRfZG93bihtb2QpIGFuZCBub3QgKG90aGVyIGFuZCBwYWRfZG93bihvdGhlcikpIHRoZW4KICAgICAgICBjb21ib19saXZlID0gdHJ1ZQogICAgICAgIC0tIHRoZSBnYW1lJ3Mgb3duIHVzZSBvZiB0aGUgYnV0dG9uIChELXBhZCBVcCA9IHBob25lKSBpcyBoZWxkIG9mZiB3aGlsZSB0aGUgY29tYm8gaXMgZG93bgogICAgICAgIGlmIHZpc2UubmF0aXZlLmF2YWlsYWJsZSgpIHRoZW4KICAgICAgICAgICAgY2FsbCgiUEFEOjpESVNBQkxFX0NPTlRST0xfQUNUSU9OIiwgImkzMix1MzIsYi0+IiwgMCwgMHg0Q0Y4NzFEMCwgZmFsc2UpCiAgICAgICAgZW5kCiAgICAgICAgcmV0dXJuIHRydWUKICAgIGVuZAogICAgcmV0dXJuIGZhbHNlCmVuZAoKbG9jYWwgZnVuY3Rpb24gcGFkX2hpbnQoc3BlYzogc3RyaW5nKTogc3RyaW5nCiAgICByZXR1cm4gKHN0cmluZy5nc3ViKHN0cmluZy5nc3ViKHNwZWMsICJEUEFEXyIsICJELVBBRCAiKSwgIiUrIiwgIiArICIpKQplbmQKCmxvY2FsIGZ1bmN0aW9uIHBvbGxfcGFkX2VkZ2VzKCk=',
        'ICAgIGlmIGtleV9wcmVzc2VkKCJDT01NQSIpIG9yIGtleV9wcmVzc2VkKCJQQUdFVVAiKSBvciBwYWRfcHJlc3NlZCgiTEIiKSB0aGVu', 'ICAgIGlmIGtleV9wcmVzc2VkKCJDT01NQSIpIG9yIHBhZF9wcmVzc2VkKCJMQiIpIHRoZW4=',
        'ICAgIGlmIGtleV9wcmVzc2VkKCJQRVJJT0QiKSBvciBrZXlfcHJlc3NlZCgiUEFHRURPV04iKSBvciBwYWRfcHJlc3NlZCgiUkIiKSB0aGVu', 'ICAgIGlmIGtleV9wcmVzc2VkKCJQRVJJT0QiKSBvciBwYWRfcHJlc3NlZCgiUkIiKSB0aGVu',
        'ICAgIGxvY2FsIGRvd24gPSBrZXlfZG93bihzZXR0aW5ncy53aGVlbF9rZXkpIG9yIHBhZF9kb3duKHNldHRpbmdzLnBhZF9idXR0b24p', 'ICAgIGxvY2FsIGRvd24gPSBrZXlfZG93bihzZXR0aW5ncy53aGVlbF9rZXkpIG9yIHdoZWVsX3BhZF9kb3duKHNldHRpbmdzLnBhZF9idXR0b24p',
        'ICAgICAgICAgICAgb3Blbl93aGVlbCh0cnVlKQogICAgICAgICAgICB1aS5zbG90ID0gbmls', 'ICAgICAgICAgICAgb3Blbl93aGVlbCh0cnVlKQogICAgICAgICAgICBwb2xsX3BhZF9lZGdlcygpICAgLS0gdGhlIHNob3VsZGVyIGhlbGQgZm9yIHRoZSBjb21ibyBpcyBub3QgYSBwYWdlIGNoYW5nZQogICAgICAgICAgICB1aS5zbG90ID0gbmls',
        'ICAgICAgICAgICAgICAgIHRvYXN0KCJIb2xkICIgLi4gc2V0dGluZ3Mud2hlZWxfa2V5IC4uICIgdG8gb3BlbiB0aGUgZW1vdGUgd2hlZWwiKQ==', 'ICAgICAgICAgICAgICAgIHRvYXN0KCJIb2xkICIgLi4gc2V0dGluZ3Mud2hlZWxfa2V5IC4uICIgKG9yICIgLi4gcGFkX2hpbnQoc2V0dGluZ3MucGFkX2J1dHRvbikgLi4gIikgdG8gb3BlbiB0aGUgZW1vdGUgd2hlZWwiKQ=='
    )
    $dec = { param($x) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($x)) }
    $new = $t
    for ($i = 0; $i -lt $edits.Count; $i += 2) {
        $o = (& $dec $edits[$i]) -replace "`r?`n", $nl; $n = (& $dec $edits[$i + 1]) -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: its script changed, binds left as its own (B / D-pad Left): $(($o -split "`r?`n")[0].Trim())"
            if ($script:emotesInstalled) { [void]$bindNotes.Add('VI Emotes: this version''s script is new to the updater, so its own keys stay (B, D-pad Left; B is larp''s jump): change them in Insert > Extensions & Custom Menus > VI Emotes') }
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: emote wheel on U (B is larp''s jump, D-pad Left SixM''s and the radio''s), NPC sync on Y')
}

function Set-EmotesParty {
    # IgnitionSync's second VI Emotes patch (after Set-EmotesBinds), again after every update of it:
    #  - stopping: a quick press that only flashes the wheel (up to 0.6 s, was 0.18 s) still stops the
    #    emote; Space, Backspace and the pad's A / B / X (Cross / Circle / Square) always stop it. With a
    #    controller the stick only walks a walking emote, so before this only that quick tap stopped it.
    #  - party: nearby NPCs join when you dance (party_auto on, once), new ones keep joining and take
    #    the farthest dancers' places once it's full, and the street fills up more (pedestrian density
    #    x3, crowd_density in scripts\.data\vi_emotes.json) while people dance with you.
    #  - RB held: D-pad Up doesn't open the phone (the wheel was RB + D-pad Up; Set-EmotesCrowd moves it).
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('IgnitionSync party patch:') -or -not $t.Contains('IgnitionSync build:')) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    # pairs of (text in its script, what it becomes), base64 so they can sit inside the setup's own
    # copy of this file; the plain text is in DEV\VI-Emotes\vi_emotes.party-patch.txt
    $edits = @(
        'LS0gKHRoZSBhY2hpZXZlbWVudHMgbGlzdCkgZG9lcyBub3Qgb3BlbiB0aGUgd2hlZWwgdG9vLg==', 'LS0gKHRoZSBhY2hpZXZlbWVudHMgbGlzdCkgZG9lcyBub3Qgb3BlbiB0aGUgd2hlZWwgdG9vLgotLQotLSBJZ25pdGlvblN5bmMgcGFydHkgcGF0Y2g6IGEgcXVpY2sgcHJlc3MgKHVwIHRvIDAuNiBzKSB0aGF0IG9ubHkgZmxhc2hlcyB0aGUgd2hlZWwgc3RpbGwKLS0gc3RvcHMgdGhlIGVtb3RlOyBTUEFDRSwgQkFDS1NQQUNFIGFuZCB0aGUgcGFkJ3MgQSAvIEIgLyBYIChDcm9zcyAvIENpcmNsZSAvIFNxdWFyZSkgYWx3YXlzCi0tIHN0b3AgaXQsIHdhbGtpbmcgZW1vdGVzIHRvbyAobW92aW5nIG9ubHkgd2Fsa3MgdGhvc2UpOyBOUENzIG5lYXJieSBqb2luIGluIGJ5IHRoZW1zZWx2ZXMgd2hlbgotLSB5b3UgZGFuY2UgKHBhcnR5X2F1dG8gb24pLCBuZXcgb25lcyBrZWVwIGpvaW5pbmcgYW5kIHRha2UgdGhlIHBsYWNlIG9mIHRoZSBmYXJ0aGVzdCBkYW5jZXJzCi0tIG9uY2UgaXQgaXMgZnVsbCwgYW5kIHRoZSBzdHJlZXQgZmlsbHMgdXAgbW9yZSAoY3Jvd2RfZGVuc2l0eSkgd2hpbGUgcGVvcGxlIGRhbmNlIHdpdGggeW91Lg==',
        'bG9jYWwgSE9MRF9PUEVOX1MgPSAwLjE4', 'bG9jYWwgSE9MRF9PUEVOX1MgPSAwLjMwCmxvY2FsIFRBUF9NQVhfUyA9IDAuNjAgICAgICAgLS0gcmVsZWFzZWQgdGhpcyBzb29uIHdpdGggbm90aGluZyBwaWNrZWQ6IGEgdGFwIChzdG9wIC8gcmVwZWF0KQ==',
        'ICAgIGV4dHJhX3BhZ2VzID0gZmFsc2UsICAgICAtLSBhbHNvIHRoZSBHVEEgZGFuY2VzIGFuZCB0aGUgRm9ydG5pdGUtdHJhY2sgcGFnZXMgb2YgdGhlIGZpcnN0IHZlcnNpb25zCn0=', 'ICAgIGV4dHJhX3BhZ2VzID0gZmFsc2UsICAgICAtLSBhbHNvIHRoZSBHVEEgZGFuY2VzIGFuZCB0aGUgRm9ydG5pdGUtdHJhY2sgcGFnZXMgb2YgdGhlIGZpcnN0IHZlcnNpb25zCiAgICBjcm93ZF9kZW5zaXR5ID0gMy4wLCAgICAgLS0gSWduaXRpb25TeW5jOiBwZWRlc3RyaWFuIGRlbnNpdHkgd2hpbGUgcGVvcGxlIGRhbmNlIHdpdGggeW91ICgxID0gdGhlIGdhbWUncykKICAgIGlnbnN5bmNfcGFydHkgPSAwLCAgICAgICAtLSBJZ25pdGlvblN5bmM6IHBhcnR5X2F1dG8gc3dpdGNoZWQgb24gb25jZQp9',
        'ICAgIHNldHRpbmdzLm11c2ljX3ZvbHVtZSA9IG1hdGguY2xhbXAoc2V0dGluZ3MubXVzaWNfdm9sdW1lLCAwLjI1LCAyLjApCmVuZA==', 'ICAgIHNldHRpbmdzLm11c2ljX3ZvbHVtZSA9IG1hdGguY2xhbXAoc2V0dGluZ3MubXVzaWNfdm9sdW1lLCAwLjI1LCAyLjApCiAgICBzZXR0aW5ncy5jcm93ZF9kZW5zaXR5ID0gbWF0aC5jbGFtcChzZXR0aW5ncy5jcm93ZF9kZW5zaXR5LCAxLjAsIDUuMCkKICAgIGlmIHNldHRpbmdzLmlnbnN5bmNfcGFydHkgfj0gMSB0aGVuCiAgICAgICAgc2V0dGluZ3MucGFydHlfYXV0byA9IHRydWUgLS0gb25jZTsgc3dpdGNoaW5nIGl0IG9mZiBpbiB0aGUgbWVudSBzdGlja3MKICAgICAgICBzZXR0aW5ncy5pZ25zeW5jX3BhcnR5ID0gMQogICAgZW5kCmVuZA==',
        'ICAgIC0tIGZvcmdldCBndWVzdHMgdGhhdCBhcmUgZ29uZSwgZGllZCBvciBmZWxsIGZhciBiZWhpbmQgd2hpbGUgd2Fsa2luZwogICAgbG9jYWwga2VwdCA9IHt9', 'ICAgIC0tIGZvcmdldCBndWVzdHMgdGhhdCBhcmUgZ29uZSwgZGllZCBvciBmZWxsIGZhciBiZWhpbmQgd2hpbGUgd2Fsa2luZwogICAgbG9jYWwga2VwdCA9IHt9CiAgICBsb2NhbCBndWVzdF9kMjogeyBbc3RyaW5nXTogbnVtYmVyIH0gPSB7fQ==',
        'ICAgICAgICAgICAgICAgIGlmIGR4ICogZHggKyBkeSAqIGR5ICsgZHogKiBkeiA+IGRyb3BfcjIgdGhlbgogICAgICAgICAgICAgICAgICAgIHJlbGVhc2VfZ3Vlc3QoaCkKICAgICAgICAgICAgICAgICAgICBrZWVwID0gZmFsc2UKICAgICAgICAgICAgICAgIGVuZA==', 'ICAgICAgICAgICAgICAgIGxvY2FsIGQyID0gZHggKiBkeCArIGR5ICogZHkgKyBkeiAqIGR6CiAgICAgICAgICAgICAgICBndWVzdF9kMltoXSA9IGQyCiAgICAgICAgICAgICAgICBpZiBkMiA+IGRyb3BfcjIgdGhlbgogICAgICAgICAgICAgICAgICAgIHJlbGVhc2VfZ3Vlc3QoaCkKICAgICAgICAgICAgICAgICAgICBrZWVwID0gZmFsc2UKICAgICAgICAgICAgICAgIGVuZA==',
        'ICAgIGxvY2FsIGNhbmRpZGF0ZXMgPSBhbGxfd29ybGRfcGVkcyhwZWQsIHB4LCBweSA6OiBudW1iZXIsIHB6IDo6IG51bWJlcikKICAgIGZvciBfLCBoIGluIGlwYWlycyhjYW5kaWRhdGVzKSBkbwogICAgICAgIGlmICNndWVzdF9saXN0ID49IHNldHRpbmdzLnN5bmNfbWF4IHRoZW4KICAgICAgICAgICAgYnJlYWsKICAgICAgICBlbmQKICAgICAgICBpZiBoIH49IHBlZCBhbmQgbm90IGd1ZXN0c1toXSBhbmQgbm90IGZsYWcoIlBFRDo6SVNfUEVEX0FfUExBWUVSIiwgaCkgYW5kIGZsYWcoIlBFRDo6SVNfUEVEX0hVTUFOIiwgaCkgYW5kIG5vdCBmbGFnKCJFTlRJVFk6OklTX0VOVElUWV9BVFRBQ0hFRCIsIGgpIGFuZCBjYW5fZW1vdGUoaCkgdGhlbgogICAgICAgICAgICBsb2NhbCB4LCB5LCB6ID0gY29vcmRzKGgpCiAgICAgICAgICAgIGlmIHggdGhlbgogICAgICAgICAgICAgICAgbG9jYWwgZHgsIGR5LCBkeiA9IHggLSBweCwgKHkgOjogbnVtYmVyKSAtIHB5LCAoeiA6OiBudW1iZXIpIC0gKHB6IDo6IG51bWJlcikKICAgICAgICAgICAgICAgIGlmIGR4ICogZHggKyBkeSAqIGR5ICsgZHogKiBkeiA8PSByMiB0aGVu', 'ICAgIGxvY2FsIGNhbmRpZGF0ZXMgPSBhbGxfd29ybGRfcGVkcyhwZWQsIHB4LCBweSA6OiBudW1iZXIsIHB6IDo6IG51bWJlcikKICAgIC0tIGZ1bGw6IHRoZSBmYXJ0aGVzdCBkYW5jZXJzIG1ha2Ugcm9vbSBmb3IgcGVvcGxlIGF0IGxlc3MgdGhhbiB+NzAgJSBvZiB0aGVpciBkaXN0YW5jZSwgYSBmZXcKICAgIC0tIHBlciBwYXNzLCBzbyB0aGUgcGx1Z2luJ3MgNTEyIHBvc2Ugc2xvdHMgaGF2ZSB0aW1lIHRvIGZyZWUgdXAKICAgIGxvY2FsIGZhcjogeyBzdHJpbmcgfSA9IHt9CiAgICBsb2NhbCBzd2FwcyA9IDAKICAgIGlmICNndWVzdF9saXN0ID49IHNldHRpbmdzLnN5bmNfbWF4IHRoZW4KICAgICAgICBmb3IgXywgaCBpbiBpcGFpcnMoZ3Vlc3RfbGlzdCkgZG8KICAgICAgICAgICAgaWYgZ3Vlc3RfZDJbaF0gdGhlbgogICAgICAgICAgICAgICAgdGFibGUuaW5zZXJ0KGZhciwgaCkKICAgICAgICAgICAgZW5kCiAgICAgICAgZW5kCiAgICAgICAgdGFibGUuc29ydChmYXIsIGZ1bmN0aW9uKGEsIGIpCiAgICAgICAgICAgIHJldHVybiBndWVzdF9kMlthXSA+IGd1ZXN0X2QyW2JdCiAgICAgICAgZW5kKQogICAgZW5kCiAgICBmb3IgXywgaCBpbiBpcGFpcnMoY2FuZGlkYXRlcykgZG8KICAgICAgICBsb2NhbCBmdWxsID0gI2d1ZXN0X2xpc3QgPj0gc2V0dGluZ3Muc3luY19tYXgKICAgICAgICBpZiBmdWxsIGFuZCBzd2FwcyA+PSBtYXRoLm1pbig4LCAjZmFyKSB0aGVuCiAgICAgICAgICAgIGJyZWFrCiAgICAgICAgZW5kCiAgICAgICAgbG9jYWwgbmVhcl9lbm91Z2ggPSB0cnVlCiAgICAgICAgaWYgZnVsbCB0aGVuCiAgICAgICAgICAgIGxvY2FsIGN4LCBjeSwgY3ogPSBjb29yZHMoaCkKICAgICAgICAgICAgbmVhcl9lbm91Z2ggPSBmYWxzZQogICAgICAgICAgICBpZiBjeCBhbmQgbm90IGd1ZXN0c1toXSB0aGVuCiAgICAgICAgICAgICAgICBsb2NhbCBleCwgZXksIGV6ID0gY3ggLSBweCwgKGN5IDo6IG51bWJlcikgLSBweSwgKGN6IDo6IG51bWJlcikgLSAocHogOjogbnVtYmVyKQogICAgICAgICAgICAgICAgbmVhcl9lbm91Z2ggPSBleCAqIGV4ICsgZXkgKiBleSArIGV6ICogZXogPCBndWVzdF9kMltmYXJbc3dhcHMgKyAxXV0gKiAwLjUKICAgICAgICAgICAgZW5kCiAgICAgICAgZW5kCiAgICAgICAgaWYgbmVhcl9lbm91Z2ggYW5kIGggfj0gcGVkIGFuZCBub3QgZ3Vlc3RzW2hdIGFuZCBub3QgZmxhZygiUEVEOjpJU19QRURfQV9QTEFZRVIiLCBoKSBhbmQgZmxhZygiUEVEOjpJU19QRURfSFVNQU4iLCBoKSBhbmQgbm90IGZsYWcoIkVOVElUWTo6SVNfRU5USVRZX0FUVEFDSEVEIiwgaCkgYW5kIGNhbl9lbW90ZShoKSB0aGVuCiAgICAgICAgICAgIGlmIGZ1bGwgdGhlbgogICAgICAgICAgICAgICAgbG9jYWwgdmljdGltID0gZmFyW3N3YXBzICsgMV0KICAgICAgICAgICAgICAgIHN3YXBzICs9IDEKICAgICAgICAgICAgICAgIHJlbGVhc2VfZ3Vlc3QodmljdGltKQogICAgICAgICAgICAgICAgZ3Vlc3RzW3ZpY3RpbV0gPSBuaWwKICAgICAgICAgICAgICAgIGZvciBpLCBnIGluIGlwYWlycyhndWVzdF9saXN0KSBkbwogICAgICAgICAgICAgICAgICAgIGlmIGcgPT0gdmljdGltIHRoZW4KICAgICAgICAgICAgICAgICAgICAgICAgdGFibGUucmVtb3ZlKGd1ZXN0X2xpc3QsIGkpCiAgICAgICAgICAgICAgICAgICAgICAgIGJyZWFrCiAgICAgICAgICAgICAgICAgICAgZW5kCiAgICAgICAgICAgICAgICBlbmQKICAgICAgICAgICAgZW5kCiAgICAgICAgICAgIGxvY2FsIHgsIHksIHogPSBjb29yZHMoaCkKICAgICAgICAgICAgaWYgeCB0aGVuCiAgICAgICAgICAgICAgICBsb2NhbCBkeCwgZHksIGR6ID0geCAtIHB4LCAoeSA6OiBudW1iZXIpIC0gcHksICh6IDo6IG51bWJlcikgLSAocHogOjogbnVtYmVyKQogICAgICAgICAgICAgICAgaWYgZHggKiBkeCArIGR5ICogZHkgKyBkeiAqIGR6IDw9IHIyIHRoZW4=',
        'ICAgICAgICAgICAgaWYgZW1vdGUgdGhlbgogICAgICAgICAgICAgICAgd2Fsa19hc2tlZCA9IGZhbHNlCiAgICAgICAgICAgICAgICBlbnF1ZXVlKHsga2luZCA9ICJwbGF5IiwgZW1vdGUgPSBlbW90ZSB9KQogICAgICAgICAgICBlbmQKICAgICAgICBlbHNlaWYgbm90IHdoZWVsX2NhbmNlbGxlZCBhbmQgaG9sZF90IDwgSE9MRF9PUEVOX1MgdGhlbg==', 'ICAgICAgICAgICAgaWYgZW1vdGUgdGhlbgogICAgICAgICAgICAgICAgd2Fsa19hc2tlZCA9IGZhbHNlCiAgICAgICAgICAgICAgICBlbnF1ZXVlKHsga2luZCA9ICJwbGF5IiwgZW1vdGUgPSBlbW90ZSB9KQogICAgICAgICAgICBlbHNlaWYgY3VycmVudCBhbmQgbm90IHdoZWVsX2NhbmNlbGxlZCBhbmQgaG9sZF90IDwgVEFQX01BWF9TIHRoZW4KICAgICAgICAgICAgICAgIGVucXVldWUoeyBraW5kID0gInN0b3AiLCBldmVyeW9uZSA9IGZhbHNlIH0pCiAgICAgICAgICAgIGVuZAogICAgICAgIGVsc2VpZiBub3Qgd2hlZWxfY2FuY2VsbGVkIGFuZCBob2xkX3QgPCBIT0xEX09QRU5fUyB0aGVu',
        'ICAgIGlmIG5vdCBjdXJyZW50IHRoZW4KICAgICAgICB3YWxrX2Fza2VkID0gZmFsc2UKICAgIGVsc2VpZiBzZXR0aW5ncy5jYW5jZWxfb25fbW92ZSBhbmQgbm90IHVpLndoZWVsX29wZW4gdGhlbg==', 'ICAgIC0tIHRoZSBjb21ibydzIHNob3VsZGVyIGhlbGQ6IEQtcGFkIFVwIGRvZXMgbm90IG9wZW4gdGhlIHBob25lCiAgICBsb2NhbCBtb2QgPSBzdHJpbmcubWF0Y2goc2V0dGluZ3MucGFkX2J1dHRvbiwgIl4oJXUrKSUrIikKICAgIGlmIG1vZCBhbmQgdmlzZS5uYXRpdmUuYXZhaWxhYmxlKCkgYW5kIHBhZF9kb3duKG1vZCkgdGhlbgogICAgICAgIGNhbGwoIlBBRDo6RElTQUJMRV9DT05UUk9MX0FDVElPTiIsICJpMzIsdTMyLGItPiIsIDAsIDB4NENGODcxRDAsIGZhbHNlKQogICAgZW5kCgogICAgLS0gYWx3YXlzIHN0b3A6IFNQQUNFLCBCQUNLU1BBQ0UsIHBhZCBBIC8gQiAvIFgKICAgIGlmIGN1cnJlbnQgYW5kIG5vdCB1aS53aGVlbF9vcGVuIGFuZCBub3QgaG9sZF9kb3duIHRoZW4KICAgICAgICBsb2NhbCBxdWl0ID0ga2V5X3ByZXNzZWQoIlNQQUNFIikgb3Iga2V5X3ByZXNzZWQoIkJBQ0tTUEFDRSIpCiAgICAgICAgZm9yIF8sIGJ0biBpbiBpcGFpcnMoeyAiQSIsICJCIiwgIlgiIH0pIGRvCiAgICAgICAgICAgIGxvY2FsIGQgPSBwYWRfZG93bihidG4pCiAgICAgICAgICAgIGlmIGQgYW5kIG5vdCBzdG9wX3BhZF9wcmV2W2J0bl0gdGhlbgogICAgICAgICAgICAgICAgcXVpdCA9IHRydWUKICAgICAgICAgICAgZW5kCiAgICAgICAgICAgIHN0b3BfcGFkX3ByZXZbYnRuXSA9IGQKICAgICAgICBlbmQKICAgICAgICBpZiBxdWl0IHRoZW4KICAgICAgICAgICAgZW5xdWV1ZSh7IGtpbmQgPSAic3RvcCIsIGV2ZXJ5b25lID0gZmFsc2UgfSkKICAgICAgICBlbmQKICAgIGVsc2VpZiB1aS53aGVlbF9vcGVuIG9yIGhvbGRfZG93biB0aGVuCiAgICAgICAgLS0gYSBidXR0b24gaGVsZCB0aHJvdWdoIHRoZSB3aGVlbCAoQiBjYW5jZWxzIGl0KSBtdXN0IGJlIGxldCBnbyBiZWZvcmUgaXQgc3RvcHMgYW55dGhpbmcKICAgICAgICBzdG9wX3BhZF9wcmV2ID0geyBBID0gdHJ1ZSwgQiA9IHRydWUsIFggPSB0cnVlIH0KICAgIGVuZAoKICAgIGlmIG5vdCBjdXJyZW50IHRoZW4KICAgICAgICB3YWxrX2Fza2VkID0gZmFsc2UKICAgIGVsc2VpZiBzZXR0aW5ncy5jYW5jZWxfb25fbW92ZSBhbmQgbm90IHVpLndoZWVsX29wZW4gdGhlbg==',
        'bG9jYWwgZnVuY3Rpb24gYXNrX3N0b3AoKQ==', 'bG9jYWwgc3RvcF9wYWRfcHJldjogeyBbc3RyaW5nXTogYm9vbGVhbiB9ID0ge30KCmxvY2FsIGZ1bmN0aW9uIGFza19zdG9wKCk=',
        'ICAgIGxvY2FsIG90aGVyID0ga2V5X2Rvd24oIkEiKSBvciBrZXlfZG93bigiUyIpIG9yIGtleV9kb3duKCJEIikgb3Iga2V5X2Rvd24oIlNQQUNFIik=', 'ICAgIGxvY2FsIG90aGVyID0ga2V5X2Rvd24oIkEiKSBvciBrZXlfZG93bigiUyIpIG9yIGtleV9kb3duKCJEIik=',
        'ICAgIHJlY3J1aXRfdCArPSBzdGVwCiAgICBpZiByZWNydWl0X3QgPj0gMC43NSB0aGVu', 'ICAgIC0tIG1vcmUgcGVvcGxlIG9uIHRoZSBzdHJlZXQgd2hpbGUgdGhleSBkYW5jZSB3aXRoIHlvdQogICAgaWYgcGVkIGFuZCBzeW5jX2Vtb3RlIGFuZCAoY3VycmVudCBvciBzeW5jX29uKSBhbmQgc2V0dGluZ3MuY3Jvd2RfZGVuc2l0eSA+IDEuMCB0aGVuCiAgICAgICAgY2FsbCgiUEVEOjpTRVRfUEVEX0RFTlNJVFlfTVVMVElQTElFUl9USElTX0ZSQU1FIiwgImYzMi0+Iiwgc2V0dGluZ3MuY3Jvd2RfZGVuc2l0eSkKICAgICAgICBjYWxsKCJQRUQ6Ol9TRVRfV0FOREVSSU5HX1BFRF9ERU5TSVRZX01VTFRJUExJRVJfVEhJU19GUkFNRSIsICJmMzItPiIsIHNldHRpbmdzLmNyb3dkX2RlbnNpdHkpCiAgICBlbmQKICAgIHJlY3J1aXRfdCArPSBzdGVwCiAgICBpZiByZWNydWl0X3QgPj0gMC43NSB0aGVu'
    )
    $dec = { param($x) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($x)) }
    $new = $t
    for ($i = 0; $i -lt $edits.Count; $i += 2) {
        $o = (& $dec $edits[$i]) -replace "`r?`n", $nl; $n = (& $dec $edits[$i + 1]) -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: its script changed, party patch not applied: $(($o -split "`r?`n")[0].Trim())"
            if ($script:emotesInstalled) { [void]$bindNotes.Add('VI Emotes: this version''s script is new to the updater, so the stop and party fixes aren''t in it') }
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: Space, Backspace or the pad''s A / B / X stop an emote; nearby NPCs join when you dance, new ones keep joining')
}

function Set-EmotesCrowd {
    # IgnitionSync's third VI Emotes patch (after Set-EmotesParty), again after every update of it:
    #  - the controller's wheel is LB + X (L1 + Square), not RB + D-pad Up: D-pad Up is the game's
    #    phone. LB held keeps X from jumping; not in a vehicle (a car's radio wheel has its own X).
    #    A saved RB + D-pad Up moves over. LB + X is free: SixM's LB combos are on the D-pad, the
    #    radio's X only works on its wheel, and with RB also held (LB + RB + X) it doesn't open.
    #  - dancers stay dancing: the pose plugin drops a dancer without telling the script when the
    #    ped's skeleton changes (its detail level as you walk past) or its pose pass stops reaching it,
    #    and the game can end a built-in dance; each dancer gets its dance again in turn (about every 3 s,
    #    same clip and beat), a built-in-dance dancer tries the real dance again every 15 s.
    #  - people on a seat, towel or lounger (attached to it) can join; in or on a vehicle, or carried,
    #    they still can't. Every 15 s the VISE log says how many were left out and why.
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('IgnitionSync crowd patch:') -or -not $t.Contains('IgnitionSync party patch:')) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    # pairs of (text in its script, what it becomes), base64 so they can sit inside the setup's own
    # copy of this file; the plain text is in DEV\VI-Emotes\vi_emotes.crowd-patch.txt
    $edits = @(
        'LS0gICBDb250cm9sbGVyICAgICAgICAgIGhvbGQgUkIgKyBELXBhZCBVUCB0byBvcGVuIHRoZSB3aGVlbCAoUkIgY2FuIHRoZW4gYmUgbGV0IGdvKSwgcmlnaHQgc3RpY2sgYWltcywKLS0gICAgICAgICAgICAgICAgICAgICAgIExCIC8gUkIgKEwxIC8gUjEpIGNoYW5nZSBwYWdlLCBCIChDaXJjbGUpIGNhbmNlbHMsIFkgKFRyaWFuZ2xlKSB0b2dnbGVzIE5QQyBzeW5jLAotLSAgICAgICAgICAgICAgICAgICAgICAgcmVsZWFzZSBELXBhZCBVUCB0byBwbGF5OyB0YXAgUkIgKyBELXBhZCBVUCBzdG9wcyAvIHJlcGVhdHMgbGFzdCBlbW90ZQ==', 'LS0gICBDb250cm9sbGVyICAgICAgICAgIGhvbGQgTEIgKyBYIChMMSArIFNxdWFyZSkgdG8gb3BlbiB0aGUgd2hlZWwgKExCIGNhbiB0aGVuIGJlIGxldCBnbyksIHJpZ2h0IHN0aWNrCi0tICAgICAgICAgICAgICAgICAgICAgICBhaW1zLCBMQiAvIFJCIChMMSAvIFIxKSBjaGFuZ2UgcGFnZSwgQiAoQ2lyY2xlKSBjYW5jZWxzLCBZIChUcmlhbmdsZSkgdG9nZ2xlcyBOUEMKLS0gICAgICAgICAgICAgICAgICAgICAgIHN5bmMsIHJlbGVhc2UgWCB0byBwbGF5OyB0YXAgTEIgKyBYIHN0b3BzIC8gcmVwZWF0cyBsYXN0IGVtb3Rl',
        'LS0gb25jZSBpdCBpcyBmdWxsLCBhbmQgdGhlIHN0cmVldCBmaWxscyB1cCBtb3JlIChjcm93ZF9kZW5zaXR5KSB3aGlsZSBwZW9wbGUgZGFuY2Ugd2l0aCB5b3Uu', 'LS0gb25jZSBpdCBpcyBmdWxsLCBhbmQgdGhlIHN0cmVldCBmaWxscyB1cCBtb3JlIChjcm93ZF9kZW5zaXR5KSB3aGlsZSBwZW9wbGUgZGFuY2Ugd2l0aCB5b3UuCi0tCi0tIElnbml0aW9uU3luYyBjcm93ZCBwYXRjaDogdGhlIHBhZCdzIHdoZWVsIGlzIExCICsgWCAobm8gRC1wYWQsIHNvIHRoZSBwaG9uZSBuZXZlciBvcGVucyk7Ci0tIGRhbmNlcnMgdGhlIHBvc2UgcGx1Z2luIHNpbGVudGx5IGRyb3BzICh0aGVpciBza2VsZXRvbiBjaGFuZ2VzIGFzIHlvdSB3YWxrIHBhc3QpIGdldCB0aGVpcgotLSBkYW5jZSBhZ2FpbiB3aXRoaW4gYSBmZXcgc2Vjb25kcywgR1RBLWRhbmNlIGRhbmNlcnMgd2hvc2UgZGFuY2UgZW5kZWQgcmVzdGFydCBpdCwgYW5kIHBlb3BsZQotLSBzaXR0aW5nIG9uIHNlYXRzLCB0b3dlbHMgb3IgbG91bmdlcnMgY2FuIGpvaW4gdG9vLiBFdmVyeSAxNSBzIHRoZSBsb2cgc2F5cyB3aG8gd2FzIGxlZnQgb3V0Lg==',
        'ICAgIHBhZF9idXR0b24gPSAiUkIrRFBBRF9VUCIs', 'ICAgIHBhZF9idXR0b24gPSAiTEIrWCIs',
        'ICAgICAgICBpZiBzYXZlZC5wYWRfYnV0dG9uID09ICJEUEFEX0xFRlQiIHRoZW4KICAgICAgICAgICAgc2V0dGluZ3MucGFkX2J1dHRvbiA9IERFRkFVTFRTLnBhZF9idXR0b24gICAgIC0tIFNpeE0ncyByYWNlIGpvaW4gLyBDdXN0b20gUmFkaW8ncyBzY3J1YgogICAgICAgIGVuZA==', 'ICAgICAgICBpZiBzYXZlZC5wYWRfYnV0dG9uID09ICJEUEFEX0xFRlQiIHRoZW4KICAgICAgICAgICAgc2V0dGluZ3MucGFkX2J1dHRvbiA9IERFRkFVTFRTLnBhZF9idXR0b24gICAgIC0tIFNpeE0ncyByYWNlIGpvaW4gLyBDdXN0b20gUmFkaW8ncyBzY3J1YgogICAgICAgIGVuZAogICAgICAgIGlmIHNhdmVkLnBhZF9idXR0b24gPT0gIlJCK0RQQURfVVAiIHRoZW4KICAgICAgICAgICAgc2V0dGluZ3MucGFkX2J1dHRvbiA9IERFRkFVTFRTLnBhZF9idXR0b24gICAgIC0tIEQtcGFkIFVwIG9wZW5lZCB0aGUgcGhvbmUgdG9vCiAgICAgICAgZW5k',
        'bG9jYWwgY29tYm9fbGl2ZSA9IGZhbHNlCmxvY2FsIGZ1bmN0aW9uIHdoZWVsX3BhZF9kb3duKHNwZWM6IHN0cmluZyk6IGJvb2xlYW4=', 'bG9jYWwgY29tYm9fbGl2ZSA9IGZhbHNlCi0tIHRoZSBnYW1lJ3Mgb3duIGFjdGlvbiBvbiB0aGUgY29tYm8ncyBidXR0b24sIGhlbGQgb2ZmIHdoaWxlIHRoZSBjb21ibydzIHNob3VsZGVyIGlzIGRvd24KbG9jYWwgQ09NQk9fR0FNRV9BQ1RJT046IHsgW3N0cmluZ106IG51bWJlciB9ID0gewogICAgRFBBRF9VUCA9IDB4NENGODcxRDAsIC0tIHBob25lCiAgICBYID0gMHhEOUQwRTFDMCwgICAgICAgLS0ganVtcAogICAgWSA9IDB4Q0VGRDkyMjAsICAgICAgIC0tIGVudGVyIHZlaGljbGUKICAgIEIgPSAweEIyRjM3N0U4LCAgICAgICAtLSBtZWxlZQp9CmxvY2FsIGZ1bmN0aW9uIGhvbGRfb2ZmX2NvbWJvX2FjdGlvbihidG46IHN0cmluZykKICAgIGxvY2FsIGFjdGlvbiA9IENPTUJPX0dBTUVfQUNUSU9OW2J0bl0KICAgIGlmIGFjdGlvbiBhbmQgdmlzZS5uYXRpdmUuYXZhaWxhYmxlKCkgdGhlbgogICAgICAgIGNhbGwoIlBBRDo6RElTQUJMRV9DT05UUk9MX0FDVElPTiIsICJpMzIsdTMyLGItPiIsIDAsIGFjdGlvbiwgZmFsc2UpCiAgICBlbmQKZW5kCmxvY2FsIGZ1bmN0aW9uIHdoZWVsX3BhZF9kb3duKHNwZWM6IHN0cmluZyk6IGJvb2xlYW4=',
        'ICAgIGlmIHBhZF9kb3duKG1vZCkgYW5kIG5vdCAob3RoZXIgYW5kIHBhZF9kb3duKG90aGVyKSkgdGhlbgogICAgICAgIGNvbWJvX2xpdmUgPSB0cnVlCiAgICAgICAgLS0gdGhlIGdhbWUncyBvd24gdXNlIG9mIHRoZSBidXR0b24gKEQtcGFkIFVwID0gcGhvbmUpIGlzIGhlbGQgb2ZmIHdoaWxlIHRoZSBjb21ibyBpcyBkb3duCiAgICAgICAgaWYgdmlzZS5uYXRpdmUuYXZhaWxhYmxlKCkgdGhlbgogICAgICAgICAgICBjYWxsKCJQQUQ6OkRJU0FCTEVfQ09OVFJPTF9BQ1RJT04iLCAiaTMyLHUzMixiLT4iLCAwLCAweDRDRjg3MUQwLCBmYWxzZSkKICAgICAgICBlbmQKICAgICAgICByZXR1cm4gdHJ1ZQ==', 'ICAgIC0tIG5vdCBpbiBhIHZlaGljbGU6IG5vIGVtb3RlcyB0aGVyZSwgYW5kIGEgY2FyJ3MgcmFkaW8gd2hlZWwgaGFzIGl0cyBvd24gWAogICAgbG9jYWwgbWUgPSBwbGF5ZXJfcGVkKCkKICAgIGlmIHBhZF9kb3duKG1vZCkgYW5kIG5vdCAob3RoZXIgYW5kIHBhZF9kb3duKG90aGVyKSkgYW5kIG5vdCAobWUgYW5kIGluX3ZlaGljbGUobWUpKSB0aGVuCiAgICAgICAgY29tYm9fbGl2ZSA9IHRydWUKICAgICAgICBob2xkX29mZl9jb21ib19hY3Rpb24oYnRuKQogICAgICAgIHJldHVybiB0cnVl',
        'ICAgIC0tIHRoZSBjb21ibydzIHNob3VsZGVyIGhlbGQ6IEQtcGFkIFVwIGRvZXMgbm90IG9wZW4gdGhlIHBob25lCiAgICBsb2NhbCBtb2QgPSBzdHJpbmcubWF0Y2goc2V0dGluZ3MucGFkX2J1dHRvbiwgIl4oJXUrKSUrIikKICAgIGlmIG1vZCBhbmQgdmlzZS5uYXRpdmUuYXZhaWxhYmxlKCkgYW5kIHBhZF9kb3duKG1vZCkgdGhlbgogICAgICAgIGNhbGwoIlBBRDo6RElTQUJMRV9DT05UUk9MX0FDVElPTiIsICJpMzIsdTMyLGItPiIsIDAsIDB4NENGODcxRDAsIGZhbHNlKQogICAgZW5k', 'ICAgIC0tIHRoZSBjb21ibydzIHNob3VsZGVyIGhlbGQ6IGl0cyBidXR0b24gZG9lcyBub3QgZG8gaXRzIGdhbWUgYWN0aW9uIChMQiArIFggZG9lcyBub3QganVtcCkKICAgIGxvY2FsIG1vZCwgbW9kX2J0biA9IHN0cmluZy5tYXRjaChzZXR0aW5ncy5wYWRfYnV0dG9uLCAiXigldSspJSsoWyV1X10rKSQiKQogICAgaWYgbW9kIGFuZCBtb2RfYnRuIGFuZCAocGFkX2Rvd24obW9kKSBvciBjb21ib19saXZlKSB0aGVuCiAgICAgICAgaG9sZF9vZmZfY29tYm9fYWN0aW9uKG1vZF9idG4pCiAgICBlbmQ=',
        'bG9jYWwgcG9vbF9wZWRzOiB7IHN0cmluZyB9ID0ge30=', 'LS0gSWduaXRpb25TeW5jIGNyb3dkIHBhdGNoOiB3aG8gbWF5IGpvaW4uIFBlb3BsZSBvbiBhIHNlYXQsIHRvd2VsIG9yIGxvdW5nZXIgYXJlIGF0dGFjaGVkIHRvIGl0OgotLSB0aGV5IGpvaW4gKGFuZCBnZXQgb2ZmIGl0KTsgcGVvcGxlIGluIG9yIG9uIGEgdmVoaWNsZSwgb3IgY2FycmllZCwgZG9uJ3QuCmxvY2FsIGZ1bmN0aW9uIGpvaW5fb2soaDogc3RyaW5nLCBza2lwcGVkOiB7IFtzdHJpbmddOiBudW1iZXIgfSk6IGJvb2xlYW4KICAgIGxvY2FsIHdoeTogc3RyaW5nPyA9IG5pbAogICAgaWYgZmxhZygiUEVEOjpJU19QRURfQV9QTEFZRVIiLCBoKSB0aGVuCiAgICAgICAgd2h5ID0gInBsYXllcnMiCiAgICBlbHNlaWYgbm90IGZsYWcoIlBFRDo6SVNfUEVEX0hVTUFOIiwgaCkgdGhlbgogICAgICAgIHdoeSA9ICJhbmltYWxzIgogICAgZWxzZWlmIGluX3ZlaGljbGUoaCkgb3IgZmxhZygiRU5USVRZOjpJU19FTlRJVFlfQVRUQUNIRURfVE9fQU5ZX1ZFSElDTEUiLCBoKSB0aGVuCiAgICAgICAgd2h5ID0gImluIHZlaGljbGVzIgogICAgZWxzZWlmIGZsYWcoIkVOVElUWTo6SVNfRU5USVRZX0FUVEFDSEVEX1RPX0FOWV9QRUQiLCBoKSB0aGVuCiAgICAgICAgd2h5ID0gImNhcnJpZWQiCiAgICBlbHNlaWYgbm90IGNhbl9lbW90ZShoKSB0aGVuCiAgICAgICAgd2h5ID0gImZhbGxpbmcsIHN3aW1taW5nLCBjbGltYmluZyBvciBkZWFkIgogICAgZW5kCiAgICBpZiB3aHkgdGhlbgogICAgICAgIHNraXBwZWRbd2h5IDo6IHN0cmluZ10gPSAoc2tpcHBlZFt3aHkgOjogc3RyaW5nXSBvciAwKSArIDEKICAgICAgICByZXR1cm4gZmFsc2UKICAgIGVuZAogICAgcmV0dXJuIHRydWUKZW5kCgpsb2NhbCByZWZyZXNoX2kgPSAwCmxvY2FsIHJlY3J1aXRfcGFzcyA9IDAKCmxvY2FsIHBvb2xfcGVkczogeyBzdHJpbmcgfSA9IHt9',
        'ICAgICAgICBpZiBuZWFyX2Vub3VnaCBhbmQgaCB+PSBwZWQgYW5kIG5vdCBndWVzdHNbaF0gYW5kIG5vdCBmbGFnKCJQRUQ6OklTX1BFRF9BX1BMQVlFUiIsIGgpIGFuZCBmbGFnKCJQRUQ6OklTX1BFRF9IVU1BTiIsIGgpIGFuZCBub3QgZmxhZygiRU5USVRZOjpJU19FTlRJVFlfQVRUQUNIRUQiLCBoKSBhbmQgY2FuX2Vtb3RlKGgpIHRoZW4=', 'ICAgICAgICBpZiBuZWFyX2Vub3VnaCBhbmQgaCB+PSBwZWQgYW5kIG5vdCBndWVzdHNbaF0gYW5kIGpvaW5fb2soaCwgc2tpcHBlZCkgdGhlbg==',
        'ICAgIGxvY2FsIGNhbmRpZGF0ZXMgPSBhbGxfd29ybGRfcGVkcyhwZWQsIHB4LCBweSA6OiBudW1iZXIsIHB6IDo6IG51bWJlcikKICAgIC0tIGZ1bGw6', 'ICAgIGxvY2FsIGNhbmRpZGF0ZXMgPSBhbGxfd29ybGRfcGVkcyhwZWQsIHB4LCBweSA6OiBudW1iZXIsIHB6IDo6IG51bWJlcikKICAgIGxvY2FsIHNraXBwZWQ6IHsgW3N0cmluZ106IG51bWJlciB9ID0ge30KICAgIHJlY3J1aXRfcGFzcyArPSAxCiAgICAtLSBmdWxsOg==',
        'ICAgICAgICAgICAgICAgICAgICBjYWxsKCJQRUQ6OlNFVF9QRURfS0VFUF9UQVNLIiwgImgsYi0+IiwgaCwgdHJ1ZSkKICAgICAgICAgICAgICAgICAgICBjbGVhcl90YXNrcyhoLCB0cnVlKQogICAgICAgICAgICAgICAgICAgIGxldmVsX3VwcmlnaHQoaCkKICAgICAgICAgICAgICAgICAgICBsb2NhbCBvaywgcG9zZWQgPSBzdGFydF9vbl9ndWVzdChoLCBzeW5jX2Vtb3RlKQogICAgICAgICAgICAgICAgICAgIGlmIG9rIHRoZW4KICAgICAgICAgICAgICAgICAgICAgICAgZ3Vlc3RzW2hdID0geyBwb3NlZCA9IHBvc2VkLCByZXRyeV9wb3NlID0gZmFsc2UsIHJldHJpZWQgPSBmYWxzZSB9', 'ICAgICAgICAgICAgICAgICAgICBjYWxsKCJQRUQ6OlNFVF9QRURfS0VFUF9UQVNLIiwgImgsYi0+IiwgaCwgdHJ1ZSkKICAgICAgICAgICAgICAgICAgICBpZiBmbGFnKCJFTlRJVFk6OklTX0VOVElUWV9BVFRBQ0hFRCIsIGgpIHRoZW4KICAgICAgICAgICAgICAgICAgICAgICAgY2FsbCgiRU5USVRZOjpERVRBQ0hfRU5USVRZIiwgImgsYixiLT4iLCBoLCB0cnVlLCB0cnVlKSAtLSBvZmYgdGhlIHNlYXQgLyB0b3dlbAogICAgICAgICAgICAgICAgICAgIGVuZAogICAgICAgICAgICAgICAgICAgIGNsZWFyX3Rhc2tzKGgsIHRydWUpCiAgICAgICAgICAgICAgICAgICAgbGV2ZWxfdXByaWdodChoKQogICAgICAgICAgICAgICAgICAgIGxvY2FsIG9rLCBwb3NlZCA9IHN0YXJ0X29uX2d1ZXN0KGgsIHN5bmNfZW1vdGUpCiAgICAgICAgICAgICAgICAgICAgaWYgb2sgdGhlbgogICAgICAgICAgICAgICAgICAgICAgICBndWVzdHNbaF0gPSB7IHBvc2VkID0gcG9zZWQsIHJldHJ5X3Bvc2UgPSBmYWxzZSwgcmV0cmllZCA9IGZhbHNlLCBwYXNzID0gcmVjcnVpdF9wYXNzIH0=',
        'ICAgIHVpLnN5bmNfY291bnQgPSAjZ3Vlc3RfbGlzdAogICAgaWYgdWkuc3luY19jb3VudCB+PSBsYXN0X3N5bmNfbG9nZ2VkIHRoZW4=', 'ICAgIC0tIElnbml0aW9uU3luYyBjcm93ZCBwYXRjaDogdGhlIHBvc2UgcGx1Z2luIGRyb3BzIGEgZGFuY2VyIHdpdGhvdXQgdGVsbGluZyB0aGUgc2NyaXB0IHdoZW4gdGhlCiAgICAtLSBwZWQncyBza2VsZXRvbiBjaGFuZ2VzIChpdHMgZGV0YWlsIGxldmVsIGFzIHlvdSB3YWxrIHBhc3QpIG9yIHRoZSBwb3NlIHBhc3Mgc3RvcHMgcmVhY2hpbmcgaXQsCiAgICAtLSBhbmQgdGhlIGdhbWUgY2FuIGVuZCBhIEdUQSBkYW5jZTsgdGhleSB0aGVuIGp1c3Qgc3RhbmQgdGhlcmUuIEV2ZXJ5IGRhbmNlciBnZXRzIGl0cyBkYW5jZQogICAgLS0gYWdhaW4gaW4gdHVybiAoYWJvdXQgZXZlcnkgMyBzKTogc2FtZSBjbGlwIGFuZCBiZWF0LCBzbyBhIGRhbmNlciBzdGlsbCBkYW5jaW5nIGRvZXNuJ3QgY2hhbmdlLgogICAgbG9jYWwgbiA9ICNndWVzdF9saXN0CiAgICBpZiBuID4gMCBhbmQgc3luY19lbW90ZSB0aGVuCiAgICAgICAgbG9jYWwgcGVyID0gbWF0aC5taW4obiwgbWF0aC5tYXgoNDAsIG1hdGguY2VpbChuIC8gNCkpKQogICAgICAgIGZvciBfID0gMSwgcGVyIGRvCiAgICAgICAgICAgIHJlZnJlc2hfaSA9IHJlZnJlc2hfaSAlIG4gKyAxCiAgICAgICAgICAgIGxvY2FsIGggPSBndWVzdF9saXN0W3JlZnJlc2hfaV0KICAgICAgICAgICAgbG9jYWwgZyA9IGd1ZXN0c1toXQogICAgICAgICAgICBpZiBnIGFuZCBleGlzdHMoaCkgYW5kIHJlY3J1aXRfcGFzcyAtIChnLnBhc3Mgb3IgMCkgPj0gMyB0aGVuCiAgICAgICAgICAgICAgICBpZiBnLnBvc2VkIGFuZCBwb3NlX3VzYWJsZShzeW5jX2Vtb3RlKSB0aGVuCiAgICAgICAgICAgICAgICAgICAgaWYgbm90IGZsYWcoIlRBU0s6OklTX1BFRF9TVElMTCIsIGgpIHRoZW4KICAgICAgICAgICAgICAgICAgICAgICAgY2FsbCgiVEFTSzo6VEFTS19TVEFORF9TVElMTCIsICJoLGkzMi0+IiwgaCwgLTEpCiAgICAgICAgICAgICAgICAgICAgZW5kCiAgICAgICAgICAgICAgICAgICAgcG9zZV9wbGF5KGgsIHN5bmNfZW1vdGUucG9zZSwgeyBzeW5jID0gIjEiLCBrZWVwX3BoYXNlID0gIjEiIH0pCiAgICAgICAgICAgICAgICBlbHNlaWYgbm90IGcucG9zZWQgdGhlbgogICAgICAgICAgICAgICAgICAgIGlmIHBvc2VfdXNhYmxlKHN5bmNfZW1vdGUpIGFuZCByZWNydWl0X3Bhc3MgLSAoZy5wYXNzIG9yIDApID49IDIwIHRoZW4KICAgICAgICAgICAgICAgICAgICAgICAgLS0gYSBHVEEtZGFuY2UgZGFuY2VyIChubyBmdWxsIHNrZWxldG9uIHRoZW4pIHRyaWVzIHRoZSByZWFsIGRhbmNlIGFnYWluCiAgICAgICAgICAgICAgICAgICAgICAgIGcucGFzcyA9IHJlY3J1aXRfcGFzcwogICAgICAgICAgICAgICAgICAgICAgICBnLnJldHJpZWQgPSBmYWxzZQogICAgICAgICAgICAgICAgICAgICAgICBjbGVhcl90YXNrcyhoLCB0cnVlKQogICAgICAgICAgICAgICAgICAgICAgICBsb2NhbCBvaywgcG9zZWQgPSBzdGFydF9vbl9ndWVzdChoLCBzeW5jX2Vtb3RlKQogICAgICAgICAgICAgICAgICAgICAgICBpZiBvayB0aGVuCiAgICAgICAgICAgICAgICAgICAgICAgICAgICBnLnBvc2VkID0gcG9zZWQKICAgICAgICAgICAgICAgICAgICAgICAgZW5kCiAgICAgICAgICAgICAgICAgICAgZWxzZWlmIG5vdCBmbGFnKCJQRUQ6OklTX1BFRF9VU0lOR19BTllfU0NFTkFSSU8iLCBoKSB0aGVuCiAgICAgICAgICAgICAgICAgICAgICAgIGcucGFzcyA9IHJlY3J1aXRfcGFzcwogICAgICAgICAgICAgICAgICAgICAgICBjbGVhcl90YXNrcyhoLCB0cnVlKQogICAgICAgICAgICAgICAgICAgICAgICBzdGFydF9zY2VuYXJpbyhoLCBzeW5jX2Vtb3RlLmhhc2ggb3IgREVGQVVMVF9EQU5DRSkKICAgICAgICAgICAgICAgICAgICBlbmQKICAgICAgICAgICAgICAgIGVuZAogICAgICAgICAgICBlbmQKICAgICAgICBlbmQKICAgIGVuZAogICAgaWYgcmVjcnVpdF9wYXNzICUgMjAgPT0gMCB0aGVuCiAgICAgICAgbG9jYWwgcGFydHMgPSB7fQogICAgICAgIGZvciB3aHksIGNvdW50IGluIHBhaXJzKHNraXBwZWQpIGRvCiAgICAgICAgICAgIHRhYmxlLmluc2VydChwYXJ0cywgYHtjb3VudH0ge3doeX1gKQogICAgICAgIGVuZAogICAgICAgIGlmICNwYXJ0cyA+IDAgdGhlbgogICAgICAgICAgICB0YWJsZS5zb3J0KHBhcnRzKQogICAgICAgICAgICB2aXNlLmxvZyhUQUcgLi4gInN5bmM6IGxlZnQgb3V0ICIgLi4gdGFibGUuY29uY2F0KHBhcnRzLCAiLCAiKSkKICAgICAgICBlbmQKICAgIGVuZAogICAgdWkuc3luY19jb3VudCA9ICNndWVzdF9saXN0CiAgICBpZiB1aS5zeW5jX2NvdW50IH49IGxhc3Rfc3luY19sb2dnZWQgdGhlbg=='
    )
    $dec = { param($x) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($x)) }
    $new = $t
    for ($i = 0; $i -lt $edits.Count; $i += 2) {
        $o = (& $dec $edits[$i]) -replace "`r?`n", $nl; $n = (& $dec $edits[$i + 1]) -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: its script changed, crowd patch not applied: $(($o -split "`r?`n")[0].Trim())"
            if ($script:emotesInstalled) { [void]$bindNotes.Add('VI Emotes: this version''s script is new to the updater, so the LB + X wheel and the keep-dancing fix aren''t in it') }
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: controller wheel on LB + X (D-pad Up opened the phone); dancers keep dancing, people sitting join too')
}

function Set-EmotesPatch4 {
    # IgnitionSync's fourth VI Emotes patch (after Set-EmotesCrowd), again after every update of it:
    #  - the controller's wheel is RB + LT, tap X (R1 + L2 + Square), then RB alone keeps it open; let
    #    go of RB to play. LB + X took the gun out (LB is the game's weapon pick). Nothing else uses
    #    RB + LT + X: the radio's RB + X works only on its wheel (in a car, where this doesn't open),
    #    and with LB also held it doesn't open. RB + LT held keeps X from jumping. A saved LB + X or
    #    RB + D-pad Up moves over.
    #  - the pose plugin only poses people the game draws: someone joining off screen used to get one
    #    try that failed, then stayed on the built-in dance or stood. Now off screen they get the built-in dance
    #    and the real one once in view (a few seconds), retried sooner after fewer misses. Every 15 s
    #    the VISE log says how many dance which.
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('IgnitionSync patch 4:') -or -not $t.Contains('IgnitionSync crowd patch:')) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    # pairs of (text in its script, what it becomes), base64 so they can sit inside the setup's own
    # copy of this file; the plain text is in DEV\VI-Emotes\vi_emotes.patch4.txt
    $edits = @(
        'LS0gICBDb250cm9sbGVyICAgICAgICAgIGhvbGQgTEIgKyBYIChMMSArIFNxdWFyZSkgdG8gb3BlbiB0aGUgd2hlZWwgKExCIGNhbiB0aGVuIGJlIGxldCBnbyksIHJpZ2h0IHN0aWNrCi0tICAgICAgICAgICAgICAgICAgICAgICBhaW1zLCBMQiAvIFJCIChMMSAvIFIxKSBjaGFuZ2UgcGFnZSwgQiAoQ2lyY2xlKSBjYW5jZWxzLCBZIChUcmlhbmdsZSkgdG9nZ2xlcyBOUEMKLS0gICAgICAgICAgICAgICAgICAgICAgIHN5bmMsIHJlbGVhc2UgWCB0byBwbGF5OyB0YXAgTEIgKyBYIHN0b3BzIC8gcmVwZWF0cyBsYXN0IGVtb3Rl', 'LS0gICBDb250cm9sbGVyICAgICAgICAgIGhvbGQgUkIgKyBMVCBhbmQgdGFwIFggKFIxICsgTDIgKyBTcXVhcmUpLCBrZWVwIGhvbGRpbmcgUkI6IHRoZSB3aGVlbCBzdGF5cyBvcGVuCi0tICAgICAgICAgICAgICAgICAgICAgICB3aGlsZSBSQiBpcyBkb3duOyByaWdodCBzdGljayBhaW1zLCBMQiAoTDEpIGNoYW5nZXMgcGFnZSwgQiAoQ2lyY2xlKSBjYW5jZWxzLAotLSAgICAgICAgICAgICAgICAgICAgICAgWSAoVHJpYW5nbGUpIHRvZ2dsZXMgTlBDIHN5bmMsIGxldCBnbyBvZiBSQiB0byBwbGF5OyBhIHF1aWNrIFJCICsgTFQgKyBYIHN0b3BzIC8KLS0gICAgICAgICAgICAgICAgICAgICAgIHJlcGVhdHMgdGhlIGxhc3QgZW1vdGU=',
        'LS0gc2l0dGluZyBvbiBzZWF0cywgdG93ZWxzIG9yIGxvdW5nZXJzIGNhbiBqb2luIHRvby4gRXZlcnkgMTUgcyB0aGUgbG9nIHNheXMgd2hvIHdhcyBsZWZ0IG91dC4=', 'LS0gc2l0dGluZyBvbiBzZWF0cywgdG93ZWxzIG9yIGxvdW5nZXJzIGNhbiBqb2luIHRvby4gRXZlcnkgMTUgcyB0aGUgbG9nIHNheXMgd2hvIHdhcyBsZWZ0IG91dC4KLS0KLS0gSWduaXRpb25TeW5jIHBhdGNoIDQ6IHRoZSBwYWQncyB3aGVlbCBpcyBSQiArIExUICsgWCAoTEIgdG9vayB0aGUgZ3VuIG91dCkuIFRoZSBwb3NlIHBsdWdpbgotLSBjYW4gb25seSBwb3NlIHBlb3BsZSB0aGUgZ2FtZSBkcmF3czogc29tZW9uZSBqb2luaW5nIG9mZiBzY3JlZW4gZGFuY2VzIHRoZSBHVEEgZGFuY2UgYW5kCi0tIHN3aXRjaGVzIHRvIHRoZSByZWFsIG9uZSBhcyBzb29uIGFzIHRoZXkgY29tZSBpbnRvIHZpZXcgKGl0IHVzZWQgdG8gdHJ5IG9uY2UsIGZhaWwgYW5kIHN0YXkKLS0gb24gdGhlIEdUQSBkYW5jZSwgb3Igc3RhbmQgc3RpbGwpLiBUaGUgbG9nIHNheXMgZXZlcnkgMTUgcyBob3cgbWFueSBkbyB3aGljaC4=',
        'ICAgIHBhZF9idXR0b24gPSAiTEIrWCIs', 'ICAgIHBhZF9idXR0b24gPSAiUkIrTFQrWCIs',
        'ICAgICAgICBpZiBzYXZlZC5wYWRfYnV0dG9uID09ICJSQitEUEFEX1VQIiB0aGVu', 'ICAgICAgICBpZiBzYXZlZC5wYWRfYnV0dG9uID09ICJMQitYIiB0aGVuCiAgICAgICAgICAgIHNldHRpbmdzLnBhZF9idXR0b24gPSBERUZBVUxUUy5wYWRfYnV0dG9uICAgICAtLSBMQiB0b29rIHRoZSBndW4gb3V0CiAgICAgICAgZW5kCiAgICAgICAgaWYgc2F2ZWQucGFkX2J1dHRvbiA9PSAiUkIrRFBBRF9VUCIgdGhlbg==',
        'bG9jYWwgZnVuY3Rpb24gcGFkX2Rvd24obmFtZTogc3RyaW5nKTogYm9vbGVhbgo=', 'LS0gTFQgKEwyKTogWElucHV0IHRocm91Z2ggVklTRSwgYW55IG90aGVyIHBhZCB0aHJvdWdoIHRoZSBnYW1lJ3MgYWltIGFjdGlvbgpsb2NhbCBmdW5jdGlvbiB0cmlnZ2VyX2Rvd24oKTogYm9vbGVhbgogICAgbG9jYWwgb2ssIHIgPSBwY2FsbCh2aXNlLmlucHV0LnBhZF9pc19kb3duLCAiTFQiKQogICAgaWYgb2sgYW5kIHIgPT0gdHJ1ZSB0aGVuCiAgICAgICAgcmV0dXJuIHRydWUKICAgIGVuZAogICAgbG9jYWwgb2thLCB2ID0gcGNhbGwodmlzZS5pbnB1dC5wYWRfYXhpcywgIkxUIikKICAgIGlmIG9rYSBhbmQgdHlwZSh2KSA9PSAibnVtYmVyIiBhbmQgdiA+IDAuNCB0aGVuCiAgICAgICAgcmV0dXJuIHRydWUKICAgIGVuZAogICAgaWYgdmlzZS5uYXRpdmUuYXZhaWxhYmxlKCkgdGhlbgogICAgICAgIGxvY2FsIG9rYywgZG93biA9IGNhbGwoIlBBRDo6SVNfQ09OVFJPTF9QUkVTU0VEIiwgImkzMix1MzItPmIiLCAwLCAweEY4NEZBNzRGKQogICAgICAgIHJldHVybiBva2MgYW5kIGRvd24gPT0gdHJ1ZQogICAgZW5kCiAgICByZXR1cm4gZmFsc2UKZW5kCgpsb2NhbCBmdW5jdGlvbiBwYWRfZG93bihuYW1lOiBzdHJpbmcpOiBib29sZWFuCiAgICBpZiBuYW1lID09ICJMVCIgdGhlbgogICAgICAgIHJldHVybiB0cmlnZ2VyX2Rvd24oKQogICAgZW5kCg==',
        'bG9jYWwgZnVuY3Rpb24gd2hlZWxfcGFkX2Rvd24oc3BlYzogc3RyaW5nKTogYm9vbGVhbgogICAgbG9jYWwgbW9kLCBidG4gPSBzdHJpbmcubWF0Y2goc3BlYywgIl4oJXUrKSUrKFsldV9dKykkIikKICAgIGlmIG5vdCBtb2QgdGhlbgogICAgICAgIHJldHVybiBwYWRfZG93bihzcGVjKQogICAgZW5kCiAgICBpZiBub3QgcGFkX2Rvd24oYnRuKSB0aGVuCiAgICAgICAgY29tYm9fbGl2ZSA9IGZhbHNlCiAgICAgICAgcmV0dXJuIGZhbHNlCiAgICBlbmQKICAgIGlmIGNvbWJvX2xpdmUgdGhlbgogICAgICAgIHJldHVybiB0cnVlCiAgICBlbmQKICAgIGxvY2FsIG90aGVyID0gaWYgbW9kID09ICJSQiIgdGhlbiAiTEIiIGVsc2VpZiBtb2QgPT0gIkxCIiB0aGVuICJSQiIgZWxzZSBuaWwKICAgIC0tIG5vdCBpbiBhIHZlaGljbGU6IG5vIGVtb3RlcyB0aGVyZSwgYW5kIGEgY2FyJ3MgcmFkaW8gd2hlZWwgaGFzIGl0cyBvd24gWAogICAgbG9jYWwgbWUgPSBwbGF5ZXJfcGVkKCkKICAgIGlmIHBhZF9kb3duKG1vZCkgYW5kIG5vdCAob3RoZXIgYW5kIHBhZF9kb3duKG90aGVyKSkgYW5kIG5vdCAobWUgYW5kIGluX3ZlaGljbGUobWUpKSB0aGVuCiAgICAgICAgY29tYm9fbGl2ZSA9IHRydWUKICAgICAgICBob2xkX29mZl9jb21ib19hY3Rpb24oYnRuKQogICAgICAgIHJldHVybiB0cnVlCiAgICBlbmQKICAgIHJldHVybiBmYWxzZQplbmQ=', 'LS0gcGFkX2J1dHRvbiBpcyAiTU9EKy4uLitCVVRUT04iIChJZ25pdGlvblN5bmMgcGF0Y2ggNCk6IGl0IG9wZW5zIHdoZW4gZXZlcnkgTU9EIGlzIGRvd24gYW5kIEJVVFRPTiBpcwotLSBwcmVzc2VkLCB3aXRoIG5vIG90aGVyIHNob3VsZGVyIGRvd247IHRoZW4gdGhlIGZpcnN0IE1PRCAob3IgQlVUVE9OKSBhbG9uZSBrZWVwcyBpdCBvcGVuLgpsb2NhbCBmdW5jdGlvbiBjb21ib19wYXJ0cyhzcGVjOiBzdHJpbmcpOiAoeyBzdHJpbmcgfSwgc3RyaW5nKQogICAgbG9jYWwgcGFydHMgPSBzdHJpbmcuc3BsaXQoc3BlYywgIisiKQogICAgbG9jYWwgYnRuID0gdGFibGUucmVtb3ZlKHBhcnRzKSA6OiBzdHJpbmcKICAgIHJldHVybiBwYXJ0cywgYnRuCmVuZApsb2NhbCBmdW5jdGlvbiBjb21ib19tb2RzX2Rvd24obW9kczogeyBzdHJpbmcgfSk6IGJvb2xlYW4KICAgIGxvY2FsIHVzZXM6IHsgW3N0cmluZ106IGJvb2xlYW4gfSA9IHt9CiAgICBmb3IgXywgbSBpbiBpcGFpcnMobW9kcykgZG8KICAgICAgICB1c2VzW21dID0gdHJ1ZQogICAgICAgIGlmIG5vdCBwYWRfZG93bihtKSB0aGVuCiAgICAgICAgICAgIHJldHVybiBmYWxzZQogICAgICAgIGVuZAogICAgZW5kCiAgICBmb3IgXywgc2ggaW4gaXBhaXJzKHsgIkxCIiwgIlJCIiB9KSBkbwogICAgICAgIGlmIG5vdCB1c2VzW3NoXSBhbmQgcGFkX2Rvd24oc2gpIHRoZW4KICAgICAgICAgICAgcmV0dXJuIGZhbHNlCiAgICAgICAgZW5kCiAgICBlbmQKICAgIHJldHVybiB0cnVlCmVuZApsb2NhbCBmdW5jdGlvbiB3aGVlbF9wYWRfZG93bihzcGVjOiBzdHJpbmcpOiBib29sZWFuCiAgICBsb2NhbCBtb2RzLCBidG4gPSBjb21ib19wYXJ0cyhzcGVjKQogICAgaWYgI21vZHMgPT0gMCB0aGVuCiAgICAgICAgcmV0dXJuIHBhZF9kb3duKGJ0bikKICAgIGVuZAogICAgaWYgY29tYm9fbGl2ZSB0aGVuCiAgICAgICAgaWYgcGFkX2Rvd24obW9kc1sxXSkgb3IgcGFkX2Rvd24oYnRuKSB0aGVuCiAgICAgICAgICAgIHJldHVybiB0cnVlCiAgICAgICAgZW5kCiAgICAgICAgY29tYm9fbGl2ZSA9IGZhbHNlCiAgICAgICAgcmV0dXJuIGZhbHNlCiAgICBlbmQKICAgIGlmIG5vdCBwYWRfZG93bihidG4pIHRoZW4KICAgICAgICByZXR1cm4gZmFsc2UKICAgIGVuZAogICAgLS0gbm90IGluIGEgdmVoaWNsZTogbm8gZW1vdGVzIHRoZXJlLCBhbmQgYSBjYXIncyByYWRpbyB3aGVlbCBoYXMgaXRzIG93biBYCiAgICBsb2NhbCBtZSA9IHBsYXllcl9wZWQoKQogICAgaWYgY29tYm9fbW9kc19kb3duKG1vZHMpIGFuZCBub3QgKG1lIGFuZCBpbl92ZWhpY2xlKG1lKSkgdGhlbgogICAgICAgIGNvbWJvX2xpdmUgPSB0cnVlCiAgICAgICAgaG9sZF9vZmZfY29tYm9fYWN0aW9uKGJ0bikKICAgICAgICByZXR1cm4gdHJ1ZQogICAgZW5kCiAgICByZXR1cm4gZmFsc2UKZW5k',
        'ICAgIGxvY2FsIG1vZCwgbW9kX2J0biA9IHN0cmluZy5tYXRjaChzZXR0aW5ncy5wYWRfYnV0dG9uLCAiXigldSspJSsoWyV1X10rKSQiKQogICAgaWYgbW9kIGFuZCBtb2RfYnRuIGFuZCAocGFkX2Rvd24obW9kKSBvciBjb21ib19saXZlKSB0aGVuCiAgICAgICAgaG9sZF9vZmZfY29tYm9fYWN0aW9uKG1vZF9idG4pCiAgICBlbmQ=', 'ICAgIGxvY2FsIGNvbWJvX21vZHMsIGNvbWJvX2J0biA9IGNvbWJvX3BhcnRzKHNldHRpbmdzLnBhZF9idXR0b24pCiAgICBpZiAjY29tYm9fbW9kcyA+IDAgYW5kIChjb21ib19saXZlIG9yIGNvbWJvX21vZHNfZG93bihjb21ib19tb2RzKSkgdGhlbgogICAgICAgIGhvbGRfb2ZmX2NvbWJvX2FjdGlvbihjb21ib19idG4pCiAgICBlbmQ=',
        'bG9jYWwgZnVuY3Rpb24gc3RhcnRfb25fZ3Vlc3QoaDogc3RyaW5nLCBlbW90ZSk6IChib29sZWFuLCBib29sZWFuKQogICAgaWYgcG9zZV91c2FibGUoZW1vdGUpIHRoZW4=', 'bG9jYWwgZnVuY3Rpb24gb25fc2NyZWVuKGg6IHN0cmluZyk6IGJvb2xlYW4KICAgIGxvY2FsIG9rLCByID0gY2FsbCgiRU5USVRZOjpJU19FTlRJVFlfT05fU0NSRUVOIiwgImgtPmIiLCBoKQogICAgcmV0dXJuIG5vdCBvayBvciByID09IHRydWUgLS0gbm8gYW5zd2VyOiB0cnkgdGhlIHBvc2UgYW55d2F5CmVuZAoKbG9jYWwgZnVuY3Rpb24gc3RhcnRfb25fZ3Vlc3QoaDogc3RyaW5nLCBlbW90ZSk6IChib29sZWFuLCBib29sZWFuKQogICAgLS0gdGhlIHBsdWdpbiBvbmx5IHBvc2VzIGEgcGVkIHRoZSBnYW1lIGRyYXdzOiBvZmYgc2NyZWVuIGl0IGZhaWxzLCBzbyB0aGUgR1RBIGRhbmNlIHVudGlsIGl0IHNob3dzCiAgICBpZiBwb3NlX3VzYWJsZShlbW90ZSkgYW5kIG9uX3NjcmVlbihoKSB0aGVu',
        'ICAgICAgICAgICAgICAgIGlmIGcucG9zZWQgYW5kIHBvc2VfdXNhYmxlKHN5bmNfZW1vdGUpIHRoZW4KICAgICAgICAgICAgICAgICAgICBpZiBub3QgZmxhZygiVEFTSzo6SVNfUEVEX1NUSUxMIiwgaCkgdGhlbg==', 'ICAgICAgICAgICAgICAgIGlmIGcucG9zZWQgYW5kIHBvc2VfdXNhYmxlKHN5bmNfZW1vdGUpIGFuZCBvbl9zY3JlZW4oaCkgdGhlbgogICAgICAgICAgICAgICAgICAgIGlmIG5vdCBmbGFnKCJUQVNLOjpJU19QRURfU1RJTEwiLCBoKSB0aGVu',
        'ICAgICAgICAgICAgICAgIGVsc2VpZiBub3QgZy5wb3NlZCB0aGVuCiAgICAgICAgICAgICAgICAgICAgaWYgcG9zZV91c2FibGUoc3luY19lbW90ZSkgYW5kIHJlY3J1aXRfcGFzcyAtIChnLnBhc3Mgb3IgMCkgPj0gMjAgdGhlbgogICAgICAgICAgICAgICAgICAgICAgICAtLSBhIEdUQS1kYW5jZSBkYW5jZXIgKG5vIGZ1bGwgc2tlbGV0b24gdGhlbikgdHJpZXMgdGhlIHJlYWwgZGFuY2UgYWdhaW4=', 'ICAgICAgICAgICAgICAgIGVsc2VpZiBub3QgZy5wb3NlZCB0aGVuCiAgICAgICAgICAgICAgICAgICAgbG9jYWwgd2FpdCA9IG1hdGgubWluKDIwLCAyICogMiBeIG1hdGgubWluKGcuZmFpbHMgb3IgMCwgNCkpCiAgICAgICAgICAgICAgICAgICAgaWYgcG9zZV91c2FibGUoc3luY19lbW90ZSkgYW5kIHJlY3J1aXRfcGFzcyAtIChnLnBhc3Mgb3IgMCkgPj0gd2FpdCBhbmQgb25fc2NyZWVuKGgpIHRoZW4KICAgICAgICAgICAgICAgICAgICAgICAgLS0gYSBHVEEtZGFuY2UgZGFuY2VyIGluIHZpZXcgbm93IGdldHMgdGhlIHJlYWwgZGFuY2UgKHNvb25lciBhZnRlciBmZXdlciBtaXNzZXMp',
        'ICAgIGlmIGcgYW5kIGcucG9zZWQgYW5kIHN5bmNfZW1vdGUgdGhlbgogICAgICAgIHBvc2Vfc3RvcChoKQogICAgICAgIGcucG9zZWQgPSBmYWxzZQ==', 'ICAgIGlmIGcgYW5kIGcucG9zZWQgYW5kIHN5bmNfZW1vdGUgdGhlbgogICAgICAgIHBvc2Vfc3RvcChoKQogICAgICAgIGcucG9zZWQgPSBmYWxzZQogICAgICAgIGcuZmFpbHMgPSAoZy5mYWlscyBvciAwKSArIDEKICAgICAgICBnLnBhc3MgPSByZWNydWl0X3Bhc3M=',
        'ICAgIGlmIHJlY3J1aXRfcGFzcyAlIDIwID09IDAgdGhlbgogICAgICAgIGxvY2FsIHBhcnRzID0ge30=', 'ICAgIGlmIHJlY3J1aXRfcGFzcyAlIDIwID09IDAgYW5kICNndWVzdF9saXN0ID4gMCB0aGVuCiAgICAgICAgbG9jYWwgcmVhbCwgZ3RhID0gMCwgMAogICAgICAgIGZvciBfLCBoIGluIGlwYWlycyhndWVzdF9saXN0KSBkbwogICAgICAgICAgICBsb2NhbCBnID0gZ3Vlc3RzW2hdCiAgICAgICAgICAgIGlmIGcgYW5kIGcucG9zZWQgdGhlbgogICAgICAgICAgICAgICAgcmVhbCArPSAxCiAgICAgICAgICAgIGVsc2VpZiBnIHRoZW4KICAgICAgICAgICAgICAgIGd0YSArPSAxCiAgICAgICAgICAgIGVuZAogICAgICAgIGVuZAogICAgICAgIHZpc2UubG9nKFRBRyAuLiBgc3luYzogeyNndWVzdF9saXN0fSBkYW5jaW5nOiB7cmVhbH0gcmVhbCBkYW5jZSwge2d0YX0gR1RBIGRhbmNlIChvZmYgc2NyZWVuIG9yIG5vIGZ1bGwgc2tlbGV0b24geWV0KWApCiAgICBlbmQKICAgIGlmIHJlY3J1aXRfcGFzcyAlIDIwID09IDAgdGhlbgogICAgICAgIGxvY2FsIHBhcnRzID0ge30='
    )
    $dec = { param($x) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($x)) }
    $new = $t
    for ($i = 0; $i -lt $edits.Count; $i += 2) {
        $o = (& $dec $edits[$i]) -replace "`r?`n", $nl; $n = (& $dec $edits[$i + 1]) -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: its script changed, patch 4 not applied: $(($o -split "`r?`n")[0].Trim())"
            if ($script:emotesInstalled) { [void]$bindNotes.Add('VI Emotes: this version''s script is new to the updater, so the RB + LT + X wheel and the off-screen fix aren''t in it') }
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: controller wheel on RB + LT, tap X, keep holding RB (LB + X took the gun out); people joining off screen get the real dance once in view')
}

function Set-Emotes11 {
    # IgnitionSync's patch for VI Emotes 1.1 and later (1.1 reworked its script, so the four 1.0
    # patches no longer match; 1.1 itself now handles NPCs who sit, leave or join late). Again after
    # every update of it; a version whose script no longer matches is left as it is (noted).
    #  - binds: its B is larp's jump, its D-pad Left SixM's race join and the radio's scrub, Page Up /
    #    Down the radio's source keys. Wheel on U, or on the pad hold RB + X and hold D-pad Right
    #    (let go to play; a quick RB + X + D-pad Right stops / repeats). Not with LB held; RB + X held
    #    keeps X from jumping. SixM's ride loses its RB + D-pad Right (Set-SixmBinds; H stays). A
    #    saved B, D-pad Left, RB + D-pad Up, LB + X or RB + LT + X moves over; a button picked in its
    #    own menu (Wheel button) stays.
    #  - stopping: a quick press (up to 0.6 s) that only flashes the wheel stops the emote; Space,
    #    Backspace and the pad's A / B always stop it (the stick only walks a walking emote).
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('IgnitionSync 1.1 patch:') -or $t.Contains('IgnitionSync build:') -or -not $t.Contains('local SETTINGS_VERSION = ')) { return }
    if ([int]([regex]::Match($t, 'local SETTINGS_VERSION = (\d+)').Groups[1].Value) -lt 8) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    # pairs of (text in its script, what it becomes), base64 so they can sit inside the setup's own
    # copy of this file; the plain text is in DEV\VI-Emotes\vi_emotes.1.1-patch.txt
    $edits = @(
        'LS0gS2V5cyBhdm9pZCBWT0RLQSdzIG93biBrZXlib2FyZCBiaW5kaW5ncyBhbmQgdmlzZS1tbmsgKEkvSi9LL0wgdHVybiB0aGUgY2FtZXJhIHRoZXJlKS4=', 'LS0gS2V5cyBhdm9pZCBWT0RLQSdzIG93biBrZXlib2FyZCBiaW5kaW5ncyBhbmQgdmlzZS1tbmsgKEkvSi9LL0wgdHVybiB0aGUgY2FtZXJhIHRoZXJlKS4KLS0KLS0gSWduaXRpb25TeW5jIDEuMSBwYXRjaDogQiBpcyBsYXJwJ3MganVtcCBhbmQgRC1wYWQgTEVGVCBTaXhNJ3MgcmFjZSBqb2luIGFuZCBDdXN0b20gUmFkaW8ncwotLSBzY3J1YiwgUEFHRSBVUCAvIERPV04gc3dpdGNoIEN1c3RvbSBSYWRpbydzIHNvdXJjZTsgc28gaGVyZSB0aGUgd2hlZWwgaXMgaG9sZCBVLCBvciBvbiB0aGUgcGFkCi0tIGhvbGQgUkIgKyBYIChSMSArIFNxdWFyZSkgYW5kIGhvbGQgRC1wYWQgUklHSFQgKHRoZSB3aGVlbCBzdGF5cyBvcGVuIHdoaWxlIFJCIG9yIEQtcGFkIFJJR0hUIGlzCi0tIGRvd247IGxldCBnbyB0byBwbGF5OyBhIHF1aWNrIFJCICsgWCArIEQtcGFkIFJJR0hUIHN0b3BzIC8gcmVwZWF0cykuIE5vdCB3aXRoIExCIGhlbGQuIFJCICsgWAotLSBoZWxkIGtlZXBzIFggZnJvbSBqdW1waW5nLiBQQUdFIFVQIC8gRE9XTiBkb24ndCBjaGFuZ2UgcGFnZS4gQSBxdWljayBwcmVzcyB0aGF0Ci0tIG9ubHkgZmxhc2hlcyB0aGUgd2hlZWwgKHVwIHRvIDAuNiBzKSBzdGlsbCBzdG9wcyB0aGUgZW1vdGUsIGFuZCBTUEFDRSwgQkFDS1NQQUNFIGFuZCB0aGUgcGFkJ3MKLS0gQSAvIEIgKENyb3NzIC8gQ2lyY2xlKSBhbHdheXMgc3RvcCBpdCAodGhlIHN0aWNrIG9ubHkgd2Fsa3MgYSB3YWxraW5nIGVtb3RlKS4=',
        'bG9jYWwgSE9MRF9PUEVOX1MgPSAwLjE4', 'bG9jYWwgSE9MRF9PUEVOX1MgPSAwLjE4CmxvY2FsIFRBUF9NQVhfUyA9IDAuNjAgICAgICAgLS0gSWduaXRpb25TeW5jOiByZWxlYXNlZCB0aGlzIHNvb24gd2l0aCBub3RoaW5nIHBpY2tlZDogYSB0YXAgKHN0b3Ap',
        'ICAgIHdoZWVsX2tleSA9ICJCIiw=', 'ICAgIHdoZWVsX2tleSA9ICJVIiw=',
        'ICAgIHBhZF9idXR0b24gPSAiRFBBRF9MRUZUIiw=', 'ICAgIHBhZF9idXR0b24gPSAiUkIrWCtEUEFEX1JJR0hUIiw=',
        'ICAgIHNldHRpbmdzLnN5bmNfcmFkaXVzID0gbWF0aC5jbGFtcChtYXRoLmZsb29yKHNldHRpbmdzLnN5bmNfcmFkaXVzKSwgMTAsIDUwMCkKICAgIHNldHRpbmdzLnN5bmNfbWF4ID0gbWF0aC5jbGFtcChtYXRoLmZsb29yKHNldHRpbmdzLnN5bmNfbWF4KSwgMSwgNTAwKQ==', 'ICAgIC0tIElnbml0aW9uU3luYzogdGhlIHN0b2NrIGtleXMgYW5kIHRoZSBmaXJzdCBjb21ib3MgdHJpZWQgaGVyZSBjbGFzaCBpbiB0aGlzIHNldHVwCiAgICBpZiBzZXR0aW5ncy53aGVlbF9rZXkgPT0gIkIiIHRoZW4KICAgICAgICBzZXR0aW5ncy53aGVlbF9rZXkgPSBERUZBVUxUUy53aGVlbF9rZXkgICAgICAgICAgIC0tIGxhcnAncyBqdW1wCiAgICBlbmQKICAgIGxvY2FsIG9sZF9wYWQgPSBzZXR0aW5ncy5wYWRfYnV0dG9uCiAgICBpZiBvbGRfcGFkID09ICJEUEFEX0xFRlQiIG9yIG9sZF9wYWQgPT0gIlJCK0RQQURfVVAiIG9yIG9sZF9wYWQgPT0gIkxCK1giIG9yIG9sZF9wYWQgPT0gIlJCK0xUK1giIHRoZW4KICAgICAgICBzZXR0aW5ncy5wYWRfYnV0dG9uID0gREVGQVVMVFMucGFkX2J1dHRvbiAgICAgICAgIC0tIHJhY2Ugam9pbiAvIHBob25lIC8gZ3VuIC8gYWltCiAgICBlbmQKICAgIHNldHRpbmdzLnN5bmNfcmFkaXVzID0gbWF0aC5jbGFtcChtYXRoLmZsb29yKHNldHRpbmdzLnN5bmNfcmFkaXVzKSwgMTAsIDUwMCkKICAgIHNldHRpbmdzLnN5bmNfbWF4ID0gbWF0aC5jbGFtcChtYXRoLmZsb29yKHNldHRpbmdzLnN5bmNfbWF4KSwgMSwgNTAwKQ==',
        'ICAgIFkgPSAiWSAvIFRyaWFuZ2xlIiw=', 'ICAgIFkgPSAiWSAvIFRyaWFuZ2xlIiwKICAgIFsiUkIrWCtEUEFEX1JJR0hUIl0gPSAiUkIgKyBYICsgaG9sZCBELVBhZCBSaWdodCIs',
        'bG9jYWwgZnVuY3Rpb24gcGFkX2Rvd24obmFtZTogc3RyaW5nKTogYm9vbGVhbgogICAgbG9jYWwgb2ssIHIgPSBwY2FsbCh2aXNlLmlucHV0LnBhZF9pc19kb3duLCBuYW1lKQogICAgaWYgb2sgYW5kIHIgPT0gdHJ1ZSB0aGVuCiAgICAgICAgcmV0dXJuIHRydWUKICAgIGVuZA==', 'bG9jYWwgZnVuY3Rpb24gcGFkX2Rvd24obmFtZTogc3RyaW5nKTogYm9vbGVhbgogICAgbG9jYWwgb2ssIHIgPSBwY2FsbCh2aXNlLmlucHV0LnBhZF9pc19kb3duLCBuYW1lKQogICAgaWYgb2sgYW5kIHIgPT0gdHJ1ZSB0aGVuCiAgICAgICAgcmV0dXJuIHRydWUKICAgIGVuZAogICAgaWYgbmFtZSA9PSAiTFQiIHRoZW4KICAgICAgICAtLSBJZ25pdGlvblN5bmM6IGFueSBwYWQncyBMMiB0aHJvdWdoIHRoZSBnYW1lJ3MgYWltIGFjdGlvbgogICAgICAgIGxvY2FsIG9rYSwgdiA9IHBjYWxsKHZpc2UuaW5wdXQucGFkX2F4aXMsICJMVCIpCiAgICAgICAgaWYgb2thIGFuZCB0eXBlKHYpID09ICJudW1iZXIiIGFuZCB2ID4gMC40IHRoZW4KICAgICAgICAgICAgcmV0dXJuIHRydWUKICAgICAgICBlbmQKICAgICAgICBpZiB2aXNlLm5hdGl2ZS5hdmFpbGFibGUoKSB0aGVuCiAgICAgICAgICAgIGxvY2FsIG9rYywgZG93biA9IGNhbGwoIlBBRDo6SVNfQ09OVFJPTF9QUkVTU0VEIiwgImkzMix1MzItPmIiLCAwLCAweEY4NEZBNzRGKQogICAgICAgICAgICByZXR1cm4gb2tjIGFuZCBkb3duID09IHRydWUKICAgICAgICBlbmQKICAgICAgICByZXR1cm4gZmFsc2UKICAgIGVuZA==',
        'bG9jYWwgZnVuY3Rpb24gcG9sbF9wYWRfZWRnZXMoKQ==', 'LS0gSWduaXRpb25TeW5jOiBwYWRfYnV0dG9uIG1heSBiZSAiTU9EKy4uLitCVVRUT04iOiBpdCBvcGVucyB3aGVuIGV2ZXJ5IE1PRCBpcyBkb3duIGFuZCBCVVRUT04gaXMKLS0gcHJlc3NlZCB3aXRoIG5vIG90aGVyIHNob3VsZGVyIGRvd247IHRoZW4gdGhlIGZpcnN0IE1PRCAob3IgQlVUVE9OKSBhbG9uZSBrZWVwcyBpdCBvcGVuLgpsb2NhbCBjb21ib19saXZlID0gZmFsc2UKbG9jYWwgZnVuY3Rpb24gY29tYm9fcGFydHMoc3BlYzogc3RyaW5nKTogKHsgc3RyaW5nIH0sIHN0cmluZykKICAgIGxvY2FsIHBhcnRzID0gc3RyaW5nLnNwbGl0KHNwZWMsICIrIikKICAgIGxvY2FsIGJ0biA9IHRhYmxlLnJlbW92ZShwYXJ0cykgOjogc3RyaW5nCiAgICByZXR1cm4gcGFydHMsIGJ0bgplbmQKbG9jYWwgZnVuY3Rpb24gY29tYm9fbW9kc19kb3duKG1vZHM6IHsgc3RyaW5nIH0pOiBib29sZWFuCiAgICBsb2NhbCB1c2VzOiB7IFtzdHJpbmddOiBib29sZWFuIH0gPSB7fQogICAgZm9yIF8sIG0gaW4gaXBhaXJzKG1vZHMpIGRvCiAgICAgICAgdXNlc1ttXSA9IHRydWUKICAgICAgICBpZiBub3QgcGFkX2Rvd24obSkgdGhlbgogICAgICAgICAgICByZXR1cm4gZmFsc2UKICAgICAgICBlbmQKICAgIGVuZAogICAgZm9yIF8sIHNoIGluIGlwYWlycyh7ICJMQiIsICJSQiIgfSkgZG8KICAgICAgICBpZiBub3QgdXNlc1tzaF0gYW5kIHBhZF9kb3duKHNoKSB0aGVuCiAgICAgICAgICAgIHJldHVybiBmYWxzZQogICAgICAgIGVuZAogICAgZW5kCiAgICByZXR1cm4gdHJ1ZQplbmQKbG9jYWwgQ09NQk9fSE9MRF9PRkY6IHsgW3N0cmluZ106IG51bWJlciB9ID0gewogICAgWCA9IDB4RDlEMEUxQzAsICAtLSBqdW1wCiAgICBSQiA9IDB4REU3OTRFM0UsIC0tIGNvdmVyCiAgICBMQiA9IDB4QUM0QkQ0RjEsIC0tIHdlYXBvbiB3aGVlbAp9CmxvY2FsIGZ1bmN0aW9uIGhvbGRfb2ZmX2NvbWJvKG1vZHM6IHsgc3RyaW5nIH0sIGJ0bjogc3RyaW5nKQogICAgaWYgbm90IHZpc2UubmF0aXZlLmF2YWlsYWJsZSgpIHRoZW4KICAgICAgICByZXR1cm4KICAgIGVuZAogICAgZm9yIF8sIGIgaW4gaXBhaXJzKG1vZHMpIGRvCiAgICAgICAgaWYgQ09NQk9fSE9MRF9PRkZbYl0gdGhlbgogICAgICAgICAgICBjYWxsKCJQQUQ6OkRJU0FCTEVfQ09OVFJPTF9BQ1RJT04iLCAiaTMyLHUzMixiLT4iLCAwLCBDT01CT19IT0xEX09GRltiXSwgZmFsc2UpCiAgICAgICAgZW5kCiAgICBlbmQKICAgIGlmIENPTUJPX0hPTERfT0ZGW2J0bl0gdGhlbgogICAgICAgIGNhbGwoIlBBRDo6RElTQUJMRV9DT05UUk9MX0FDVElPTiIsICJpMzIsdTMyLGItPiIsIDAsIENPTUJPX0hPTERfT0ZGW2J0bl0sIGZhbHNlKQogICAgZW5kCiAgICBjYWxsKCJQQUQ6OkRJU0FCTEVfQ09OVFJPTF9BQ1RJT04iLCAiaTMyLHUzMixiLT4iLCAwLCAweDA3Q0UxRTYxLCBmYWxzZSkgLS0gYXR0YWNrCmVuZApsb2NhbCBmdW5jdGlvbiB3aGVlbF9wYWRfZG93bihzcGVjOiBzdHJpbmcpOiBib29sZWFuCiAgICBsb2NhbCBtb2RzLCBidG4gPSBjb21ib19wYXJ0cyhzcGVjKQogICAgaWYgI21vZHMgPT0gMCB0aGVuCiAgICAgICAgcmV0dXJuIHBhZF9kb3duKGJ0bikKICAgIGVuZAogICAgaWYgY29tYm9fbGl2ZSB0aGVuCiAgICAgICAgaWYgcGFkX2Rvd24obW9kc1sxXSkgb3IgcGFkX2Rvd24oYnRuKSB0aGVuCiAgICAgICAgICAgIHJldHVybiB0cnVlCiAgICAgICAgZW5kCiAgICAgICAgY29tYm9fbGl2ZSA9IGZhbHNlCiAgICAgICAgcmV0dXJuIGZhbHNlCiAgICBlbmQKICAgIGlmIG5vdCBjb21ib19tb2RzX2Rvd24obW9kcykgdGhlbgogICAgICAgIHJldHVybiBmYWxzZQogICAgZW5kCiAgICBob2xkX29mZl9jb21ibyhtb2RzLCBidG4pIC0tIFJCICsgWCBoZWxkOiBYIGRvZXNuJ3QganVtcAogICAgaWYgcGFkX2Rvd24oYnRuKSB0aGVuCiAgICAgICAgY29tYm9fbGl2ZSA9IHRydWUKICAgICAgICByZXR1cm4gdHJ1ZQogICAgZW5kCiAgICByZXR1cm4gZmFsc2UKZW5kCmxvY2FsIGZ1bmN0aW9uIHBhZF9oaW50KHNwZWM6IHN0cmluZyk6IHN0cmluZwogICAgcmV0dXJuIFBBRF9CVE5fTEFCRUxTW3NwZWNdIG9yIHNwZWMKZW5kCgpsb2NhbCBmdW5jdGlvbiBwb2xsX3BhZF9lZGdlcygp',
        'ICAgIGlmIGtleV9wcmVzc2VkKCJDT01NQSIpIG9yIGtleV9wcmVzc2VkKCJQQUdFVVAiKSBvciAoc2V0dGluZ3MucGFkX2J1dHRvbiB+PSAiTEIiIGFuZCBwYWRfcHJlc3NlZCgiTEIiKSkgdGhlbg==', 'ICAgIGlmIGtleV9wcmVzc2VkKCJDT01NQSIpIG9yIChzZXR0aW5ncy5wYWRfYnV0dG9uIH49ICJMQiIgYW5kIHBhZF9wcmVzc2VkKCJMQiIpKSB0aGVu',
        'ICAgIGlmIGtleV9wcmVzc2VkKCJQRVJJT0QiKSBvciBrZXlfcHJlc3NlZCgiUEFHRURPV04iKSBvciAoc2V0dGluZ3MucGFkX2J1dHRvbiB+PSAiUkIiIGFuZCBwYWRfcHJlc3NlZCgiUkIiKSkgdGhlbg==', 'ICAgIGlmIGtleV9wcmVzc2VkKCJQRVJJT0QiKSBvciAoc2V0dGluZ3MucGFkX2J1dHRvbiB+PSAiUkIiIGFuZCBub3QgY29tYm9fbGl2ZSBhbmQgcGFkX3ByZXNzZWQoIlJCIikpIHRoZW4=',
        'bG9jYWwgZnVuY3Rpb24gYXNrX3N0b3AoKQ==', 'bG9jYWwgc3RvcF9wYWRfcHJldjogeyBbc3RyaW5nXTogYm9vbGVhbiB9ID0ge30KCmxvY2FsIGZ1bmN0aW9uIGFza19zdG9wKCk=',
        'ICAgIGxvY2FsIG90aGVyID0ga2V5X2Rvd24oIkEiKSBvciBrZXlfZG93bigiUyIpIG9yIGtleV9kb3duKCJEIikgb3Iga2V5X2Rvd24oIlNQQUNFIik=', 'ICAgIGxvY2FsIG90aGVyID0ga2V5X2Rvd24oIkEiKSBvciBrZXlfZG93bigiUyIpIG9yIGtleV9kb3duKCJEIik=',
        'ICAgICAgICBsb2NhbCBkb3duID0ga2V5X2Rvd24oc2V0dGluZ3Mud2hlZWxfa2V5KSBvciBwYWRfZG93bihzZXR0aW5ncy5wYWRfYnV0dG9uKQ==', 'ICAgICAgICBsb2NhbCBkb3duID0ga2V5X2Rvd24oc2V0dGluZ3Mud2hlZWxfa2V5KSBvciB3aGVlbF9wYWRfZG93bihzZXR0aW5ncy5wYWRfYnV0dG9uKQ==',
        'ICAgICAgICAgICAgICAgIGlmIGVtb3RlIHRoZW4KICAgICAgICAgICAgICAgICAgICB3YWxrX2Fza2VkID0gZmFsc2UKICAgICAgICAgICAgICAgICAgICBlbnF1ZXVlKHsga2luZCA9ICJwbGF5IiwgZW1vdGUgPSBlbW90ZSB9KQogICAgICAgICAgICAgICAgZW5kCiAgICAgICAgICAgIGVsc2VpZiBub3Qgd2hlZWxfY2FuY2VsbGVkIGFuZCBob2xkX3QgPCBIT0xEX09QRU5fUyB0aGVu', 'ICAgICAgICAgICAgICAgIGlmIGVtb3RlIHRoZW4KICAgICAgICAgICAgICAgICAgICB3YWxrX2Fza2VkID0gZmFsc2UKICAgICAgICAgICAgICAgICAgICBlbnF1ZXVlKHsga2luZCA9ICJwbGF5IiwgZW1vdGUgPSBlbW90ZSB9KQogICAgICAgICAgICAgICAgZWxzZWlmIGN1cnJlbnQgYW5kIG5vdCB3aGVlbF9jYW5jZWxsZWQgYW5kIGhvbGRfdCA8IFRBUF9NQVhfUyB0aGVuCiAgICAgICAgICAgICAgICAgICAgZW5xdWV1ZSh7IGtpbmQgPSAic3RvcCIsIGV2ZXJ5b25lID0gZmFsc2UgfSkKICAgICAgICAgICAgICAgIGVuZAogICAgICAgICAgICBlbHNlaWYgbm90IHdoZWVsX2NhbmNlbGxlZCBhbmQgaG9sZF90IDwgSE9MRF9PUEVOX1MgdGhlbg==',
        'ICAgICAgICAgICAgICAgICAgICB0b2FzdCgiSG9sZCAiIC4uIHNldHRpbmdzLndoZWVsX2tleSAuLiAiIHRvIG9wZW4gdGhlIGVtb3RlIHdoZWVsIik=', 'ICAgICAgICAgICAgICAgICAgICB0b2FzdCgiSG9sZCAiIC4uIHNldHRpbmdzLndoZWVsX2tleSAuLiAiIChvciAiIC4uIHBhZF9oaW50KHNldHRpbmdzLnBhZF9idXR0b24pIC4uICIpIHRvIG9wZW4gdGhlIGVtb3RlIHdoZWVsIik=',
        'ICAgIGlmIG5vdCBjdXJyZW50IHRoZW4KICAgICAgICB3YWxrX2Fza2VkID0gZmFsc2UKICAgIGVsc2VpZiBzZXR0aW5ncy5jYW5jZWxfb25fbW92ZSBhbmQgbm90IHVpLndoZWVsX29wZW4gdGhlbg==', 'ICAgIC0tIElnbml0aW9uU3luYzogYWx3YXlzIHN0b3A6IFNQQUNFLCBCQUNLU1BBQ0UsIHBhZCBBIC8gQgogICAgaWYgY3VycmVudCBhbmQgbm90IHVpLndoZWVsX29wZW4gYW5kIG5vdCBob2xkX2Rvd24gdGhlbgogICAgICAgIGxvY2FsIHF1aXQgPSBrZXlfcHJlc3NlZCgiU1BBQ0UiKSBvciBrZXlfcHJlc3NlZCgiQkFDS1NQQUNFIikKICAgICAgICBmb3IgXywgYnRuIGluIGlwYWlycyh7ICJBIiwgIkIiIH0pIGRvCiAgICAgICAgICAgIGxvY2FsIGQgPSBwYWRfZG93bihidG4pCiAgICAgICAgICAgIGlmIGQgYW5kIG5vdCBzdG9wX3BhZF9wcmV2W2J0bl0gdGhlbgogICAgICAgICAgICAgICAgcXVpdCA9IHRydWUKICAgICAgICAgICAgZW5kCiAgICAgICAgICAgIHN0b3BfcGFkX3ByZXZbYnRuXSA9IGQKICAgICAgICBlbmQKICAgICAgICBpZiBxdWl0IHRoZW4KICAgICAgICAgICAgZW5xdWV1ZSh7IGtpbmQgPSAic3RvcCIsIGV2ZXJ5b25lID0gZmFsc2UgfSkKICAgICAgICBlbmQKICAgIGVsc2VpZiB1aS53aGVlbF9vcGVuIG9yIGhvbGRfZG93biB0aGVuCiAgICAgICAgLS0gYSBidXR0b24gaGVsZCB0aHJvdWdoIHRoZSB3aGVlbCAoQiBjYW5jZWxzIGl0KSBtdXN0IGJlIGxldCBnbyBiZWZvcmUgaXQgc3RvcHMgYW55dGhpbmcKICAgICAgICBzdG9wX3BhZF9wcmV2ID0geyBBID0gdHJ1ZSwgQiA9IHRydWUgfQogICAgZW5kCgogICAgaWYgbm90IGN1cnJlbnQgdGhlbgogICAgICAgIHdhbGtfYXNrZWQgPSBmYWxzZQogICAgZWxzZWlmIHNldHRpbmdzLmNhbmNlbF9vbl9tb3ZlIGFuZCBub3QgdWkud2hlZWxfb3BlbiB0aGVu'
    )
    # VI Emotes 1.2 reworded a few of the lines above (page buttons by pad_page_mode, the tap that stops
    # is its own quick_tap option, no "Hold ..." toast): those edits have a 1.2 form, or are left out
    $alt = @{
        8  = @('    if key_pressed("COMMA") or key_pressed("PAGEUP") or (settings.pad_button ~= pad_prev_btn and pad_pressed(pad_prev_btn)) then',
               '    if key_pressed("COMMA") or (settings.pad_button ~= pad_prev_btn and not combo_live and pad_pressed(pad_prev_btn)) then')
        9  = @('    if key_pressed("PERIOD") or key_pressed("PAGEDOWN") or (settings.pad_button ~= pad_next_btn and pad_pressed(pad_next_btn)) then',
               '    if key_pressed("PERIOD") or (settings.pad_button ~= pad_next_btn and not combo_live and pad_pressed(pad_next_btn)) then')
        13 = @("                if emote then`n                    walk_asked = false`n                    enqueue({ kind = `"play`", emote = emote })`n                end`n            elseif not wheel_cancelled and hold_t < HOLD_OPEN_S and settings.quick_tap then",
               "                if emote then`n                    walk_asked = false`n                    enqueue({ kind = `"play`", emote = emote })`n                elseif current and not wheel_cancelled and hold_t < TAP_MAX_S then`n                    enqueue({ kind = `"stop`", everyone = false })`n                end`n            elseif not wheel_cancelled and hold_t < HOLD_OPEN_S and settings.quick_tap then")
        14 = $null
    }
    $dec = { param($x) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($x)) }
    $new = $t
    for ($i = 0; $i -lt $edits.Count; $i += 2) {
        $o = (& $dec $edits[$i]) -replace "`r?`n", $nl; $n = (& $dec $edits[$i + 1]) -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -and $alt.ContainsKey($i / 2)) {
            $a = $alt[$i / 2]
            if ($null -eq $a) { continue }
            $o = $a[0] -replace "`r?`n", $nl; $n = $a[1] -replace "`r?`n", $nl
            $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        }
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: its script changed, 1.1 patch not applied: $(($o -split "`r?`n")[0].Trim())"
            [void]$bindNotes.Add('VI Emotes: this version''s script is new to the updater, so its own keys stay (B, D-pad Left; B is larp''s jump): pick others in Insert > Extensions & Custom Menus > VI Emotes')
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: emote wheel on U, or RB + X + hold D-pad Right; Space, Backspace or pad A / B stop an emote')
}

function Set-EmotesWheelRtB {
    # Q6: the pad's emote wheel is LT + B (L2 + Circle), then hold D-pad Left (Jared's pick; it was
    # RB + X + D-pad Right, then RT + B for a moment). Goes on top of Set-Emotes11, again after every
    # update; a saved earlier combo moves over, a button picked in its own menu stays. While LT + B are
    # down, B doesn't jump, melee or reload and the gun doesn't fire. LB / RB always change the page
    # while the wheel is open (the combo uses no bumper).
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('Q6 wheel patch: LT + B') -or $t.Contains('Q6 wheel patch: LT + Y') -or -not $t.Contains('IgnitionSync 1.1 patch:')) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    $hold = "    call(`"PAD::DISABLE_CONTROL_ACTION`", `"i32,u32,b->`", 0, 0x07CE1E61, false) -- attack`n    if btn == `"B`" or table.find(mods, `"B`") then`n        call(`"PAD::DISABLE_CONTROL_ACTION`", `"i32,u32,b->`", 0, 0xD9D0E1C0, false) -- jump (larp's B)`n        call(`"PAD::DISABLE_CONTROL_ACTION`", `"i32,u32,b->`", 0, 0xE30CD707, false) -- reload`n    end"
    $head = "-- Q6 wheel patch: LT + B (L2 + Circle), then hold D-pad LEFT opens the wheel on the pad instead`n-- (it stays open while LT or D-pad LEFT is down; let go to play; LB / RB change page). LT + B held:`n-- B doesn't jump and the gun doesn't fire.`n"
    if ($t.Contains('Q6 wheel patch: RT + B')) {
        # the RT + B version of this patch: moved to LT + B
        $edits = @(
            @("-- Q6 wheel patch: RT + B (R2 + Circle), then hold D-pad LEFT opens the wheel on the pad instead`n-- (it stays open while RT or D-pad LEFT is down; let go to play). RT + B held: B doesn't jump`n-- and RT doesn't fire.`n", $head),
            @('    pad_button = "RT+B+DPAD_LEFT",', '    pad_button = "LT+B+DPAD_LEFT",'),
            @('    ["RT+B+DPAD_LEFT"] = "RT + B + hold D-Pad Left",', "    [`"RT+B+DPAD_LEFT`"] = `"RT + B + hold D-Pad Left`",`n    [`"LT+B+DPAD_LEFT`"] = `"LT + B + hold D-Pad Left`","),
            @('or old_pad == "RB+X+DPAD_RIGHT" then', 'or old_pad == "RB+X+DPAD_RIGHT" or old_pad == "RT+B+DPAD_LEFT" then'),
            @("    B = 0xB2F377E8,  -- melee`n", "    B = 0xB2F377E8,  -- melee`n    LT = 0xF84FA74F, -- aim`n")
        )
    } else {
        $edits = @(
            @("-- VISE menu: Insert > Extensions & Custom Menus > VI Emotes.", ($head + "-- VISE menu: Insert > Extensions & Custom Menus > VI Emotes.")),
            @('    pad_button = "RB+X+DPAD_RIGHT",', '    pad_button = "LT+B+DPAD_LEFT",'),
            @('    ["RB+X+DPAD_RIGHT"] = "RB + X + hold D-Pad Right",', "    [`"RB+X+DPAD_RIGHT`"] = `"RB + X + hold D-Pad Right`",`n    [`"LT+B+DPAD_LEFT`"] = `"LT + B + hold D-Pad Left`","),
            @('or old_pad == "RB+LT+X" then', 'or old_pad == "RB+LT+X" or old_pad == "RB+X+DPAD_RIGHT" or old_pad == "RT+B+DPAD_LEFT" then'),
            @("    X = 0xD9D0E1C0,  -- jump`n", "    X = 0xD9D0E1C0,  -- jump`n    B = 0xB2F377E8,  -- melee`n    LT = 0xF84FA74F, -- aim`n"),
            @('    call("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, 0x07CE1E61, false) -- attack', $hold)
        )
    }
    $new = $t
    foreach ($e in $edits) {
        $o = $e[0] -replace "`r?`n", $nl; $n = $e[1] -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: LT + B wheel patch not applied (script changed): $(($o -split "`r?`n")[0].Trim())"
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    # the bumpers change page while the wheel is open (the RB + X combo held RB, so they were kept off then)
    $new = $new.Replace(' and not combo_live and pad_pressed(', ' and pad_pressed(')
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: controller wheel on LT + B + hold D-pad Left; LB / RB change page')
}

function Set-EmotesWheelLtY {
    # Q6: the pad's emote wheel is LT + Y (L2 + Triangle), then hold D-pad Left (Jared's final pick).
    # Goes on top of Set-EmotesWheelRtB (LT + B), again after every update; a saved LT + B moves over.
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('Q6 wheel patch: LT + Y') -or -not $t.Contains('Q6 wheel patch: LT + B')) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    $edits = @(
        @("-- Q6 wheel patch: LT + B (L2 + Circle), then hold D-pad LEFT opens the wheel on the pad instead`n-- (it stays open while LT or D-pad LEFT is down; let go to play; LB / RB change page). LT + B held:`n-- B doesn't jump and the gun doesn't fire.`n",
          "-- Q6 wheel patch: LT + Y (L2 + Triangle), then hold D-pad LEFT opens the wheel on the pad instead`n-- (it stays open while LT or D-pad LEFT is down; let go to play; LB / RB change page). LT + Y held:`n-- the gun doesn't fire.`n"),
        @('    pad_button = "LT+B+DPAD_LEFT",', '    pad_button = "LT+Y+DPAD_LEFT",'),
        @('    ["LT+B+DPAD_LEFT"] = "LT + B + hold D-Pad Left",', "    [`"LT+B+DPAD_LEFT`"] = `"LT + B + hold D-Pad Left`",`n    [`"LT+Y+DPAD_LEFT`"] = `"LT + Y + hold D-Pad Left`","),
        @('or old_pad == "RT+B+DPAD_LEFT" then', 'or old_pad == "RT+B+DPAD_LEFT" or old_pad == "LT+B+DPAD_LEFT" then')
    )
    $new = $t
    foreach ($e in $edits) {
        $o = $e[0] -replace "`r?`n", $nl; $n = $e[1] -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: LT + Y wheel patch not applied (script changed): $(($o -split "`r?`n")[0].Trim())"
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: controller wheel on LT + Y + hold D-pad Left')
}

function Set-EmotesPageLock {
    # Q6: one page per LB / RB press in the pad's emote wheel. A press can be seen twice (VISE's own
    # just-pressed and the game's button state a frame later), which turned two pages at once; after a
    # page turn that button waits until it is let go (and at least 12 frames) before it turns again.
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('Q6 page lock') -or -not ($t.Contains('Q6 wheel patch: LT + B') -or $t.Contains('Q6 wheel patch: LT + Y'))) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    $edits = @(
        @("local function wheel_input()`n", "-- Q6 page lock: frames before each pad page button may turn the page again`nlocal page_lock = {}`n`nlocal function wheel_input()`n"),
        @("    if key_pressed(`"COMMA`") or (settings.pad_button ~= pad_prev_btn and pad_pressed(pad_prev_btn)) then`n        change_page(-1)`n    end`n",
          "    if key_pressed(`"COMMA`") or (settings.pad_button ~= pad_prev_btn and (page_lock[pad_prev_btn] or 0) == 0 and pad_pressed(pad_prev_btn)) then`n        page_lock[pad_prev_btn] = 12`n        change_page(-1)`n    end`n"),
        @("    if key_pressed(`"PERIOD`") or (settings.pad_button ~= pad_next_btn and pad_pressed(pad_next_btn)) then`n        change_page(1)`n    end`n",
          "    if key_pressed(`"PERIOD`") or (settings.pad_button ~= pad_next_btn and (page_lock[pad_next_btn] or 0) == 0 and pad_pressed(pad_next_btn)) then`n        page_lock[pad_next_btn] = 12`n        change_page(1)`n    end`n    for _, b in ipairs({ `"LB`", `"RB`", `"LT`", `"RT`" }) do`n        local c = page_lock[b] or 0`n        if pad_now[b] then`n            page_lock[b] = math.max(c - 1, 2) -- held: stays locked until let go`n        elseif c > 0 then`n            page_lock[b] = c - 1`n        end`n    end`n")
    )
    $new = $t
    foreach ($e in $edits) {
        $o = $e[0] -replace "`r?`n", $nl; $n = $e[1] -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: page lock not applied (script changed): $(($o -split "`r?`n")[0].Trim())"
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: LB / RB turn one page per press')
}

function Set-EmotesPatch5 {
    # IgnitionSync's fifth patch for VI Emotes 1.0 (after Set-EmotesPatch4), again after every update:
    #  - the controller's wheel is RB + X, then hold D-pad Right (RB + LT + X aimed the gun); RB + X held
    #    keeps X from jumping; pad X no longer stops an emote (A / B still do). SixM's ride keeps H only.
    $f = Join-Path $bin 'scripts\vi_emotes.luau'
    if (-not (Test-Path -LiteralPath $f)) { return }
    $t = [IO.File]::ReadAllText($f)
    if ($t.Contains('IgnitionSync patch 5:') -or -not $t.Contains('IgnitionSync patch 4:')) { return }
    $nl = if ($t.Contains("`r`n")) { "`r`n" } else { "`n" }
    # pairs of (text in its script, what it becomes), base64 so they can sit inside the setup's own
    # copy of this file; the plain text is in DEV\VI-Emotes\vi_emotes.patch5.txt
    $edits = @(
        'LS0gICBDb250cm9sbGVyICAgICAgICAgIGhvbGQgUkIgKyBMVCBhbmQgdGFwIFggKFIxICsgTDIgKyBTcXVhcmUpLCBrZWVwIGhvbGRpbmcgUkI6IHRoZSB3aGVlbCBzdGF5cyBvcGVuCi0tICAgICAgICAgICAgICAgICAgICAgICB3aGlsZSBSQiBpcyBkb3duOyByaWdodCBzdGljayBhaW1zLCBMQiAoTDEpIGNoYW5nZXMgcGFnZSwgQiAoQ2lyY2xlKSBjYW5jZWxzLAotLSAgICAgICAgICAgICAgICAgICAgICAgWSAoVHJpYW5nbGUpIHRvZ2dsZXMgTlBDIHN5bmMsIGxldCBnbyBvZiBSQiB0byBwbGF5OyBhIHF1aWNrIFJCICsgTFQgKyBYIHN0b3BzIC8KLS0gICAgICAgICAgICAgICAgICAgICAgIHJlcGVhdHMgdGhlIGxhc3QgZW1vdGU=', 'LS0gICBDb250cm9sbGVyICAgICAgICAgIGhvbGQgUkIgKyBYIChSMSArIFNxdWFyZSkgYW5kIGhvbGQgRC1wYWQgUklHSFQ6IHRoZSB3aGVlbCBzdGF5cyBvcGVuIHdoaWxlCi0tICAgICAgICAgICAgICAgICAgICAgICBELXBhZCBSSUdIVCAob3IgUkIpIGlzIGRvd247IHJpZ2h0IHN0aWNrIGFpbXMsIExCIChMMSkgY2hhbmdlcyBwYWdlLCBCIChDaXJjbGUpCi0tICAgICAgICAgICAgICAgICAgICAgICBjYW5jZWxzLCBZIChUcmlhbmdsZSkgdG9nZ2xlcyBOUEMgc3luYywgbGV0IGdvIHRvIHBsYXk7IGEgcXVpY2sgUkIgKyBYICsgRC1wYWQKLS0gICAgICAgICAgICAgICAgICAgICAgIFJJR0hUIHN0b3BzIC8gcmVwZWF0cyB0aGUgbGFzdCBlbW90ZQotLQotLSBJZ25pdGlvblN5bmMgcGF0Y2ggNTogdGhlIHBhZCdzIHdoZWVsIGlzIFJCICsgWCArIEQtcGFkIFJJR0hUIChSQiArIExUICsgWCBhaW1lZCB0aGUgZ3VuKTsgUkIgKyBYCi0tIGhlbGQga2VlcHMgWCBmcm9tIGp1bXBpbmcuIFNpeE0ncyByaWRlIGtlZXBzIEggb25seSAoaXRzIFJCICsgRC1wYWQgUklHSFQgaXMgaW5zaWRlIHRoaXMgY29tYm8pLg==',
        'ICAgIHBhZF9idXR0b24gPSAiUkIrTFQrWCIs', 'ICAgIHBhZF9idXR0b24gPSAiUkIrWCtEUEFEX1JJR0hUIiw=',
        'ICAgICAgICBpZiBzYXZlZC5wYWRfYnV0dG9uID09ICJMQitYIiB0aGVu', 'ICAgICAgICBpZiBzYXZlZC5wYWRfYnV0dG9uID09ICJSQitMVCtYIiB0aGVuCiAgICAgICAgICAgIHNldHRpbmdzLnBhZF9idXR0b24gPSBERUZBVUxUUy5wYWRfYnV0dG9uICAgICAtLSBMVCBhaW1lZCB0aGUgZ3VuCiAgICAgICAgZW5kCiAgICAgICAgaWYgc2F2ZWQucGFkX2J1dHRvbiA9PSAiTEIrWCIgdGhlbg==',
        'ICAgIGlmICNjb21ib19tb2RzID4gMCBhbmQgKGNvbWJvX2xpdmUgb3IgY29tYm9fbW9kc19kb3duKGNvbWJvX21vZHMpKSB0aGVuCiAgICAgICAgaG9sZF9vZmZfY29tYm9fYWN0aW9uKGNvbWJvX2J0bikKICAgIGVuZA==', 'ICAgIGlmICNjb21ib19tb2RzID4gMCBhbmQgKGNvbWJvX2xpdmUgb3IgY29tYm9fbW9kc19kb3duKGNvbWJvX21vZHMpKSB0aGVuCiAgICAgICAgaG9sZF9vZmZfY29tYm9fYWN0aW9uKGNvbWJvX2J0bikKICAgICAgICBmb3IgXywgbSBpbiBpcGFpcnMoY29tYm9fbW9kcykgZG8KICAgICAgICAgICAgaG9sZF9vZmZfY29tYm9fYWN0aW9uKG0pIC0tIFJCICsgWCBoZWxkOiBYIGRvZXNuJ3QganVtcAogICAgICAgIGVuZAogICAgZW5k',
        'ICAgIC0tIGFsd2F5cyBzdG9wOiBTUEFDRSwgQkFDS1NQQUNFLCBwYWQgQSAvIEIgLyBYCiAgICBpZiBjdXJyZW50IGFuZCBub3QgdWkud2hlZWxfb3BlbiBhbmQgbm90IGhvbGRfZG93biB0aGVuCiAgICAgICAgbG9jYWwgcXVpdCA9IGtleV9wcmVzc2VkKCJTUEFDRSIpIG9yIGtleV9wcmVzc2VkKCJCQUNLU1BBQ0UiKQogICAgICAgIGZvciBfLCBidG4gaW4gaXBhaXJzKHsgIkEiLCAiQiIsICJYIiB9KSBkbw==', 'ICAgIC0tIGFsd2F5cyBzdG9wOiBTUEFDRSwgQkFDS1NQQUNFLCBwYWQgQSAvIEIgKFggaXMgaW4gdGhlIHdoZWVsJ3MgY29tYm8gbm93KQogICAgaWYgY3VycmVudCBhbmQgbm90IHVpLndoZWVsX29wZW4gYW5kIG5vdCBob2xkX2Rvd24gdGhlbgogICAgICAgIGxvY2FsIHF1aXQgPSBrZXlfcHJlc3NlZCgiU1BBQ0UiKSBvciBrZXlfcHJlc3NlZCgiQkFDS1NQQUNFIikKICAgICAgICBmb3IgXywgYnRuIGluIGlwYWlycyh7ICJBIiwgIkIiIH0pIGRv',
        'ICAgICAgICBzdG9wX3BhZF9wcmV2ID0geyBBID0gdHJ1ZSwgQiA9IHRydWUsIFggPSB0cnVlIH0=', 'ICAgICAgICBzdG9wX3BhZF9wcmV2ID0geyBBID0gdHJ1ZSwgQiA9IHRydWUgfQ=='
    )
    $dec = { param($x) [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($x)) }
    $new = $t
    for ($i = 0; $i -lt $edits.Count; $i += 2) {
        $o = (& $dec $edits[$i]) -replace "`r?`n", $nl; $n = (& $dec $edits[$i + 1]) -replace "`r?`n", $nl
        $at = $new.IndexOf($o, [StringComparison]::Ordinal)
        if ($at -lt 0 -or $new.IndexOf($o, $at + 1, [StringComparison]::Ordinal) -ge 0) {
            Log "  VI Emotes: its script changed, patch 5 not applied: $(($o -split "`r?`n")[0].Trim())"
            if ($script:emotesInstalled) { [void]$bindNotes.Add('VI Emotes: this version''s script is new to the updater, so the RB + X + D-pad Right wheel isn''t in it') }
            return
        }
        $new = $new.Substring(0, $at) + $n + $new.Substring($at + $o.Length)
    }
    Backup-File $f
    [IO.File]::WriteAllText($f, $new, $utf8)
    [void]$bindNotes.Add('VI Emotes: controller wheel on RB + X + hold D-pad Right (RB + LT + X aimed the gun)')
}


function Set-SixmBinds {
    # SixM keeps its bindings in %LOCALAPPDATA%\larp\mods-data\sixm\bindings.json (its host's data
    # folder). Codes: Windows key codes, and SixM's pad bits (A 4, B 8, X 0x10, Y 0x20, Up 0x40,
    # Down 0x80, Left 0x100, Right 0x200, LB 0x400, RB 0x800).
    $sd = Join-Path $env:LOCALAPPDATA 'larp\mods-data\sixm'
    $bj = Join-Path $sd 'bindings.json'
    $sw = [ordered]@{ menu = @(0x24, 0x480); console = @(0x23, 0); roster = @(0xC0, 0x820); ride = @(0x48, 0) }   # Home + LB+Down, End, ` + RB+Y, H only
    $old  = @{ menu = @(0x77, 0x840); console = @(0x78, 0); roster = @(0xC0, 0x880); ride = @(0x48, 0xA00) }         # its defaults: F8 + RB+Up, F9, ` + RB+Down, H + RB+Right
    # ride's RB + D-pad Right is inside VI Emotes' wheel combo (RB + X + D-pad Right): it keeps H only
    if (-not (Test-Path -LiteralPath $bj)) {
        if (Test-Path -LiteralPath (Join-Path $sd 'keys.txt')) { return }      # keys chosen the old way: left as they are
        $rows = @(
            @('menu', 0x24, 0x480), @('console', 0x23, 0), @('ride', 0x48, 0), @('spawn', 0x72, 0x500),
            @('chat', 0x54, 0x600), @('command_chat', 0xBF, 0), @('roster', 0xC0, 0x820), @('talk', 0x4E, 0),
            @('up', 0x26, 0x40), @('down', 0x28, 0x80), @('left', 0x25, 0x100), @('right', 0x27, 0x200),
            @('accept', 0x0D, 0x4), @('back', 0x1B, 0x8), @('secondary', 0x52, 0x10), @('tertiary', 0x4D, 0x20),
            @('page_up', 0x21, 0x400), @('page_down', 0x22, 0x800), @('hotmic', 0, 0))
        $lines = @($rows | ForEach-Object { '    {{ "id": "{0}", "key": {1}, "pad": {2} }}' -f $_[0], $_[1], $_[2] })
        New-Item -ItemType Directory -Force -Path $sd | Out-Null
        [IO.File]::WriteAllText($bj, "{`r`n  `"layout`": 3,`r`n  `"rows`": [`r`n" + ($lines -join ",`r`n") + "`r`n  ]`r`n}`r`n", $utf8)
        [void]$bindNotes.Add('SixM: server browser Home (LB + D-pad Down), console End, player list RB + Y (F8 / F9 are vodka''s, RB + Down is Menyoo''s)')
        return
    }
    # already there: only its own defaults that clash are moved, and only to a key / button nothing else has
    try { $j = [IO.File]::ReadAllText($bj) | ConvertFrom-Json } catch { Log "  SixM bindings.json not read: $($_.Exception.Message)"; return }
    if (-not $j.rows) { return }
    $changed = $false
    foreach ($id in $sw.Keys) {
        $r = $j.rows | Where-Object { $_.id -eq $id } | Select-Object -First 1
        if (-not $r) { continue }
        foreach ($f in 0, 1) {
            $field = @('key', 'pad')[$f]
            if ([int64]$r.$field -ne $old[$id][$f] -or $old[$id][$f] -eq $sw[$id][$f]) { continue }
            $to = $sw[$id][$f]
            if ($to -ne 0 -and ($j.rows | Where-Object { $_.id -ne $id -and [int64]$_.$field -eq $to })) { continue }
            $r.$field = $to; $changed = $true
        }
    }
    if ($changed) {
        Backup-File $bj
        [IO.File]::WriteAllText($bj, ($j | ConvertTo-Json -Depth 5), $utf8)
        [void]$bindNotes.Add('SixM: its F8 / F9 and controller combos that clashed moved to Home / End, LB + D-pad Down and RB + Y; ride is H only (RB + D-pad Right is in the emote wheel''s combo)')
    }
}

function Set-SixmStoryStart {
    # SixM starts in free roam, where the game sees SixM's own save instead of yours (they stay
    # on disk, hidden). Here it starts in story mode, with your saves: start-mode.txt = story, set
    # once (start-mode.set-by-ignitionsync marks it). "story off" in its console (End) chooses
    # free roam from then on, and joining a free-roam server switches for that game only.
    $sd = Join-Path $env:LOCALAPPDATA 'larp\mods-data\sixm'
    $mark = Join-Path $sd 'start-mode.set-by-ignitionsync'
    if (Test-Path -LiteralPath $mark) { return }
    New-Item -ItemType Directory -Force -Path $sd | Out-Null
    $sm = Join-Path $sd 'start-mode.txt'
    if ((Test-Path -LiteralPath $sm) -and ([IO.File]::ReadAllText($sm).Trim() -ne 'story')) { Backup-File $sm }
    [IO.File]::WriteAllText($sm, 'story', (New-Object System.Text.UTF8Encoding($false)))
    [IO.File]::WriteAllText($mark, "IgnitionSync set start-mode.txt to story once; delete this file to have it do so again.`r`n", $utf8)
    [void]$bindNotes.Add('SixM starts in story mode with your own saves ("story off" in its console, End, for free roam)')
}

function Set-SixmNoAutoBrowser {
    # SixM opens its server browser by itself once the world is up. no-browser.txt in its data folder
    # stops that (its own switch); Home / LB + D-pad Down still open it. Made once (the marker file):
    # delete no-browser.txt to have the browser open at start again.
    $sd = Join-Path $env:LOCALAPPDATA 'larp\mods-data\sixm'
    $mark = Join-Path $sd 'no-browser.set-by-ignitionsync'
    if (Test-Path -LiteralPath $mark) { return }
    New-Item -ItemType Directory -Force -Path $sd | Out-Null
    $nb = Join-Path $sd 'no-browser.txt'
    if (-not (Test-Path -LiteralPath $nb)) { [IO.File]::WriteAllText($nb, "IgnitionSync: SixM's server browser doesn't open by itself at start (Home / LB + D-pad Down opens it). Delete this file to have it open at start again.`r`n", $utf8) }
    [IO.File]::WriteAllText($mark, "IgnitionSync made no-browser.txt once; delete this file to have it do so again.`r`n", $utf8)
    [void]$bindNotes.Add('SixM''s server browser no longer opens by itself at start (Home or LB + D-pad Down opens it)')
}

function Ensure-Bridge {
    # Ignition's small plugin that lets VISE start ViceHook (Kerosene's loader)
    $br = Join-Path $plugins '001-vicehook-bridge.asi'
    if (Test-Path -LiteralPath $br) { return }
    New-Item -ItemType Directory -Force -Path $plugins | Out-Null
    Invoke-WebRequest -Uri 'https://raw.githubusercontent.com/zro-zro-zro-zro/Ignition/main/bridge/vicehook-bridge.asi' -OutFile $br -Headers @{ 'User-Agent' = $gh['User-Agent'] } -UseBasicParsing -TimeoutSec 60
}

# --- controller and key binds (run after every install / update; only changes what differs) ---
$bindNotes = New-Object System.Collections.ArrayList
function Apply-Binds {
    # VISE 0.5+ brings its own ViceHook.dll. Under Ignition that one loads first, Ignition's bridge
    # then finds "ViceHook already loaded" and never loads mods\ViceHook.dll, so Kerosene and every
    # mod in mods\ stay off. Ignition's own ViceHook wins: VISE's copy is set aside.
    $vh = Join-Path $bin 'ViceHook.dll'
    if ((Test-Path -LiteralPath $vh) -and (Test-Path -LiteralPath (Join-Path $ign 'mods\ViceHook.dll'))) {
        try {
            Backup-File $vh; Remove-Item -LiteralPath $vh -Force
            [void]$bindNotes.Add('VISE''s own ViceHook.dll set aside (it stopped Kerosene loading under Ignition)')
        } catch { Log "  could not set bin\ViceHook.dll aside: $($_.Exception.Message)" }
    }
    # Controller combos (no two the same, none on another mod's):
    #   Kerosene  RB + D-pad Left   (its own, can't be changed)
    #   Menyoo    RB + D-pad Down   (its own since 4.x, can't be changed)
    #   VISE menu no controller combo at all (gamepad_enabled = false), so it can't clash with
    #             Kerosene; it opens with the keyboard only: Insert instead of F4 (Kerosene's key)
    #   Radio     RB + A / B / X and D-pad Up / Down only while its wheel is open (its own)
    #   Achievements  LB + RB + D-pad Up, keyboard F11. Its default LB + RB + D-pad Down also
    #             presses Menyoo's RB + D-pad Down, so a config.ini still on that is moved to Up.
    #   SixM      server browser Home and LB + D-pad Down, console End (its F8 / F9 are vodka's),
    #             player list RB + Y (its RB + D-pad Down is Menyoo's; its browser's RB + D-pad Up
    #             was inside the achievements combo). Ride is H only (its RB + Right is inside VI
    #             Emotes' RB + X + Right); spawn F3 / LB + Left and chat T / LB + Right stay its own.
    #   VI Emotes wheel RB + X + hold D-pad Right (not with LB held, not in a vehicle; RB + X held
    #             keeps X from jumping), keyboard U; NPC sync Y. Its first combos here, RB + D-pad Up,
    #             LB + X and RB + LT + X, opened the phone, took the gun out and aimed. Its own B is larp's jump, its D-pad Left SixM's race join
    #             and the radio's scrub, its Page Up / Down the radio's source keys (Set-EmotesBinds).
    $vs = Join-Path $plugins 'vise-menu-settings.json'
    $menuThere = (Test-Path -LiteralPath (Join-Path $plugins 'vise-menu.asi')) -or (Test-Path -LiteralPath (Join-Path $plugins '.disabled\vise-menu.asi'))
    if (Test-Path -LiteralPath $vs) {
        $t = [IO.File]::ReadAllText($vs)
        $t2 = [regex]::Replace($t, '("gamepad_enabled"\s*:\s*)true', '${1}false')
        $t2 = [regex]::Replace($t2, '("toggle_vk"\s*:\s*)115\b', '${1}45')
        if ($t2 -ne $t) { Backup-File $vs; [IO.File]::WriteAllText($vs, $t2, $utf8); [void]$bindNotes.Add('VISE menu: no controller combo, Insert key') }
    } elseif ($menuThere) {
        [IO.File]::WriteAllText($vs, "{`r`n  `"version`": 1,`r`n  `"ui`": {`r`n    `"toggle_vk`": 45,`r`n    `"gamepad_enabled`": false,`r`n    `"gamepad_combo`": 2`r`n  }`r`n}`r`n", $utf8)
        [void]$bindNotes.Add('VISE menu: no controller combo, Insert key')
    }
    # the VISE trainer script (F4-F11 hotkeys, on top of Kerosene's keys) stays off: moved into scripts\.disabled,
    # the way VISE's own manager turns scripts off
    $tr = Join-Path $bin 'scripts\vise_trainer.luau'
    if (Test-Path -LiteralPath $tr) {
        $off = Join-Path $bin 'scripts\.disabled'
        New-Item -ItemType Directory -Force -Path $off | Out-Null
        Move-Item -LiteralPath $tr -Destination (Join-Path $off 'vise_trainer.luau') -Force
        [void]$bindNotes.Add('VISE trainer script turned off (its F4-F11 keys clash with Kerosene)')
    }
    if (Test-Path -LiteralPath (Join-Path $binMods 'Achievements.dll')) {
        # its data folder: <LARP_DATA_DIR>\achievements (Ignition\data), else %LOCALAPPDATA%\larp\achievements
        $achDirs = @((Join-Path $ign 'data\achievements'))
        if ($env:LOCALAPPDATA) { $achDirs += (Join-Path $env:LOCALAPPDATA 'larp\achievements') }
        $achSet = $false
        foreach ($d in $achDirs) {
            $ac = Join-Path $d 'config.ini'
            if (Test-Path -LiteralPath $ac) {
                $v = [string](Read-Ini $ac)['pad']
                if (-not $v -or ($v -replace '\s', '') -match '^(LB\+RB\+Down|L1\+R1\+Down|RB\+LB\+Down|R1\+L1\+Down)$') {
                    Backup-File $ac
                    if (Set-IniValue $ac 'pad' 'LB+RB+Up') { $achSet = $true }
                }
            } elseif ($d -like "$ign\*") {
                # not started yet: a config.ini with only the combo, the mod fills in the rest
                New-Item -ItemType Directory -Force -Path $d | Out-Null
                [IO.File]::WriteAllText($ac, "pad = LB+RB+Up`r`n", $utf8); $achSet = $true
            }
        }
        if ($achSet) { [void]$bindNotes.Add('Achievements list: LB + RB + D-pad Up (its LB + RB + Down also opened Menyoo), F11 on the keyboard') }
    }
    if ((Test-Path -LiteralPath (Join-Path $binMods 'sixm.dll')) -and $env:LOCALAPPDATA) { Set-SixmBinds; Set-SixmStoryStart; Set-SixmNoAutoBrowser }
    Set-Emotes11
    Set-EmotesWheelRtB
    Set-EmotesWheelLtY
    Set-EmotesPageLock
    Set-EmotesBinds
    Set-EmotesParty
    Set-EmotesCrowd
    Set-EmotesPatch4
    Set-EmotesPatch5
    # Menyoo: F7 is vodka's first-person key, so Menyoo opens on F1 instead (its default was F7)
    $cfg = Join-Path $bin 'menyooStuff\menyooConfig.ini'
    if (Test-Path -LiteralPath $cfg) {
        $v = (Read-Ini $cfg)['open_key']
        if (-not $v -or $v -eq '118' -or $v -eq 'F7') { if (Set-IniValue $cfg 'open_key' '112') { [void]$bindNotes.Add('Menyoo opens on F1 (F7 is vodka''s first person)') } }
        # F9 is vodka's performance overlay; Menyoo's Object Spooner / free cam hotkey took it over, so it is on Delete
        $f9 = (Read-Ini $cfg)['detached_cam_hotkey']
        if (-not $f9) {   # not in the file: Menyoo's default is F9, and the line belongs under [freecam]
            $t = [IO.File]::ReadAllText($cfg)
            $nl = if ($t -match "`r`n") { "`r`n" } else { "`n" }
            if ($t -match '(?m)^\[freecam\][^\r\n]*') { [IO.File]::WriteAllText($cfg, [regex]::Replace($t, '(?m)^\[freecam\][^\r\n]*', { param($m) $m.Value + $nl + 'detached_cam_hotkey = 46' }, 1), $utf8); [void]$bindNotes.Add('Menyoo''s Object Spooner is on Delete (F9 is vodka''s performance overlay)') }
        } elseif ($f9 -eq '120' -or $f9 -eq 'F9') { if (Set-IniValue $cfg 'detached_cam_hotkey' '46') { [void]$bindNotes.Add('Menyoo''s Object Spooner is on Delete (F9 is vodka''s performance overlay)') } }
    }
}

