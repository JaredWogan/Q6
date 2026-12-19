<#
  Q6.Runtimes.ps1: the graphics runtimes a build needs and doesn't ship (NVIDIA's DLSS and Streamline,
  AMD FidelityFX, Intel XeSS, the Direct3D 12 Agility SDK, SDL3, MFG Unlocker), downloaded from their
  makers and checked file by file against a pinned SHA-256 (and, for a signed dll, its maker's
  Authenticode signature).
    vodka  the same packages, sources and pins as the vodka launcher's own runtime installer
           (launcher/src-tauri/src/runtimes.rs and scripts/get-runtimes.ps1), into bin\.
    Bogdy  ships D3D12, FSR and SDL3 itself. NVIDIA's files go where VIctory Suspect looks for them
           (bin\dlss, bin\streamline, as its launcher's nvfiles.rs pins them): the same Streamline SDK
           2.14.16 and DLSS 310.9.16 files, plus sl.dlss.dll, which vodka doesn't use.
  Member names are relative to the build's bin folder. Need: put in by a fresh install of that build.
#>

function RtFile([string]$name, [string]$sha, [string]$src = '', [string[]]$only = @()) { @{ Name = $name; Sha = $sha.ToLowerInvariant(); Src = $src; Only = $only } }

$script:RtDlssBase = 'https://github.com/NVIDIA/DLSS/raw/9981c6350dc58c0ce21f024fd65e31e851c31689/lib/Windows_x86_64/rel'
$script:RtNrArchive = @{ Url = 'https://github.com/ShyVortex/dlss-unlocked/releases/download/NR-v0.10.11/dlss-unlocked-standalone-NR-v0.10.11.zip'; Pin = 'ccdaeed76f8a1cf4247909b11635b79aa23a727012a7baf867c8b4796f7488e4' }
$script:RuntimePackages = [ordered]@{
    agility = @{ Title = 'Direct3D 12 Agility SDK 1.620.2'; Detail = 'Microsoft''s Direct3D 12 runtime.'; Signer = 'Microsoft Corporation'; Size = 20
        Archive = @{ Url = 'https://api.nuget.org/v3-flatcontainer/microsoft.direct3d.d3d12/1.620.2/microsoft.direct3d.d3d12.1.620.2.nupkg'; Pin = '70489669c2bbeaf318b62d72b0ac3e753d521387bfc848c9763791c4e920bfcc' }
        Files = @((RtFile 'D3D12\D3D12Core.dll' '70A6D47D335B4A15180544C01A35B84474522A369DC582D85FE057313A3AEAA0' 'build/native/bin/x64/D3D12Core.dll'), (RtFile 'D3D12\LICENSE.txt' 'c30b054818f141f016901bbb6260069bed3bdb0ee30bbad52f389258ec1a50af' 'LICENSE.txt'))
        Builds = @{ vodka = 'need' } }
    sdl = @{ Title = 'SDL3 3.4.20'; Detail = 'Window and controller support.'; Size = 3
        Archive = @{ Url = 'https://github.com/libsdl-org/SDL/releases/download/release-3.4.20/SDL3-3.4.20-win32-x64.zip'; Pin = '368bed8b24e44ad9ea372990814f2343fcfb9e468abb7f8f4a3bc146c7304752' }
        Files = @((RtFile 'SDL3.dll' '66844F10251CC1C10619ED5D8E4E3224F564900EE6D69BA87D63DE782ADDAE40' 'SDL3.dll'), (RtFile 'sdl3-license.txt' '1c040b8271b37e5076359f8fd54240e371114112924d2df81ef87c7d6a1dfdfd' 'LICENSE.txt'))
        Builds = @{ vodka = 'need' } }
    dlss = @{ Title = 'NVIDIA DLSS 310.9.16'; Detail = 'DLSS upscaling and DLAA for GeForce RTX.'; Signer = 'NVIDIA Corporation'; Size = 57
        Base = $RtDlssBase
        Files = @((RtFile 'dlss\nvngx_dlss.dll' 'd00b5b0ab29c3ca101b70c3a5ecb3a01b7ef33766a3383a28a18623083e6123e' 'nvngx_dlss.dll'))
        Builds = @{ vodka = 'need'; bogdy = 'need' } }
    'dlss-rr' = @{ Title = 'NVIDIA DLSS Ray Reconstruction 310.9.16'; Detail = 'Reduces noise in reflections and lighting on RTX cards.'; Signer = 'NVIDIA Corporation'; Size = 47
        Base = $RtDlssBase
        Files = @((RtFile 'dlss\nvngx_dlssd.dll' 'b49435ae346f227feafe7bbe937d88277ea0ee7323975ec06488f377fdb46cee' 'nvngx_dlssd.dll'))
        Builds = @{ vodka = 'optional'; bogdy = 'need' } }
    streamline = @{ Title = 'NVIDIA Streamline 2.14.16'; Detail = 'DLSS frame generation and NVIDIA Reflex (a 263 MB download from NVIDIA, only its dlls are kept).'; Signer = 'NVIDIA Corporation'; Size = 263
        Archive = @{ Url = 'https://github.com/NVIDIA-RTX/Streamline/releases/download/v2.14.16/streamline-sdk-v2.14.16.zip'; Pin = '32041e51db0cab709a271b72a352281b690c2abbd669a827809401a5dd23956b' }
        Files = @(
            (RtFile 'streamline\sl.interposer.dll' 'b1d7395aebd7b9722841d64dcf7433680020b6a8e421f851c16d5ba0c2182edf' 'bin/x64/sl.interposer.dll')
            (RtFile 'streamline\sl.common.dll' '38eea3b4209afc455636ea372b5933d65fcc13becec6c84d101dcfc4d8648f75' 'bin/x64/sl.common.dll')
            (RtFile 'streamline\sl.dlss_g.dll' '3ed9538df724993bea8a050195a6a78b9c8c8a566d5b05ade477aab3c390e90f' 'bin/x64/sl.dlss_g.dll')
            (RtFile 'streamline\sl.reflex.dll' '443577e869352436ff7ec8f4d9c90418d3e95368436ce219261e0f4f07a38122' 'bin/x64/sl.reflex.dll')
            (RtFile 'streamline\sl.pcl.dll' '5698c38e722318681f215c9fe68e45b9bedd51378acc699d8eee26e961e57770' 'bin/x64/sl.pcl.dll')
            (RtFile 'streamline\nvngx_dlssg.dll' '8d59d49b36410dd6b62fef2503a5871d347415bd85d943fa0848563a95dd50c7' 'bin/x64/nvngx_dlssg.dll')
            (RtFile 'streamline\sl.dlss.dll' '18871eea87c90345da97d8109faa81ea7d5840e8d99b51b55b0e46cfa177f84e' 'bin/x64/sl.dlss.dll' @('bogdy'))
            (RtFile 'streamline\license.txt' '7b6f23e7d6f3ad6292f9308d2b42cdc3d82ae4e9b2abb55f230279d83bedd43d' 'license.txt')
            (RtFile 'streamline\reflex.license.txt' 'ebf83c07fb3b2939908c3795d887afde3161c89a28ba391724efc784ce1bdabe' 'bin/x64/reflex.license.txt')
            (RtFile 'streamline\nvngx_dlss.license.txt' '3027f23ca5a46dd9cb8183fbd522983a86f64d7daac5982912bf9f214671f294' 'bin/x64/nvngx_dlss.license.txt' @('vodka'))
            (RtFile 'dlss\nvngx_dlss.license.txt' '3027f23ca5a46dd9cb8183fbd522983a86f64d7daac5982912bf9f214671f294' 'bin/x64/nvngx_dlss.license.txt' @('bogdy'))
        )
        Builds = @{ vodka = 'need'; bogdy = 'need' } }
    fsr = @{ Title = 'AMD FidelityFX 2.4.0'; Detail = 'FSR upscaling and 2x frame generation.'; Signer = 'Advanced Micro Devices'; Size = 90
        Base = 'https://github.com/GPUOpen-LibrariesAndSDKs/FidelityFX-SDK/raw/7539ae8b6568ad29ed78a753404351daf3b5cca7/Kits/FidelityFX/signedbin'
        Files = @(
            (RtFile 'fsr\amd_fidelityfx_loader_dx12.dll' 'e2191d3c0828be45eb8affd4e3ec0378f2293adc345b772a7170edcf3b021ecb' 'amd_fidelityfx_loader_dx12.dll')
            (RtFile 'fsr\amd_fidelityfx_upscaler_dx12.dll' 'aad4fccccb29084a655f9a4f9f613bd22c8c03fb4a0f8840148cc6543b4ccace' 'amd_fidelityfx_upscaler_dx12.dll')
            (RtFile 'fsr\amd_fidelityfx_framegeneration_dx12.dll' 'e6843252f58b0341a0d80f6a20bc0d840643ee95bc48c22cac08745344577bb6' 'amd_fidelityfx_framegeneration_dx12.dll')
        )
        Builds = @{ vodka = 'need' } }
    xess = @{ Title = 'Intel XeSS 3.0.2'; Detail = 'XeSS upscaling and frame generation.'; Signer = 'Intel Corporation'; Size = 60
        Archive = @{ Url = 'https://github.com/intel/xess/releases/download/v3.0.2/XeSS_SDK_3.0.2.zip'; Pin = '88b8a373f30e33f3558a77a93e634f11b8132fc3047ea1a8edeead32b8471990' }
        Files = @(
            (RtFile 'xess\libxess.dll' '251659dd84a3e84de67c886a4186e01f3eca49b00641906fe38bb6b807e5d5b7' 'bin/libxess.dll')
            (RtFile 'xess\libxess_fg.dll' 'ec5e0c65e075570c6ede72618bb666d0be0c2e10b2ea9762c0fe8cb8e375ab27' 'bin/libxess_fg.dll')
            (RtFile 'xess\libxell.dll' 'd2030dcd694fda8f2ec7e044b13e6db8f0b56d4ba9113a5efad334e3f3ded8c7' 'bin/libxell.dll')
            (RtFile 'xess\LICENSE.txt' '784be42c39a4a4d03cf85d88e15e59d75828fca773ce45b8dbfffbd7eaf208df' 'LICENSE.txt')
        )
        Builds = @{ vodka = 'need'; bogdy = 'optional' } }
    mfg = @{ Title = 'Universal MFG-Unlocker 1.7.3'; Detail = 'DLSS frame generation on RTX 20, 30 and 40 cards (unofficial: one frame generator at a time).'; Size = 1
        Archive = @{ Url = 'https://github.com/dashdogy/MFG-Unlocker/releases/download/v1.7.3/MFGUnlocker-v1.7.3.zip'; Pin = '004a22747fd00aa0ea906b5d9a6f2f7ef35578631b7f3849da73cba811cd1222' }
        Files = @((RtFile 'mfg\MFGUnlocker.dll' 'ae31d1d40ad47c017e7a61c94b40ee828475ebc544bf4a84711c70b7fa46db7c' 'MFGUnlocker.dll'))
        Builds = @{ vodka = 'need'; bogdy = 'optional' } }
    'dlss-latewarp' = @{ Title = 'NVIDIA Reflex 2 Frame Warp 310.7'; Detail = 'Lower camera latency on RTX cards (optional).'; Signer = 'NVIDIA Corporation'; Size = 10
        Base = 'https://github.com/skuza-oss/vodka-runtimes/releases/download/latewarp-310.7'
        Files = @((RtFile 'dlss\nvngx_latewarp.dll' '4cd075c1602458f731480db39c8c84965fb15c36e77c5ecc3304a6c199a893d2' 'nvngx_latewarp.dll'))
        Builds = @{ vodka = 'optional'; bogdy = 'optional' } }
    'dlss-int8' = @{ Title = 'DLSS INT8 Accelerator 0.4.3-bugfix2'; Detail = 'Speeds up DLSS on RTX 20 and 30 cards.'; Size = 60
        Archive = @{ Url = 'https://github.com/sdli1995/dlssg_for_sm86/releases/download/0.4.3-bugfix2/dlssg-release-0.4.3-bugfix2-x64.zip'; Pin = '032735c063d372d52961ca4583d449fa2f800be74d5d6373da3ee9b574bc0860' }
        Files = @(
            # a private name, so Windows only loads it when vodka asks for it
            (RtFile 'dlss-int8\dlssg_sm86.dll' '898190fe1521027cd6b3a2a881a2558a993be7dbf9c94ec90c6128e36f634a56' 'version.dll')
            (RtFile 'dlss-int8\dlssg_sm86\backend\sm86_backend.dll' '2e73ff16db16cf75bd9aecfdbe918520c112db4595572602bab0be311e472fdb' 'dlssg_sm86/backend/sm86_backend.dll')
            (RtFile 'dlss-int8\dlssg_sm86\kernels\fg_kernels.dll' '1b98a185873edefbfac0fbc2874b1da85289b84c963d340f87c7cc5e7eaff7b3' 'dlssg_sm86/kernels/fg_kernels.dll')
            (RtFile 'dlss-int8\dlssg_sm86\runtime\nvngx_dlssg.dll' 'cadee1aa6db3907babdc3285da2aebc4553d92b89c38ba3eae8abd8bba1bea72' 'dlssg_sm86/runtime/nvngx_dlssg.dll')
            (RtFile 'dlss-int8\dlssg_sm86\sr\nvngx_dlss.dll' '858ccff96360c3098db9264cd6f13d04a027e09b6ce7ad5bbc297570e824b4f2' 'dlssg_sm86/sr/nvngx_dlss.dll')
            (RtFile 'dlss-int8\dlssg_sm86\sr\sr_kernels.dll' 'da77fb2ee39137145545511b68a179c85942b32615ddc615dcc4807a9c48801c' 'dlssg_sm86/sr/sr_kernels.dll')
            (RtFile 'dlss-int8\dlssg_sm86\rr\nvngx_dlssd.dll' '8be37e0da7a04852a84e45315f7d231ca59a3c3c71f6b4ea9680e883966b3cbf' 'dlssg_sm86/rr/nvngx_dlssd.dll')
            (RtFile 'dlss-int8\dlssg_sm86\rr\rr_kernels.dll' '66450c1e516c8341323adb95eb4b872b8165ee6bec0edc0c7919368c94d4cc7a' 'dlssg_sm86/rr/rr_kernels.dll')
            (RtFile 'dlss-int8\THIRD_PARTY_NOTICES.txt' '4963071aad4988b4b2323a35eb36ae0fbb23faba3d50be03cf0d85313f5206b9' 'THIRD_PARTY_NOTICES.txt')
        )
        Builds = @{ vodka = 'optional' } }
    'dlss-nr' = @{ Title = 'DLSS 5 Neural Rendering 310.9.16 (RTX 50, NVIDIA-signed)'; Detail = 'Experimental. A 745 MB download.'; Signer = 'NVIDIA Corporation'; Size = 745
        Archive = $RtNrArchive
        Files = @((RtFile 'dlss\nvngx_dlssnr.dll' '2bc19bc09a7b89dd44f73e2ac0108fcc586e2154bdd0830f242f4f040e28789f' 'OptiScaler/streamline/nvngx_dlssnr.dll'))
        Builds = @{ vodka = 'optional'; bogdy = 'optional' } }
    'dlss-nr-compat' = @{ Title = 'DLSS 5 Neural Rendering 310.9.16 (RTX 20/30/40, unsigned openNR)'; Detail = 'Experimental. A 745 MB download.'; Size = 745
        Archive = $RtNrArchive
        Files = @((RtFile 'dlss-nr-compat\nvngx_dlssnr.dll' 'cdfa6c1ec784867182164c7836f324f087b5c9f374d0c9fe46f54999feabf3ed' 'nvngx_dlssnr.dll'))
        Builds = @{ vodka = 'optional' } }
}

function Get-RuntimeFiles([string]$id, [string]$b) { @($RuntimePackages[$id].Files | Where-Object { -not $_.Only.Count -or $_.Only -contains $b }) }
function Get-FileSha256([string]$path) {
    # (Windows PowerShell can lose Get-FileHash when PowerShell 7's modules come first on PSModulePath)
    $sha = [Security.Cryptography.SHA256]::Create(); $st = $null
    try { $st = [IO.File]::OpenRead($path); ([BitConverter]::ToString($sha.ComputeHash($st)) -replace '-', '').ToLowerInvariant() }
    finally { if ($st) { $st.Dispose() }; $sha.Dispose() }
}
function Test-RuntimeFile([string]$path, $f, [string]$signer) {
    # $null when the file is there, has its pinned SHA-256 and (a signed dll) its maker's valid signature
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { return 'missing' }
    $got = Get-FileSha256 $path
    if ($got -ne $f.Sha) { return "SHA-256 is $got, expected $($f.Sha)" }
    if ($signer -and $IsWin -and $path -like '*.dll') {
        try {
            $sig = Get-AuthenticodeSignature -LiteralPath $path
            if ($sig.Status -ne 'Valid' -or $sig.SignerCertificate.Subject -notmatch ('^CN=' + [regex]::Escape($signer) + '(,|$)')) { return "not validly signed by $signer ($($sig.Status))" }
        } catch { Log "  runtimes: signature of $path not checked: $($_.Exception.Message)" }
    }
    $null
}
function Get-RuntimeStatus([string]$b) {
    # every package this build can use: verified / unverified (there, but another file) / missing
    $bin = Get-BuildBin $b
    @(foreach ($id in $RuntimePackages.Keys) {
        $pk = $RuntimePackages[$id]
        if (-not $pk.Builds.Contains($b)) { continue }
        $miss = @(); $bad = @()
        foreach ($f in Get-RuntimeFiles $id $b) {
            $pth = Join-Path $bin $f.Name
            if (-not (Test-Path -LiteralPath $pth -PathType Leaf)) { $miss += $f.Name; continue }
            # by size and hash only on the page (signatures are checked when a file is put in)
            if ((Get-FileSha256 $pth) -ne $f.Sha) { $bad += $f.Name }
        }
        [ordered]@{ key = $id; name = $pk.Title; detail = $pk.Detail; need = ($pk.Builds[$b] -eq 'need'); sizeMb = $pk.Size
                    status = $(if ($miss.Count) { 'missing' } elseif ($bad.Count) { 'unverified' } else { 'verified' }); missing = $miss; mismatched = $bad }
    })
}
function Get-RuntimeNeeds([string]$b) { @(Get-RuntimeStatus $b | Where-Object { $_.need -and $_.status -ne 'verified' } | ForEach-Object { $_.key }) }

function Save-RuntimeDownload([string]$url, [string]$path) {
    $curl = if ($IsWin) { Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1 } else { $null }
    if ($curl) {
        & $curl.Source --location --fail --silent --show-error --retry 2 --proto '=https' --proto-redir '=https' --output $path $url
        if ($LASTEXITCODE -ne 0) { throw "download failed: $url (curl exit $LASTEXITCODE)" }
    } else { Invoke-WebRequest -Uri $url -OutFile $path -Headers @{ 'User-Agent' = 'Q6-launcher' } -UseBasicParsing -TimeoutSec 1800 }
}
function Install-Runtimes([string]$b, [string[]]$ids) {
    # each package's missing or changed files, downloaded, checked, then put in place; a package that
    # fails its check leaves the files there as they were. Returns one line per package.
    Add-Type -AssemblyName System.IO.Compression.FileSystem
    $bin = Get-BuildBin $b
    $notes = @()
    $todo = @($ids | Where-Object { $RuntimePackages.Contains($_) -and $RuntimePackages[$_].Builds.Contains($b) } | Select-Object -Unique)
    $archives = @{}   # one download for packages from the same archive (the two DLSS 5 ones)
    $stage = Join-Path $P.Temp ('q6-runtimes-' + [guid]::NewGuid().ToString('N').Substring(0, 8))
    New-Item -ItemType Directory -Force -Path $stage | Out-Null
    try {
        $n = 0
        foreach ($id in $todo) {
            $pk = $RuntimePackages[$id]; $n++
            $pct = 100 * ($n - 1) / [math]::Max(1, $todo.Count)
            $need = @(Get-RuntimeFiles $id $b | Where-Object { Test-RuntimeFile (Join-Path $bin $_.Name) $_ $pk.Signer })
            if (-not $need.Count) { $notes += "$($pk.Title): already verified"; Log "  runtimes: $($pk.Title) already verified in $bin"; continue }
            Show-Status "Downloading $($pk.Title)$(if ($pk.Size -ge 100) { " ($($pk.Size) MB)" }) ..."
            if (Get-Command Set-JobPct -ErrorAction SilentlyContinue) { Set-JobPct $pct }
            try {
                $zip = $null
                if ($pk.Archive) {
                    $a = $pk.Archive.Url
                    if (-not $archives.ContainsKey($a)) {
                        $file = Join-Path $stage ("archive-$($archives.Count).part")
                        Save-RuntimeDownload $a $file
                        $got = Get-FileSha256 $file
                        if ($got -ne $pk.Archive.Pin) { throw "the download's SHA-256 is $got, expected $($pk.Archive.Pin)" }
                        $archives[$a] = $file
                    }
                    $zip = [IO.Compression.ZipFile]::OpenRead($archives[$a])
                }
                try {
                    $ready = @()
                    foreach ($f in $need) {
                        $tmp = Join-Path $stage ([guid]::NewGuid().ToString('N'))
                        if ($zip) {
                            $e = $zip.GetEntry($f.Src)
                            if (-not $e) { $e = $zip.Entries | Where-Object { $_.FullName -replace '\\', '/' -eq $f.Src } | Select-Object -First 1 }
                            if (-not $e) { throw "the download has no $($f.Src)" }
                            [IO.Compression.ZipFileExtensions]::ExtractToFile($e, $tmp)
                        } else { Save-RuntimeDownload "$($pk.Base)/$($f.Src)" $tmp }
                        $why = Test-RuntimeFile $tmp $f $pk.Signer
                        if ($why) { throw "$(Split-Path -Leaf $f.Name): $why" }
                        $ready += @{ From = $tmp; To = (Join-Path $bin $f.Name) }
                    }
                    # only once every file of the package checked out
                    foreach ($r in $ready) {
                        New-Item -ItemType Directory -Force -Path (Split-Path -Parent $r.To) | Out-Null
                        if (Test-Path -LiteralPath $r.To) { Remove-Item -LiteralPath $r.To -Force }
                        Move-Item -LiteralPath $r.From -Destination $r.To
                    }
                } finally { if ($zip) { $zip.Dispose() } }
                $notes += "$($pk.Title): installed and verified"; Log "  runtimes: $($pk.Title) -> $bin ($($need.Count) file(s))"
            } catch {
                $notes += "$($pk.Title): not installed ($($_.Exception.Message))"; Log "  runtimes: $($pk.Title) FAILED: $($_.Exception.Message)"
            }
        }
    } finally { Remove-Item -LiteralPath $stage -Recurse -Force -ErrorAction SilentlyContinue }
    $notes
}
function Copy-RuntimesFrom([string]$b, [string]$from) {
    # the files another installed build already has (same pins): no download for them
    $bin = Get-BuildBin $b; $src = Get-BuildBin $from; $n = 0
    foreach ($id in $RuntimePackages.Keys) {
        $pk = $RuntimePackages[$id]; if (-not $pk.Builds.Contains($b) -or -not $pk.Builds.Contains($from)) { continue }
        foreach ($f in Get-RuntimeFiles $id $b) {
            $to = Join-Path $bin $f.Name
            if (-not (Test-RuntimeFile $to $f $null)) { continue }
            foreach ($o in $pk.Files | Where-Object { $_.Sha -eq $f.Sha }) {
                $s = Join-Path $src $o.Name
                if (-not (Test-RuntimeFile $s $f $null)) { New-Item -ItemType Directory -Force -Path (Split-Path -Parent $to) | Out-Null; Copy-Item -LiteralPath $s -Destination $to -Force; $n++; break }
            }
        }
    }
    if ($n) { Log "  runtimes: $n file(s) copied from $from into $b" }
    $n
}
