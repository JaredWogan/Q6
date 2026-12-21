<#
  Q6.Launch.ps1: Play, the Tools page (shader warm-up, runtimes, NVIDIA shader heap, shader cache,
  checks), the save manager and shortcuts.
#>

function Get-WeatherModOn {
    $dll = Join-Path $binMods 'VarIableWeather.dll'
    if (-not (Test-Path -LiteralPath $dll)) { return $false }
    $ini = Join-Path $binMods 'VarIableWeather.ini'
    -not ((Test-Path -LiteralPath $ini) -and [regex]::IsMatch([IO.File]::ReadAllText($ini), '(?m)^[ \t]*enabled[ \t]*=[ \t]*0\b'))
}
function Get-BindingsFile {
    # one key-binding file for every build, in SAVES (made from the build's own once)
    $f = Join-Path $P.Data 'bindings.ini'
    if (-not (Test-Path -LiteralPath $f)) {
        foreach ($c in @((Join-Path (Get-BuildRoot 'lmb') 'bindings.ini'), (Join-Path (Get-BuildBin 'vodka') 'bindings.ini'), (Join-Path (Get-BuildBin 'bogdy') 'bindings.ini'))) { if (Test-Path -LiteralPath $c) { Copy-Item -LiteralPath $c -Destination $f; break } }
    }
    if (Test-Path -LiteralPath $f) { $f } else { $null }
}
function Get-ProgressFile { Join-Path $P.Run 'progress.txt' }
function Read-Progress {
    # LARP_PRECOMPILE_PROGRESS: what <tab> done <tab> total <tab> rate <tab> seconds left <tab> ended
    $f = Get-ProgressFile
    if (-not (Test-Path -LiteralPath $f)) { return $null }
    try { $t = [IO.File]::ReadAllText($f).Trim() } catch { return $null }
    if (-not $t) { return $null }
    $a = $t -split "`t"
    [ordered]@{ what = $a[0]; done = [int64]("0" + ($a[1] -replace '\D')); total = [int64]("0" + ($a[2] -replace '\D')); rate = $(if ($a.Count -gt 3) { $a[3] }); left = $(if ($a.Count -gt 4) { $a[4] }); ended = ($a.Count -gt 5 -and $a[5] -eq '1'); at = (Get-Item -LiteralPath $f).LastWriteTimeUtc.ToString('o') }
}
function Get-GameProcess([string]$b) {
    # only vodka*/larp*/victory* processes are looked at (reading every process's path is slow on Windows)
    $root = Get-BuildRoot $b
    @(Get-Process -Name 'vodka*', 'larp*', 'victory*' -ErrorAction SilentlyContinue | Where-Object { try { $_.Path -and $_.Path -like "$root\*" } catch { $false } })
}
function Test-GameRunning { foreach ($b in $Builds.Keys) { if (@(Get-GameProcess $b).Count) { return $true } }; $false }
function Get-GameIconFile {
    # the game's icon, made once from the logo pictures in your own game folder (xbs_logo_*.png; Q6 ships no
    # copy of it) into CACHE\game.ico: 16, 24, 32, 48 and 256 pixel pictures
    $ico = Join-Path $P.Cache 'game.ico'
    if (Test-Path -LiteralPath $ico) { return $ico }
    if (-not $Cfg.gameDir) { return $null }
    $src = @('xbs_logo_480.png', 'xbs_logo_150.png', 'xbs_logo_44.png' | ForEach-Object { Join-Path $Cfg.gameDir $_ } | Where-Object { Test-Path -LiteralPath $_ }) | Select-Object -First 1
    if (-not $src) { return $null }
    Add-Type -AssemblyName System.Drawing
    $img = [System.Drawing.Image]::FromFile($src)
    try {
        $frames = foreach ($sz in 16, 24, 32, 48, 256) {
            $bm = New-Object System.Drawing.Bitmap $sz, $sz
            $g = [System.Drawing.Graphics]::FromImage($bm); $g.InterpolationMode = 'HighQualityBicubic'; $g.SmoothingMode = 'HighQuality'; $g.PixelOffsetMode = 'HighQuality'
            $g.DrawImage($img, 0, 0, $sz, $sz); $g.Dispose()
            $ms = New-Object IO.MemoryStream; $bm.Save($ms, [System.Drawing.Imaging.ImageFormat]::Png); $bm.Dispose()
            , @($sz, $ms.ToArray())
        }
    } finally { $img.Dispose() }
    New-Item -ItemType Directory -Force -Path $P.Cache | Out-Null
    $out = New-Object IO.MemoryStream; $w = New-Object IO.BinaryWriter $out
    $w.Write([uint16]0); $w.Write([uint16]1); $w.Write([uint16]$frames.Count)
    $at = 6 + 16 * $frames.Count
    foreach ($f in $frames) { $d = [byte]$(if ($f[0] -ge 256) { 0 } else { $f[0] }); $w.Write($d); $w.Write($d); $w.Write([byte]0); $w.Write([byte]0); $w.Write([uint16]1); $w.Write([uint16]32); $w.Write([uint32]$f[1].Length); $w.Write([uint32]$at); $at += $f[1].Length }
    foreach ($f in $frames) { $w.Write([byte[]]$f[1]) }
    $w.Flush(); [IO.File]::WriteAllBytes($ico, $out.ToArray())
    Log "  game icon made from $(Split-Path -Leaf $src)"
    $ico
}
function Set-GameWindowIcon {
    # the game's window gets the game's own icon (Get-GameIconFile) on its title bar and taskbar button, in
    # place of the plain app icon: set on each new game window Q6 sees
    if (-not $IsWin) { return 0 }
    $ico = Get-GameIconFile
    if (-not $ico) { return 0 }
    if (-not ('Q6.WinIcon' -as [type])) {
        Add-Type -Namespace Q6 -Name WinIcon -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr LoadImage(IntPtr hinst, string name, uint type, int cx, int cy, uint load);
[DllImport("user32.dll")] public static extern IntPtr SendMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
[DllImport("user32.dll", EntryPoint = "SetClassLongPtrW")] public static extern IntPtr SetClassLongPtr(IntPtr hwnd, int index, IntPtr value);
[DllImport("user32.dll")] public static extern int GetSystemMetrics(int index);
[DllImport("user32.dll")] public static extern bool IsWindow(IntPtr hwnd);
'@
    }
    if (-not $script:gameIcons) {
        $big = [Q6.WinIcon]::LoadImage([IntPtr]::Zero, $ico, 1, [Q6.WinIcon]::GetSystemMetrics(11), [Q6.WinIcon]::GetSystemMetrics(12), 0x10)
        $small = [Q6.WinIcon]::LoadImage([IntPtr]::Zero, $ico, 1, [Q6.WinIcon]::GetSystemMetrics(49), [Q6.WinIcon]::GetSystemMetrics(50), 0x10)
        if ($big -eq [IntPtr]::Zero) { return 0 }
        $script:gameIcons = @{ big = $big; small = $small }
        $script:iconDone = @{}
    }
    $n = 0
    foreach ($pr in @(Get-Process -Name 'game_scarlett_master*', 'vodka*', 'larp*' -ErrorAction SilentlyContinue)) {
        $h = $pr.MainWindowHandle
        if ($h -eq [IntPtr]::Zero -or $script:iconDone.ContainsKey([string]$h)) { continue }
        [void][Q6.WinIcon]::SendMessage($h, 0x80, [IntPtr]1, $gameIcons.big)       # WM_SETICON, ICON_BIG
        [void][Q6.WinIcon]::SendMessage($h, 0x80, [IntPtr]0, $gameIcons.small)     # ICON_SMALL
        [void][Q6.WinIcon]::SetClassLongPtr($h, -14, $gameIcons.big)              # GCLP_HICON (the taskbar's)
        [void][Q6.WinIcon]::SetClassLongPtr($h, -34, $gameIcons.small)            # GCLP_HICONSM
        $script:iconDone[[string]$h] = $true; $n++
        Log "  game window icon set ($($pr.ProcessName), window $h)"
    }
    $n
}
function Sync-BuildLogs {
    # vodka, LMB and their mods write logs beside themselves (vise.log, RTXMFG-*.log, launcher.log, ...)
    # and the game writes crash logs into SAVES: a copy of each lands in LOGS\vodka, LOGS\lmb, LOGS\game
    $n = 0
    $sets = @()
    foreach ($b in $Builds.Keys) { $sets += , @((Get-BuildRoot $b), (Join-Path $P.Logs $b), '*.log', $true) }
    $sets += , @($P.Data, (Join-Path $P.Logs 'game'), '*.log', $false)
    $sets += , @((Join-Path $P.Data $TitleId), (Join-Path $P.Logs 'game'), '*.log', $false)
    $sets += , @((Join-Path $P.Data "$TitleId\temp"), (Join-Path $P.Logs 'game\crashes'), '*.log', $false)
    foreach ($s in $sets) {
        $src = $s[0]; if (-not (Test-Path -LiteralPath $src)) { continue }
        $opt = if ($s[3]) { [IO.SearchOption]::AllDirectories } else { [IO.SearchOption]::TopDirectoryOnly }
        try { $files = [IO.Directory]::GetFiles($src, $s[2], $opt) } catch { continue }
        foreach ($f in $files) {
            try {
                $fi = New-Object IO.FileInfo $f
                if ($fi.Length -gt 64MB) { continue }
                $dst = Join-Path $s[1] $f.Substring($src.Length).TrimStart('\', '/')
                if ((Test-Path -LiteralPath $dst) -and (Get-Item -LiteralPath $dst).LastWriteTimeUtc -ge $fi.LastWriteTimeUtc) { continue }
                $dd = Split-Path -Parent $dst; if (-not (Test-Path -LiteralPath $dd)) { New-Item -ItemType Directory -Force -Path $dd | Out-Null }
                # shared read: the game may still have it open
                $in = [IO.File]::Open($f, 'Open', 'Read', 'ReadWrite, Delete')
                try { $out = [IO.File]::Create($dst); try { $in.CopyTo($out) } finally { $out.Dispose() } } finally { $in.Dispose() }
                (Get-Item -LiteralPath $dst).LastWriteTimeUtc = $fi.LastWriteTimeUtc
                $n++
            } catch {}
        }
    }
    $n
}
function Start-Hidden([string]$exe, [string]$argLine, [string]$logPath, [hashtable]$vars, [string]$cwd) {
    # a program with no window, its output into a log, with its own environment (not the server's)
    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = $env:ComSpec; if (-not $psi.FileName) { $psi.FileName = 'cmd.exe' }
    $psi.Arguments = '/d /c ""' + $exe + '" ' + $argLine + ' > "' + $logPath + '" 2>&1"'
    $psi.UseShellExecute = $false; $psi.CreateNoWindow = $true
    $psi.WorkingDirectory = $cwd
    if ($vars) { foreach ($k in $vars.Keys) { if ($null -eq $vars[$k] -or "$($vars[$k])" -eq '') { [void]$psi.EnvironmentVariables.Remove($k) } else { $psi.EnvironmentVariables[$k] = "$($vars[$k])" } } }
    [System.Diagnostics.Process]::Start($psi)
}
function Q([string]$s) { '"' + $s + '"' }

function Get-PandaMartLimitValue([string]$kind, [int64]$n) {
    switch ($kind) {
        'n' { $n } 'n-1' { $n - 1 } 'n+1' { $n + 1 } 'n-2' { $n - 2 }
        '-n' { -$n } '-n-1' { -$n - 1 } 'L-n' { 1000000000 - $n }
    }
}
function Repair-PandaMartBuckMe {
    # PandaMart pays business takings only into the BuckMe account it knows, item 00fc0216 (the account
    # of the save its author measured). A save whose BuckMe account is another item never gets paid
    # ("BuckMe balance no active stack"). phonemod.log names the bank accounts the game counts for the
    # player: the one PandaMart doesn't know is the player's BuckMe, and its id is put in the DLL's
    # place of 00fc0216. PandaMart also takes that account to hold $400,000 natively, but another
    # account can hold less (the game stops a deposit at its limit: "daily deposit 9 of 23785"). Q6
    # measures that limit from the log and puts it in PandaMart's place of $400,000, so PandaMart's
    # own route for a balance above the game's limit (a save record, put back at load) carries the rest.
    # Every patch starts from the DLL as it came, kept in BACKUPS\pandamart.
    if (-not (& $parts['pandamart'].Present) -or (Test-PartOff 'pandamart')) { return }
    $dll = @(Get-ChildItem -LiteralPath $binMods -Filter 'phonemod*.dll' -File -ErrorAction SilentlyContinue)[0]
    if (-not $dll) { return }
    $logs = @((Join-Path $P.Data 'phonemod.log'), (Join-Path $P.Logs 'game\phonemod.log')) | Where-Object { Test-Path -LiteralPath $_ } | Sort-Object { (Get-Item -LiteralPath $_).LastWriteTimeUtc } -Descending
    $accounts = $null; $measured = $null; $measuredAt = [datetime]::MinValue
    foreach ($l in $logs) {
        if (-not $accounts) {
            $m = @(Select-String -LiteralPath $l -Pattern 'bank buckets are the accounts \[([^\]]*)\]' -ErrorAction SilentlyContinue)
            if ($m.Count) { $accounts = @([regex]::Matches($m[-1].Matches[0].Groups[1].Value, '[0-9a-f]{8}') | ForEach-Object { $_.Value }) }
        }
        # The game's limit for one BuckMe stack: the balance right after a deposit it cut short. The newest log that shows one wins.
        if ($null -ne $measured) { continue }
        $short = $false
        foreach ($s in @(Select-String -LiteralPath $l -Pattern 'daily deposit (\d+) of (\d+) to BuckMe|BuckMe balance \$([\d,]+)' -ErrorAction SilentlyContinue)) {
            $g = $s.Matches[0].Groups
            if ($g[1].Success) { $short = [int64]$g[1].Value -lt [int64]$g[2].Value }
            elseif ($short) { $measured = [int64]($g[3].Value -replace ',', ''); $short = $false }
        }
    }
    if (-not $accounts) { Log "  PandaMart BuckMe: no account list in phonemod.log yet (play once with PandaMart on), $($dll.Name) left as it is"; return }
    $known = '00fc0216', '33894998', 'db44180c', '72151ac3', 'a61b8949'
    $mine = @($accounts | Where-Object { $_ -notin $known } | Select-Object -Unique)
    $want = if ($mine.Count -eq 1) { $mine[0] } elseif (-not $mine.Count -and ($accounts -contains '00fc0216')) { '00fc0216' } else { $null }
    if (-not $want) { Log "  PandaMart BuckMe: can't tell which of the accounts [$($accounts -join ', ')] is your BuckMe, $($dll.Name) left as it is"; return }
    if (-not ('Q6.BytePatch2' -as [type])) {
        Add-Type -Namespace Q6 -Name BytePatch2 -MemberDefinition @'
public static int Find(byte[] d, byte[] what) {
    for (int i = 0; i + what.Length <= d.Length; i++) {
        bool hit = true;
        for (int j = 0; j < what.Length; j++) { if (d[i + j] != what[j]) { hit = false; break; } }
        if (hit) return i;
    }
    return -1;
}
public static bool Same(byte[] a, byte[] b) {
    if (a.Length != b.Length) return false;
    for (int i = 0; i < a.Length; i++) if (a[i] != b[i]) return false;
    return true;
}
public static int Replace(byte[] d, byte[] from, byte[] to) {
    int n = 0;
    for (int i = 0; i + from.Length <= d.Length; i++) {
        bool hit = true;
        for (int j = 0; j < from.Length; j++) { if (d[i + j] != from[j]) { hit = false; break; } }
        if (hit) { System.Array.Copy(to, 0, d, i, to.Length); n++; i += from.Length - 1; }
    }
    return n;
}
'@
    }
    $bk = Join-Path $P.Backups 'pandamart'
    $orig = Join-Path $bk ($dll.Name + '.orig')
    $state = Join-Path $bk ($dll.Name + '.q6')
    $from = [BitConverter]::GetBytes([uint32]0x00fc0216)
    $bytes = [IO.File]::ReadAllBytes($dll.FullName)
    # PandaMart FixedBuckMe (JaredWogan/PandaMart-FixedBuckMe, v7.1 on) finds the BuckMe account and its limit
    # itself and never fills a stack past the game's limit: nothing to patch.
    if ([Q6.BytePatch2]::Find($bytes, [Text.Encoding]::ASCII.GetBytes('PandaMart-FixedBuckMe')) -ge 0) {
        Log "  PandaMart BuckMe: $($dll.Name) is PandaMart FixedBuckMe, which finds your BuckMe account itself; not patched"
        return
    }
    $hadLimit = 400000
    if ([Q6.BytePatch2]::Replace($bytes.Clone(), $from, $from) -ge 20) {
        # The DLL as it came (first run, or a new PandaMart): it becomes the original every patch starts from.
        New-Item -ItemType Directory -Force -Path $bk | Out-Null
        Copy-Item -LiteralPath $dll.FullName -Destination $orig -Force
        Remove-Item -LiteralPath $state -Force -ErrorAction SilentlyContinue
        $had = '00fc0216'
    } else {
        # Patched before: re-patch only from the original Q6 kept, and only if the DLL is the one Q6 wrote.
        if (-not (Test-Path -LiteralPath $orig)) { Log "  PandaMart BuckMe: $($dll.Name) was changed by something other than Q6, left as it is"; return }
        $cur = $bytes; $bytes = [IO.File]::ReadAllBytes($orig)
        $st = if (Test-Path -LiteralPath $state) { @((Get-Content -LiteralPath $state -Raw).Trim() -split '\s+') } else { @() }
        $hash = (Get-FileHash -LiteralPath $dll.FullName -Algorithm MD5).Hash
        if ($st.Count -eq 2 -and $hash -eq $st[1]) { $had = $st[0] }
        elseif ($st.Count -eq 3 -and $hash -eq $st[2]) { $had = $st[0]; $hadLimit = [int64]$st[1] }
        else {
            # No record (patched by Q6 0.5.1): read the id at the first place the original holds 00fc0216,
            # and accept it only if patching the original with it gives exactly this DLL.
            if ($cur.Length -ne $bytes.Length) { return }
            $at = [Q6.BytePatch2]::Find($bytes, $from)
            if ($at -lt 0) { return }
            $had = '{0:x8}' -f [BitConverter]::ToUInt32($cur, $at)
            $chk = $bytes.Clone(); [void][Q6.BytePatch2]::Replace($chk, $from, [BitConverter]::GetBytes([uint32][Convert]::ToUInt32($had, 16)))
            if (-not [Q6.BytePatch2]::Same($chk, $cur)) { return }
        }
    }
    # The limit: PandaMart's own for its account; else the one just measured, or the one Q6 put in for this account before.
    $limit = 400000
    $limits = Join-Path $bk 'buckme-limit.txt'
    if ($want -ne '00fc0216') {
        $limitOf = @{}
        if (Test-Path -LiteralPath $limits) { foreach ($ln in Get-Content -LiteralPath $limits) { $w = $ln.Trim() -split '\s+'; if ($w.Count -eq 2 -and $w[1] -match '^\d+$') { $limitOf[$w[0]] = [int64]$w[1] } } }
        if ($measured -and $measured -ge 1000 -and $measured -lt 400000) { $limit = $measured }
        elseif ($limitOf.ContainsKey($want)) { $limit = $limitOf[$want] }
        elseif ($had -eq $want) { $limit = $hadLimit }
        if ($limit -ne 400000 -and $limitOf[$want] -ne $limit) {
            $limitOf[$want] = $limit
            Set-Content -LiteralPath $limits -Value @($limitOf.Keys | ForEach-Object { "$_ $($limitOf[$_])" }) -Encoding ASCII
        }
    }
    if ($had -eq $want -and $hadLimit -eq $limit) { return }
    # Where PandaMart 6.7 and 6.8 hold their BuckMe limit, $400,000 (shopbuckme.rs NATIVE): file offset of each 32-bit
    # value and what it is in terms of the limit n (L is its top balance, 1,000,000,000). Keyed by the MD5
    # of the DLL as it came; every value is checked before it is changed.
    $limitSites = @{
        '304E804DD57DED2889500D2331EC00B7' = '735e:n,d7114:n,f6f21:n,13e5c0:n,13ef9e:n,1829f8:n,2200b5:n,2200eb:n,33fae3:n,34747d:n,356f48:n,357cbf:n,35cedb:n,35f06c:n,35f5bd:n,37cc51:n,357d52:n-1,336abd:n+1,33f84d:n-2,361034:n-2,361489:n-2,3627a3:n-2,362a67:n-2,21ff1f:-n,3176d5:-n,3176ae:-n-1,33627e:-n-1,3176b4:L-n,336284:L-n'
        '6283C0C99D954A0DA3F2F0CC69705A80' = '6bbe:n,159738:n,212554:n,21738e:n+1,2173bc:-n,2344b1:n,27b7b0:n,27c18e:n,27c2ce:-n-1,27c2d4:L-n,27caed:n+1,2ea64f:-n,2ea7e5:n,2ea81b:n,404fbd:n-2,405253:n,40cb7d:n,41f7a8:n,42051f:n,4205b2:n-1,42554b:n,4276dc:n,427c2d:n,4296a4:n-2,429af9:n-2,42ae13:n-2,42b0d7:n-2,445f61:n'
    }
    $origHash = (Get-FileHash -LiteralPath $orig -Algorithm MD5).Hash
    $to = [BitConverter]::GetBytes([uint32][Convert]::ToUInt32($want, 16))
    $n = [Q6.BytePatch2]::Replace($bytes, $from, $to)
    if ($n -lt 20) { if ($n) { Log "  PandaMart BuckMe: $n place(s) of 00fc0216 only, left as it is" }; return }
    $put = 400000
    if ($limit -ne 400000) {
        $sites = $limitSites[$origHash]
        if (-not $sites) { Log "  PandaMart BuckMe: your account holds `$$limit in the game, but Q6 doesn't know where this PandaMart keeps its limit; deposits stop at `$$limit" }
        else {
            $plan = @(foreach ($e in $sites -split ',') { $o, $k = $e -split ':'; [pscustomobject]@{ At = [Convert]::ToInt32($o, 16); Kind = $k } })
            $ok = @($plan | Where-Object { $_.At + 4 -le $bytes.Length -and [BitConverter]::ToInt32($bytes, $_.At) -eq (Get-PandaMartLimitValue $_.Kind 400000) }).Count -eq $plan.Count
            if (-not $ok) { Log "  PandaMart BuckMe: the limit's places in $($dll.Name) aren't as expected; its limit left at `$400,000" }
            else {
                foreach ($e in $plan) { [Array]::Copy([BitConverter]::GetBytes([int32](Get-PandaMartLimitValue $e.Kind $limit)), 0, $bytes, $e.At, 4) }
                $put = $limit
            }
        }
    }
    $tmp = $dll.FullName + '.q6tmp'
    [IO.File]::WriteAllBytes($tmp, $bytes); Move-Item -LiteralPath $tmp -Destination $dll.FullName -Force
    Set-Content -LiteralPath $state -Value ("$want $put " + (Get-FileHash -LiteralPath $dll.FullName -Algorithm MD5).Hash) -Encoding ASCII
    if ($want -eq '00fc0216') { Log "  PandaMart BuckMe: this save's BuckMe is the one PandaMart knows, $($dll.Name) put back as it came" }
    else {
        $lim = if ($put -ne 400000) { ", its limit in the game `$$put (deposits past it go through PandaMart's big-balance route)" } else { '' }
        Log "  PandaMart BuckMe: your BuckMe account is $want (was $had)$lim, put in $($dll.Name) (the DLL as it came: $orig)"
    }
}
function Start-Q6Game {
    $note = $null
    $b = Get-ActiveBuild
    try { Sync-NativeSettings } catch { Log "  native launcher sync: $($_.Exception.Message)" }
    Use-Build $b
    $game = Get-GameDir
    if (-not $game) { throw 'Pick the game folder first (Settings > Q6).' }
    if (-not (Test-BuildInstalled $b)) { throw "$($Builds[$b].Long) isn't installed yet: install it on the Play page." }
    if (Test-GameRunning) { throw 'The game is already running.' }
    try { Move-StrayModSaves } catch { Log "  PandaMart saves: $($_.Exception.Message)" }
    try { Repair-PandaMartBuckMe } catch { Log "  PandaMart BuckMe: $($_.Exception.Message)" }
    try { Use-ShippedDefaults $b; Use-Build $b; Sync-RayReconstruction $b } catch { Log "  shipped defaults: $($_.Exception.Message)" }
    $pf = Get-ProgressFile; Remove-Item -LiteralPath $pf -Force -ErrorAction SilentlyContinue
    $weather = (Get-WeatherModOn) -and -not (Test-PartOff 'weather')
    $genv = @{ LARP_DATA_DIR = $P.Data; LARP_PRECOMPILE_PROGRESS = $pf }
    $bind = Get-BindingsFile; if ($bind) { $genv.LARP_MNK_BINDINGS = $bind }
    New-Item -ItemType Directory -Force -Path $P.Data | Out-Null
    if ($b -eq 'vodka') {
        Sync-ViseProfiles $bin
        $cache = Join-Path $P.Cache 'vodka'; New-Item -ItemType Directory -Force -Path $cache | Out-Null
        $genv.LARP_CACHE_DIR = $cache
        $L = Get-VodkaLaunch $BState.settings $bin $weather
        foreach ($k in $L.Env.Keys) { $genv[$k] = $L.Env[$k] }
        $exe = Join-Path $bin 'vodka.exe'; if (-not (Test-Path -LiteralPath $exe)) { $exe = Join-Path $bin 'larp.exe' }
        $line = 'run ' + (Q (Join-Path $game $GameExeName)) + ' --execute ' + ($L.Args -join ' ') + ' --'
        if ($L.GameArgs.Count) { $line += ' ' + ($L.GameArgs -join ' ') }
        $log = Join-Path $P.Logs 'play-vodka.log'
        Log "Play (vodka): $exe $line"
        $null = Start-Hidden $exe $line $log $genv $bin
    } elseif ($b -eq 'bogdy') {
        Sync-ViseProfiles $bin
        $L = Get-BogdyLaunch $BState.settings $bin $weather $game
        # PandaMart (and other larp-lineage mods) keep their saves in LARP_DATA_DIR, which Bogdy doesn't
        # set: the same shared folder as on vodka and LMB, so they stay with the saves and profiles
        $L.Env.LARP_DATA_DIR = $P.Data
        # PandaMart's businesses check the game's lock function (+0x4b40) before they run: Bogdy's spin-lock
        # speed-up rewrites it (as LMB's does), so it stays off while PandaMart is on
        if ((& $parts['pandamart'].Present) -and -not (Test-PartOff 'pandamart')) { $L.Env.BOGDY_TTAS_SPINFIX = '0'; Log '  BOGDY_TTAS_SPINFIX=0: PandaMart is on' }
        New-Item -ItemType Directory -Force -Path $L.Env.BOGDY_CACHE_DIR | Out-Null
        # its own launcher removes every BOGDY_ / VICTORY_ variable it didn't set: the server's are left out too
        foreach ($k in @([Environment]::GetEnvironmentVariables().Keys)) { if ("$k" -match '^(BOGDY|VICTORY)_' -and -not $L.Env.Contains("$k")) { $L.Env["$k"] = '' } }
        $need = @(Get-RuntimeNeeds 'bogdy' | Where-Object { $_ -in 'dlss', 'streamline' })
        if ($need.Count) { $note = 'NVIDIA''s DLSS / Streamline files aren''t in Bogdy yet, so DLSS and frame generation stay off. Get them under Tools > Graphics runtimes.' }
        $exe = Get-BuildExe 'bogdy'
        $line = 'run ' + (Q (Join-Path $game $GameExeName)) + ' --execute ' + ($L.Args -join ' ') + ' --'
        if ($L.GameArgs.Count) { $line += ' ' + ($L.GameArgs -join ' ') }
        $log = Join-Path $P.Logs 'play-bogdy.log'
        Log "Play (Bogdy): $exe $line"
        $null = Start-Hidden $exe $line $log $L.Env $bin
    } else {
        $lr = Get-BuildRoot 'lmb'
        [IO.File]::WriteAllText((Join-Path $lr 'game-dir.txt'), $game, $utf8)
        Sync-ViseProfiles $bin
        if ($weather) { $o = Get-LmbOptionsFile; if ((Read-Ini $o)['weather_fix'] -ne 'off') { [void](Set-IniValue $o 'weather_fix' 'off'); Log '  weather_fix off: VarIable Weather is on' }; [void](Set-LmbTomlKey 'weather_fix' 'off') }
        # env.ini: Q6's block (saves and keys in the install folder); lines of yours outside it stay and win
        $lenv = [ordered]@{ LARP_DATA_DIR = $P.Data; LARP_MNK_BINDINGS = $bind }
        # PandaMart's businesses and empire check the game's lock function (+0x4b40) before they run; LMB's
        # spin-lock speed-up (on by default) rewrites that function, so it stays off while PandaMart is on
        if (Test-LmbV7) { $lc = Get-LmbCacheDir; if ($lc -like "$($P.Cache)*") { New-Item -ItemType Directory -Force -Path $lc | Out-Null; $lenv.LARP_CACHE_DIR = $lc } }
        if ((& $parts['pandamart'].Present) -and -not (Test-PartOff 'pandamart')) {
            $lenv.LARP_TTAS_SPINFIX = '0'; Log '  LARP_TTAS_SPINFIX=0: PandaMart is on'
            # LMB 0.7's pause-menu settings rows hook the title's text lookup in a way VISE can't chain,
            # so VISE turns its phone app events off and PandaMart's app won't open (F10 still has every setting)
            if (Test-LmbV7) { $lenv.LARP_NATIVE_SETTINGS = '0'; Log '  LARP_NATIVE_SETTINGS=0: PandaMart needs VISE phone app events' }
        }
        Set-EnvBlock (Join-Path $lr 'env.ini') $lenv
        if (Test-LmbV7) { $note = Start-LmbV7 $lr $lenv $pf $game } else {
        $st = Get-BuildState 'lmb'
        $a = '-NoProfile -ExecutionPolicy Bypass -File ' + (Q (Join-Path $lr 'bin\launch.ps1')) + ' -ProgressFile ' + (Q $pf)
        if ((Get-Opt $st.settings '_console' 'x') -eq 's') { $a += ' -SeriesS' }
        $ps = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
        Log "Play (LMB): $ps $a"
        $null = Start-Hidden $ps $a (Join-Path $P.Logs 'play-lmb.log') @{} $lr
        }
    }
    $Cfg.app.lastPlay = (Get-Date).ToString('s'); Save-Q6Config
    $note
}
function Get-LmbCacheDir {
    # LMB 0.7's shader, pipeline and image cache: Q6\CACHE\lmb (as vodka's is Q6\CACHE\vodka). A cache LMB
    # already made in %LOCALAPPDATA% stays in use (moving it means rebuilding it) until it has been moved over.
    $new = Join-Path $P.Cache 'lmb'
    $old = if ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'larp-epoch3-frontier\cache-v06' } else { $null }
    if ((Test-Path -LiteralPath (Join-Path $new 'shaders')) -or -not ($old -and (Test-Path -LiteralPath (Join-Path $old 'shaders')))) { return $new }
    $old
}
function Start-LmbV7([string]$lr, $lenv, [string]$pf, [string]$game) {
    # LMB 0.7 starts through its own larp-launcher.exe, which reads lmb.toml. Its first start moves
    # options.ini, env.ini (Q6's saves folder, keys file) and settings.ini into lmb.toml, in its own
    # window: Q6 opens that window when there is no lmb.toml yet, and starts the game with --play after.
    $exe = Join-Path $lr 'larp-launcher.exe'
    $tf = Get-LmbTomlFile
    $flat = Read-TomlFlat $tf
    if (-not $flat.Count -or "$($flat['meta.setup_done'])" -ne 'on') {
        Log "Play (LMB 0.7): first start, its own window for setup: $exe"
        $psi = New-Object System.Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.WorkingDirectory = $lr; $psi.UseShellExecute = $false
        foreach ($k in $lenv.Keys) { if ($lenv[$k]) { $psi.EnvironmentVariables[$k] = "$($lenv[$k])" } }
        [void][System.Diagnostics.Process]::Start($psi)
        return 'LMB 0.7 opened its own window for a one-time setup (it moves your LMB settings into lmb.toml). If it asks for the game folder, pick ' + $game + '. Then press Play there, or close it and press Play in Q6.'
    }
    # Q6's environment as lmb.toml [overrides] (0.7 reads env.ini only once): saves, keys, and the rest
    foreach ($k in $lenv.Keys) { if ($lenv[$k]) { [void](Set-TomlValue $tf 'overrides' $k "$($lenv[$k])" -Create) } }
    foreach ($k in 'LARP_TTAS_SPINFIX', 'LARP_NATIVE_SETTINGS', 'LARP_NATIVE_SETTINGSUI', 'LARP_CACHE_DIR') { if (-not $lenv.Contains($k)) { Remove-TomlValue $tf 'overrides' $k } }
    $genv = @{ LARP_PROGRESS_FILE = $pf; LARP_PRECOMPILE_PROGRESS = $pf }
    foreach ($k in $lenv.Keys) { $genv[$k] = $lenv[$k] }
    $a = '--play'
    Log "Play (LMB 0.7): $exe $a"
    $null = Start-Hidden $exe $a (Join-Path $P.Logs 'play-lmb.log') $genv $lr
    $null
}
function Set-EnvBlock([string]$file, $vars) {
    $begin = '# >>> Q6: written by the Q6 launcher at each Play. Lines below the block win over it.'
    $end = '# <<< Q6'
    $t = if (Test-Path -LiteralPath $file) { [IO.File]::ReadAllText($file) } else { '' }
    $outside = [regex]::Replace($t, '(?s)# >>> Q6[^\r\n]*\r?\n.*?' + [regex]::Escape($end) + '\r?\n?', '')
    $lines = @($begin); foreach ($k in $vars.Keys) { if ($vars[$k]) { $lines += "$k = $($vars[$k])" } }; $lines += $end
    $new = ($lines -join "`r`n") + "`r`n" + $outside.TrimStart("`r", "`n")
    if ($new -ne $t) { [IO.File]::WriteAllText($file, $new, $utf8) }
}

# --- Tools -----------------------------------------------------------------------------------------
function Get-CacheDir([string]$b) {
    switch ($b) { 'vodka' { Join-Path $P.Cache 'vodka' } 'bogdy' { Join-Path $P.Cache 'bogdy' } default { if (Test-LmbV7) { Get-LmbCacheDir } else { Join-Path (Get-BuildRoot 'lmb') 'cache-v06' } } }
}
function Get-ToolsInfo([string]$b) {
    Use-Build $b
    $rt = @(); if ($b -ne 'lmb' -and (Test-BuildInstalled $b)) { $rt = @(Get-RuntimeStatus $b) }
    $cache = Get-CacheDir $b
    $sr = Test-ShaderReplace $b
    [ordered]@{
        build = $b; installed = (Test-BuildInstalled $b); runtimes = $rt; runtimesScript = ($b -ne 'lmb' -and (Test-BuildInstalled $b))
        cacheDir = $cache; cacheMb = $(if (Test-Path -LiteralPath $cache) { [math]::Round(((Get-ChildItem -LiteralPath $cache -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum) / 1MB) } else { 0 })
        warmup = ($b -in 'vodka', 'bogdy'); progress = (Read-Progress); exe = (Split-Path -Leaf (Get-BuildExe $b))
        shaderReplace = $sr; prepareMode = (Get-Opt $BState.settings 'prepareMode' 'full')
        weatherMod = (Get-WeatherModOn)
    }
}
function Get-DriverCaches {
    $l = $env:LOCALAPPDATA; $u = $env:USERPROFILE
    @(
        @{ Name = 'NVIDIA DXCache'; Path = (Join-Path $l 'NVIDIA\DXCache') }
        @{ Name = 'NVIDIA per-driver DXCache'; Path = (Join-Path $u 'AppData\LocalLow\NVIDIA\PerDriverVersion\DXCache') }
        @{ Name = 'AMD DxCache'; Path = (Join-Path $l 'AMD\DxCache') }
        @{ Name = 'AMD DxcCache'; Path = (Join-Path $l 'AMD\DxcCache') }
        @{ Name = 'Windows D3DSCache'; Path = (Join-Path $l 'D3DSCache') }
    ) | Where-Object { $_.Path -and (Test-Path -LiteralPath $_.Path) }
}

# --- saves ----------------------------------------------------------------------------------------
# A save profile is a whole set of saves (every story slot, the autosave, SixM's free-roam save, and the
# game's storage). The live one is in the save folder; the others wait in save-profiles\<name>\.
function Get-SaveRoot { Join-Path $P.Data $TitleId }
function Get-SlotInfo([string]$titleDir) {
    $out = @()
    $sv = Join-Path $titleDir 'saves'
    if (-not (Test-Path -LiteralPath $sv)) { return ,$out }
    foreach ($user in Get-ChildItem -LiteralPath $sv -Directory -ErrorAction SilentlyContinue) {
        foreach ($cont in Get-ChildItem -LiteralPath $user.FullName -Directory -ErrorAction SilentlyContinue) {
            foreach ($blob in Get-ChildItem -LiteralPath $cont.FullName -Directory -ErrorAction SilentlyContinue) {
                $n = ($blob.Name -split '~')[0]
                $kind = $null; $label = $null
                if ($n -match '^SARC(\d{4})$') { $i = [int]$matches[1]; if ($i -ge 15) { $kind = 'story'; $label = 'Autosave' } else { $kind = 'story'; $label = "Save slot $($i + 1)" } }
                elseif ($n -match '^SIXM(\d{4})$') { $kind = 'sixm'; $label = 'SixM free roam' }
                elseif ($n -match '^Player$') { $kind = 'profile'; $label = 'Player profile' }
                elseif ($n -match 'Settings') { $kind = 'settings'; $label = 'Game settings' }
                else { $kind = 'other'; $label = $n }
                $vd = Get-ChildItem -LiteralPath $blob.FullName -Directory -ErrorAction SilentlyContinue | Sort-Object LastWriteTime -Descending | Select-Object -First 1
                $when = if ($vd) { $vd.LastWriteTime } else { $blob.LastWriteTime }
                $writes = if ($vd -and $vd.Name -match '^v(\d+)$') { [int]$matches[1] } else { $null }
                $size = (Get-ChildItem -LiteralPath $blob.FullName -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
                $out += [ordered]@{ id = $n; kind = $kind; label = $label; when = $when.ToString('s'); writes = $writes; kb = [math]::Round($size / 1KB) }
            }
        }
    }
    ,@($out | Sort-Object @{ e = { @{ story = 0; sixm = 1; profile = 2; settings = 3; other = 4 }[$_.kind] } }, id)
}
function Get-ProfileMetaAll { $m = Get-Opt $Cfg.app 'profiles' $null; if (-not $m) { $m = [ordered]@{}; $Cfg.app.profiles = $m }; $m }
function Get-ProfileMeta([string]$name) { $all = Get-ProfileMetaAll; if ($all.Contains($name)) { $all[$name] } else { [ordered]@{} } }
function Set-ProfileMeta([string]$name, $values) {
    $all = Get-ProfileMetaAll
    if (-not $all.Contains($name) -or -not $all[$name]) { $all[$name] = [ordered]@{} }
    foreach ($k in $values.Keys) { $all[$name][$k] = "$($values[$k])".Trim() }
    Save-Q6Config
}
function Get-SaveProfiles {
    $active = Get-Opt $Cfg.app 'saveProfile' 'Main'
    $mk = { param($n, $act, $path) $m = Get-ProfileMeta $n; [ordered]@{ name = $n; nickname = (Get-Opt $m 'nickname' ''); note = (Get-Opt $m 'note' ''); active = $act; path = $path; slots = (Get-SlotInfo $path) } }
    $list = @(& $mk $active $true (Get-SaveRoot))
    if (Test-Path -LiteralPath $P.Saves) {
        foreach ($d in Get-ChildItem -LiteralPath $P.Saves -Directory | Sort-Object Name) {
            if ($d.Name -eq $active) { continue }
            $td = Join-Path $d.FullName $TitleId; if (-not (Test-Path -LiteralPath $td)) { $td = $d.FullName }
            $list += & $mk $d.Name $false $td
        }
    }
    ,$list
}
function Test-ProfileName([string]$name) { if ($name -notmatch '^[\w .\-()]{1,40}$') { throw 'Use letters, numbers, spaces, dots, dashes or brackets (up to 40).' } }
function Rename-SaveProfile([string]$old, [string]$new) {
    Test-ProfileName $new
    if ($old -eq $new) { return }
    if (Test-Path -LiteralPath (Join-Path $P.Saves $new)) { throw "There is already a profile called $new." }
    $active = Get-Opt $Cfg.app 'saveProfile' 'Main'
    if ($old -eq $active) { $Cfg.app.saveProfile = $new; $stale = Join-Path $P.Saves $old; if (Test-Path -LiteralPath $stale) { Rename-Item -LiteralPath $stale -NewName $new } }
    else { $d = Join-Path $P.Saves $old; if (-not (Test-Path -LiteralPath $d)) { throw "No save profile called $old." }; Rename-Item -LiteralPath $d -NewName $new }
    $all = Get-ProfileMetaAll; if ($all.Contains($old)) { $all[$new] = $all[$old]; $all.Remove($old) }
    Save-Q6Config
}
function Remove-SaveProfile([string]$name) {
    $active = Get-Opt $Cfg.app 'saveProfile' 'Main'
    if ($name -eq $active) { throw 'That profile is in use. Switch to another one first.' }
    $d = Join-Path $P.Saves $name
    if (-not (Test-Path -LiteralPath $d)) { throw "No save profile called $name." }
    # into the backups (the Backups page can bring it back as a profile), not deleted
    $nick = Get-Opt (Get-ProfileMeta $name) 'nickname' ''
    $dst = Join-Path $P.Backups ("SAVES\" + (Get-Date -Format 'yyyyMMdd-HHmmss') + "-" + $name)
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
    $src = Join-Path $d $TitleId; if (-not (Test-Path -LiteralPath $src)) { $src = $d }
    Copy-SaveSet $src $dst
    New-BackupMeta $dst 'saves' "Deleted profile: $name$(if ($nick) { " ($nick)" })" 'Bring it back with Restore.' $null
    Remove-Item -LiteralPath $d -Recurse -Force
    $all = Get-ProfileMetaAll; $all.Remove($name); Save-Q6Config
}
function Find-SaveSources {
    # places with saves Q6 can import: Ignition's data, the SAVES snapshots folder, LMB's own data
    $out = @()
    $cands = @()
    $ign = Find-Ignition
    if ($ign) { $cands += @{ path = (Join-Path $ign 'bin\data'); label = 'Ignition' }; $cands += @{ path = (Join-Path $ign 'data'); label = 'Ignition' } }
    $g = Get-GameDir
    if ($g) {
        $top = Split-Path -Parent $g
        $sv = Join-Path $top 'SAVES'
        if (Test-Path -LiteralPath $sv) { foreach ($d in Get-ChildItem -LiteralPath $sv -Directory | Sort-Object Name -Descending | Select-Object -First 12) { $cands += @{ path = $d.FullName; label = "SAVES\$($d.Name)" } } }
    }
    $cands += @{ path = (Join-Path (Get-BuildRoot 'lmb') 'data'); label = 'Larp More Better (its own folder)' }
    if ($env:LOCALAPPDATA) { $cands += @{ path = (Join-Path $env:LOCALAPPDATA 'larp-epoch3-frontier\data'); label = 'Larp More Better (AppData)' } }
    foreach ($c in $cands) {
        $t = Resolve-SaveSource $c.path
        if (-not $t) { continue }
        $slots = @(Get-SlotInfo $t)
        if (-not $slots.Count) { continue }
        $when = ($slots | Sort-Object when -Descending | Select-Object -First 1).when
        $out += [ordered]@{ path = $c.path; label = $c.label; slots = $slots.Count; when = $when }
    }
    ,@($out)
}
function Resolve-SaveSource([string]$path) {
    # a folder with saves: <x>\7952987A\saves, <x>\saves, or a folder holding one of those
    if (-not $path -or -not (Test-Path -LiteralPath $path)) { return $null }
    foreach ($c in @((Join-Path $path $TitleId), $path, (Join-Path $path "data\$TitleId"))) { if (Test-Path -LiteralPath (Join-Path $c 'saves')) { return $c } }
    $hit = Get-ChildItem -LiteralPath $path -Directory -Recurse -Depth 3 -Filter 'saves' -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($hit) { return $hit.Parent.FullName }
    $null
}
function Import-Saves([string]$path, [string]$name, [string]$nickname, [string]$mode) {
    if (Test-GameRunning) { throw 'Close the game first.' }
    $path = "$path".Trim().Trim('"')
    $tmp = $null
    if ($path -match '(?i)\.zip$' -and (Test-Path -LiteralPath $path -PathType Leaf)) {
        $tmp = Join-Path $P.Temp ('import-' + (Get-Date -Format 'yyyyMMddHHmmss'))
        Expand-Archive -LiteralPath $path -DestinationPath $tmp -Force
        $path = $tmp
    }
    try {
        $src = Resolve-SaveSource $path
        if (-not $src) { throw "No saves found in $path. Pick the folder that has a saves folder (or $TitleId) in it." }
        if ($mode -eq 'replace') {
            $bk = Backup-Saves 'Before importing saves' "Replaced by: $path"
            Copy-SaveSet $src (Get-SaveRoot)
            $act = Get-Opt $Cfg.app 'saveProfile' 'Main'
            if ($nickname) { Set-ProfileMeta $act @{ nickname = $nickname } }
            return "Imported into $act. What was there is on the Backups page."
        }
        if (-not $name) { $name = 'Imported ' + (Get-Date -Format 'yyyy-MM-dd HHmm') }
        Test-ProfileName $name
        New-SaveProfile $name $src
        Set-ProfileMeta $name ([ordered]@{ nickname = $nickname; note = "Imported from $path" })
        "Imported as the profile ""$name""."
    } finally { if ($tmp) { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue } }
}
function Get-ModSaveDir([string]$titleDir) {
    # PandaMart's own saves (phonemod-saves, one record per game save slot): it writes them into
    # LARP_DATA_DIR, beside the 7952987A folder. A profile keeps them the same way (<profile>\phonemod-saves
    # beside <profile>\7952987A); a backup, or a profile without that folder level, inside it.
    if ((Split-Path -Leaf $titleDir) -eq $TitleId) { Join-Path (Split-Path -Parent $titleDir) 'phonemod-saves' } else { Join-Path $titleDir 'phonemod-saves' }
}
function Copy-SaveSet([string]$from, [string]$to) {
    # saves and storage (both are needed: saves alone reads as an empty profile), and larp-mod (the
    # built-in PandaMart's records)
    foreach ($s in 'saves', 'storage', 'larp-mod') {
        $src = Join-Path $from $s; $dst = Join-Path $to $s
        if ($s -eq 'larp-mod' -and -not (Test-Path -LiteralPath $src)) { continue }
        if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Recurse -Force }
        if (Test-Path -LiteralPath $src) { New-Item -ItemType Directory -Force -Path $to | Out-Null; Copy-Item -LiteralPath $src -Destination $dst -Recurse -Force }
    }
    # PandaMart's saves go with the game saves they belong to. A set made before Q6 kept them (an
    # older profile or backup) has none: then what is there stays, as it did before.
    $ms = Get-ModSaveDir $from; $md = Get-ModSaveDir $to
    if (Test-Path -LiteralPath $ms) {
        if (Test-Path -LiteralPath $md) { Remove-Item -LiteralPath $md -Recurse -Force }
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $md) | Out-Null
        Copy-Item -LiteralPath $ms -Destination $md -Recurse -Force
    }
}
function Move-StrayModSaves {
    # PandaMart writes beside its dll when a build starts it without LARP_DATA_DIR (as Bogdy did before
    # Q6 0.5.0): those saves are moved to the shared folder, where every build and profile finds them
    $live = Get-ModSaveDir (Get-SaveRoot)
    foreach ($k in $Builds.Keys) {
        $s = Join-Path (Get-BuildBin $k) 'mods\phonemod-saves'
        if (-not (Test-Path -LiteralPath $s)) { continue }
        if (-not (Test-Path -LiteralPath $live)) { New-Item -ItemType Directory -Force -Path $live | Out-Null }
        foreach ($f in Get-ChildItem -LiteralPath $s -Recurse -File -Force) {
            $d = Join-Path $live $f.FullName.Substring($s.Length).TrimStart('\', '/')
            # the newer copy of a record wins
            if ((Test-Path -LiteralPath $d) -and (Get-Item -LiteralPath $d).LastWriteTimeUtc -ge $f.LastWriteTimeUtc) { continue }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $d) | Out-Null
            Copy-Item -LiteralPath $f.FullName -Destination $d -Force
        }
        # the old folder stays beside the dll under another name (PandaMart no longer reads it)
        $bk = "$s.moved-$(Get-Date -Format 'yyyyMMdd-HHmmss')"
        Move-Item -LiteralPath $s -Destination $bk
        Log "  PandaMart saves from $k's mods folder moved to $live (the old folder: $bk)"
    }
}
function Switch-SaveProfile([string]$name) {
    if (Test-GameRunning) { throw 'Close the game first.' }
    $active = Get-Opt $Cfg.app 'saveProfile' 'Main'
    if ($name -eq $active) { return }
    $live = Get-SaveRoot
    $target = Join-Path $P.Saves "$name\$TitleId"
    if (-not (Test-Path -LiteralPath $target)) { $alt = Join-Path $P.Saves $name; if (Test-Path -LiteralPath (Join-Path $alt 'saves')) { $target = $alt } else { throw "No save profile called $name." } }
    # the live set goes into its own profile folder first, so nothing is lost
    Copy-SaveSet $live (Join-Path $P.Saves "$active\$TitleId")
    Copy-SaveSet $target $live
    $Cfg.app.saveProfile = $name; Save-Q6Config
    Log "save profile: $active -> $name"
}
function New-SaveProfile([string]$name, [string]$from) {
    Test-ProfileName $name
    $dst = Join-Path $P.Saves "$name\$TitleId"
    if (Test-Path -LiteralPath $dst) { throw "There is already a profile called $name." }
    $src = if ($from) { $f = $from; if (Test-Path -LiteralPath (Join-Path $f $TitleId)) { $f = Join-Path $f $TitleId }; $f } else { Get-SaveRoot }
    if (-not (Test-Path -LiteralPath (Join-Path $src 'saves'))) { throw "$src has no saves folder." }
    New-Item -ItemType Directory -Force -Path $dst | Out-Null
    Copy-SaveSet $src $dst
}
function Backup-Saves([string]$title = 'Saves backup', [string]$detail = '') {
    $prof = Get-Opt $Cfg.app 'saveProfile' 'Main'
    $live = Get-SaveRoot
    if (-not (Test-Path -LiteralPath (Join-Path $live 'saves'))) { return $null }
    $dst = Join-Path $P.Backups ("SAVES\" + (Get-Date -Format 'yyyyMMdd-HHmmss') + "-" + $prof)
    Copy-SaveSet $live $dst
    $nick = Get-Opt (Get-ProfileMeta $prof) 'nickname' ''
    New-BackupMeta $dst 'saves' "$title ($prof$(if ($nick) { ", $nick" }))" $detail $null
    try { [void](Invoke-BackupCleanup) } catch {}
    $dst
}

# --- shortcuts -----------------------------------------------------------------------------------
function New-Q6Shortcut([string]$where) {
    $dir = if ($where -eq 'start') { Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs' } else { [Environment]::GetFolderPath('Desktop') }
    $lnk = Join-Path $dir 'Q6.lnk'
    $sh = New-Object -ComObject WScript.Shell
    $s = $sh.CreateShortcut($lnk)
    $exe = Join-Path $P.Launcher 'Q6.exe'
    if (Test-Path -LiteralPath $exe) { $s.TargetPath = $exe; $s.Arguments = '' }
    else { $s.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'; $s.Arguments = '"' + (Join-Path $P.Launcher 'Q6.vbs') + '"' }
    $s.WorkingDirectory = $P.Launcher
    $s.IconLocation = (Join-Path $P.Assets 'q6.ico') + ',0'
    $s.Description = 'Q6: play with vodka or Larp More Better, your mods and settings'
    $s.Save()
    $lnk
}
function Test-Q6Shortcut([string]$where) {
    try {
        $dir = if ($where -eq 'start') { Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs' } else { [Environment]::GetFolderPath('Desktop') }
        if (-not $dir) { return $false }
        Test-Path -LiteralPath (Join-Path $dir 'Q6.lnk')
    } catch { $false }
}

# --- playtime ------------------------------------------------------------------------------------
# Q6 counts the time a build's game runs (checked every 10 s while Q6 is open). If Q6 was closed and
# opened again while the game ran, the time in between counts too (the game process is the same one).
# Ignition's own total (launcher.ini play_seconds, all of it vodka) is added once.
function Get-PlayCfg {
    $pt = Get-Opt $Cfg.app 'playtime' $null
    if (-not $pt) { $pt = [ordered]@{ vodka = 0; lmb = 0; bogdy = 0; pid = 0; until = 0; ignition = 0 }; $Cfg.app.playtime = $pt }
    foreach ($k in @($Builds.Keys) + @('pid', 'until', 'ignition')) { if (-not $pt.Contains($k)) { $pt[$k] = 0 } }
    $pt
}
function Import-IgnitionPlaytime {
    $pt = Get-PlayCfg
    if ([bool](Get-Opt $Cfg.app 'playtimeImported' $false)) { return }
    $ign = Find-Ignition
    $Cfg.app.playtimeImported = $true
    if ($ign) {
        $f = Join-Path $ign 'launcher.ini'
        if (Test-Path -LiteralPath $f) {
            $m = Select-String -LiteralPath $f -Pattern '^\s*play_seconds\s*=\s*(\d+)' | Select-Object -First 1
            if ($m) { $s = [int64]$m.Matches[0].Groups[1].Value; $pt.ignition = $s; $pt.vodka = [int64]$pt.vodka + $s; Log "  playtime: $([math]::Round($s / 3600, 1)) h imported from Ignition" }
        }
    }
    Save-Q6Config
}
function Update-Playtime {
    # (no `$p` here: PowerShell names ignore case, and a `$p` would hide Q6's `$P` folders from Get-GameProcess)
    $pt = Get-PlayCfg
    $now = [DateTimeOffset]::UtcNow.ToUnixTimeSeconds()
    foreach ($b in @($Builds.Keys)) {
        $proc = $null; try { $proc = @(Get-GameProcess $b | Sort-Object Id)[0] } catch {}
        if ($null -eq $proc) { continue }
        $id = [int64]$proc.Id
        $from = $now
        # the same game (or, as with LMB 0.7, its launcher handing over to the game) carries on from the last count
        if ([int64]$pt['until'] -gt 0 -and ([int64]$pt['pid'] -eq $id -or ($now - [int64]$pt['until']) -le 60)) { $from = [int64]$pt['until'] }
        else {
            try { $from = [int64]([DateTimeOffset]$proc.StartTime).ToUnixTimeSeconds() } catch {}
            Log "  playtime: counting $b (process $id, $($proc.ProcessName), started $([math]::Round(($now - $from) / 60)) min ago)"
        }
        [int64]$add = $now - $from; if ($add -lt 0) { $add = 0 }; if ($add -gt 604800) { $add = 604800 }
        $pt[$b] = [int64]$pt[$b] + $add; $pt['pid'] = $id; $pt['until'] = $now
        if (($now - [int64](Get-Opt $Cfg.app 'playtimeSaved' 0)) -ge 60 -or $add -gt 60) { $Cfg.app['playtimeSaved'] = $now; Save-Q6Config }
        return
    }
    if ([int64]$pt['pid']) { $pt['pid'] = 0; $pt['until'] = 0; Save-Q6Config; Log "  playtime: game closed, total $([math]::Round((Get-Playtime).total / 3600, 1)) h" }
}
function Get-Playtime {
    $pt = Get-PlayCfg
    [ordered]@{ total = [int64]$pt.vodka + [int64]$pt.lmb + [int64]$pt.bogdy; vodka = [int64]$pt.vodka; lmb = [int64]$pt.lmb; bogdy = [int64]$pt.bogdy; ignition = [int64]$pt.ignition }
}
