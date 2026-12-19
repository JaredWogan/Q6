<#
  Q6.Settings.ps1: the settings pages.
    Launch settings  vodka: Q6's own list below (what the vodka launcher passes to the game, as found by
                     IgnitionSync's sync), kept in builds\vodka\q6-state.json and turned into LARP_
                     variables and switches at Play.
                     LMB: read from LMB's own launcher (bin\launcher.ps1, Q6.LmbSchema.ps1) and kept in
                     its options.ini, which its bin\launch.ps1 reads at Play. A new LMB option shows up by itself.
    Game settings    the build's settings.ini in the save folder (the F10 menu's file), read from its own
                     comments: every option, its values and what it does, for whichever build wrote it.
#>
. (Join-Path $PSScriptRoot 'Q6.LmbSchema.ps1')
. (Join-Path $PSScriptRoot 'Q6.LmbView.ps1')

function C([string]$label, [string]$value) { [ordered]@{ label = $label; value = $value } }
function OnOff([string]$on = 'On', [string]$off = 'Off') { @((C $on 'on'), (C $off 'off')) }
# The settings Q6 ships with (app\templates\defaults: vodka.json and lmb.json, each build's launch settings;
# game.json, the in-game settings both share): a fresh install starts with them, and they are the defaults shown.
$script:ShippedCache = @{}
function Get-ShippedDefaults([string]$which) {
    if (-not $ShippedCache.ContainsKey($which)) { $ShippedCache[$which] = Read-Json (Join-Path $P.App "templates\defaults\$which.json") ([ordered]@{}) }
    $ShippedCache[$which]
}
function Use-ShippedDefaults([string]$b) {
    # once: the shipped settings fill in what a build (and the shared in-game settings) don't have yet
    if ($b -eq 'vodka') {
        $st = Get-BuildState 'vodka'; $sd = Get-ShippedDefaults 'vodka'; $n = 0
        foreach ($k in @($sd.Keys)) { if ($null -eq (Get-Opt $st.settings $k $null)) { $st.settings[$k] = [string]$sd[$k]; $n++ } }
        if ($n) { Save-BuildState 'vodka' $st; Log "  vodka: $n shipped default setting(s) filled in" }
    } elseif ($b -eq 'bogdy') {
        if (Test-BuildInstalled 'bogdy') { Initialize-BogdySettings }
    } elseif ((Test-BuildInstalled 'lmb') -and -not ((Test-LmbV7) -and (Test-Path -LiteralPath (Get-LmbTomlFile)))) {   # (0.7 makes lmb.toml from options.ini once)
        $st = Get-BuildState 'lmb'
        if (-not (Get-Opt $st.settings '_defaults' $null)) {
            $f = Get-LmbOptionsFile
            if (-not (Test-Path -LiteralPath $f)) { Copy-Item -LiteralPath (Join-Path $P.App 'templates\lmb-options.ini') -Destination $f }
            $sd = Get-ShippedDefaults 'lmb'
            foreach ($k in @($sd.Keys)) { if ($k -match '^[A-Za-z_][\w.]*$') { [void](Set-IniValue $f $k ([string]$sd[$k])) } }
            $st = Get-BuildState 'lmb'; $st.settings['_defaults'] = '1'; Save-BuildState 'lmb' $st
            Log "  LMB: the shipped settings put in options.ini"
        }
    }
    if (-not (Get-Opt $Cfg.app 'gameDefaults' $null)) {
        $cur = Get-GameValues; $sd = Get-ShippedDefaults 'game'; $n = 0
        foreach ($k in @($sd.Keys)) { if ($k -match '^[a-z0-9_]+$' -and "$(Get-Opt $cur $k 'default')" -eq 'default') { Set-GameSetting $k ([string]$sd[$k]); $n++ } }
        $Cfg.app['gameDefaults'] = '1'; Save-Q6Config
        Log "  in-game settings: $n shipped default(s) filled in"
    }
}
function S([string]$key, [string]$label, $choices, [string]$def, [string]$hint, [string]$type = 'choice') {
    $sd = Get-ShippedDefaults 'vodka'; if ($sd.Contains($key)) { $def = [string]$sd[$key] }
    [ordered]@{ key = $key; label = $label; choices = @($choices); default = $def; hint = $hint; type = $type } }

function Get-VodkaSchema {
    $res = @((C 'Game default' 'default'), (C '3840 x 2160 (4K)' '3840x2160'), (C '3440 x 1440 (ultrawide)' '3440x1440'), (C '2560 x 1440' '2560x1440'), (C '1920 x 1080' '1920x1080'), (C '1664 x 936' '1664x936'), (C '1280 x 720' '1280x720'))
    @(
        [ordered]@{ page = 'Game'; title = 'Starting the game'; items = @(
            (S 'console' 'Console the game sees' @((C 'Xbox Series X (best picture, 12 GB+ video memory)' 'series-x'), (C 'Xbox Series S (for 8 GB cards)' 'series-s')) 'series-x' 'Series X has full detail and textures. Series S lowers detail so it fits on 8 GB cards.')
            (S 'skipIntro' 'Skip the intro video' (OnOff 'Skip it' 'Play it') 'on' 'Goes straight to the menu. Later movies still play.')
            (S 'gameLanguage' 'Game language' @((C 'Same as Windows' 'auto'), (C 'English' 'en'), (C 'Deutsch' 'de'), (C 'Francais' 'fr'), (C 'Italiano' 'it'), (C 'Espanol' 'es'), (C 'Espanol (Mexico)' 'es-MX'), (C 'Portugues (Brasil)' 'pt-BR'), (C 'Polski' 'pl'), (C 'Russkiy' 'ru'), (C 'Japanese' 'ja'), (C 'Korean' 'ko'), (C 'Chinese (Simplified)' 'zh-CN'), (C 'Chinese (Traditional)' 'zh-TW')) 'auto' 'The language of the game''s text and voices.')
        ) }
        [ordered]@{ page = 'Game'; title = 'Add-ons you own'; items = @(
            (S 'ultimateEdition' 'Ultimate Edition content' (OnOff 'I own it' 'No') 'off' 'Only unlocks what is already in your game files.')
            (S 'viceCityPack' 'Add-on pack' (OnOff 'I own it' 'No') 'off' 'Only unlocks what is already in your game files.')
        ) }
        [ordered]@{ page = 'Display'; title = 'Screen'; items = @(
            (S 'resolution' 'Resolution' $res 'default' 'The size the game renders its picture at. Pick your monitor''s size.')
            (S 'ultrawide' 'Ultrawide (21:9) picture' (OnOff) 'off' 'For ultrawide monitors. Needs the Series X console.')
            (S 'frameRate' 'Frame-rate cap' @((C 'The game''s own (change it live in F10)' 'game'), (C '30' '30'), (C '40' '40'), (C '60' '60'), (C '90' '90'), (C '120' '120'), (C '144' '144'), (C 'No cap' 'unlimited')) '60' 'Frames a second the game aims for. Frame generation multiplies it. A number here wins over F10''s cap.')
            (S 'vsync' 'V-Sync' (OnOff) 'off' 'Waits for the monitor between frames: no tearing, a little more input delay.')
            (S 'allowTearing' 'Allow tearing (for G-Sync / FreeSync)' (OnOff) 'on' 'Leave on with a variable-refresh monitor. Turn off if you see a tear line.')
        ) }
        [ordered]@{ page = 'Display'; title = 'On-screen info'; items = @(
            (S 'perfOverlay' 'Performance panel at start' @((C 'Hidden (F9 shows it)' 'off'), (C 'Small' 'mini'), (C 'Medium' 'medium')) 'off' 'Frame rate and memory use in a corner. F9 turns it on or off in game.')
            (S 'hidePipelineBanner' 'Hide the shader-building banner' (OnOff 'Hide it' 'Show it') 'on' 'The counter at the top while shaders are built.')
            (S 'theme' 'Menu theme (F10)' @((C 'Default' 'default'), (C 'Obsidian' 'obsidian')) 'default' 'The colours of the build''s own in-game menu.')
        ) }
        [ordered]@{ page = 'Graphics'; title = 'Picture'; items = @(
            (S 'rt' 'Ray tracing' @((C 'Game default' 'default'), (C 'Hardware ray tracing' 'hardware'), (C 'Software' 'software')) 'hardware' 'Hardware uses your card''s RT cores: best lighting and reflections.')
            (S 'dlssPreset' 'DLSS model' @((C 'NVIDIA''s default' 'default'), (C 'J (transformer)' 'J'), (C 'K (transformer)' 'K'), (C 'L' 'L'), (C 'M (newest)' 'M')) 'default' 'Which DLSS AI model upscales the picture. Newer letters are sharper, a bit slower.')
            (S 'dlssInt8' 'DLSS INT8 (older RTX cards)' @((C 'Off' 'off'), (C 'On' 'on')) 'off' 'A faster DLSS path for RTX 20 and 30 cards.')
            (S 'mipBias' 'Texture sharpness' @((C 'Game default' 'default'), (C 'Sharper (-1)' '-1'), (C 'A bit sharper (-0.5)' '-0.5'), (C 'Neutral (0)' '0'), (C 'Softer (0.5)' '0.5')) 'default' 'Negative is sharper but can shimmer.')
            (S 'weatherFix' 'Weather fix' (OnOff) 'on' 'The build''s own fix for stuck weather. Kept off while VarIable Weather is on.')
        ) }
        [ordered]@{ page = 'Graphics'; title = 'Frame generation'; items = @(
            (S 'useMfgUnlocker' 'MFG Unlocker (3x-4x on RTX 20/30/40)' (OnOff) 'on' 'Lets DLSS frame generation make up to 4 frames on cards NVIDIA limits to 2x. Needs the runtimes (Tools).')
        ) }
        [ordered]@{ page = 'Performance'; title = 'Memory'; items = @(
            (S 'streamBudget' 'Streaming budget' @((C 'Game default' 'default'), (C '5000 MB' '5000'), (C '4000 MB' '4000'), (C '3000 MB' '3000'), (C '2500 MB (8 GB cards)' '2500'), (C '2000 MB' '2000'), (C '1500 MB (6 GB cards)' '1500')) 'default' 'Video memory the game may fill with textures and models. Lower it if your card runs out (textures pop in).')
            (S 'cardBudget' 'Video memory limit' @((C 'Automatic' 'default'), (C '16000 MB' '16000'), (C '12000 MB' '12000'), (C '10000 MB' '10000'), (C '8000 MB' '8000'), (C '6000 MB' '6000')) 'default' 'Holds the build under this much of your card''s memory.')
            (S 'keptMipsMb' 'Unused texture cache' @((C 'Automatic' 'default'), (C 'Off' '0'), (C '128 MB' '128'), (C '256 MB' '256'), (C '512 MB' '512')) 'default' 'Keeps recently used texture levels around so revisits don''t reload them.')
            (S 'dstorageCacheGb' 'Disk read cache' @((C 'Automatic' 'default'), (C '32 GB' '32'), (C '64 GB' '64'), (C '128 GB' '128'), (C '256 GB' '256')) 'default' 'How much unpacked game data is kept on disk to load faster.')
        ) }
        [ordered]@{ page = 'Performance'; title = 'Smoothness'; items = @(
            (S 'stutterFix' 'Stutter fix' (OnOff) 'off' 'Stops the freezes some PCs get (vodka issue #1896), for a few percent less frame rate.')
            (S 'subrenderWorkers' 'Render threads' @((C 'Automatic' 'default'), (C '2' '2'), (C '4' '4'), (C '6' '6'), (C '8' '8'), (C '12' '12'), (C '16' '16')) 'default' 'Threads that prepare each frame. Around half your CPU threads works well.')
            (S 'lazyPipelines' 'Build shaders while playing' (OnOff) 'off' 'On: starts sooner but stutters the first time you see new things. Off: builds them first.')
            (S 'asyncCompute' 'Async compute' (OnOff) 'on' 'Runs some GPU work side by side. Turn off only if you see flicker or crashes.')
            (S 'prepareMode' 'Shader warm-up (Tools)' @((C 'Full: every shader and pipeline' 'full'), (C 'Balanced: what you have seen before' 'balanced'), (C 'Fast: shaders only' 'fast')) 'full' 'What Tools > Warm up shaders builds before you play.')
        ) }
        [ordered]@{ page = 'Controller'; title = 'PlayStation controller'; items = @(
            (S 'dsInput' 'DualSense support' @((C 'Automatic' 'default'), (C 'Native (adaptive triggers, haptics)' 'native'), (C 'SDL (most compatible)' 'sdl')) 'default' 'How a PlayStation controller is read.')
            (S 'dsTriggers' 'Adaptive triggers' (OnOff) 'on' 'Trigger resistance on a DualSense.')
            (S 'dsTriggerStrength' 'Trigger strength' @((C 'Game default' 'default'), (C 'Weak' 'weak'), (C 'Medium' 'medium'), (C 'Strong' 'strong')) 'strong' 'How hard the triggers push back.')
            (S 'dsLightbar' 'Light bar' @((C 'Follow the game' 'dynamic'), (C 'Off' 'off'), (C 'Red' 'red'), (C 'Amber' 'amber'), (C 'Magenta' 'magenta'), (C 'White' 'white')) 'dynamic' 'The controller''s LED colour.')
            (S 'dsHaptics' 'Haptic feedback' (OnOff) 'on' 'Fine vibration through the DualSense''s actuators.')
        ) }
        [ordered]@{ page = 'Advanced'; title = 'Troubleshooting'; items = @(
            (S 'disableNativeMods' 'Start without mods' (OnOff 'No mods' 'Load mods') 'off' 'Starts the game with every dll / asi mod left out, to test a problem.')
            (S 'gpuCrashDiagnostics' 'GPU crash details' (OnOff) 'off' 'Writes what the graphics card was doing when it crashed into the log. A little slower.')
            (S 'extraEnv' 'Extra settings (advanced)' @() '' 'NAME=value lines passed to the game, one per line (for example LARP_HITCH_MS=100).' 'text')
        ) }
    )
}

# vodka's settings -> LARP_ variables and command-line switches (the mapping of Sync-VodkaToIgnition.ps1)
function Get-VodkaLaunch($s, [string]$bin, [bool]$weatherMod) {
    function V($k, $d) { Get-Opt $s $k $d }
    function On($k, $d) { (V $k $d) -eq 'on' }
    $e = [ordered]@{}
    $sr = Join-Path $bin 'shader-replace'; if (Test-Path -LiteralPath $sr) { $e.LARP_SHADER_REPLACE = $sr }
    foreach ($pair in @(@('LARP_STREAMLINE_DIR', 'streamline'), @('LARP_XESS_PATH', 'xess'), @('LARP_DLSS_PATH', 'dlss'), @('LARP_FSR_PATH', 'fsr'))) { $d = Join-Path $bin $pair[1]; if (Test-Path -LiteralPath $d) { $e[$pair[0]] = $d } }
    if ((V 'theme' 'default') -ne 'default') { $e.LARP_OVERLAY_THEME = V 'theme' '' }
    if ((V 'resolution' 'default') -ne 'default') { $e.LARP_RESOLUTION = V 'resolution' '' }
    if ((V 'keptMipsMb' 'default') -ne 'default') { $e.LARP_KEPT_MIPS_MB = V 'keptMipsMb' '' }
    $owned = @(); if (On 'ultimateEdition' 'off') { $owned += '9PN4LLBR8RCH' }; if (On 'viceCityPack' 'off') { $owned += '9PLVSSH8849X' }
    if ($owned.Count) { $e.LARP_OWNED = $owned -join ',' }
    if ((V 'dlssPreset' 'default') -ne 'default') { $e.LARP_DLSS_PRESET = V 'dlssPreset' '' }
    if ((V 'dlssInt8' 'off') -ne 'off') { $e.LARP_DLSS_INT8 = V 'dlssInt8' '' }
    if ((V 'rt' 'default') -ne 'default') { $e.LARP_RT = V 'rt' '' }
    if ((V 'mipBias' 'default') -ne 'default') { $e.LARP_MIP_BIAS = V 'mipBias' '' }
    if ((V 'subrenderWorkers' 'default') -ne 'default') { $e.LARP_SUBRENDER_WORKERS = V 'subrenderWorkers' '' }
    $e.LARP_LAZY_PIPELINES = $(if (On 'lazyPipelines' 'off') { 1 } else { 0 })
    $po = V 'perfOverlay' 'off'; if ($po -ne 'off') { $e.LARP_PERF_OVERLAY = $po }
    if (On 'hidePipelineBanner' 'on') { $e.LARP_HIDE_PIPELINE_BANNER = 1 }
    if ((V 'gameLanguage' 'auto') -ne 'auto') { $e.LARP_GAME_LANGUAGE = V 'gameLanguage' '' }
    $e.LARP_ULTRAWIDE = $(if (On 'ultrawide' 'off') { 1 } else { 0 })
    if (-not (On 'allowTearing' 'on')) { $e.LARP_NO_TEARING = 1 }
    if (On 'vsync' 'off') { $e.LARP_VSYNC = 1 }
    if (-not (On 'asyncCompute' 'on')) { $e.LARP_ASYNC_COMPUTE = 0 }
    $e.LARP_WEATHER_FIX = $(if ((On 'weatherFix' 'on') -and -not $weatherMod) { 1 } else { 0 })
    if (-not (On 'dsTriggers' 'on')) { $e.LARP_DS_TRIGGERS = 0 } elseif ((V 'dsTriggerStrength' 'default') -ne 'default') { $e.LARP_DS_TRIGGER_STRENGTH = V 'dsTriggerStrength' '' }
    if ((V 'dsLightbar' 'dynamic') -ne 'dynamic') { $e.LARP_DS_LIGHTBAR = V 'dsLightbar' '' }
    if (-not (On 'dsHaptics' 'on')) { $e.LARP_DS_HAPTICS = 0 }
    if (On 'disableNativeMods' 'off') { $e.LARP_NO_MODS = 1 }
    if (On 'gpuCrashDiagnostics' 'off') { $e.LARP_D3D12_DRED = 1 }
    switch (V 'dsInput' 'default') { 'native' { $e.LARP_DUALSENSE = 'native'; $e.LARP_DS_SDL = 0 } 'sdl' { $e.LARP_DUALSENSE = 'auto'; $e.LARP_DS_SDL = 1 } }
    if ((V 'dstorageCacheGb' 'default') -ne 'default') { $e.LARP_DSTORAGE_CACHE_GB = V 'dstorageCacheGb' '' }
    if (On 'useMfgUnlocker' 'on') { $m = Join-Path $bin 'mfg\MFGUnlocker.dll'; if (Test-Path -LiteralPath $m) { $e.LARP_MFG_UNLOCKER = $m } }
    $fr = V 'frameRate' '60'
    if ($fr -eq 'unlimited') { $e.LARP_FRAME_RATE = 1000 } elseif ($fr -match '^\d+$') { $e.LARP_FRAME_RATE = $fr }
    if (On 'stutterFix' 'off') { $e.LARP_DEFER_LISTS = 0 }
    if (On 'skipIntro' 'on') { $e.LARP_SKIP_INTRO = 1 }
    foreach ($l in ((V 'extraEnv' '') -split "`r?`n")) { if ($l -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') { $e[$matches[1]] = $matches[2] } }
    $cli = @('--console', (V 'console' 'series-x'))
    if ((V 'streamBudget' 'default') -match '^\d+$') { $cli += @('--stream-budget', (V 'streamBudget' '')) }
    if ((V 'cardBudget' 'default') -match '^\d+$') { $cli += @('--card-budget', (V 'cardBudget' '')) }
    $after = @(); if (On 'skipIntro' 'on') { $after += '-skipToIIS' }
    @{ Env = $e; Args = $cli; GameArgs = $after }
}

# --- Bogdy (VIctory Suspect) ---------------------------------------------------------------------------
# Most of Bogdy's settings are in the shared settings.ini (its F10 menu's file, read from its own
# default-settings.ini's comments on its settings page). Q6 keeps only what its launcher would pass at
# the start (the console, add-ons, MFG Unlocker, memory budgets) in builds\bogdy\q6-state.json.
function SB([string]$key, [string]$label, $choices, [string]$def, [string]$hint, [string]$type = 'choice') {
    $sd = Get-ShippedDefaults 'bogdy'; if ($sd.Contains($key)) { $def = [string]$sd[$key] }
    [ordered]@{ key = $key; label = $label; choices = @($choices); default = $def; hint = $hint; type = $type } }
function Get-BogdySchema {
    @(
        [ordered]@{ page = 'Game'; title = 'Starting the game'; items = @(
            (SB 'console' 'Console the game sees' @((C 'Xbox Series X (best picture, 12 GB+ video memory)' 'series-x'), (C 'Xbox Series S (for 8 GB cards)' 'series-s')) 'series-x' 'A picture mode chosen in F10 (or on the Picture page) wins over this, as in Bogdy''s own launcher.')
            (SB 'skipIntro' 'Skip the intro video' (OnOff 'Skip it' 'Play it') 'on' 'Goes straight to the menu. Later movies still play.')
        ) }
        [ordered]@{ page = 'Game'; title = 'Add-ons you own'; items = @(
            (SB 'ultimateEdition' 'Ultimate Edition content' (OnOff 'I own it' 'No') 'off' 'Only unlocks what is already in your game files.')
            (SB 'viceCityPack' 'Add-on pack' (OnOff 'I own it' 'No') 'off' 'Only unlocks what is already in your game files.')
        ) }
        [ordered]@{ page = 'Game'; title = 'Frame generation'; items = @(
            (SB 'useMfgUnlocker' 'MFG Unlocker (3x-4x on RTX 20/30/40)' (OnOff) 'off' 'Unofficial: lets DLSS frame generation make more frames on cards NVIDIA limits. Only one frame generator works at a time. Install it under Tools > Graphics runtimes.')
        ) }
        [ordered]@{ page = 'Game'; title = 'Memory'; items = @(
            (SB 'streamBudget' 'Streaming budget' @((C 'Game default' 'default'), (C '5000 MB' '5000'), (C '4000 MB' '4000'), (C '3000 MB' '3000'), (C '2500 MB (8 GB cards)' '2500'), (C '2000 MB' '2000'), (C '1500 MB (6 GB cards)' '1500')) 'default' 'Video memory the game streams textures and models into.')
            (SB 'cardBudget' 'Video memory limit' @((C 'Automatic' 'default'), (C '16000 MB' '16000'), (C '12000 MB' '12000'), (C '10000 MB' '10000'), (C '8000 MB' '8000'), (C '6000 MB' '6000')) 'default' 'Holds the build under this much of your card''s memory.')
        ) }
        [ordered]@{ page = 'Advanced'; title = 'Troubleshooting'; items = @(
            (SB 'disableNativeMods' 'Start without mods' (OnOff 'No mods' 'Load mods') 'off' 'Starts the game with every dll / asi mod left out, to test a problem.')
            (SB 'gpuCrashDiagnostics' 'GPU crash details' (OnOff) 'off' 'Writes what the graphics card was doing when it crashed into the log. A little slower.')
            (SB 'extraEnv' 'Extra settings (advanced)' @() '' 'NAME=value lines passed to the game, one per line (for example BOGDY_NV_VRAM_GUARD=1).' 'text')
        ) }
    )
}
function Get-BogdyTemplateFile {
    # Bogdy's own commented settings: its package's default-settings.ini
    $f = Join-Path (Get-BuildBin 'bogdy') 'default-settings.ini'
    if (Test-Path -LiteralPath $f) { $f } else { $null }
}
function Initialize-BogdySettings {
    # once, when Bogdy is first set up: Q6's shipped Bogdy settings, then the settings every build shares
    # taken from the build in use (vodka, else LMB), so Bogdy starts the way the others do
    $st = Get-BuildState 'bogdy'
    if (Get-Opt $st.settings '_matched' $null) { return }
    $sd = Get-ShippedDefaults 'bogdy'
    foreach ($k in @($sd.Keys)) { if ($null -eq (Get-Opt $st.settings $k $null)) { $st.settings[$k] = [string]$sd[$k] } }
    $st.settings['_matched'] = '1'; Save-BuildState 'bogdy' $st
    $from = Get-ActiveBuild; if ($from -eq 'bogdy' -or -not (Test-BuildInstalled $from)) { $from = @(Get-OtherBuilds 'bogdy' -Installed) | Select-Object -First 1 }
    if ($from) { try { [void](Sync-AllShared $from @('bogdy')) } catch { Log "  Bogdy settings match: $($_.Exception.Message)" } }
}
function Get-BogdyLaunch($s, [string]$bin, [bool]$weatherMod, [string]$game) {
    # Bogdy's settings -> its BOGDY_ / VICTORY_ variables and switches, as its own launcher puts a start
    # together (launcher/src-tauri/src/engine.rs plan()): Q6's saves, cache and keys, NVIDIA's files in bin\.
    function V($k, $d) { Get-Opt $s $k $d }
    function On($k, $d) { (V $k $d) -eq 'on' }
    $e = [ordered]@{}
    $e.BOGDY_DATA_DIR = $P.Data
    $e.BOGDY_CACHE_DIR = Join-Path $P.Cache 'bogdy'
    if ($game) { $e.BOGDY_GAME_DIR = $game.TrimEnd('\') }
    $e.BOGDY_FSR_PATH = Join-Path $bin 'fsr'
    $e.BOGDY_STREAMLINE_DIR = Join-Path $bin 'streamline'
    $e.BOGDY_DLSS_PATH = Join-Path $bin 'dlss'
    $xp = Join-Path $bin 'xess'; if (Test-Path -LiteralPath (Join-Path $xp 'libxess.dll')) { $e.BOGDY_XESS_PATH = $xp }
    $bind = Get-BindingsFile; if ($bind) { $e.BOGDY_MNK_BINDINGS = $bind }
    $e.BOGDY_PRELOAD_THREADS = 'max'
    $owned = @(); if (On 'ultimateEdition' 'off') { $owned += '9PN4LLBR8RCH' }; if (On 'viceCityPack' 'off') { $owned += '9PLVSSH8849X' }
    if ($owned.Count) { $e.BOGDY_OWNED = $owned -join ',' }
    if (On 'useMfgUnlocker' 'off') { $m = Join-Path $bin 'mfg\MFGUnlocker.dll'; if (Test-Path -LiteralPath $m) { $e.BOGDY_MFG_UNLOCKER = $m } }
    $e.VICTORY_SKIP_INTRO = $(if (On 'skipIntro' 'on') { '1' } else { '0' })
    if ($weatherMod) { $e.BOGDY_WEATHER_FIX = '0' }      # VarIable Weather: the build's own fix stays off (the variable wins over settings.ini)
    if (On 'disableNativeMods' 'off') { $e.BOGDY_NO_MODS = '1' }
    if (On 'gpuCrashDiagnostics' 'off') { $e.BOGDY_D3D12_DRED = '1' }
    foreach ($l in ((V 'extraEnv' '') -split "`r?`n")) { if ($l -match '^\s*([A-Za-z_][A-Za-z0-9_]*)\s*=\s*(.*?)\s*$') { $e[$matches[1]] = $matches[2] } }
    # the console: a picture mode chosen in F10 (settings.ini picture_mode) wins, as in Bogdy's launcher
    $console = V 'console' 'series-x'
    $gv = Get-GameValues
    $pm = "$($gv['picture_mode'])" -replace '^series-s-fsr$', 'series-s-upscaled' -replace '^1080p-fsr$', '1080p-upscaled'
    $modeSize = $null; $mode = $false
    if ($pm -in 'series-s-upscaled', 'series-s') { $console = 'series-s'; $mode = $true }
    elseif ($pm -in '1080p-to-1440p', '1080p-upscaled', 'native-1440p') { $console = 'series-x'; $modeSize = '2560x1440'; $mode = $true }
    elseif ($pm -eq 'series-x') { $console = 'series-x'; $mode = $true }
    # the output size, as its launcher works it out (engine.rs output_size): one picked in F10 for this
    # picture mode, else the picture mode's, else the file's
    $saved = "$($gv['resolution'])"; if ($saved -notmatch '^\d{3,4}x\d{3,4}$') { $saved = $null }
    $note = "$($gv['resolution_picked'])" -replace '^series-s-fsr$', 'series-s-upscaled' -replace '^1080p-fsr$', '1080p-upscaled'
    $picked = $saved -and $note -and ($note -eq $(if ($mode) { $pm } else { 'f10' }))
    $size = if ($picked) { $saved } elseif ($mode) { $modeSize } else { $saved }
    if ($size) { $e.BOGDY_RESOLUTION = $size; $e.VICTORY_RESOLUTION_SOURCE = $(if ($picked) { 'picked' } else { 'default' }) }
    $e.VICTORY_ULTRAWIDE = $(if ("$($gv['ultrawide'])" -in 'on', 'off') { "$($gv['ultrawide'])" } else { 'auto' })
    $cli = @('--console', $console)
    if ((V 'streamBudget' 'default') -match '^\d+$') { $cli += @('--stream-budget', (V 'streamBudget' '')) }
    if ((V 'cardBudget' 'default') -match '^\d+$') { $cli += @('--card-budget', (V 'cardBudget' '')) }
    $after = @(); if (On 'skipIntro' 'on') { $after += '-skipToIIS' }
    @{ Env = $e; Args = $cli; GameArgs = $after }
}

# --- the builds' own launchers ----------------------------------------------------------------------
# vodka's launcher (bin\vodka-launcher.exe) keeps its choices in %APPDATA%\app.skuza.vodka\launcher-config.json;
# LMB's (larp-launcher.exe) in options.ini (0.6) or lmb.toml (0.7), which Q6 reads as they are. Q6 copies its
# vodka settings into the vodka launcher's file before opening it, and takes back what changed there after.
$script:VodkaCfgText = @('console', 'resolution', 'gameLanguage', 'dlssPreset', 'dlssInt8', 'rt', 'dsTriggerStrength', 'dsLightbar', 'dsInput', 'prepareMode')
$script:VodkaCfgNum = @('keptMipsMb', 'mipBias', 'subrenderWorkers', 'dstorageCacheGb', 'streamBudget', 'cardBudget')
$script:VodkaCfgBool = @('skipIntro', 'ultimateEdition', 'viceCityPack', 'ultrawide', 'vsync', 'allowTearing', 'asyncCompute', 'weatherFix', 'dsTriggers', 'dsHaptics', 'lazyPipelines', 'hidePipelineBanner', 'useMfgUnlocker', 'disableNativeMods', 'gpuCrashDiagnostics')
function Get-VodkaLauncherConfigFile { if ($env:APPDATA) { Join-Path $env:APPDATA 'app.skuza.vodka\launcher-config.json' } else { $null } }
function Convert-VodkaLauncherConfig($cfg) {
    $s = [ordered]@{}
    if (-not $cfg -or -not $cfg.launch) { return $s }
    $L = $cfg.launch
    function B($v) { if ($v -eq $true -or "$v" -eq 'True') { 'on' } else { 'off' } }
    foreach ($k in $VodkaCfgText) { if ($L.Contains($k) -and "$($L[$k])") { $s[$k] = "$($L[$k])" } }
    foreach ($k in $VodkaCfgNum) { if ($L.Contains($k) -and $null -ne $L[$k]) { $s[$k] = "$($L[$k])" } }
    foreach ($k in $VodkaCfgBool) { if ($L.Contains($k) -and $null -ne $L[$k]) { $s[$k] = B $L[$k] } }
    if ($L.Contains('perfOverlay')) { $s.perfOverlay = $(if ($L.perfOverlay -eq $true) { 'medium' } else { 'off' }) }
    if ($cfg.theme -and $cfg.theme.preset) { $s.theme = "$($cfg.theme.preset)" }
    $s
}
function Export-VodkaLauncherConfig {
    # Q6's vodka settings into the vodka launcher's file (only keys it already has, in their own types)
    $f = Get-VodkaLauncherConfigFile; if (-not $f -or -not (Test-Path -LiteralPath $f)) { return }
    $cfg = Read-Json $f $null; if (-not $cfg -or -not $cfg.launch) { return }
    $L = $cfg.launch; $st = Get-BuildState 'vodka'; $n = 0
    foreach ($k in @($L.Keys)) {
        $q = Get-Opt $st.settings $k $null; if ($null -eq $q) { continue }
        $new = if ($VodkaCfgBool -contains $k) { $q -eq 'on' } elseif ($VodkaCfgNum -contains $k) { if ("$q" -match '^-?\d+$') { [int64]$q } elseif ("$q" -match '^-?\d*\.\d+$') { [double]$q } else { continue } } elseif ($VodkaCfgText -contains $k) { "$q" } elseif ($k -eq 'perfOverlay') { $q -ne 'off' } else { continue }
        if ("$($L[$k])" -cne "$new") { $L[$k] = $new; $n++ }
    }
    $th = Get-Opt $st.settings 'theme' $null
    if ($th -and $cfg.theme -and $cfg.theme.Contains('preset') -and "$($cfg.theme.preset)" -ne $th) { $cfg.theme.preset = $th; $n++ }
    if ($n) { Write-Json $f $cfg; Log "  vodka launcher: $n setting(s) copied from Q6" }
    $st = Get-BuildState 'vodka'; $st.settings['_nativeStamp'] = "$((Get-Item -LiteralPath $f).LastWriteTimeUtc.Ticks)"; Save-BuildState 'vodka' $st
}
function Sync-NativeSettings {
    # what changed in a build's own launcher since Q6 last looked: into Q6 (and the other build's shared settings)
    $f = Get-VodkaLauncherConfigFile
    if ($f -and (Test-Path -LiteralPath $f) -and (Test-BuildInstalled 'vodka')) {
        $stamp = "$((Get-Item -LiteralPath $f).LastWriteTimeUtc.Ticks)"
        $st = Get-BuildState 'vodka'; $seen = Get-Opt $st.settings '_nativeStamp' $null
        if ($seen -ne $stamp) {
            if ($seen) {
                $c = Convert-VodkaLauncherConfig (Read-Json $f $null); $n = 0
                foreach ($k in $c.Keys) { if ("$(Get-Opt $st.settings $k '')" -cne "$($c[$k])") { $st.settings[$k] = "$($c[$k])"; $n++; Save-BuildState 'vodka' $st; try { Sync-SharedSetting 'vodka' $k "$($c[$k])" } catch {}; $st = Get-BuildState 'vodka' } }
                if ($n) { Log "  vodka launcher: $n changed setting(s) taken into Q6" }
            }
            $st = Get-BuildState 'vodka'; $st.settings['_nativeStamp'] = $stamp; Save-BuildState 'vodka' $st
        }
    }
    if (Test-BuildInstalled 'lmb') {
        try { Use-LmbV7Defaults } catch { Log "  LMB 0.7 shipped settings: $($_.Exception.Message)" }
        $lf = if ((Test-LmbV7) -and (Test-Path -LiteralPath (Get-LmbTomlFile))) { Get-LmbTomlFile } else { Get-LmbOptionsFile }
        if (Test-Path -LiteralPath $lf) {
            $stamp = "$((Get-Item -LiteralPath $lf).LastWriteTimeUtc.Ticks)"
            $st = Get-BuildState 'lmb'; $seen = Get-Opt $st.settings '_nativeStamp' $null
            if ($seen -ne $stamp) {
                if ($seen -and (Test-BuildInstalled 'vodka')) { try { $n = Sync-AllShared 'lmb'; if ($n) { Log "  LMB launcher: $n shared setting(s) copied to vodka" } } catch { Log "  LMB launcher sync: $($_.Exception.Message)" } }
                $st = Get-BuildState 'lmb'; $st.settings['_nativeStamp'] = $stamp; Save-BuildState 'lmb' $st
            }
        }
    }
}
function Open-NativeLauncher([string]$b) {
    # the build's own launcher, with Q6's saves folder and keys (so a Play there uses them too)
    if ($b -eq 'bogdy') { throw 'Bogdy''s own launcher isn''t part of its release: Q6 plays it directly, with the same settings here and its F10 menu in game.' }
    Sync-NativeSettings
    $env2 = @{ LARP_DATA_DIR = $P.Data }; $bind = Get-BindingsFile; if ($bind) { $env2.LARP_MNK_BINDINGS = $bind }
    if ($b -eq 'vodka') {
        $exe = Join-Path (Get-BuildBin 'vodka') 'vodka-launcher.exe'
        if (-not (Test-Path -LiteralPath $exe)) { throw 'This vodka has no vodka-launcher.exe.' }
        try { Export-VodkaLauncherConfig } catch { Log "  vodka launcher: $($_.Exception.Message)" }
        $cache = Join-Path $P.Cache 'vodka'; New-Item -ItemType Directory -Force -Path $cache | Out-Null; $env2.LARP_CACHE_DIR = $cache
        $cwd = Get-BuildBin 'vodka'
    } else {
        $lr = Get-BuildRoot 'lmb'; $exe = Join-Path $lr 'larp-launcher.exe'
        if (Test-LmbV7) { $lc = Get-LmbCacheDir; if ($lc -like "$($P.Cache)*") { New-Item -ItemType Directory -Force -Path $lc | Out-Null; $env2.LARP_CACHE_DIR = $lc } }
        if (-not (Test-Path -LiteralPath $exe)) { $exe = Join-Path $lr 'launcher.cmd' }
        if (-not (Test-Path -LiteralPath $exe)) { throw 'This LMB has no launcher of its own.' }
        Set-EnvBlock (Join-Path $lr 'env.ini') ([ordered]@{ LARP_DATA_DIR = $P.Data; LARP_MNK_BINDINGS = $bind })
        $tf = Get-LmbTomlFile; if ((Test-LmbV7) -and (Test-Path -LiteralPath $tf)) { foreach ($k in $env2.Keys) { [void](Set-TomlValue $tf 'overrides' $k "$($env2[$k])" -Create) } }
        $cwd = $lr
    }
    $psi = New-Object System.Diagnostics.ProcessStartInfo; $psi.FileName = $exe; $psi.WorkingDirectory = $cwd; $psi.UseShellExecute = $false
    foreach ($k in $env2.Keys) { $psi.EnvironmentVariables[$k] = "$($env2[$k])" }
    [void][System.Diagnostics.Process]::Start($psi)
    Log "  opened $($Builds[$b].Long)'s own launcher: $exe"
}

function Import-VodkaSettings {
    # first start: the vodka launcher's own choices (or what IgnitionSync passed Ignition), so nothing changes
    $s = [ordered]@{}
    $cfg = $null
    if ($env:APPDATA) { $cfg = Read-Json (Join-Path $env:APPDATA 'app.skuza.vodka\launcher-config.json') $null }
    if ($cfg -and $cfg.launch) { $c = Convert-VodkaLauncherConfig $cfg; foreach ($k in $c.Keys) { $s[$k] = $c[$k] } }
    $sync = Join-Path (Split-Path -Parent $Root) 'IgnitionSync\overrides.ini'
    if (Test-Path -LiteralPath $sync) {
        $o = Read-Ini $sync
        if ($o.Contains('frame_rate')) { $v = "$($o.frame_rate)".ToLower(); $s.frameRate = $(if ($v -in 'unlimited', 'off', 'none', '0') { 'unlimited' } elseif ($v -in '', 'default') { 'game' } else { $v }) }
        if ($o.Contains('stutter_fix')) { $s.stutterFix = $(if ($o.stutter_fix -match '^(1|on|yes|true)$') { 'on' } else { 'off' }) }
    }
    if (-not $cfg) {
        $ign = Find-Ignition
        $ee = if ($ign) { Join-Path $ign 'bin\extra-env.txt' } else { $null }
        if ($ee -and (Test-Path -LiteralPath $ee)) {
            $x = @{}; foreach ($l in Get-Content -LiteralPath $ee) { if ($l -match '^\s*(LARP_\w+)\s*=\s*(.*)$') { $x[$matches[1]] = $matches[2].Trim() } }
            if ($x.LARP_RESOLUTION) { $s.resolution = $x.LARP_RESOLUTION }
            if ($x.LARP_DLSS_PRESET) { $s.dlssPreset = $x.LARP_DLSS_PRESET }
            if ($x.LARP_RT) { $s.rt = $x.LARP_RT }
            if ($x.LARP_SUBRENDER_WORKERS) { $s.subrenderWorkers = $x.LARP_SUBRENDER_WORKERS }
            if ($x.LARP_OVERLAY_THEME) { $s.theme = $x.LARP_OVERLAY_THEME }
            if ($x.LARP_OWNED) { if ($x.LARP_OWNED -match '9PN4LLBR8RCH') { $s.ultimateEdition = 'on' }; if ($x.LARP_OWNED -match '9PLVSSH8849X') { $s.viceCityPack = 'on' } }
            if ($x.LARP_DS_TRIGGER_STRENGTH) { $s.dsTriggerStrength = $x.LARP_DS_TRIGGER_STRENGTH }
            if ($x.Contains('LARP_HIDE_PIPELINE_BANNER')) { $s.hidePipelineBanner = 'on' }
            if ($x.Contains('LARP_ULTRAWIDE')) { $s.ultrawide = $(if ($x.LARP_ULTRAWIDE -eq '1') { 'on' } else { 'off' }) }
        }
        $li = if ($ign) { Join-Path $ign 'launcher.ini' } else { $null }
        if ($li -and (Test-Path -LiteralPath $li)) { $l = Read-Ini $li; if ($l.console) { $s.console = $l.console }; if ($l.Contains('intro')) { $s.skipIntro = $(if ($l.intro -eq '0') { 'on' } else { 'off' }) } }
    }
    $s
}

# --- LMB 0.7: lmb.toml -------------------------------------------------------------------------------
# LMB 0.7 keeps every launcher setting (and the game's own) in one lmb.toml beside larp-launcher.exe,
# made from options.ini, env.ini and settings.ini the first time it starts. Its keys keep their 0.6
# names, in sections ([display], [graphics], [graphics.game], [controls], [addons], [ui], [overrides]).
# Q6 reads and changes single key = value lines there and leaves the rest of the file as it is.
function Test-LmbV7 {
    $r = Get-BuildRoot 'lmb'
    (Test-Path -LiteralPath (Join-Path $r 'bin\larp.exe')) -and (Test-Path -LiteralPath (Join-Path $r 'larp-launcher.exe')) -and -not (Test-Path -LiteralPath (Join-Path $r 'bin\launch.ps1'))
}
function Get-LmbTomlFile { Join-Path (Get-BuildRoot 'lmb') 'lmb.toml' }
function ConvertFrom-TomlValue([string]$raw) {
    $r = $raw.Trim()
    if ($r -match '^"((?:[^"\\]|\\.)*)"') { return ($matches[1] -replace '\\(["\\])', '$1') }
    if ($r -match "^'([^']*)'") { return $matches[1] }
    $r = ($r -replace '\s+#.*$', '').Trim()
    if ($r -eq 'true') { return 'on' }; if ($r -eq 'false') { return 'off' }
    $r
}
function Read-TomlFlat([string]$file) {
    # "section.key" -> value (strings unquoted, true / false as on / off)
    $out = [ordered]@{}
    if (-not (Test-Path -LiteralPath $file)) { return $out }
    $sec = ''
    foreach ($l in [IO.File]::ReadAllLines($file)) {
        if ($l -match '^\s*\[\s*([A-Za-z0-9_.\-]+)\s*\]\s*(#.*)?$') { $sec = $matches[1]; continue }
        if ($l -match '^\s*("?)([A-Za-z0-9_.\-]+)\1\s*=\s*(.+?)\s*$') { $out["$sec.$($matches[2])".TrimStart('.')] = ConvertFrom-TomlValue $matches[3] }
    }
    $out
}
function Find-TomlKey($flat, [string]$key, [switch]$Game) {
    # where a 0.6 name lives in lmb.toml: the game's own keys first in [graphics.game]
    $order = if ($Game) { @('graphics.game', 'graphics', 'display', 'controls', 'addons', 'ui') } else { @('display', 'graphics', 'controls', 'addons', 'ui', 'graphics.game') }
    foreach ($sec in $order) { if ($flat.Contains("$sec.$key")) { return "$sec.$key" } }
    $null
}
function Set-TomlValue([string]$file, [string]$section, [string]$key, [string]$value, [switch]$Create, [string]$Raw) {
    # one key's value, written as the line already had it (string, true / false or number); $Create adds
    # a missing key (as a literal string) to its section, and the section if it isn't there
    $lines = New-Object System.Collections.Generic.List[string]
    if (Test-Path -LiteralPath $file) { $lines.AddRange([string[]][IO.File]::ReadAllLines($file)) }
    $sec = ''; $secEnd = -1; $hit = -1
    for ($i = 0; $i -lt $lines.Count; $i++) {
        $l = $lines[$i]
        if ($l -match '^\s*\[\s*([A-Za-z0-9_.\-]+)\s*\]') { $sec = $matches[1]; continue }
        if ($sec -eq $section) {
            if ($l.Trim()) { $secEnd = $i }
            if ($l -match ('^\s*"?' + [regex]::Escape($key) + '"?\s*=')) { $hit = $i }
        }
    }
    $lit = { param($v) if ($v -notmatch "'" -and $v -notmatch '[\r\n]') { "'$v'" } else { '"' + ($v -replace '\\', '\\' -replace '"', '\"') + '"' } }
    if ($hit -ge 0) {
        $m = [regex]::Match($lines[$hit], '^(\s*"?[A-Za-z0-9_.\-]+"?\s*=\s*)(.*?)\s*$')
        $old = $m.Groups[2].Value.Trim()
        $nv = if ($old -match '^(true|false)\b' -and $value -in 'on', 'off', 'true', 'false') { $(if ($value -in 'on', 'true') { 'true' } else { 'false' }) }
              elseif ($old -match '^-?\d+(\.\d+)?\b' -and $value -match '^-?\d+(\.\d+)?$') { $value }
              elseif ($old.StartsWith("'")) { & $lit $value }
              else { '"' + ($value -replace '\\', '\\' -replace '"', '\"') + '"' }
        $new = $m.Groups[1].Value + $nv
        if ($new -eq $lines[$hit]) { return $false }
        $lines[$hit] = $new
    } elseif ($Create) {
        $line = if ($Raw) { "$key = $Raw" } else { "$key = $(& $lit $value)" }   # $Raw: the value as TOML has it
        if ($secEnd -ge 0) { $lines.Insert($secEnd + 1, $line) }
        else {
            # a section with no lines yet: its header (found again) or a new one at the end
            $hdr = -1; for ($i = 0; $i -lt $lines.Count; $i++) { if ($lines[$i] -match ('^\s*\[\s*' + [regex]::Escape($section) + '\s*\]')) { $hdr = $i } }
            if ($hdr -ge 0) { $lines.Insert($hdr + 1, $line) } else { if ($lines.Count -and $lines[$lines.Count - 1].Trim()) { $lines.Add('') }; $lines.Add("[$section]"); $lines.Add($line) }
        }
    } else { return $false }
    [IO.File]::WriteAllText($file, (($lines -join "`r`n") + "`r`n"), $utf8)
    $true
}
function Use-LmbV7Defaults {
    # once, after LMB 0.7's own first-time setup (meta.setup_done): Q6's shipped settings
    # (templates\defaults\lmb07.toml) into lmb.toml, each key kept as the type the file has
    if (-not (Test-LmbV7)) { return }
    $tf = Get-LmbTomlFile; if (-not (Test-Path -LiteralPath $tf)) { return }
    $st = Get-BuildState 'lmb'; if (Get-Opt $st.settings '_defaults07' $null) { return }
    if ("$((Read-TomlFlat $tf)['meta.setup_done'])" -ne 'on') { return }
    $src = Join-Path $P.App 'templates\defaults\lmb07.toml'; if (-not (Test-Path -LiteralPath $src)) { return }
    $sec = ''; $n = 0
    foreach ($l in [IO.File]::ReadAllLines($src)) {
        if ($l -match '^\s*\[\s*([A-Za-z0-9_.\-]+)\s*\]') { $sec = $matches[1]; continue }
        if ($sec -and $l -match '^\s*([A-Za-z0-9_\-]+)\s*=\s*(.+?)\s*$') {
            if (Set-TomlValue $tf $sec $matches[1] (ConvertFrom-TomlValue $matches[2]) -Create -Raw $matches[2]) { $n++ }
        }
    }
    $st = Get-BuildState 'lmb'; $st.settings['_defaults07'] = '1'; Save-BuildState 'lmb' $st
    Log "  LMB 0.7: Q6's shipped settings put in lmb.toml ($n changed)"
}
function Remove-TomlValue([string]$file, [string]$section, [string]$key) {
    if (-not (Test-Path -LiteralPath $file)) { return }
    $lines = [IO.File]::ReadAllLines($file); $sec = ''; $keep = New-Object System.Collections.Generic.List[string]; $gone = $false
    foreach ($l in $lines) {
        if ($l -match '^\s*\[\s*([A-Za-z0-9_.\-]+)\s*\]') { $sec = $matches[1] }
        elseif ($sec -eq $section -and $l -match ('^\s*"?' + [regex]::Escape($key) + '"?\s*=')) { $gone = $true; continue }
        $keep.Add($l)
    }
    if ($gone) { [IO.File]::WriteAllText($file, (($keep -join "`r`n") + "`r`n"), $utf8) }
}
function Set-LmbTomlKey([string]$key, [string]$value, [switch]$Game) {
    # a 0.6 key changed in Q6 -> the same key in lmb.toml, where 0.7 has it (false: it has no such key)
    if (-not (Test-LmbV7)) { return $false }
    $f = Get-LmbTomlFile; if (-not (Test-Path -LiteralPath $f)) { return $false }
    $at = Find-TomlKey (Read-TomlFlat $f) $key -Game:$Game
    if (-not $at) { return $false }
    $i = $at.LastIndexOf('.')
    [void](Set-TomlValue $f $at.Substring(0, $i) $at.Substring($i + 1) $value)
    $true
}

# --- LMB: options.ini ------------------------------------------------------------------------------
function Get-LmbSchemaCached {
    $lp = Join-Path (Get-BuildBin 'lmb') 'launcher.ps1'
    if (-not (Test-Path -LiteralPath $lp)) {
        # LMB 0.7 has no launcher.ps1 to read: the 0.6 menu (the last one read, else Q6's copy), with only
        # the keys its lmb.toml has (Get-LmbV7Groups)
        foreach ($f in @((Join-Path $P.Run 'lmb-schema-v2.json'), (Join-Path $P.App 'templates\lmb-schema.json'))) { $c = Read-Json $f $null; if ($c -and $c.groups) { return ,@($c.groups) } }
        return @()
    }
    # LMB's own pages and wording, as its launcher has them (Q6.LmbView.ps1 sorts and words them for Q6)
    $cacheF = Join-Path $P.Run 'lmb-schema-v2.json'
    $stampV = (Get-Item -LiteralPath $lp).LastWriteTimeUtc.Ticks
    $c = Read-Json $cacheF $null
    if ($c -and "$($c.stamp)" -eq "$stampV") { return ,@($c.groups) }
    $g = Get-LmbSchema $lp      # (not @(...): that would wrap the whole list as one group)
    $out = @(foreach ($grp in $g) { [ordered]@{ page = [string]$grp.page; title = [string]$grp.title; items = @($grp.items) } })
    Write-Json $cacheF ([ordered]@{ stamp = "$stampV"; groups = $out })
    ,$out
}
function Get-LmbOptionsFile { Join-Path (Get-BuildRoot 'lmb') 'options.ini' }
function Get-LmbExtraGroup($groups) {
    # options.ini keys that LMB's launcher has no menu for (free text like owned_addons): each shows as a
    # text box, labelled from the comment above it, so nothing in options.ini is out of reach
    $known = @{}; foreach ($g in $groups) { foreach ($i in $g.items) { $known[$i.key] = $true } }
    foreach ($k in $LmbHidden) { $known[$k] = $true }
    $tpl = Join-Path $P.App 'templates\lmb-options.ini'
    $defaults = Read-Ini $tpl
    $f = Get-LmbOptionsFile; if (-not (Test-Path -LiteralPath $f)) { $f = $tpl }
    $named = @{ owned_addons = @('Owned add-ons', 'Store product IDs of add-ons, separated by commas, for example 9ABCDEFGHIJK,9LMNOPQRSTUV. "none" turns it off.') }
    $items = New-Object System.Collections.ArrayList
    $note = ''
    foreach ($l in @(Get-Content -LiteralPath $f -ErrorAction SilentlyContinue)) {
        if ($l -match '^\s*[;#]\s*(.*?)\s*$') { $note = $matches[1]; continue }
        if ($l -notmatch '^\s*([A-Za-z_][\w.]*)\s*=\s*(.*?)\s*$') { $note = ''; continue }
        $k = $matches[1]
        if (-not $known.ContainsKey($k)) {
            $known[$k] = $true
            $label = if ($named.Contains($k)) { $named[$k][0] } else { (Get-Culture).TextInfo.ToTitleCase(($k -replace '_', ' ')) }
            $hint = if ($named.Contains($k)) { $named[$k][1] } else { $note }
            [void]$items.Add([ordered]@{ key = $k; label = $label; type = 'line'; default = [string](Get-Opt $defaults $k ''); hint = $hint })
        }
        $note = ''
    }
    if ($items.Count) { [ordered]@{ page = 'Advanced'; title = 'Other options'; items = $items.ToArray() } }
}
function Get-LmbValues {
    $v = Read-Ini (Get-LmbOptionsFile)
    $tf = if (Test-LmbV7) { Read-TomlFlat (Get-LmbTomlFile) } else { $null }
    if ($tf) { foreach ($k in @($v.Keys)) { $at = Find-TomlKey $tf $k; if ($at) { $v[$k] = $tf[$at] } }; foreach ($e in $tf.GetEnumerator()) { if ($e.Key -match '^(display|graphics|controls|addons|ui|graphics\.game)\.([^.]+)$' -and -not $v.Contains($matches[2])) { $v[$matches[2]] = $e.Value } } }
    $st = Get-BuildState 'lmb'
    $v['_console'] = Get-Opt $st.settings '_console' 'x'
    $own = Get-LmbOwned; foreach ($a in $OwnedAddons) { $v["_own:$($a.id)"] = $(if ($own -contains $a.id) { 'on' } else { 'off' }) }
    if ($tf) { foreach ($p2 in @(@('9PN4LLBR8RCH', 'addons.ultimate_edition'), @('9PLVSSH8849X', 'addons.vice_city_pack'))) { if ($tf.Contains($p2[1]) -and $tf[$p2[1]] -in 'on', 'off') { $v["_own:$($p2[0])"] = $tf[$p2[1]] } } }
    foreach ($k in (Get-GameValues).GetEnumerator()) { $v["game:$($k.Key)"] = $k.Value }
    if ($tf) { foreach ($e in $tf.GetEnumerator()) { if ($e.Key -match '^graphics\.game\.(.+)$') { $v["game:$($matches[1])"] = $e.Value } }; foreach ($gk in 'upscaler', 'upscaler_mode', 'frame_generator', 'frame_generation', 'resolution', 'frame_rate', 'dlss_preset', 'sharpen_mode', 'reflex') { $at = Find-TomlKey $tf $gk -Game; if ($at) { $v["game:$gk"] = $tf[$at] } } }
    # Ray Reconstruction kept as vodka spells it (see Sync-RayReconstruction): LMB's name for it is shown
    if ($v['game:upscaler'] -eq 'dlss' -and $v['game:ray_reconstruction'] -eq 'on') { $v['game:upscaler'] = 'dlss-rr' }
    $v
}
function Set-LmbValue([string]$key, [string]$value) {
    if ($key -like '_own:*') { Set-LmbOwned ($key.Substring(5)) ($value -eq 'on'); return }
    if ($key -like 'game:*') {
        $gk = $key.Substring(5); if ($gk -notmatch '^[a-z0-9_]+$') { throw "Not a game setting: $gk" }
        $val = ($value -replace '[\r\n]+', ' ').Trim()
        Set-GameSetting $gk $val
        # Ray Reconstruction: LMB's upscaler = dlss-rr, vodka's ray_reconstruction = on, kept in step
        if ($gk -eq 'upscaler') { Set-GameSetting 'ray_reconstruction' $(if ($val -eq 'dlss-rr') { 'on' } else { 'off' }) }
        return
    }
    if ($key -like '_*') {
        $st = Get-BuildState 'lmb'; $st.settings[$key] = $value; Save-BuildState 'lmb' $st
        # LMB 0.7 keeps the console in lmb.toml ([meta] console = series-x / series-s)
        if ($key -eq '_console' -and (Test-LmbV7)) { $tf = Get-LmbTomlFile; $cur = (Read-TomlFlat $tf)['meta.console']; if ("$cur" -match '^series-') { [void](Set-TomlValue $tf 'meta' 'console' $(if ($value -eq 's') { 'series-s' } else { 'series-x' })) } }
        return
    }
    $f = Get-LmbOptionsFile
    if (-not (Test-Path -LiteralPath $f)) { Copy-Item -LiteralPath (Join-Path $P.App 'templates\lmb-options.ini') -Destination $f }
    if ($key -notmatch '^[A-Za-z_][\w.]*$') { throw "Not an option name: $key" }
    [void](Set-IniValue $f $key (($value -replace '[\r\n]+', ' ').Trim()))
    [void](Set-LmbTomlKey $key (($value -replace '[\r\n]+', ' ').Trim()))
    if ($key -eq 'fg_target' -and $value -ne 'off') {
        # dynamic frame generation is DLSS's, and needs frame generation on with room to move: turned on with it
        $g = Get-GameValues
        if ("$($g['upscaler'])" -notin 'dlss', 'dlss-rr') { Set-GameSetting 'upscaler' 'dlss' }
        if ("$($g['frame_generator'])" -notin 'dlss', 'skodar') { Set-GameSetting 'frame_generator' 'dlss' }
        if ("$($g['frame_generation'])" -notmatch '^[2-6]x$') { Set-GameSetting 'frame_generation' '6x' }
        return 'Dynamic frame generation on: DLSS upscaling and DLSS frame generation (up to 6x) were turned on with it'
    }
}

# --- settings.ini (the game's / F10's) -------------------------------------------------------------
function Get-GameSettingsFile { Join-Path $P.Data "$TitleId\settings.ini" }
function Read-SettingsComments([string]$file) {
    # sections of options from the comments: "; Title. What it does." "; Values: a, b. Takes effect ... LARP_X wins over it."
    $out = New-Object System.Collections.ArrayList
    if (-not (Test-Path -LiteralPath $file)) { return ,$out.ToArray() }
    $sec = $null; $title = $null; $desc = $null; $vals = $null; $effect = $null; $envv = $null; $pending = $null
    foreach ($l in [IO.File]::ReadAllLines($file)) {
        if ($l -match '^\s*\[([^\]]+)\]') { $sec = [ordered]@{ name = $matches[1]; items = (New-Object System.Collections.ArrayList) }; [void]$out.Add($sec); $pending = $null; continue }
        if (-not $sec) { continue }
        if ($l -match '^;\s*Values:\s*(.*)$') {
            $rest = $matches[1]
            $m = [regex]::Match($rest, '^(.*?)\.\s+(Takes effect.*)$')
            $list = if ($m.Success) { $m.Groups[1].Value } else { $rest.TrimEnd('.') }
            $tail = if ($m.Success) { $m.Groups[2].Value } else { '' }
            $vals = @($list -split ',\s*' | ForEach-Object { $_.Trim() } | Where-Object { $_ })
            $em = [regex]::Match($tail, '((?:LARP|BOGDY|VICTORY)_\w+) wins over it'); $envv = if ($em.Success) { $em.Groups[1].Value } else { $null }
            $effect = if ($tail -match 'at once|immediately') { 'live' } elseif ($tail -match 'next start|restart') { 'restart' } else { '' }
            if ($pending) { $pending.values = $vals; $pending.effect = $effect; $pending.env = $envv }
            continue
        }
        if ($l -match '^;\s*(.+)$') {
            $t = $matches[1]
            $m = [regex]::Match($t, '^([^.]{2,60}?)\.\s+(.*)$')
            if ($m.Success -and -not ($t -match '^(The compatibility|`default`|each change|default this|\(each option)|Settings whose effect')) {
                $pending = [ordered]@{ key = $null; title = $m.Groups[1].Value.Trim(); desc = $m.Groups[2].Value.Trim(); values = @(); effect = ''; env = $null; value = 'default' }
                [void]$sec.items.Add($pending)
            }
            continue
        }
        if ($l -match '^\s*([a-z0-9_]+)\s*=\s*(.*?)\s*$') {
            if ($pending -and -not $pending.key) { $pending.key = $matches[1]; $pending.value = $matches[2] }
            else { [void]$sec.items.Add([ordered]@{ key = $matches[1]; title = $matches[1]; desc = ''; values = @(); effect = ''; env = $null; value = $matches[2] }) }
            $pending = $null
        }
    }
    ,$out.ToArray()
}
function Get-GameSettings([string]$b) {
    # the live file's values and comments; options it lists without a key line get theirs from LMB's template
    # (matched by title), which also stands in when the game hasn't made the file yet
    $tplF = Join-Path (Get-BuildBin 'lmb') 'settings-template.ini'
    if (-not (Test-Path -LiteralPath $tplF)) { $tplF = Join-Path $P.App 'templates\settings-template.ini' }
    $tpl = Read-SettingsComments $tplF
    $byTitle = @{}; foreach ($s in $tpl) { foreach ($i in $s.items) { if ($i.key) { $byTitle["$($s.name)|$($i.title)"] = $i } } }
    $file = Get-GameSettingsFile
    $live = if (Test-Path -LiteralPath $file) { Read-SettingsComments $file } else { $null }
    $src = if ($live -and $b -eq 'vodka') { $live } else { $tpl }
    # Bogdy: its own options, from its package's commented default-settings.ini (the shared file may hold
    # another build's comments), with the shared file's values
    $bt = if ($b -eq 'bogdy') { Get-BogdyTemplateFile } else { $null }
    if ($bt) { $src = Read-SettingsComments $bt }
    $liveVals = @{}
    if ($live) { foreach ($s in $live) { foreach ($i in $s.items) { if ($i.key) { $liveVals[$i.key] = $i.value } } } }
    $names = @{ picture = 'Picture'; untested = 'Untested (may change nothing)'; layer = 'Compatibility layer'; textures = 'Textures'; ray_tracing = 'Ray tracing'; controller = 'Controller'; monitor = 'Overlay (F9)' }
    $res = @(foreach ($s in $src) {
        $items = @(foreach ($i in $s.items) {
            $k = $i.key; if (-not $k) { $t = $byTitle["$($s.name)|$($i.title)"]; if ($t) { $k = $t.key } }
            if (-not $k -or -not $i.values.Count) { continue }
            $v = if ($liveVals.ContainsKey($k)) { $liveVals[$k] } else { 'default' }
            $d = ($i.desc -split '(?<=\.)\s+' | Select-Object -First 2) -join ' '
            [ordered]@{ key = $k; label = $i.title; hint = $d; full = $i.desc; choices = @($i.values | ForEach-Object { [ordered]@{ label = $(if ($_ -eq 'default') { 'Game default' } else { $_ }); value = $_ } }); default = 'default'; value = $v; effect = $i.effect; env = $i.env }
        })
        if ($items.Count) { [ordered]@{ page = $(if ($names.Contains($s.name)) { $names[$s.name] } else { $s.name }); title = $(if ($names.Contains($s.name)) { $names[$s.name] } else { $s.name }); items = $items } }
    })
    @{ groups = $res; file = $file; exists = [bool]$live }
}
function Get-MonitorSize {
    # the main screen's size in pixels, e.g. 2560x1440 (once per run: the video card query takes a moment)
    if ($script:MonitorSize) { return $script:MonitorSize }
    $script:MonitorSize = try {
        $c = @(Get-CimInstance Win32_VideoController -ErrorAction Stop | Where-Object { $_.CurrentHorizontalResolution -gt 0 }) | Select-Object -First 1
        if ($c) { "$($c.CurrentHorizontalResolution)x$($c.CurrentVerticalResolution)" } else { '' }
    } catch { '' }
    $script:MonitorSize
}
function Get-GameValues {
    # the game's settings file: key -> value (the last line of a key wins, as in the game; comments after a value dropped)
    $out = @{}
    $f = Get-GameSettingsFile
    if (-not (Test-Path -LiteralPath $f)) { return $out }
    foreach ($l in [IO.File]::ReadAllLines($f)) { if ($l -match '^\s*([a-z0-9_]+)\s*=\s*(.*?)\s*$') { $out[$matches[1]] = ($matches[2] -replace '\s*[;#].*$', '').Trim() } }
    $out
}
function Sync-RayReconstruction([string]$b) {
    # Ray Reconstruction is spelled differently by the two builds in their shared settings.ini: vodka
    # reads ray_reconstruction = on next to upscaler = dlss; LMB ignores that key and wants upscaler =
    # dlss-rr instead (vodka doesn't know dlss-rr). ray_reconstruction keeps the choice; before each
    # start the upscaler line is set to what the build starting reads.
    $v = Get-GameValues
    $up = "$($v['upscaler'])"; $rr = "$($v['ray_reconstruction'])"
    if ($up -eq 'dlss-rr' -and $rr -ne 'on') { Set-GameSetting 'ray_reconstruction' 'on'; $rr = 'on' }
    if ($b -eq 'lmb' -and $rr -eq 'on' -and $up -eq 'dlss') { Set-GameSetting 'upscaler' 'dlss-rr'; Log '  Ray Reconstruction: upscaler = dlss-rr for LMB' }
    if ($b -in 'vodka', 'bogdy' -and $up -eq 'dlss-rr') { Set-GameSetting 'upscaler' 'dlss'; Log "  Ray Reconstruction: upscaler = dlss with ray_reconstruction = on for $b" }
}
function Set-GameSetting([string]$key, [string]$value, [string]$b) {
    $file = Get-GameSettingsFile
    if (-not (Test-Path -LiteralPath $file)) {
        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $file) | Out-Null
        $tplF = Join-Path (Get-BuildBin 'lmb') 'settings-template.ini'; if (-not (Test-Path -LiteralPath $tplF)) { $tplF = Join-Path $P.App 'templates\settings-template.ini' }
        if ($b -eq 'bogdy' -and (Get-BogdyTemplateFile)) { $tplF = Get-BogdyTemplateFile }
        Copy-Item -LiteralPath $tplF -Destination $file
    }
    $t = [IO.File]::ReadAllText($file)
    $nl = if ($t -match "`r`n") { "`r`n" } else { "`n" }
    $re = '(?m)^(\s*' + [regex]::Escape($key) + '\s*=)[^\r\n]*'
    if ($t -match $re) { $t = [regex]::Replace($t, $re, { param($m) $m.Groups[1].Value + ' ' + $value }, 1) }
    else {
        # no key line: after its comment block (found by the LMB template's title for it), else at the end
        $tplF = Join-Path $P.App 'templates\settings-template.ini'
        $title = $null; foreach ($s in (Read-SettingsComments $tplF)) { foreach ($i in $s.items) { if ($i.key -eq $key) { $title = $i.title } } }
        $at = -1
        # a Bogdy option (not in the shared template): with its comment lines from Bogdy's own file, at the end
        $bt = Get-BogdyTemplateFile
        if (-not $title -and $bt) {
            $bm = [regex]::Match([IO.File]::ReadAllText($bt), '(?m)((?:^;[^\r\n]*\r?\n)+)^\s*' + [regex]::Escape($key) + '\s*=')
            if ($bm.Success) { $t = $t.TrimEnd("`r", "`n") + $nl + $nl + ($bm.Groups[1].Value -replace '\r?\n', $nl) + "$key = $value$nl"; $at = -2 }
        }
        if ($title) { $m = [regex]::Match($t, '(?m)^;\s*' + [regex]::Escape($title) + '\.[^\r\n]*\r?\n;\s*Values:[^\r\n]*\r?\n'); if ($m.Success) { $at = $m.Index + $m.Length } }
        if ($at -ge 0) { $t = $t.Substring(0, $at) + "$key = $value$nl" + $t.Substring($at) } elseif ($at -eq -1) { $t = $t.TrimEnd("`r", "`n") + $nl + "$key = $value$nl" }
    }
    [IO.File]::WriteAllText($file, $t, $utf8)
    # LMB 0.7 keeps the game's settings in its lmb.toml too: the same change there
    try { [void](Set-LmbTomlKey $key $value -Game) } catch { Log "  lmb.toml: $($_.Exception.Message)" }
}

# --- settings the builds share ---------------------------------------------------------------------
# The mouse and keyboard keys are one file for every build (bindings.ini in SAVES, passed to each at
# Play), saves and the in-game settings (settings.ini, the F10 menu's) are one folder. These launch
# settings mean the same in each: changing one in any build changes it in the others.
# Each entry is in vodka's values. v / l / b: the key in vodka's settings, in LMB's options.ini and in
# Bogdy's (game:x is the shared settings.ini's x; b2 a second Bogdy key that takes the same value);
# vl / vb: vodka's value -> LMB's / Bogdy's (no vb: the same values); rv / bv: back to vodka's, where it
# isn't just vl / vb reversed. An entry with no b isn't Bogdy's.
$script:SharedSettings = @(
    @{ v = 'console'; l = '_console'; vl = @{ 'series-x' = 'x'; 'series-s' = 's' }; b = 'console' }
    @{ v = 'skipIntro'; l = 'movies'; vl = @{ on = 'intro'; off = 'off' }; rv = @{ intro = 'on'; once = 'on'; all = 'on'; off = 'off' }; b = 'skipIntro' }
    @{ v = 'vsync'; l = 'vsync'; vl = @{ on = 'on'; off = 'off' }; rv = @{ on = 'on'; off = 'off'; default = 'off' }; b = 'game:vsync'; vb = @{ on = 'on'; off = 'off' }; bv = @{ on = 'on'; off = 'off'; default = 'off' } }
    @{ v = 'allowTearing'; l = 'no_tearing'; vl = @{ on = 'default'; off = 'on' }; rv = @{ default = 'on'; off = 'on'; on = 'off' } }
    @{ v = 'dlssPreset'; l = 'dlss_preset'; vl = @{ default = 'default'; J = 'j'; K = 'k'; L = 'l'; M = 'm' }; b = 'game:dlss_preset'; vb = @{ default = 'default'; J = 'J'; K = 'K'; L = 'L'; M = 'M' } }
    @{ v = 'weatherFix'; l = 'weather_fix'; vl = @{ on = 'on'; off = 'off' }; b = 'game:weather_fix'; vb = @{ on = 'on'; off = 'off' } }
    @{ v = 'useMfgUnlocker'; l = 'mfg_unlocker'; vl = @{ on = 'auto'; off = 'off' }; rv = @{ auto = 'on'; on = 'on'; off = 'off' }; b = 'useMfgUnlocker' }
    @{ v = 'streamBudget'; l = 'stream_budget'; vl = @{ default = 'default'; '5000' = '5000'; '4000' = '4000' }; b = 'streamBudget' }
    @{ v = 'cardBudget'; l = 'card_budget'; vl = @{ default = 'default'; '16000' = '16384'; '12000' = '12288'; '10000' = '10240'; '8000' = '8192' }; b = 'cardBudget' }
    @{ v = 'gpuCrashDiagnostics'; l = 'gpu_debug'; vl = @{ on = 'on'; off = 'off' }; b = 'gpuCrashDiagnostics' }
    @{ v = 'dsTriggers'; l = 'ds_triggers'; vl = @{ on = 'auto'; off = 'off' }; b = 'game:ds_triggers'; vb = @{ on = 'on'; off = 'off' }; bv = @{ on = 'on'; auto = 'on'; default = 'on'; off = 'off' } }
    @{ v = 'dsHaptics'; l = 'ds_haptics'; vl = @{ on = 'auto'; off = 'off' }; b = 'game:ds_haptics'; vb = @{ on = 'on'; off = 'off' }; bv = @{ on = 'on'; auto = 'on'; default = 'on'; off = 'off' } }
    @{ v = 'dsTriggerStrength'; l = 'ds_trigger_strength'; vl = @{ weak = 'weak'; medium = 'medium'; strong = 'strong' }; b = 'game:ds_strength_left'; b2 = 'game:ds_strength_right'; vb = @{ weak = 'weak'; medium = 'medium'; strong = 'strong' } }
    @{ v = 'dsLightbar'; l = 'ds_lightbar'; vl = @{ dynamic = 'game'; off = 'off'; red = 'red'; amber = 'amber'; magenta = 'magenta'; white = 'white' }; b = 'game:ds_lightbar'; vb = @{ dynamic = 'default'; off = 'off'; red = 'red'; amber = 'amber'; magenta = 'magenta'; white = 'white' } }
    @{ v = 'resolution'; l = 'game:resolution'; vl = @{ default = 'default'; '3840x2160' = '3840x2160'; '3440x1440' = '3440x1440'; '2560x1440' = '2560x1440'; '1920x1080' = '1920x1080'; '1664x936' = '1664x936'; '1280x720' = '1280x720' }; b = 'game:resolution'; vb = @{ default = 'default'; '3840x2160' = '3840x2160'; '3440x1440' = '3440x1440'; '2560x1440' = '2560x1440'; '1920x1080' = '1920x1080'; '1664x936' = '1664x936'; '1280x720' = '1280x720' } }
    @{ v = 'frameRate'; l = 'game:frame_rate'; vl = @{ game = 'default'; '30' = '30'; '40' = '40'; '60' = '60'; '120' = '120'; unlimited = 'unlimited' }; b = 'game:frame_rate'; vb = @{ game = 'default'; '30' = '30'; '40' = '40'; '60' = '60'; '120' = '120'; unlimited = 'unlimited' } }
    @{ v = 'ultimateEdition'; l = '_own:9PN4LLBR8RCH'; vl = @{ on = 'on'; off = 'off' }; b = 'ultimateEdition' }
    @{ v = 'viceCityPack'; l = '_own:9PLVSSH8849X'; vl = @{ on = 'on'; off = 'off' }; b = 'viceCityPack' }
)
function Get-SharedKey($s, [string]$b) { switch ($b) { 'vodka' { $s.v } 'lmb' { $s.l } 'bogdy' { $s.b } default { $null } } }
function Get-SharedKeys([string]$b) { @($SharedSettings | ForEach-Object { Get-SharedKey $_ $b } | Where-Object { $_ }) }
function ConvertTo-SharedCanon($s, [string]$from, [string]$value) {
    # a build's value in vodka's terms, or $null where it has none
    if ($from -eq 'vodka') { return $value }
    $to = if ($from -eq 'lmb') { $s.vl } else { $s.vb }; $back = if ($from -eq 'lmb') { $s.rv } else { $s.bv }
    if ($back) { if ($back.ContainsKey($value)) { return $back[$value] }; return $null }
    if (-not $to) { return $value }
    foreach ($k in $to.Keys) { if ($to[$k] -ceq $value) { return $k } }
    $null
}
function ConvertFrom-SharedCanon($s, [string]$to, [string]$value) {
    if ($null -eq $value) { return $null }
    if ($to -eq 'vodka') { return $value }
    $m = if ($to -eq 'lmb') { $s.vl } else { $s.vb }
    if (-not $m) { return $value }
    if ($m.ContainsKey($value)) { return $m[$value] }
    $null
}
function Get-SharedMatch($s, [string]$from, [string]$value, [string]$to) {
    # the value in build $to for build $from's $value, or $null where it has none to match
    if (-not $to) { $to = if ($from -eq 'vodka') { 'lmb' } else { 'vodka' } }
    ConvertFrom-SharedCanon $s $to (ConvertTo-SharedCanon $s $from $value)
}
function Set-BogdyValue([string]$key, [string]$value) {
    if ($key -like 'game:*') {
        $gk = $key.Substring(5); if ($gk -notmatch '^[a-z0-9_]+$') { throw "Not a game setting: $gk" }
        Set-GameSetting $gk (($value -replace '[\r\n]+', ' ').Trim()) 'bogdy'
        return
    }
    $st = Get-BuildState 'bogdy'; $st.settings[$key] = $value; Save-BuildState 'bogdy' $st
}
function Set-SharedValue($s, [string]$to, [string]$value) {
    switch ($to) {
        'lmb' { if (Test-BuildInstalled 'lmb') { [void](Set-LmbValue $s.l $value) } else { $st = Get-BuildState 'lmb'; $st.settings[$s.l] = $value; Save-BuildState 'lmb' $st } }
        'bogdy' { Set-BogdyValue $s.b $value; if ($s.b2) { Set-BogdyValue $s.b2 $value } }
        default { $st = Get-BuildState 'vodka'; $st.settings[$s.v] = $value; Save-BuildState 'vodka' $st }
    }
}
function Sync-SharedSetting([string]$from, [string]$key, [string]$value) {
    # one setting changed in $from: the same in every other build that has it
    foreach ($s in $SharedSettings) {
        if ((Get-SharedKey $s $from) -ne $key) { continue }
        foreach ($to in Get-OtherBuilds $from) {
            $k2 = Get-SharedKey $s $to; if (-not $k2) { continue }
            # (LMB and Bogdy both keep resolution and frame rate in the shared settings.ini: nothing to copy)
            if ($k2 -like 'game:*' -and $k2 -eq $key) { continue }
            $m = Get-SharedMatch $s $from $value $to
            if ($null -ne $m) { Set-SharedValue $s $to $m }
        }
        return
    }
}
function Get-BuildSettingValues([string]$b) {
    if ($b -eq 'vodka') { $st = Get-BuildState 'vodka'; $vals = @{}; foreach ($g in Get-VodkaSchema) { foreach ($i in $g.items) { $vals[$i.key] = [string](Get-Opt $st.settings $i.key $i.default) } }; return $vals }
    if ($b -eq 'bogdy') {
        $st = Get-BuildState 'bogdy'; $gv = Get-GameValues; $defs = @{}
        foreach ($g in Get-BogdySchema) { foreach ($i in $g.items) { $defs[$i.key] = [string]$i.default } }
        $vals = @{}
        foreach ($s in $SharedSettings) { foreach ($k in @($s.b, $s.b2)) { if (-not $k) { continue }; $vals[$k] = if ($k -like 'game:*') { [string](Get-Opt $gv $k.Substring(5) 'default') } else { [string](Get-Opt $st.settings $k (Get-Opt $defs $k '')) } } }
        return $vals
    }
    $v = Get-LmbValues; $defs = @{}
    foreach ($g in @(Get-LmbSchemaCached)) { foreach ($i in @($g.items)) { $defs[$i.key] = [string]$i.default } }
    $vals = @{}; foreach ($s in $SharedSettings) { $vals[$s.l] = [string](Get-Opt $v $s.l (Get-Opt $defs $s.l '')) }
    $vals
}
function Sync-AllShared([string]$from, [string[]]$to) {
    # every shared setting copied from one build to the others (Settings > "Match ...")
    if (-not $Builds.Contains($from)) { $from = 'vodka' }
    if (-not $to) { $to = @(Get-OtherBuilds $from) }
    $src = Get-BuildSettingValues $from
    $n = 0
    foreach ($t in $to) {
        if ($t -eq 'lmb' -and -not (Test-BuildInstalled 'lmb')) { continue }   # (LMB's values come from its own files)
        $dst = Get-BuildSettingValues $t
        foreach ($s in $SharedSettings) {
            $k = Get-SharedKey $s $from; $k2 = Get-SharedKey $s $t
            if (-not $k -or -not $k2 -or -not $src.ContainsKey($k)) { continue }
            if ($k2 -like 'game:*' -and $k2 -eq $k) { continue }
            $m = Get-SharedMatch $s $from $src[$k] $t
            if ($null -eq $m -or "$($dst[$k2])" -ceq "$m") { continue }
            if ($s.v -in 'ultimateEdition', 'viceCityPack' -and $m -eq 'off') { continue }   # an add-on you said you own is never switched off by a match
            Set-SharedValue $s $t $m; $n++
        }
        Log "  settings: matched from $from to $t"
    }
    Log "  settings: $n matched from $from"
    $n
}
