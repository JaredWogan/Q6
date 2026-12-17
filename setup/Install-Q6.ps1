<#
  Install-Q6.ps1: installs or updates Q6. Run it through "Install Q6.bat".
  Asks where to put Q6: a Q6 folder is made inside the folder you pick (everything Q6 makes later, builds, mods, saves and shader cache,
  lands in that folder unless you point a part elsewhere in Q6), copies the program files,
  offers a desktop shortcut, and starts Q6. Updating keeps q6.json, builds, saves and cache.
    -Path <folder Q6 goes in>  -Desktop  -StartMenu  -NoLaunch  -Quiet   (for scripts: no window)
#>
param([string]$Path, [switch]$Desktop, [switch]$StartMenu, [switch]$NoLaunch, [switch]$Quiet)
$ErrorActionPreference = 'Stop'
# the setup's log goes in <install folder>\LOGS\install.log, like every other Q6 log. Lines from before
# the folder is known wait in memory and are written there once it is.
$script:InstallLog = $null
$script:LogLines = New-Object System.Collections.ArrayList
function Write-InstallLog([string]$m) {
    $line = "[{0:yyyy-MM-dd HH:mm:ss}] {1}" -f (Get-Date), $m
    if ($InstallLog) { try { Add-Content -LiteralPath $InstallLog -Value $line -Encoding UTF8 } catch {} } else { [void]$LogLines.Add($line) }
}
function Open-InstallLog([string]$dir) {
    try {
        $ld = Join-Path $dir 'LOGS'; New-Item -ItemType Directory -Force -Path $ld | Out-Null
        $script:InstallLog = Join-Path $ld 'install.log'
        if ($LogLines.Count) { Add-Content -LiteralPath $InstallLog -Value ([string[]]$LogLines) -Encoding UTF8; $LogLines.Clear() }
    } catch { $script:InstallLog = $null }
}
function Show-InstallError([string]$m) {
    Write-InstallLog "ERROR: $m"
    $where = if ($InstallLog) { "`r`n`r`nDetails are in $InstallLog" } else { '' }
    if ($Quiet) { Write-Host "Couldn't install Q6: $m$where"; return }
    try { Add-Type -AssemblyName System.Windows.Forms; [void][Windows.Forms.MessageBox]::Show("Couldn't install Q6:`r`n`r`n$m$where", 'Q6 setup', 'OK', 'Error') }
    catch { Write-Host "Couldn't install Q6: $m$where"; Read-Host 'Press Enter to close' }
}
# any error that isn't handled ends here: shown in a box (and written to LOGS\install.log once the folder is known)
trap { Show-InstallError ("$($_.Exception.Message)`r`n" + "$($_.InvocationInfo.PositionMessage)"); exit 1 }
Write-InstallLog "setup started from $PSScriptRoot (PowerShell $($PSVersionTable.PSVersion))"
if (-not $Quiet) {
    # the console window this runs in is hidden once the installer's own window is up
    try {
        Add-Type -Namespace Q6Setup -Name Win -MemberDefinition '[DllImport("kernel32.dll")] public static extern System.IntPtr GetConsoleWindow(); [DllImport("user32.dll")] public static extern bool ShowWindow(System.IntPtr h, int n);'
        $script:ConsoleHwnd = [Q6Setup.Win]::GetConsoleWindow()
    } catch { $script:ConsoleHwnd = [IntPtr]::Zero }
}
$payload = Join-Path $PSScriptRoot 'payload'
if (-not (Test-Path -LiteralPath (Join-Path $payload 'app\Q6.ps1'))) { throw "The installer's files are missing (setup\payload). Extract the whole Q6-Setup.zip first (right-click > Extract All), then run Install Q6.bat from the extracted folder." }
$newVer = (Get-Content -LiteralPath (Join-Path $payload 'app\version.txt') -TotalCount 1)

function Find-DefaultPath {
    # the folder Q6's own folder goes in. An earlier install wins (from its Start menu or desktop shortcut)
    foreach ($d in @([Environment]::GetFolderPath('Desktop'), (Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs'))) {
        $l = Join-Path $d 'Q6.lnk'
        if (Test-Path -LiteralPath $l) {
            try { $w = (New-Object -ComObject WScript.Shell).CreateShortcut($l).WorkingDirectory; if ($w -and (Test-Path -LiteralPath (Join-Path $w 'app\Q6.ps1'))) { return (Split-Path -Parent $w) } } catch {}
        }
    }
    # next to the game: a top folder of a drive that holds Ignition, or the game one folder down
    foreach ($dr in (Get-PSDrive -PSProvider FileSystem -ErrorAction SilentlyContinue | Where-Object { $_.Root -match '^[A-Z]:\\$' })) {
        foreach ($g in @(Get-ChildItem -LiteralPath $dr.Root -Directory -ErrorAction SilentlyContinue | ForEach-Object { $_.FullName })) {
            if (Test-Path -LiteralPath (Join-Path $g 'Ignition')) { return $g }
            foreach ($s in @(Get-ChildItem -LiteralPath $g -Directory -ErrorAction SilentlyContinue | Select-Object -First 200)) {
                if (Test-Path -LiteralPath (Join-Path $s.FullName 'game_scarlett_master.exe')) { return $g }
            }
        }
    }
    Join-Path $env:LOCALAPPDATA 'Programs'
}
function Get-InstallDir([string]$parent) {
    # the Q6 folder inside the folder you picked (or that folder itself when it already is a Q6 install)
    $parent = [Environment]::ExpandEnvironmentVariables("$parent".Trim().Trim('"')).TrimEnd('\')
    if (-not $parent) { return '' }
    if ($parent -match '^[A-Za-z]:$') { $parent += '\' }
    if (Test-Path -LiteralPath (Join-Path $parent 'app\Q6.ps1')) { return $parent }
    Join-Path $parent 'Q6'
}

function Stop-RunningQ6([string]$dir) {
    $procs = @(Get-CimInstance Win32_Process -Filter "Name='powershell.exe' OR Name='pwsh.exe'" -ErrorAction SilentlyContinue | Where-Object { $_.ProcessId -ne $PID -and $_.CommandLine -and $_.CommandLine.IndexOf((Join-Path $dir 'app\Q6.ps1'), [StringComparison]::OrdinalIgnoreCase) -ge 0 })
    foreach ($pr in $procs) { try { Stop-Process -Id $pr.ProcessId -Force -ErrorAction Stop } catch {} }
    if ($procs.Count) { Start-Sleep -Milliseconds 800 }
}

function New-Shortcut([string]$dir, [string]$where) {
    $folder = if ($where -eq 'start') { Join-Path $env:APPDATA 'Microsoft\Windows\Start Menu\Programs' } else { [Environment]::GetFolderPath('Desktop') }
    $s = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $folder 'Q6.lnk'))
    $exe = Join-Path $dir 'Q6.exe'
    if (Test-Path -LiteralPath $exe) { $s.TargetPath = $exe; $s.Arguments = '' }
    else { $s.TargetPath = Join-Path $env:SystemRoot 'System32\wscript.exe'; $s.Arguments = '"' + (Join-Path $dir 'Q6.vbs') + '"' }
    $s.WorkingDirectory = $dir
    $s.IconLocation = (Join-Path $dir 'assets\q6.ico') + ',0'
    $s.Description = 'Q6: play with vodka or Larp More Better, your mods and settings'
    $s.Save()
}

function Install-Q6([string]$parent, [bool]$desk, [bool]$start, [scriptblock]$say) {
    $parent = [Environment]::ExpandEnvironmentVariables($parent.Trim().Trim('"')).TrimEnd('\')
    if (-not $parent -or -not [IO.Path]::IsPathRooted($parent)) { throw 'Pick a folder, for example D:\Games. Q6 makes its own Q6 folder inside it.' }
    $dir = Get-InstallDir $parent
    if (Test-Path -LiteralPath $dir -PathType Leaf) { throw "$dir is a file, not a folder." }
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    Open-InstallLog $dir
    Write-InstallLog "installing $newVer into $dir"
    $isUpdate = Test-Path -LiteralPath (Join-Path $dir 'app\Q6.ps1')
    & $say 'Closing Q6 if it is open ...'
    Stop-RunningQ6 $dir
    New-Item -ItemType Directory -Force -Path $dir | Out-Null
    & $say $(if ($isUpdate) { 'Updating the program files ...' } else { 'Copying the program files ...' })
    # program folders are mirrored (old files go); your folders (builds, data, cache, saves, backups, q6.json) are never touched
    foreach ($sub in 'app', 'ui', 'assets') {
        $null = robocopy (Join-Path $payload $sub) (Join-Path $dir $sub) /MIR /R:2 /W:1 /NFL /NDL /NJH /NJS /NP
        if ($LASTEXITCODE -ge 8) { throw "Couldn't copy $sub (robocopy code $LASTEXITCODE). Is a file in $dir open?" }
    }
    foreach ($f in Get-ChildItem -LiteralPath $payload -File) { Copy-Item -LiteralPath $f.FullName -Destination $dir -Force }
    Get-ChildItem -LiteralPath $dir -Recurse -File -Include *.ps1, *.vbs, *.bat, *.js, *.html -ErrorAction SilentlyContinue | Unblock-File -ErrorAction SilentlyContinue
    # remember that the shortcut question was asked here, so Q6 doesn't ask again
    $cfgFile = Join-Path $dir 'q6.json'
    $cfg = if (Test-Path -LiteralPath $cfgFile) { try { Get-Content -LiteralPath $cfgFile -Raw | ConvertFrom-Json } catch { $null } }
    if (-not $cfg) { $cfg = [pscustomobject]@{} }
    if (-not $cfg.PSObject.Properties['app'] -or -not $cfg.app) { $cfg | Add-Member -Force -NotePropertyName app -NotePropertyValue ([pscustomobject]@{}) }
    $cfg.app | Add-Member -Force -NotePropertyName shortcutAsked -NotePropertyValue $true
    $cfg.app | Add-Member -Force -NotePropertyName installedVersion -NotePropertyValue $newVer
    [IO.File]::WriteAllText($cfgFile, ($cfg | ConvertTo-Json -Depth 20), (New-Object Text.UTF8Encoding $false))
    & $say 'Making shortcuts ...'
    if ($desk) { New-Shortcut $dir 'desktop' }
    if ($start) { New-Shortcut $dir 'start' }
    $dir
}

function Start-Q6([string]$dir) {
    $exe = Join-Path $dir 'Q6.exe'
    if (Test-Path -LiteralPath $exe) { Start-Process -FilePath $exe -WorkingDirectory $dir }
    else { Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\wscript.exe') -ArgumentList ('"' + (Join-Path $dir 'Q6.vbs') + '"') -WorkingDirectory $dir }
}

# --- no window (scripts) ---------------------------------------------------------------------------
if ($Quiet) {
    if (-not $Path) { $Path = Find-DefaultPath }
    $d = Install-Q6 $Path $Desktop.IsPresent $StartMenu.IsPresent { param($m) Write-Host $m }
    Write-Host "Q6 $newVer is in $d"
    if (-not $NoLaunch) { Start-Q6 $d }
    return
}

# --- the installer window ---------------------------------------------------------------------------
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
[Windows.Forms.Application]::EnableVisualStyles()
$bg = [Drawing.Color]::FromArgb(16, 15, 24); $panel = [Drawing.Color]::FromArgb(28, 26, 40); $text = [Drawing.Color]::FromArgb(240, 238, 246)
$mute = [Drawing.Color]::FromArgb(155, 151, 168); $accent = [Drawing.Color]::FromArgb(255, 77, 141)
$font = New-Object Drawing.Font('Segoe UI', 10)

$form = New-Object Windows.Forms.Form
$form.Text = "Install Q6 $newVer"; $form.ClientSize = New-Object Drawing.Size(560, 430); $form.StartPosition = 'CenterScreen'
$form.FormBorderStyle = 'FixedDialog'; $form.MaximizeBox = $false; $form.BackColor = $bg; $form.ForeColor = $text; $form.Font = $font
$ico = Join-Path $payload 'assets\q6.ico'; if (Test-Path -LiteralPath $ico) { try { $form.Icon = New-Object Drawing.Icon($ico) } catch { Write-InstallLog "icon: $($_.Exception.Message)" } }

$logo = New-Object Windows.Forms.PictureBox
$logo.Location = New-Object Drawing.Point(32, 28); $logo.Size = New-Object Drawing.Size(64, 64); $logo.SizeMode = 'Zoom'
$png = Join-Path $payload 'assets\q6-256.png'; if (Test-Path -LiteralPath $png) { try { $logo.Image = [Drawing.Image]::FromFile($png) } catch { Write-InstallLog "logo: $($_.Exception.Message)" } }
$form.Controls.Add($logo)

$h1 = New-Object Windows.Forms.Label
$h1.Text = 'Install Q6'; $h1.Font = New-Object Drawing.Font('Segoe UI Semibold', 20); $h1.AutoSize = $true; $h1.Location = New-Object Drawing.Point(110, 30)
$form.Controls.Add($h1)
$sub = New-Object Windows.Forms.Label
$sub.Text = 'One launcher for vodka and Larp More Better, your mods, settings and saves.'; $sub.ForeColor = $mute; $sub.AutoSize = $true; $sub.Location = New-Object Drawing.Point(112, 70)
$form.Controls.Add($sub)

$lp = New-Object Windows.Forms.Label
$lp.Text = 'Install location (a Q6 folder is made inside it)'; $lp.AutoSize = $true; $lp.Location = New-Object Drawing.Point(32, 120)
$form.Controls.Add($lp)
$tb = New-Object Windows.Forms.TextBox
$tb.Location = New-Object Drawing.Point(32, 144); $tb.Size = New-Object Drawing.Size(390, 28); $tb.BackColor = $panel; $tb.ForeColor = $text; $tb.BorderStyle = 'FixedSingle'
$tb.Text = $(if ($Path) { $Path } else { Find-DefaultPath })
$form.Controls.Add($tb)
$bb = New-Object Windows.Forms.Button
$bb.Text = 'Browse ...'; $bb.Location = New-Object Drawing.Point(432, 142); $bb.Size = New-Object Drawing.Size(96, 30); $bb.FlatStyle = 'Flat'; $bb.BackColor = $panel
$bb.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(60, 58, 76)
$form.Controls.Add($bb)
$note = New-Object Windows.Forms.Label
$note.Text = "Builds, mods, save profiles and the shader cache go in the Q6 folder too, so pick a drive with room (about 10 GB or more). You can move any of them later in Q6."
$note.ForeColor = $mute; $note.Location = New-Object Drawing.Point(32, 198); $note.Size = New-Object Drawing.Size(496, 36)
$form.Controls.Add($note)
$where = New-Object Windows.Forms.Label
$where.ForeColor = [Drawing.Color]::FromArgb(190, 160, 255); $where.Location = New-Object Drawing.Point(32, 176); $where.Size = New-Object Drawing.Size(496, 20)
$form.Controls.Add($where)

function New-Tick([string]$t, [int]$y, [bool]$on) {
    $c = New-Object Windows.Forms.CheckBox
    $c.Text = $t; $c.Checked = $on; $c.AutoSize = $true; $c.Location = New-Object Drawing.Point(32, $y); $c.ForeColor = $text
    $form.Controls.Add($c); $c
}
$cDesk = New-Tick 'Make a desktop shortcut' 242 $true
$cStart = New-Tick 'Add Q6 to the Start menu' 270 $true
$cRun = New-Tick 'Open Q6 when done' 298 (-not $NoLaunch)

$status = New-Object Windows.Forms.Label
$status.Text = ''; $status.ForeColor = $mute; $status.Location = New-Object Drawing.Point(32, 330); $status.Size = New-Object Drawing.Size(496, 36)
$form.Controls.Add($status)

$go = New-Object Windows.Forms.Button
$go.Text = 'Install'; $go.Location = New-Object Drawing.Point(388, 376); $go.Size = New-Object Drawing.Size(140, 36); $go.FlatStyle = 'Flat'
$go.BackColor = $accent; $go.ForeColor = [Drawing.Color]::FromArgb(20, 8, 16); $go.Font = New-Object Drawing.Font('Segoe UI Semibold', 10.5); $go.FlatAppearance.BorderSize = 0
$form.Controls.Add($go); $form.AcceptButton = $go
$cancel = New-Object Windows.Forms.Button
$cancel.Text = 'Cancel'; $cancel.Location = New-Object Drawing.Point(280, 376); $cancel.Size = New-Object Drawing.Size(96, 36); $cancel.FlatStyle = 'Flat'; $cancel.BackColor = $bg
$cancel.FlatAppearance.BorderColor = [Drawing.Color]::FromArgb(60, 58, 76); $cancel.DialogResult = 'Cancel'
$form.Controls.Add($cancel); $form.CancelButton = $cancel

$updateTb = {
    try {
        $d = Get-InstallDir $tb.Text
        $where.Text = if ($d) { "Q6 goes in:  $d" } else { '' }
        if ($d -and (Test-Path -LiteralPath (Join-Path $d 'app\Q6.ps1'))) { $go.Text = 'Update'; $where.Text += '  (updates it, keeping your builds, saves and settings)' } else { $go.Text = 'Install' }
    } catch { $where.Text = ''; $go.Text = 'Install' }
}
$tb.Add_TextChanged($updateTb); & $updateTb

$bb.Add_Click({
    $d = New-Object Windows.Forms.FolderBrowserDialog
    $d.Description = 'Where should Q6 go? A Q6 folder is made inside the folder you pick.'
    $d.ShowNewFolderButton = $true
    try { $cur = $tb.Text.Trim(); while ($cur -and -not (Test-Path -LiteralPath $cur)) { $cur = Split-Path -Parent $cur }; if ($cur) { $d.SelectedPath = $cur } } catch {}
    if ($d.ShowDialog($form) -eq 'OK') { $tb.Text = $d.SelectedPath }
})

$script:done = $null
$go.Add_Click({
    if ($script:done) { $form.Close(); return }
    $go.Enabled = $false; $cancel.Enabled = $false; $form.UseWaitCursor = $true
    try {
        $say = { param($m) $status.ForeColor = $mute; $status.Text = $m; [Windows.Forms.Application]::DoEvents() }
        $script:done = Install-Q6 $tb.Text $cDesk.Checked $cStart.Checked $say
        Write-InstallLog "installed $newVer in $script:done"
        $status.ForeColor = [Drawing.Color]::FromArgb(62, 230, 168)
        $status.Text = "Q6 $newVer is installed in $script:done."
        if ($cRun.Checked) { Start-Q6 $script:done; $form.Close(); return }
        $go.Text = 'Close'
    } catch {
        Write-InstallLog "install failed: $($_.Exception.Message)`r`n$($_.ScriptStackTrace)"
        $status.ForeColor = [Drawing.Color]::FromArgb(255, 93, 108); $status.Text = "Couldn't install: $($_.Exception.Message)$(if ($InstallLog) { " (details in $InstallLog)" })"
        $cancel.Enabled = $true
    } finally { $go.Enabled = $true; $form.UseWaitCursor = $false }
})

$form.Add_Shown({ if ($script:ConsoleHwnd -and $script:ConsoleHwnd -ne [IntPtr]::Zero) { try { [void][Q6Setup.Win]::ShowWindow($script:ConsoleHwnd, 0) } catch {} }; $form.Activate() })
[void]$form.ShowDialog()
