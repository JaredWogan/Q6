# Q6.LmbView.ps1: how LMB's settings are shown in Q6. LMB's own launcher (read by Q6.LmbSchema.ps1) has its
# own pages and developer wording; here they are sorted into the same six tabs as vodka's (Game, Display,
# Graphics, Performance, Controller, Advanced), given plain names and descriptions where Q6 knows the
# option, and the store IDs of owned add-ons become the same "I own it" switches vodka has.
# An option LMB adds later still shows up: on the tab its LMB page suggests, with LMB's own text
# (the developer bits taken out).

$script:LmbTabOrder = @('Game', 'Display', 'Graphics', 'Performance', 'Controller', 'Advanced')

# LMB's heading -> Q6's tab and group title (first match wins; $null keeps LMB's heading)
$script:LmbHeadingMap = @(
    ,@('^Start', 'Game', 'Starting the game')
    ,@('^Owned add-ons', 'Game', 'Add-ons you own')
    ,@('^Picture', 'Graphics', 'Picture')
    ,@('^Effects', 'Graphics', 'Screen effects')
    ,@('^Ray tracing', 'Graphics', 'Ray tracing and detail')
    ,@('^DLSS upscaling', 'Graphics', 'DLSS, FSR and XeSS extras')
    ,@('^DLSS frame generation', 'Graphics', 'DLSS, FSR and XeSS extras')
    ,@('^FSR frame generation', 'Graphics', 'DLSS, FSR and XeSS extras')
    ,@('^XeSS frame generation', 'Graphics', 'DLSS, FSR and XeSS extras')
    ,@('^Experimental', 'Graphics', 'DLSS, FSR and XeSS extras')
    ,@('^Resolution', 'Display', 'Screen')
    ,@('^Frame rate', 'Display', 'Frame rate')
    ,@('^HDR', 'Display', 'HDR')
    ,@('^Mouse and keyboard', 'Controller', 'Mouse and keyboard')
    ,@('^Controller', 'Controller', 'PlayStation controller')
    ,@('^Shader building', 'Performance', 'Shaders and CPU')
    ,@('^System memory', 'Performance', 'Memory')
    ,@('^Video memory', 'Performance', 'Memory')
    ,@('^Fast paths', 'Advanced', 'Speed-ups (turn one off only to test a problem)')
    ,@('^DLSS 5', 'Advanced', 'DLSS 5 neural rendering (known to be buggy: leave it off)')
    ,@('^NVIDIA driver', 'Advanced', 'NVIDIA driver settings for the game')
    ,@('^Radeon', 'Advanced', 'AMD Radeon fixes ("Automatic" already turns on what your card needs)')
    ,@('^Any card', 'Advanced', 'Troubleshooting')
    ,@('^System', 'Advanced', 'Troubleshooting')
)
# LMB's page -> Q6's tab, for a heading the list above doesn't know
$script:LmbPageMap = @{ 'Setup' = 'Game'; 'Game' = 'Graphics'; 'Display' = 'Display'; 'Input' = 'Controller'; 'Performance' = 'Performance'; 'Graphics card' = 'Graphics'; 'Diagnostics' = 'Advanced' }

# Options LMB's launcher handles itself, or that live in the game's own settings (Q6's In-game tab)
$script:LmbHidden = @('updates', 'launcher_language', 'system_checks', 'owned_addons', 'frame_rate', 'resolution', 'borderless', 'vram_limit', 'monitor')

# Plain wording for the options people use most: label, description, [tab, group] to move it,
# and choice labels by value. Anything not here keeps LMB's own text.
function LmbText([string]$label, [string]$hint, $choices = $null, [string]$tab = '', [string]$group = '') { @{ label = $label; hint = $hint; choices = $choices; tab = $tab; group = $group } }
$OnOffLabels = @{ on = 'On'; off = 'Off' }
$script:LmbPlain = @{
    '_console'            = LmbText 'Console the game sees' 'Series X has full detail and textures (12 GB or more of video memory). Series S lowers detail so it fits on 8 GB cards. Ultrawide needs Series X.' @{ x = 'Xbox Series X (best picture, 12 GB+ video memory)'; s = 'Xbox Series S (for 8 GB cards)' }
    'movies'              = LmbText 'Intro and movies' 'Skip the intro to go straight to the menu. The other choices also skip the logos, or every movie (the menu backgrounds then stay dark).' @{ off = 'Play them'; intro = 'Skip the intro'; once = 'Skip logos and intros'; all = 'Skip every movie' }
    'precompile'          = LmbText 'Build shaders before the game starts' 'On: a longer start, smoother first minutes. Off: starts sooner and builds them while you play.' $OnOffLabels
    'lumasharpen'         = LmbText 'Sharpening' 'Makes the picture crisper. Higher can look grainy.' @{ off = 'Off'; '0.4' = 'Light'; '0.65' = 'Medium'; '1.0' = 'Strong' }
    'vibrance'            = LmbText 'Colour vibrance' 'Makes colours richer (or calmer with the negative setting).' @{ off = 'Off'; '0.15' = 'A little'; '0.3' = 'More'; '0.5' = 'A lot'; '-0.2' = 'Calmer colours' }
    'aim_vignette'        = LmbText 'Darkening when aiming or at speed' 'The dark edges the game adds while you aim or drive fast.' $OnOffLabels
    'lens_flare'          = LmbText 'Lens flare' 'Light streaks from the sun and bright lights.' $OnOffLabels
    'letterbox'           = LmbText 'Black bars in cutscenes' 'Automatic keeps them only where the game wants them.' @{ auto = 'Automatic'; on = 'Always'; off = 'Never' }
    'dark_edges'          = LmbText 'Dark screen corners' 'The soft gradient the game puts at the edges of the screen.' $OnOffLabels
    'screen_overlay'      = LmbText 'Screen overlay' 'The game''s full-screen colour overlay.' $OnOffLabels
    'depth_of_field'      = LmbText 'Depth of field' 'Blurs what is far from the focus point.' $OnOffLabels
    'vignette'            = LmbText 'Vignette' 'Darker corners on the whole picture.' $OnOffLabels
    'rt_experimental'     = LmbText 'Experimental ray tracing' 'Extra ray-traced effects that are still being tested. Can crash.' @{ off = 'Off'; on = 'On'; default = 'The game''s own' }
    'rt_ultra'            = LmbText 'Ray tracing quality' 'Cleaner reflections and lighting. Max is for high-end cards. RR needs DLSS Ray Reconstruction.' @{ off = 'The game''s own'; auto = 'Automatic (Crisp)'; crisp = 'Crisp'; max = 'Max (high-end cards)'; raw = 'Raw (for DLSS-RR)'; rr = 'DLSS Ray Reconstruction' }
    'rr_rt_blend'         = LmbText 'Ray Reconstruction blend' 'How DLSS Ray Reconstruction mixes with the game''s own denoising. Leave on Automatic.' @{ auto = 'Automatic'; '0' = 'None'; '0.5' = 'Half'; off = 'Off' } 'Advanced' 'Troubleshooting'
    'stream_pool_12g'     = LmbText 'Bigger texture pool (12 GB cards)' 'Lets 12 GB cards keep more textures loaded.' @{ default = 'Automatic'; on = 'On'; off = 'Off' } 'Performance' 'Memory'
    'ui_half'             = LmbText 'Half-resolution menus and HUD' 'Draws the HUD at half size to save a little video memory.' @{ default = 'Automatic'; on = 'On'; off = 'Off' } 'Performance' 'Memory'
    'weather_fix'         = LmbText 'Weather fix' 'Fixes stuck rain and weather changes, keeping story weather. Kept off while VarIable Weather is on.' $OnOffLabels
    'hair_tile_shadows'   = LmbText 'Hair shadows' 'Finer shadows on hair.' $OnOffLabels
    'aniso_16'            = LmbText 'Sharp textures at an angle (16x filtering)' 'Keeps roads and floors sharp into the distance. Costs almost nothing.' $OnOffLabels
    'rt_boot_cycle'       = LmbText 'Rebuild ray tracing after loading' 'A fix for missing reflections after a load. Leave off unless you see that.' $OnOffLabels 'Advanced' 'Troubleshooting'
    'rt_q3_probes'        = LmbText 'Lighting detail (global illumination)' 'More probes give smoother indirect light, at some speed.' @{ '32' = 'High (32)'; '16' = 'Medium (16)'; '8' = 'Low (8)' }
    'view_distance'       = LmbText 'View distance' 'How far detail reaches. Higher costs speed.' @{ '0.75' = 'Shorter (0.75x)'; '1.00' = 'The game''s (1x)'; '1.10' = '1.1x'; '1.25' = '1.25x'; '1.50' = '1.5x'; '1.75' = '1.75x'; '2.00' = 'Double (2x)' } 'Graphics' 'Ray tracing and detail'
    'max_refresh'         = LmbText 'Highest refresh rate' 'The fastest your monitor goes. Automatic reads it from Windows.' @{ auto = 'Automatic' }
    'fg_target'           = LmbText 'Dynamic frame generation (DLSS)' 'Changes the frame generation multiplier by itself to reach this frame rate. Picking one turns on DLSS upscaling and DLSS frame generation at up to 6x.' @{ off = 'Off (a fixed multiplier)'; auto = 'Up to your frame cap'; '60' = '60 fps'; '90' = '90 fps'; '120' = '120 fps'; '144' = '144 fps'; '165' = '165 fps'; '200' = '200 fps'; '240' = '240 fps'; '360' = '360 fps'; '480' = '480 fps' } 'Graphics' 'Frame generation'
    'fg_min_fps'          = LmbText 'Frame generation only above' 'Lowers the multiplier so the game itself still runs at least this fast (smoother controls).' @{ off = 'Off (the multiplier as set)' } 'Graphics' 'Frame generation'
    'vsync'               = LmbText 'V-Sync' 'Waits for the monitor between frames: no tearing, a little more input delay.' @{ default = 'Off (default)'; on = 'On'; off = 'Off' }
    'no_tearing'          = LmbText 'Block tearing' 'Leave off with a G-Sync or FreeSync monitor. Turn on if the screen flickers or loses signal.' @{ default = 'Off (default: tearing allowed)'; on = 'On'; off = 'Off' }
    'background_fps'      = LmbText 'Frame rate when in the background' 'Lowers the frame rate while you are in another window, to save power.' @{ default = 'Automatic'; off = 'No limit' }
    'frame_pacing'        = LmbText 'Frame pacing' 'Cap: a plain frame-rate cap. Smooth: evens out frame times. Static: a fixed rate (below).' @{ cap = 'Cap'; smooth = 'Smooth'; static = 'Static' }
    'pacing_fps'          = LmbText 'Fixed frame rate' 'Used when Frame pacing is Static.' @{ auto = 'Automatic' }
    'dlss_unlocked'       = LmbText 'DLSS frame generation on RTX 20 and 30' 'Lets older RTX cards use DLSS frame generation.' @{ auto = 'Automatic'; off = 'Off' } 'Graphics' 'DLSS, FSR and XeSS extras'
    'hdr'                 = LmbText 'HDR' 'High dynamic range picture on an HDR monitor or TV.' $OnOffLabels
    'hdr_auto'            = LmbText 'Turn on Windows HDR for the game' 'Switches Windows HDR on while the game runs, then back.' $OnOffLabels
    'hdr_paper_white'     = LmbText 'Menu and HUD brightness (nits)' 'How bright white text and menus are in HDR.' $null
    'hdr_tonemap'         = LmbText 'HDR look' 'How bright scenes are fitted to your screen. RenoDRT is a natural, popular choice.' @{ game = 'The game''s own'; renodrt = 'RenoDRT (natural)'; renodx = 'RenoDX'; psychov = 'PsychoV'; aces = 'ACES (filmic)'; dice = 'DICE'; reinhard = 'Reinhard'; off = 'Off' }
    'hdr_max_nits'        = LmbText 'Peak brightness' 'Your screen''s brightest point. Display reads it from Windows.' @{ display = 'From the display' }
    'kbm_controls'        = LmbText 'Mouse and keyboard' 'Play with mouse and keyboard (your keys are shared with vodka).' $OnOffLabels
    'input_mix'           = LmbText 'Use the pad and the keyboard together' 'Both work at the same time.' $OnOffLabels
    'mouse_confine'       = LmbText 'Keep the mouse in the game window' 'Stops the pointer wandering onto another screen.' $OnOffLabels
    'prompts'             = LmbText 'Button hints' 'Which buttons the game''s hints show.' @{ auto = 'Automatic'; xbox = 'Xbox'; playstation = 'PlayStation'; keys = 'Keyboard keys' }
    'mixed_input'         = LmbText 'Switch between pad and keyboard live' 'The game follows whichever you touch last.' $OnOffLabels
    'ds_triggers'         = LmbText 'Adaptive triggers' 'Trigger resistance on a DualSense.' @{ auto = 'On (with a PlayStation pad)'; off = 'Off' }
    'ds_haptics'          = LmbText 'Haptic feedback' 'Fine vibration through the DualSense.' @{ auto = 'On (with a PlayStation pad)'; off = 'Off' }
    'ds_haptics_gain'     = LmbText 'Haptics strength' 'Higher is stronger.' $null
    'ds_trigger_rumble'   = LmbText 'Trigger rumble' 'Vibration: the triggers buzz. Wall: they push back like a wall.' @{ vibration = 'Vibration'; wall = 'Wall' }
    'ds_lightbar'         = LmbText 'Light bar' 'The controller''s LED colour.' @{ game = 'Follow the game'; off = 'Off'; red = 'Red'; amber = 'Amber'; magenta = 'Magenta'; white = 'White' }
    'ds_trigger_strength' = LmbText 'Trigger strength' 'How hard the triggers push back.' @{ strong = 'Strong'; medium = 'Medium'; weak = 'Weak'; off = 'Off' }
    'pad_hides_cursor'    = LmbText 'Hide the mouse pointer when using a pad' '' $OnOffLabels
    'ds_speed_limiter'    = LmbText 'Speed limiter feel on the triggers' 'The triggers push back when a car is speed-limited.' $OnOffLabels
    'ds_full_power'       = LmbText 'Full trigger power' 'The strongest trigger effects the pad can do.' $OnOffLabels
    'ds_touchpad'         = LmbText 'Touchpad' 'Map: the touchpad opens the map. Split: left and right halves do different things.' @{ auto = 'Automatic'; map = 'Map'; split = 'Split'; off = 'Off' }
    'ds_pad'              = LmbText 'PlayStation controller support' 'Both: also when it is connected through Steam.' @{ auto = 'Automatic'; both = 'Both'; off = 'Off' }
    'ds_ps5_drive'        = LmbText 'Driving feel' 'Triggers and haptics that follow the road and the engine.' $OnOffLabels
    'ds_haptics_layers'   = LmbText 'Layered haptics' 'Several effects at once (engine, road, weapon).' $OnOffLabels
    'ds_haptics_band'     = LmbText 'Soften haptics' 'Keeps haptics in a comfortable range.' $OnOffLabels
    'ds_lightbar_idle'    = LmbText 'Light bar before the game starts' '' @{ off = 'Off'; blue = 'Blue' }
    'ds_create'           = LmbText 'Create button' 'Console: like on a PS5. View: works as the Xbox View button.' @{ console = 'Like a PS5'; view = 'Xbox View button' }
    'cull_first'          = LmbText 'Build visible shaders first' 'What is on screen is ready sooner.' $OnOffLabels
    'compile_threads'     = LmbText 'Shader building threads' 'More builds shaders faster but can stutter the game while it does.' @{ default = 'Automatic'; high = 'High'; '8' = '8'; '4' = '4' }
    'compile_async'       = LmbText 'Build shaders in the background' 'Keeps the game moving while shaders are made.' $OnOffLabels
    'threads_auto'        = LmbText 'Fit threads to your CPU' '' $OnOffLabels
    'apu_workers'         = LmbText 'Audio on its own threads' 'Can help on CPUs with many cores.' $OnOffLabels
    'dsp_thread'          = LmbText 'Reverb on its own thread' '' $OnOffLabels
    'xma_pool'            = LmbText 'Pooled audio buffers' '' $OnOffLabels
    'pipeline_hold'       = LmbText 'Keep shaders in memory' 'All: smoother, more memory. Drawn: only the ones used.' @{ all = 'All'; drawn = 'Only the ones used' }
    'pipeline_wait'       = LmbText 'When a shader is late' 'Full: wait for it (no glitches). A number: wait that many frames, then draw without it.' @{ full = 'Wait for it'; '8' = 'Up to 8 frames'; '4' = 'Up to 4 frames' }
    'vram_priority'       = LmbText 'Keep the screen in video memory first' '' @{ default = 'Automatic'; on = 'On'; off = 'Off' }
    'cpu_cores'           = LmbText 'CPU cores' 'Fast: the game uses your fastest cores. Free: Windows decides.' @{ fast = 'Fast cores'; free = 'Windows decides'; title = 'The game''s own' }
    'first_draw'          = LmbText 'Make shaders while playing' 'On: starts sooner, stutters the first time you see something.' $OnOffLabels
    'kept_auto_cap'       = LmbText 'Fewer kept textures on small cards' '' $OnOffLabels
    'low_memory'          = LmbText 'Low memory mode' 'For PCs with 16 GB of RAM or less.' $OnOffLabels
    'kept_textures'       = LmbText 'Texture cache' 'Recently used textures kept around so they don''t reload.' @{ default = 'Automatic'; '16384' = '16 GB'; '8192' = '8 GB'; '4096' = '4 GB'; '2048' = '2 GB' }
    'card_budget'         = LmbText 'Video memory limit' 'Holds the game under this much of your card''s memory.' @{ default = 'Automatic'; '24576' = '24 GB'; '16384' = '16 GB'; '12288' = '12 GB'; '10240' = '10 GB'; '8192' = '8 GB' }
    'stream_budget'       = LmbText 'Streaming budget' 'Video memory the game may fill with textures. Lower it if textures pop in.' @{ default = 'Automatic'; title = 'The game''s own'; '5000' = '5000 MB'; '4000' = '4000 MB' }
    'dlss_preset'         = LmbText 'DLSS model' 'Step 4 (DLSS only): which DLSS AI model upscales the picture. K is the best quality. Used from the next Play: LMB''s F10 menu can''t switch it while you play.' @{ default = 'NVIDIA''s default (M)'; k = 'K (best quality)'; j = 'J (less ghosting)'; l = 'L (sharper)'; m = 'M (fast)' } 'Graphics' 'Render resolution and upscaling'
    'streamline'          = LmbText 'DLSS frame generation' 'NVIDIA''s frame generation (needs an RTX 40 or 50, or the unlocker).' $OnOffLabels
    'frame_warp'          = LmbText 'Reflex Frame Warp' 'Lower input delay with frame generation. Experimental.' $OnOffLabels
    'mfg_unlocker'        = LmbText 'MFG Unlocker (3x-4x on RTX 20/30/40)' 'Lets DLSS frame generation make up to 4 frames on cards NVIDIA limits to 2x.' @{ auto = 'Automatic'; on = 'On'; off = 'Off' }
    'fg_proxy'            = LmbText 'FSR frame generation pacing' 'Smoother frame times with FSR frame generation.' $OnOffLabels
    'fsr_fg_version'      = LmbText 'FSR frame generation version' '' @{ default = 'Automatic' }
    'xess_fg'             = LmbText 'XeSS frame generation (Intel)' 'Generated frames for each real one.' @{ off = 'Off'; '2' = '2x'; '3' = '3x'; '4' = '4x' }
    'intel_mesh_rest'     = LmbText 'Intel Arc hang fix' '' @{ default = 'Automatic' } 'Advanced' 'AMD Radeon fixes ("Automatic" already turns on what your card needs)'
    'nvapi_cvv'           = LmbText 'CPU-visible video memory (RTX 20)' 'A speed-up for RTX 20 cards. Leave off unless told to try it.' $OnOffLabels 'Advanced' 'NVIDIA driver settings for the game'
    'gpu_debug'           = LmbText 'GPU crash details' 'Writes what the graphics card was doing when it crashed into the log. A little slower.' $OnOffLabels
}

function Remove-LmbJargon([string]$t) {
    # LMB's descriptions name its environment variables and Windows internals: leave the plain part
    if (-not $t) { return '' }
    $t = [regex]::Replace($t, '\s*\((LARP_|DXGI|D3D|NVAPI|SDL_|0x)[^)]*\)', '')
    $t = [regex]::Replace($t, '\bLARP_[A-Z0-9_]+\b', 'this')
    $t.Trim()
}

function Convert-LmbGroups($raw, $gameRows = @()) {
    # LMB's groups -> Q6's six tabs, in vodka's order, with plain text; $gameRows: Get-GameTabRows's
    $byTab = [ordered]@{}; foreach ($t in $LmbTabOrder) { $byTab[$t] = [ordered]@{} }
    # the groups people look for first, at the top of their tabs
    foreach ($tg in @(@('Display', 'Screen'), @('Display', 'Frame rate'), @('Graphics', 'Render resolution and upscaling'), @('Graphics', 'Frame generation'), @('Graphics', 'DLSS, FSR and XeSS extras'), @('Graphics', 'Picture'), @('Graphics', 'Ray-traced shadows'))) { $byTab[$tg[0]][$tg[1]] = New-Object System.Collections.ArrayList }
    # the game's own rows first: in a group both fill, Output resolution, Upscaler and its quality lead
    foreach ($r in @($gameRows)) {
        if (-not $byTab[$r.tab].Contains($r.group)) { $byTab[$r.tab][$r.group] = New-Object System.Collections.ArrayList }
        [void]$byTab[$r.tab][$r.group].Add($r.item)
    }
    foreach ($g in @($raw)) {
        $tab = $null; $title = $null
        foreach ($m in $LmbHeadingMap) { if ([string]$g.title -match $m[0]) { $tab = $m[1]; $title = $m[2]; break } }
        if (-not $tab) { $tab = if ($LmbPageMap.Contains([string]$g.page)) { $LmbPageMap[[string]$g.page] } else { 'Advanced' }; $title = [string]$g.title }
        foreach ($i in @($g.items)) {
            if ($LmbHidden -contains $i.key) { continue }
            $it = [ordered]@{ key = $i.key; label = [string]$i.label; choices = @($i.choices); default = [string]$i.default; hint = (Remove-LmbJargon ([string]$i.hint)) }
            $sdL = Get-ShippedDefaults 'lmb'; if ($sdL.Contains([string]$i.key)) { $it.default = [string]$sdL[[string]$i.key] }
            if ($i.type) { $it.type = $i.type }
            $t2 = $tab; $g2 = $title
            if ($LmbPlain.Contains($i.key)) {
                $pl = $LmbPlain[$i.key]
                $it.label = $pl.label; if ($pl.hint -or -not $it.hint) { $it.hint = $pl.hint }
                if ($pl.choices) { $it.choices = @(foreach ($c in @($i.choices)) { $v = [string]$c.value; [ordered]@{ label = $(if ($pl.choices.Contains($v)) { $pl.choices[$v] } else { [string]$c.label }); value = $v } }) }
                if ($pl.tab) { $t2 = $pl.tab; $g2 = $pl.group }
                if ($i.key -eq 'dlss_preset') { $it.showIf = @{ key = 'game:upscaler'; in = @('dlss', 'dlss-rr') } }
            }
            # a choice LMB lists twice (one of its own quirks) shows once
            $seenV = @{}; $it.choices = @(foreach ($c in $it.choices) { if (-not $seenV.ContainsKey([string]$c.value)) { $seenV[[string]$c.value] = $true; $c } })
            if (-not $byTab[$t2].Contains($g2)) { $byTab[$t2][$g2] = New-Object System.Collections.ArrayList }
            [void]$byTab[$t2][$g2].Add($it)
        }
    }
    # owned add-ons: the same two switches as vodka's, written into owned_addons
    $own = [ordered]@{}; $own['Add-ons you own'] = New-Object System.Collections.ArrayList
    foreach ($a in $OwnedAddons) {
        [void]$own['Add-ons you own'].Add([ordered]@{ key = "_own:$($a.id)"; label = $a.name; choices = @([ordered]@{ label = 'I own it'; value = 'on' }, [ordered]@{ label = 'No'; value = 'off' }); default = $(if ("$((Get-ShippedDefaults 'lmb')['owned_addons'])" -match $a.id) { 'on' } else { 'off' }); hint = 'Only unlocks what is already in your game files.' })
    }
    foreach ($k in $byTab['Game'].Keys) { $own[$k] = $byTab['Game'][$k] }
    $byTab['Game'] = $own
    $out = New-Object System.Collections.ArrayList
    foreach ($t in $LmbTabOrder) { foreach ($k in $byTab[$t].Keys) { if ($byTab[$t][$k].Count) { [void]$out.Add([ordered]@{ page = $t; title = $k; items = $byTab[$t][$k].ToArray() }) } } }
    ,$out.ToArray()
}

# the add-ons vodka's settings know (store product IDs in LARP_OWNED / owned_addons)
$script:OwnedAddons = @(@{ id = '9PN4LLBR8RCH'; name = 'Ultimate Edition content'; v = 'ultimateEdition' }, @{ id = '9PLVSSH8849X'; name = 'Add-on pack'; v = 'viceCityPack' })
function Get-LmbOwned {
    $v = (Read-Ini (Get-LmbOptionsFile))['owned_addons']
    @("$v" -split ',' | ForEach-Object { $_.Trim().ToUpperInvariant() } | Where-Object { $_ -and $_ -ne 'NONE' })
}
function Set-LmbOwned([string]$id, [bool]$on) {
    $ids = New-Object System.Collections.ArrayList; foreach ($x in Get-LmbOwned) { if ($x -ne $id) { [void]$ids.Add($x) } }
    if ($on) { [void]$ids.Add($id) }
    $f = Get-LmbOptionsFile
    if (-not (Test-Path -LiteralPath $f)) { Copy-Item -LiteralPath (Join-Path $P.App 'templates\lmb-options.ini') -Destination $f }
    [void](Set-IniValue $f 'owned_addons' $(if ($ids.Count) { $ids -join ',' } else { 'none' }))
    # LMB 0.7: its two add-on switches in lmb.toml
    $tk = @{ '9PN4LLBR8RCH' = 'ultimate_edition'; '9PLVSSH8849X' = 'vice_city_pack' }
    if ($tk.Contains($id)) { [void](Set-LmbTomlKey $tk[$id] $(if ($on) { 'on' } else { 'off' })) }
}

# --- the game's own settings (settings.ini, the F10 menu's) on the same six tabs ----------------------------
# Render resolution, the upscaler and its quality, frame generation, the output size and frame cap live in the
# game's settings file, not in LMB's options.ini: shown here as "game:<key>" rows, with plain wording.
$GameQ = @{ default = 'The game''s own'; low = 'Low'; medium = 'Medium'; high = 'High'; ultra = 'Ultra'; 'ultra+' = 'Ultra+' }
$script:GamePlain = [ordered]@{
    'resolution'          = LmbText 'Output resolution' 'Step 1: the final size of the picture on your screen. Pick your monitor''s size. Wide sizes (21:9, 32:9) need the Series X console.' @{ default = 'The game''s own (your screen)'; '5120x2160' = '5120 x 2160 (ultrawide 5K)'; '3840x2160' = '3840 x 2160 (4K)'; '5120x1440' = '5120 x 1440 (super ultrawide)'; '3440x1440' = '3440 x 1440 (ultrawide)'; '2560x1440' = '2560 x 1440'; '1920x1080' = '1920 x 1080'; '1664x936' = '1664 x 936'; '1280x720' = '1280 x 720' } 'Graphics' 'Render resolution and upscaling'
    'upscaler'            = LmbText 'Upscaler' 'Step 2: what draws a smaller picture and sharpens it up to the output resolution. DLSS for NVIDIA RTX cards, FSR for AMD (or any card), XeSS for Intel. The game''s own renders at two thirds of your screen size.' @{ default = 'The game''s own'; off = 'Off (the game''s own)'; dlss = 'NVIDIA DLSS'; fsr = 'AMD FSR'; dittosr = 'DittoSR'; xess = 'Intel XeSS'; 'dlss-rr' = 'NVIDIA DLSS with Ray Reconstruction' } 'Graphics' 'Render resolution and upscaling'
    'upscaler_mode'       = LmbText 'Upscaler quality' 'Step 3: the size the game really draws at before the upscaler, shown for your output resolution. Native is sharpest, Ultra Performance fastest. Quality is a good start.' @{ default = 'The game''s own'; native = 'Native'; 'ultra quality' = 'Ultra Quality'; quality = 'Quality'; balanced = 'Balanced'; performance = 'Performance'; 'ultra performance' = 'Ultra Performance' } 'Graphics' 'Render resolution and upscaling'
    'scaling_mode'        = LmbText 'Render resolution' 'Step 3: the size the game really draws at, shown for your output resolution. The game''s own upscaling stretches it to the output.' @{ default = 'The game''s own'; '1/1' = 'Full size' } 'Graphics' 'Render resolution and upscaling'
    'upscaler_sharpening' = LmbText 'Upscaler sharpening' 'Extra sharpening after upscaling. Too much looks grainy.' @{ default = 'The game''s own'; off = 'Off' } 'Graphics' 'Render resolution and upscaling'
    'texture_bias'        = LmbText 'Texture sharpness when upscaling' 'Keeps textures crisp at lower render resolutions. Automatic is best.' @{ default = 'The game''s own'; auto = 'Automatic' } 'Graphics' 'Render resolution and upscaling'
    'rr_mode'             = LmbText 'Ray Reconstruction quality' 'The render size while Ray Reconstruction runs. The default follows the upscaler quality above.' @{ default = 'Same as the upscaler quality'; native = 'Native'; quality = 'Quality'; balanced = 'Balanced'; performance = 'Performance'; 'ultra performance' = 'Ultra Performance' } 'Graphics' 'Render resolution and upscaling'
    'rr_preset'           = LmbText 'Ray Reconstruction model' 'Which DLSS Ray Reconstruction model runs. Automatic lets NVIDIA pick.' @{ default = 'The game''s own'; auto = 'Automatic'; d = 'D'; e = 'E'; f = 'F' } 'Graphics' 'Render resolution and upscaling'
    'frame_generation'    = LmbText 'Frame generation' 'Adds made-up frames between real ones for a smoother picture (needs an upscaler on). 2x adds one, 3x two, and so on. FSR and DittoSR only do 2x.' @{ default = 'The game''s own'; off = 'Off'; '2x' = '2x'; '3x' = '3x'; '4x' = '4x'; '5x' = '5x'; '6x' = '6x' } 'Graphics' 'Frame generation'
    'frame_generator'     = LmbText 'Frame generator' 'What makes the extra frames. MVFG works on any card, up to 6x.' @{ default = 'The game''s own'; dlss = 'NVIDIA DLSS'; fsr = 'AMD FSR'; mvfg = 'MVFG (any card)'; ditto = 'DittoSR'; skodar = 'Skodar (needs a restart)' } 'Graphics' 'Frame generation'
    'hud_placement'       = LmbText 'Radar position on ultrawide' 'Where the radar sits on a wide screen.' @{ default = 'The game''s own'; centered = 'Centred (16:9 area)'; 'screen edges' = 'Screen edges' } 'Display' 'Screen'
    'hud_scale'           = LmbText 'Radar size' 'How big the radar is.' @{ default = 'The game''s own' } 'Display' 'Screen'
    'frame_rate'          = LmbText 'Frame-rate cap' 'The most frames a second the game aims for. Frame generation multiplies it.' @{ default = 'The game''s own'; unlimited = 'No cap' } 'Display' 'Frame rate'
    'sync_interval'       = LmbText 'V-Sync interval' 'How many screen refreshes each frame waits for. 1 is normal V-Sync, 2 halves the frame rate.' @{ default = 'The game''s own'; '1' = 'Every refresh'; '2' = 'Every 2nd refresh'; '3' = 'Every 3rd refresh'; '4' = 'Every 4th refresh' } 'Display' 'Frame rate'
    'reflex'              = LmbText 'NVIDIA Reflex' 'Less delay between your controls and the screen on NVIDIA cards. Boost also keeps the card at full speed.' @{ default = 'The game''s own'; off = 'Off'; on = 'On'; boost = 'On + Boost' } 'Display' 'Frame rate'
    'rt_directional_shadows' = LmbText 'Ray-traced sun shadows' 'How sharp and steady the ray-traced shadows from the sun and moon are. Higher costs more frames; low is the steadiest.' @{ default = 'The game''s own'; low = 'Low'; medium = 'Medium'; high = 'High'; ultra = 'Ultra' } 'Graphics' 'Ray-traced shadows'
    'rt_dynamic_shadows'  = LmbText 'Ray-traced shadows on moving things' 'Ray-traced shadows for cars, people and other things that move. Off stops the grainy, flickering shadows under cars.' @{ default = 'The game''s own'; off = 'Off'; on = 'On' } 'Graphics' 'Ray-traced shadows'
    'exposure'            = LmbText 'Brightness' 'Makes the whole picture brighter or darker, in steps of light (EV). 0 is unchanged.' @{ default = 'The game''s own' } 'Graphics' 'Picture'
    'gamma'               = LmbText 'Gamma' 'The game''s gamma: higher lifts the dark parts.' @{ default = 'The game''s own' } 'Graphics' 'Picture'
    'taa'                 = LmbText 'Anti-aliasing (TAA) level' 'Smooths jagged edges. The upscaler does this itself when it is on.' @{ default = 'The game''s own'; '0' = 'Level 0'; '1' = 'Level 1'; '2' = 'Level 2' } 'Graphics' 'Picture'
    'motion_blur'         = LmbText 'Motion blur' 'Blurs things that move fast, and the screen when you turn.' @{ default = 'The game''s own'; off = 'Off'; on = 'On' } 'Graphics' 'Screen effects'
    'first_person'        = LmbText 'First-person view' 'Plays from the character''s eyes.' @{ default = 'The game''s own'; off = 'Off'; on = 'On' } 'Game' 'Playing'
    'overlay_style'       = LmbText 'F10 menu style' 'Which in-game settings menu opens with F10.' @{ default = 'The game''s own'; quick = 'Quick'; classic = 'Classic' } 'Game' 'Playing'
    'language'            = LmbText 'Game language' 'The language of the game''s text (may not work yet).' @{ default = 'The game''s own'; en = 'English'; de = 'Deutsch'; fr = 'Francais'; pl = 'Polski'; tr = 'Turkce'; 'zh-CN' = 'Chinese (Simplified)'; 'zh-TW' = 'Chinese (Traditional)'; es = 'Espanol'; 'pt-BR' = 'Portugues (Brasil)'; ru = 'Russkiy' } 'Game' 'Playing'
    'texture_detail'      = LmbText 'Texture detail' 'Lower texture detail to save video memory when the card runs out (stutter, blurry patches).' @{ default = 'The game''s own'; full = 'Full'; '1 level down' = 'One step lower (saves memory)'; '2 levels down' = 'Two steps lower (saves more)' } 'Performance' 'Memory'
    'vram_limit'          = LmbText 'Video memory limit' 'Keeps LMB under a share of your card''s memory, leaving room for recording or other programs.' @{ default = 'The game''s own (no limit)'; off = 'Off' } 'Performance' 'Memory'
    'nvapi_cvv'           = LmbText 'NVIDIA fast memory path' 'For NVIDIA cards with Resizable BAR on Windows 10, or RTX 20 cards. Most PCs don''t need it. Needs a restart.' @{ default = 'The game''s own (off)'; off = 'Off'; on = 'On' } 'Performance' 'Memory'
    'keep_graphics_pipelines' = LmbText 'Keep warmed-up shaders in memory' 'Only for PCs with 64 GB of memory or more. Fewer hitches after warm-up.' @{ default = 'The game''s own (off)'; off = 'Off'; on = 'On' } 'Performance' 'Shaders and CPU'
    'hdr_tonemap'         = LmbText 'HDR picture style' 'How bright scenes are fitted to your HDR screen. RenoDRT is the reference look. Only when HDR is on.' @{ default = 'The game''s own'; off = 'Off (untouched)'; game = 'The game''s own curve'; renodrt = 'RenoDRT (reference)'; aces = 'ACES (film look)'; dice = 'DICE'; reinhard = 'Reinhard (soft)'; renodx = 'RenoDX'; psychov = 'PsychoV' } 'Display' 'HDR'
    'hdr_peak_nits'       = LmbText 'HDR peak brightness' 'The brightest highlights may get, in nits. "Your screen''s" uses what Windows reports for it.' @{ default = 'The game''s own'; display = 'Your screen''s' } 'Display' 'HDR'
    'hdr_game_nits'       = LmbText 'HDR scene brightness (paper white)' 'How bright white looks in HDR. 203 is the reference, 150 to 300 to taste.' @{ default = 'The game''s own' } 'Display' 'HDR'
}
# the quality rows of the game's [untested] section that matter most: Graphics, the rest go to Advanced
$script:UpscaleOf = @{ native = 1.0; 'ultra quality' = 0.77; quality = 0.667; balanced = 0.58; performance = 0.5; 'ultra performance' = 0.333 }
$script:GameMainDetail = @('texture_quality', 'lighting_quality', 'directional_shadow_quality', 'reflection_quality', 'water_quality', 'volumetrics_quality', 'particle_quality', 'tessellation', 'global_illumination_quality', 'local_shadow_quality', 'lod_scale', 'grass_lod', 'tree_quality')
$script:GameHeld = @{ rt_directional_shadows = 'LMB keeps this at Low: above it hair glows in sunlight.'; tree_quality = 'LMB keeps this at the game''s own: above it trees vanish.'; imposter_quality = 'LMB keeps this at the game''s own: above it trees vanish.'; alpha_transmission = 'LMB keeps this at the game''s own: higher fills faces with coloured noise.'; rt_local_shadows = 'LMB keeps this at the game''s own: higher makes lamps cast blocky shadows.' }
function Get-GameChoiceLabel([string]$v) {
    if ($GameQ.Contains($v)) { return $GameQ[$v] }
    if ($v -in 'on', 'off') { return (Get-Culture).TextInfo.ToTitleCase($v) }
    $v
}
$GameExtra = [ordered]@{
    'rt_directional_shadows' = @{ label = 'Ray-traced sun shadows'; hint = 'How sharp and steady the ray-traced shadows from the sun and moon are. Higher costs more frames; low is the steadiest.'; values = @('default', 'low', 'medium', 'high', 'ultra'); choices = @{ default = 'The game''s own'; low = 'Low'; medium = 'Medium'; high = 'High'; ultra = 'Ultra' }; tab = 'Graphics'; group = 'Ray-traced shadows' }
    'rt_dynamic_shadows'     = @{ label = 'Ray-traced shadows on moving things'; hint = 'Ray-traced shadows for cars, people and other things that move. Off stops the grainy, flickering shadows under cars.'; values = @('default', 'off', 'on'); choices = @{ default = 'The game''s own'; off = 'Off'; on = 'On' }; tab = 'Graphics'; group = 'Ray-traced shadows' }
}
function Get-GameTabRows([string]$b) {
    # the game's settings as Q6 rows: @{ tab; group; item } with key "game:<key>"
    $gs = Get-GameSettings $b
    $out = New-Object System.Collections.ArrayList
    foreach ($g in @($gs.groups)) {
        foreach ($i in @($g.items)) {
            $k = [string]$i.key
            if ($k -in 'pipeline_cache_dir', 'borderless', 'vehicle_camera', 'profile_quality') { continue }
            $hint = Remove-LmbJargon ([string]$i.hint)
            $bn = if ($b -eq 'bogdy') { 'Bogdy' } else { 'LMB' }
            $hint = $hint -replace "\b[Tt]he title's\b", "the game's" -replace '\b[Tt]he title\b', 'the game' -replace "\b[Tt]he layer's\b", "$bn's" -replace '\b[Tt]he layer\b', $bn
            $label = [string]$i.label; $plainCh = $null
            $isMain = $GameMainDetail -contains $k
            if ($GamePlain.Contains($k)) { $pl = $GamePlain[$k]; $label = $pl.label; $hint = $pl.hint; $plainCh = $pl.choices; $tab = $pl.tab; $grp = $pl.group }
            elseif ($b -eq 'bogdy' -and $k -in 'picture_mode', 'display_mode', 'ultrawide', 'hdr', 'vsync', 'panel_scale') { $tab = 'Display'; $grp = 'Screen' }
            elseif ($b -eq 'bogdy' -and $k -in 'weather_fix', 'discord_presence', 'first_person_fov', 'crowd_density', 'traffic_density') { $tab = 'Game'; $grp = 'Playing' }
            elseif ($b -eq 'bogdy' -and [string]$g.title -in 'Controller', 'Ray tracing', 'Textures', 'Overlay (F9)') {
                $tab = @{ 'Controller' = 'Controller'; 'Ray tracing' = 'Graphics'; 'Textures' = 'Graphics'; 'Overlay (F9)' = 'Advanced' }[[string]$g.title]
                $grp = @{ 'Controller' = 'DualSense and buttons'; 'Ray tracing' = 'Ray tracing'; 'Textures' = 'Textures'; 'Overlay (F9)' = 'Overlay (F9)' }[[string]$g.title]
            }
            elseif ($k -like 'hdr_*') { $tab = 'Display'; $grp = 'HDR fine-tuning'; $label = $label -replace '^HDR\s+', '' -replace '\s*\(RenoDX\)', ' (RenoDX style only)'; $label = $label.Substring(0, 1).ToUpper() + $label.Substring(1) }
            elseif ($isMain) { $tab = 'Graphics'; $grp = 'Detail (may not change anything yet)' }
            elseif ([string]$g.title -match '^Untested') { $tab = 'Advanced'; $grp = 'Fine detail (untested: may not change anything)' }
            elseif ($k -like 'motion_blur_*') { $tab = 'Graphics'; $grp = 'Screen effects' }
            else { $tab = 'Advanced'; $grp = 'More in-game settings' }
            if ($GameHeld.ContainsKey($k) -and $b -eq 'lmb') { $hint = (($hint + ' ' + $GameHeld[$k]).Trim()) }
            # "80 to 500" in the file's list of values: the numbers in between
            $vals = New-Object System.Collections.ArrayList
            foreach ($c in @($i.choices)) {
                $m = [regex]::Match([string]$c.value, '^(-?\d+) to (-?\d+)$')
                if ($m.Success) { $a = [int]$m.Groups[1].Value; $z = [int]$m.Groups[2].Value; $step = if (($z - $a) -gt 100) { 10 } else { 1 }; for ($n = $a; $n -le $z; $n += $step) { [void]$vals.Add([ordered]@{ value = [string]$n }) } }
                else { [void]$vals.Add($c) }
            }
            $ch = @(foreach ($c in $vals) { $v = [string]$c.value; [ordered]@{ label = $(if ($plainCh -and $plainCh.Contains($v)) { $plainCh[$v] } else { Get-GameChoiceLabel $v }); value = $v } })
            $sdG = Get-ShippedDefaults 'game'
            $it = [ordered]@{ key = "game:$k"; label = $label; choices = $ch; default = $(if ($sdG.Contains($k)) { [string]$sdG[$k] } else { 'default' }); hint = $hint; value = [string]$i.value }
            if ($i.effect) { $it.effect = $i.effect }
            # the size each choice draws at, worked out for the output resolution on the page
            $UpOn = @('dlss', 'fsr', 'dittosr', 'xess', 'dlss-rr')
            switch ($k) {
                'upscaler_mode' { $it.scales = $UpscaleOf; $it.showIf = @{ key = 'game:upscaler'; in = $UpOn } }
                'rr_mode' { $it.scales = $UpscaleOf; $it.showIf = @{ key = 'game:upscaler'; in = @('dlss-rr') } }
                'rr_preset' { $it.showIf = @{ key = 'game:upscaler'; in = @('dlss-rr') } }
                'upscaler_sharpening' { $it.showIf = @{ key = 'game:upscaler'; in = $UpOn } }
                'texture_bias' { $it.showIf = @{ key = 'game:upscaler'; in = $UpOn } }
                'scaling_mode' {
                    $sc = @{ default = 0.6667 }; foreach ($c in $ch) { if ($c.value -match '^(\d+)/(\d+)$') { $sc[$c.value] = [double]$matches[1] / [double]$matches[2] } }
                    $it.scales = $sc; $it.showIf = @{ key = 'game:upscaler'; in = @('default', 'off') }
                }
            }
            [void]$out.Add(@{ tab = $tab; group = $grp; item = $it; order = $(if ($GamePlain.Contains($k)) { @($GamePlain.Keys).IndexOf($k) } else { 1000 + $out.Count }) })
        }
    }
    # options LMB reads that its settings file doesn't list (and F10 doesn't show): added here
    $seen = @{}; foreach ($r in $out) { $seen[$r.item.key] = $true }
    $gv = Get-GameValues; $sdG = Get-ShippedDefaults 'game'
    foreach ($e in $GameExtra.GetEnumerator()) {
        if ($seen.ContainsKey("game:$($e.Key)")) { continue }
        $x = $e.Value
        $ch = @(foreach ($v in $x.values) { [ordered]@{ label = $(if ($x.choices.Contains($v)) { $x.choices[$v] } else { Get-GameChoiceLabel $v }); value = $v } })
        $it = [ordered]@{ key = "game:$($e.Key)"; label = $x.label; choices = $ch; default = $(if ($sdG.Contains($e.Key)) { [string]$sdG[$e.Key] } else { 'default' }); hint = $x.hint; value = $(if ($gv.ContainsKey($e.Key)) { [string]$gv[$e.Key] } else { 'default' }); effect = 'live' }
        [void]$out.Add(@{ tab = $x.tab; group = $x.group; item = $it; order = 900 + $out.Count })
    }
    # in the order above (the upscaler, then its quality, ...), then the file's
    ,@($out | Sort-Object { $_.order })
}
