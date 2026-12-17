<#
  Q6.Backups.ps1: the Backups page. Everything Q6 sets aside lives in the backups folder:
    <build>\<stamp>                 files an update replaced (and added.txt: files it added)
    <build>\<stamp>-removed-<mod>   a mod you removed
    SAVES\<stamp>-<profile>         a copy of your saves (before switching builds, or by hand)
  Each has a q6-backup.json (kind, title, size, pinned). Cleanup keeps the newest of each kind and
  anything pinned, then takes the oldest out until the count and size limits hold.
#>

function Get-BackupMeta([string]$dir) {
    $f = Join-Path $dir 'q6-backup.json'
    $m = Read-Json $f ([ordered]@{})
    $name = Split-Path -Leaf $dir
    $parent = Split-Path -Leaf (Split-Path -Parent $dir)
    $dirty = $false
    if (-not $m.Contains('kind')) {
        $dirty = $true
        if ($parent -eq 'saves') { $m.kind = 'saves'; $m.title = 'Saves' + $(if ($name -match '^\d{8}-\d{6}-(.+)$') { ": $($matches[1])" }) }
        elseif ($name -match '-removed-(.+)$') { $m.kind = 'removed'; $m.part = $matches[1]; $m.title = "$($matches[1]) removed"; $m.build = $parent }
        else { $m.kind = 'update'; $m.title = 'Files an update replaced'; $m.build = $parent }
    }
    if (-not $m.Contains('created')) {
        $dirty = $true
        $m.created = if ($name -match '^(\d{4})(\d\d)(\d\d)-(\d\d)(\d\d)(\d\d)') { "$($matches[1])-$($matches[2])-$($matches[3])T$($matches[4]):$($matches[5]):$($matches[6])" } else { (Get-Item -LiteralPath $dir).CreationTime.ToString('s') }
    }
    if (-not $m.Contains('bytes')) {
        $dirty = $true
        $m.bytes = [int64](Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    }
    if ($dirty) { try { Write-Json $f $m } catch {} }
    $m
}
function Get-Backups {
    $out = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $P.Backups)) { return ,$out.ToArray() }
    $root = (Resolve-Path -LiteralPath $P.Backups).Path.TrimEnd('\', '/')
    foreach ($grp in Get-ChildItem -LiteralPath $root -Directory -Force) {
        foreach ($d in Get-ChildItem -LiteralPath $grp.FullName -Directory -Force) {
            $m = Get-BackupMeta $d.FullName
            [void]$out.Add([ordered]@{
                id = $d.FullName.Substring($root.Length + 1); kind = $m.kind; build = (Get-Opt $m 'build' $null); title = $m.title
                detail = (Get-Opt $m 'detail' $null); created = $m.created; bytes = [int64]$m.bytes; pinned = [bool](Get-Opt $m 'pinned' $false)
                undone = ($d.Name -like '*-undone'); part = (Get-Opt $m 'part' $null) })
        }
    }
    ,@($out | Sort-Object { $_.created } -Descending)
}
function Resolve-BackupDir([string]$id) {
    if (-not $id -or $id -match '\.\.' -or [IO.Path]::IsPathRooted($id)) { throw 'Not a backup.' }
    $d = Join-Path $P.Backups $id
    if (-not (Test-Path -LiteralPath $d -PathType Container)) { throw 'That backup is gone.' }
    $d
}
function Set-BackupMeta([string]$dir, $values) {
    $m = Get-BackupMeta $dir
    foreach ($k in $values.Keys) { $m[$k] = $values[$k] }
    Write-Json (Join-Path $dir 'q6-backup.json') $m
}
function New-BackupMeta([string]$dir, [string]$kind, [string]$title, [string]$detail, [string]$b) {
    if (-not (Test-Path -LiteralPath $dir)) { return }
    $m = [ordered]@{ kind = $kind; title = $title; detail = $detail; build = $b; created = (Get-Date).ToString('s') }
    $m.bytes = [int64](Get-ChildItem -LiteralPath $dir -Recurse -File -Force -ErrorAction SilentlyContinue | Measure-Object Length -Sum).Sum
    Write-Json (Join-Path $dir 'q6-backup.json') $m
}

function Restore-Backup([string]$id) {
    if ((Get-GameProcess 'vodka').Count -or (Get-GameProcess 'lmb').Count) { throw 'Close the game first.' }
    $dir = Resolve-BackupDir $id
    $m = Get-BackupMeta $dir
    switch ($m.kind) {
        'saves' {
            $name = 'Restored ' + ([datetime]$m.created).ToString('yyyy-MM-dd HHmm')
            $i = 2; $base = $name; while (Test-Path -LiteralPath (Join-Path $P.Saves $name)) { $name = "$base ($i)"; $i++ }
            New-SaveProfile $name $dir
            Set-ProfileMeta $name ([ordered]@{ nickname = ''; note = "From the backup: $($m.title)" })
            return "Made the save profile ""$name"" from it. Switch to it on the Saves page."
        }
        'removed' {
            Use-Build $m.build
            $root = (Resolve-Path -LiteralPath $dir).Path.TrimEnd('\')
            foreach ($it in Get-ChildItem -LiteralPath $root -Force) {
                if ($it.Name -eq 'q6-backup.json') { continue }
                foreach ($f in @(if ($it.PSIsContainer) { Get-ChildItem -LiteralPath $it.FullName -Recurse -File -Force } else { $it })) {
                    $dst = Join-Path $ign $f.FullName.Substring($root.Length + 1)
                    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
                    Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
                }
            }
            $k = $m.part
            if ($m.Contains('customDef') -and $m.customDef) { $cm = Get-CustomMods; if (-not $cm.Contains($k)) { $cm[$k] = $m.customDef; Save-Q6Config }; Register-CustomMods }
            if ($m.Contains('files') -and $m.files) { if (-not $BState.Contains('custom') -or -not $BState.custom) { $BState.custom = [ordered]@{} }; $BState.custom[$k] = @($m.files) }
            if ($m.version) { $state[$k] = $m.version }
            Save-CurState
            try { Apply-Binds } catch {}
            Remove-Item -LiteralPath $dir -Recurse -Force
            return "$($m.title -replace ' removed$', '') is back in $($Builds[$m.build].Long)."
        }
        default {
            Use-Build $m.build
            $r = Restore-UpdateBackup $dir
            return $r
        }
    }
}
function Restore-UpdateBackup([string]$root) {
    # put back the files an update replaced, and take out the ones it added
    $root = (Resolve-Path -LiteralPath $root).Path.TrimEnd('\')
    $addedF = Join-Path $root 'added.txt'
    if (Test-Path -LiteralPath $addedF) { foreach ($r in Get-Content -LiteralPath $addedF | Where-Object { $_ }) { $f = Join-Path $ign $r; if (Test-Path -LiteralPath $f) { Remove-Item -LiteralPath $f -Force } } }
    foreach ($f in Get-ChildItem -LiteralPath $root -Recurse -File) {
        $r = $f.FullName.Substring($root.Length + 1)
        if ($r -in 'added.txt', 'q6-backup.json' -or $r -like 'outside\*') { continue }
        $dst = Join-Path $ign $r
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $dst) | Out-Null
        if (Test-Path -LiteralPath $dst) { Remove-Item -LiteralPath $dst -Force }
        Copy-Item -LiteralPath $f.FullName -Destination $dst -Force
    }
    $m = Get-BackupMeta $root
    if ($m.Contains('versions') -and $m.versions) { foreach ($k in $m.versions.Keys) { if ($m.versions[$k]) { $state[$k] = $m.versions[$k] } else { $state.Remove($k) } }; Save-CurState }
    $leaf = Split-Path -Leaf $root
    if ($leaf -notlike '*-undone') { Rename-Item -LiteralPath $root -NewName ($leaf + '-undone') }
    "Put back the files from: $($m.title)."
}
function Remove-Backup([string]$id) {
    $dir = Resolve-BackupDir $id
    Remove-Item -LiteralPath $dir -Recurse -Force
    Log "backup deleted: $id"
}

function Get-BackupLimits {
    [ordered]@{
        keep = [int](Get-Opt $Cfg.app 'backupKeep' 30)          # 0 = no limit
        maxGB = [double](Get-Opt $Cfg.app 'backupMaxGB' 20)     # 0 = no limit
        auto = [bool](Get-Opt $Cfg.app 'backupAuto' $true)
        switchSaves = [bool](Get-Opt $Cfg.app 'backupOnSwitch' $true)
        updateSaves = [bool](Get-Opt $Cfg.app 'backupOnUpdate' $true)
    }
}
function Invoke-BackupCleanup([switch]$Force) {
    $lim = Get-BackupLimits
    if (-not $Force -and -not $lim.auto) { return @() }
    $all = Get-Backups
    $newestOfKind = @{}
    foreach ($b in $all) { $kk = "$($b.kind)|$($b.build)"; if (-not $newestOfKind.ContainsKey($kk)) { $newestOfKind[$kk] = $b.id } }
    $count = 0; $bytes = [int64]0; $gone = @()
    foreach ($b in $all) {
        $protected = $b.pinned -or ($newestOfKind.Values -contains $b.id)
        $over = ($lim.keep -gt 0 -and $count + 1 -gt $lim.keep) -or ($lim.maxGB -gt 0 -and ($bytes + $b.bytes) -gt $lim.maxGB * 1GB)
        if ($over -and -not $protected) {
            try { Remove-Backup $b.id; $gone += $b.title } catch { Log "  cleanup: $($b.id): $($_.Exception.Message)" }
            continue
        }
        $count++; $bytes += $b.bytes
    }
    if ($gone.Count) { Log "backup cleanup: $($gone.Count) removed" }
    ,$gone
}
function Get-BackupsPayload {
    $all = Get-Backups
    $tb = [int64]0; foreach ($x in $all) { $tb += [int64]$x.bytes }
    [ordered]@{ backups = $all; limits = (Get-BackupLimits); totalBytes = [int64]$tb; folder = $P.Backups }
}
