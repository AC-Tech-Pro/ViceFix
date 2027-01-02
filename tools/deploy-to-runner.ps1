<#
.SYNOPSIS
  Deploys ViceFix scripts, phone apps, assets, and compiled ASI plugins to a local VISE runner directory.
.PARAMETER RunnerDir
  Path to the VISE runner bin directory (e.g. $env:LOCALAPPDATA\larp-more-better\bin).
  Defaults to $env:VICEFIX_RUNNER_DIR or $env:LOCALAPPDATA\larp-more-better\bin.
.PARAMETER OverwriteConfigs
  If set, overwrites existing user classic_mode_vise.ini / mod_manager_bridge.ini files.
#>
[CmdletBinding()]
param(
  [string]$RunnerDir = $(if ($env:VICEFIX_RUNNER_DIR) { $env:VICEFIX_RUNNER_DIR } else { Join-Path $env:LOCALAPPDATA 'larp-more-better\bin' }),
  [switch]$OverwriteConfigs
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
if (-not (Test-Path $RunnerDir)) {
  throw "Runner directory not found: $RunnerDir. Pass -RunnerDir or set VICEFIX_RUNNER_DIR."
}

$pluginsDst = Join-Path $RunnerDir 'plugins'
$scriptsDst = Join-Path $RunnerDir 'scripts'
$libDst     = Join-Path $scriptsDst 'lib'
$iconsDst   = Join-Path $scriptsDst 'leonida_icons'
$voicesDst  = Join-Path $scriptsDst 'leonida_voices'
$appsDst    = Join-Path $scriptsDst 'real_garages_phone\apps'

New-Item -ItemType Directory -Force -Path $pluginsDst, $scriptsDst, $libDst, $iconsDst, $voicesDst, $appsDst | Out-Null

# 1. Compiled ASI plugins & standalone phone host (if built)
$builtPlugins = Join-Path $RepoRoot 'build\plugins'
if (Test-Path $builtPlugins) {
  Get-ChildItem $builtPlugins | Where-Object { $_.Extension -in @('.asi', '.exe') } | ForEach-Object {
    Copy-Item $_.FullName (Join-Path $pluginsDst $_.Name) -Force
    Write-Host "[Deploy] Plugin/Host: $($_.Name)"
  }
} else {
  Write-Warning "No built plugins in $builtPlugins (run tools\build-plugins.ps1 first if deploying native C++/Rust changes)."
}

# 2. Luau scripts & shared libs
$luauMain = Get-ChildItem (Join-Path $RepoRoot 'src\scripts\*.luau')
$luauLib  = Get-ChildItem (Join-Path $RepoRoot 'src\scripts\lib\*.luau')
Copy-Item (Join-Path $RepoRoot 'src\scripts\*.luau') $scriptsDst -Force
Copy-Item (Join-Path $RepoRoot 'src\scripts\lib\*.luau') $libDst -Force
# Retire legacy duplicate Boat phone scripts & tiles (unified cleanly inside Marine & Sunshine!)
$disScripts = Join-Path $scriptsDst '.disabled'
foreach ($dup in @('vicegarageboats_hoes.luau', 'vicegarageboats_shop.luau')) {
  $p = Join-Path $scriptsDst $dup
  if (Test-Path $p) {
    New-Item -ItemType Directory -Force -Path $disScripts | Out-Null
    Move-Item $p (Join-Path $disScripts $dup) -Force
  }
}
Write-Host "[Deploy] Synced $($luauMain.Count + $luauLib.Count) Luau scripts & libraries."

# 3. Exact 5 Unified 1:1 Sunshine-Grammar 3D Phone Apps (Sunshine [Garages] + Realty [Properties] + Motors + Marine + Aviation)
# Remove retired/duplicate third-party boat tiles cleanly!
foreach ($staleApp in @('vicegarageboats_hoes', 'vicegarageboats_shop')) {
  $stalePath = Join-Path $appsDst $staleApp
  if (Test-Path $stalePath) {
    Remove-Item $stalePath -Recurse -Force -ErrorAction SilentlyContinue
  }
}
foreach ($app in @('leonida-realty', 'leonida-motors', 'leonida-marine', 'leonida-aviation')) {
  $srcApp = Join-Path $RepoRoot "src\phone\apps\$app"
  $dstApp = Join-Path $appsDst $app
  $dstPics = Join-Path $dstApp 'pics'
  New-Item -ItemType Directory -Force -Path $dstPics | Out-Null
  Get-ChildItem $dstPics -Filter '*.jpg' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  Copy-Item (Join-Path $srcApp 'app.json'), (Join-Path $srcApp 'icon.png'), (Join-Path $srcApp 'index.html') $dstApp -Force
  Copy-Item (Join-Path $srcApp 'pics\*.jpg') $dstPics -Force -ErrorAction SilentlyContinue
}
$sunshineDir = Join-Path $appsDst 'sunshine'
$sunPics = Join-Path $sunshineDir 'pics'
New-Item -ItemType Directory -Force -Path $sunPics | Out-Null
$hasRgvi = (Test-Path (Join-Path $pluginsDst 'rgvi-phone.asi')) -or (Test-Path (Join-Path $pluginsDst 'rgvi-phone\rgvi-phone.asi'))
if ($hasRgvi -and (Test-Path (Join-Path $sunshineDir 'marv.png'))) {
  # Real Garages VI installed alongside VicePlus: keep coexistence patch!
  Copy-Item (Join-Path $RepoRoot 'src\phone\apps\sunshine\pics\*.jpg') $sunPics -Force -ErrorAction SilentlyContinue
  Copy-Item (Join-Path $RepoRoot 'src\phone\apps\sunshine-patch\index.html') (Join-Path $sunshineDir 'index.html') -Force
  Write-Host "[Deploy] Applied unified 5-app Sunshine suite (Real Garages VI coexistence mode)."
} else {
  # 100% Standalone VicePlus 5-App Suite (zero third-party mod dependencies!)
  $srcSun = Join-Path $RepoRoot 'src\phone\apps\sunshine'
  Copy-Item (Join-Path $srcSun 'app.json'), (Join-Path $srcSun 'icon.png'), (Join-Path $srcSun 'index.html') $sunshineDir -Force
  Copy-Item (Join-Path $srcSun 'pics\*.jpg') $sunPics -Force -ErrorAction SilentlyContinue
  Write-Host "[Deploy] Applied standalone 5-app VicePlus Sunshine suite (Sunshine, Realty, Motors, Marine, Aviation)."
}

# 4. Custom map icons & fallback studio voices (prune retired orphan PNGs first)
foreach ($staleIcon in @('realty.png', 'realty_lux.png', 'phone_motors.png', 'phone_realty.png')) {
  $sp = Join-Path $iconsDst $staleIcon
  if (Test-Path $sp) { Remove-Item $sp -Force -ErrorAction SilentlyContinue }
}
Copy-Item (Join-Path $RepoRoot 'src\assets\icons\*') $iconsDst -Force
Copy-Item (Join-Path $RepoRoot 'src\assets\voices\*') $voicesDst -Force
Write-Host "[Deploy] Synced custom icons and studio fallback voices."

# 5. Default INI templates (preserve existing user settings unless -OverwriteConfigs) + approved mod catalog
Get-ChildItem (Join-Path $RepoRoot 'src\configs\*.ini') | ForEach-Object {
  $target = Join-Path $pluginsDst $_.Name
  if ($OverwriteConfigs -or -not (Test-Path $target)) {
    Copy-Item $_.FullName $target -Force
    Write-Host "[Deploy] Config: $($_.Name)"
  }
}
Get-ChildItem (Join-Path $RepoRoot 'src\configs\*.json') -ErrorAction SilentlyContinue | ForEach-Object {
  Copy-Item $_.FullName (Join-Path $pluginsDst $_.Name) -Force
  Write-Host "[Deploy] Catalog: $($_.Name)"
}
$i18nSrc = Join-Path $RepoRoot 'src\configs\i18n'
if (Test-Path $i18nSrc) {
  $i18nDst = Join-Path $pluginsDst 'i18n'
  New-Item -ItemType Directory -Force -Path $i18nDst | Out-Null
  $i18nFiles = @(Get-ChildItem $i18nSrc -Filter '*.json')
  Copy-Item (Join-Path $i18nSrc '*.json') $i18nDst -Force
  Write-Host "[Deploy] Synced $($i18nFiles.Count) 12-language localization packs -> $i18nDst"
}

# 6. Native DLSS 5 Neural Rendering model staging (zero external apps / zero ReShade)
# Automatically detects verified official FP16 nvngx_dlssnr.dll from the game install's dlss5-compat folder
# and stages it into the active runner's native bin\dlssnr\fp16\ and bin\dlss\ paths (plus Vodka if installed).
$runnerRoot = Split-Path -Parent $RunnerDir
$gameDirCandidates = @()
$tomlPath = Join-Path $runnerRoot 'lmb.toml'
if (Test-Path $tomlPath) {
  $m = Select-String -Path $tomlPath -Pattern '^\s*game_dir\s*=\s*"(.+)"' | Select-Object -First 1
  if ($m) { $gameDirCandidates += ($m.Matches[0].Groups[1].Value -replace '\\\\', '\') }
}
$gdTxt = Join-Path $runnerRoot 'game-dir.txt'
if (Test-Path $gdTxt) {
  $gline = (Get-Content $gdTxt -TotalCount 1).Trim()
  if ($gline) { $gameDirCandidates += $gline }
}
$expectedFp16Sha = 'cdfa6c1ec784867182164c7836f324f087b5c9f374d0c9fe46f54999feabf3ed'
$dlss5Src = $null
foreach ($gd in ($gameDirCandidates | Select-Object -Unique)) {
  $cand = Join-Path $gd 'dlss5-compat\nvngx_dlssnr.dll'
  if (Test-Path $cand) {
    $sha = (Get-FileHash -Path $cand -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($sha -eq $expectedFp16Sha) {
      $dlss5Src = $cand
      break
    }
  }
}
if ($dlss5Src) {
  $dlss5Targets = @(
    (Join-Path $RunnerDir 'dlssnr\fp16\nvngx_dlssnr.dll'),
    (Join-Path $RunnerDir 'dlss\nvngx_dlssnr.dll')
  )
  $vodkaDir = Join-Path $env:LOCALAPPDATA 'vodka'
  if (Test-Path $vodkaDir) {
    $dlss5Targets += (Join-Path $vodkaDir 'dlssnr\fp16\nvngx_dlssnr.dll')
  }
  foreach ($dst in $dlss5Targets) {
    $dstParent = Split-Path -Parent $dst
    New-Item -ItemType Directory -Force -Path $dstParent | Out-Null
    $needCopy = $true
    if (Test-Path $dst) {
      $existingSha = (Get-FileHash -Path $dst -Algorithm SHA256).Hash.ToLowerInvariant()
      if ($existingSha -eq $expectedFp16Sha) { $needCopy = $false }
    }
    if ($needCopy) {
      Copy-Item -LiteralPath $dlss5Src -Destination $dst -Force
      Write-Host "[Deploy] Staged verified DLSS 5 FP16 model (310.9.16.0) -> $dst"
    }
  }
}

# 7. Compiled Vice City Casino 3D Architecture, Doorway & BC7 Texture Stream Assets (if built)
$casStreamSrc = Join-Path $RepoRoot 'build\casino_stream'
if (Test-Path (Join-Path $casStreamSrc 'stream\addon')) {
  $dstAddon = Join-Path $RunnerDir 'mods\stream\addon'
  $dstCas   = Join-Path $RunnerDir 'mods\stream\vicefix_casino'
  $dstTex   = Join-Path $RunnerDir 'mods\textures\vicefix_casino'
  New-Item -ItemType Directory -Force -Path $dstAddon, $dstCas, $dstTex | Out-Null
  Get-ChildItem $dstAddon -Filter 'vf_cas_*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  Get-ChildItem $dstCas   -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  Get-ChildItem $dstTex   -Filter '*.dgtex' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  $texFiles = @(Get-ChildItem (Join-Path $casStreamSrc 'textures\vicefix_casino\*.dgtex') -ErrorAction SilentlyContinue)
  Copy-Item (Join-Path $casStreamSrc 'stream\addon\vf_cas_*') $dstAddon -Force
  Copy-Item (Join-Path $casStreamSrc 'stream\vicefix_casino\*') $dstCas -Force
  Copy-Item (Join-Path $casStreamSrc 'textures\vicefix_casino\*.dgtex') $dstTex -Force
  Write-Host "[Deploy] Synced Vice City Casino 3D architecture, doorways & $($texFiles.Count) BC7 textures -> $RunnerDir\mods\"
}

# 8. Compiled Custom Wheeled Skateboard 3D Drawable & Texture Stream Assets (if built)
$boardStreamSrc = Join-Path $RepoRoot 'build\board_stream'
if (Test-Path (Join-Path $boardStreamSrc 'stream\addon')) {
  $dstAddon = Join-Path $RunnerDir 'mods\stream\addon'
  $dstTex   = Join-Path $RunnerDir 'mods\textures\vicefix_boards'
  New-Item -ItemType Directory -Force -Path $dstAddon, $dstTex | Out-Null
  Get-ChildItem $dstAddon -Filter 'vf_board*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  Get-ChildItem $dstTex   -Filter '*.dgtex'   -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  $bTexFiles = @(Get-ChildItem (Join-Path $boardStreamSrc 'textures\vicefix_boards\*.dgtex') -ErrorAction SilentlyContinue)
  Copy-Item (Join-Path $boardStreamSrc 'stream\addon\vf_board*') $dstAddon -Force
  Copy-Item (Join-Path $boardStreamSrc 'textures\vicefix_boards\*.dgtex') $dstTex -Force
  Write-Host "[Deploy] Synced custom wheeled Skateboard 3D drawables & $($bTexFiles.Count) textures -> $RunnerDir\mods\"
}

# 9. Compiled Walk-In 3D Architectural Offices Pack (6x 2048px PBR offices + box collisions)
$officeStreamSrc = Join-Path $RepoRoot 'build\office_stream'
if (Test-Path (Join-Path $officeStreamSrc 'stream\addon')) {
  $dstAddon = Join-Path $RunnerDir 'mods\stream\addon'
  $dstTex   = Join-Path $RunnerDir 'mods\textures\vicefix_offices'
  New-Item -ItemType Directory -Force -Path $dstAddon, $dstTex | Out-Null
  Get-ChildItem $dstAddon -Filter 'vf_off_*' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  Get-ChildItem $dstTex   -Filter '*.dgtex'  -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  $oTexFiles = @(Get-ChildItem (Join-Path $officeStreamSrc 'textures\vicefix_offices\*.dgtex') -ErrorAction SilentlyContinue)
  Copy-Item (Join-Path $officeStreamSrc 'stream\addon\vf_off_*') $dstAddon -Force
  Copy-Item (Join-Path $officeStreamSrc 'textures\vicefix_offices\*.dgtex') $dstTex -Force
  Write-Host "[Deploy] Synced Walk-In 3D Architectural Offices & $($oTexFiles.Count) PBR BC7 textures -> $RunnerDir\mods\"
}

Write-Host "[ViceFix] Deployment to $RunnerDir complete."
