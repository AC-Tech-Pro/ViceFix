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

# 1. Compiled ASI plugins (if built)
$builtPlugins = Join-Path $RepoRoot 'build\plugins'
if (Test-Path $builtPlugins) {
  Get-ChildItem $builtPlugins -Filter '*.asi' | ForEach-Object {
    Copy-Item $_.FullName (Join-Path $pluginsDst $_.Name) -Force
    Write-Host "[Deploy] Plugin: $($_.Name)"
  }
} else {
  Write-Warning "No built plugins in $builtPlugins (run tools\build-plugins.ps1 first if deploying native C++/Rust changes)."
}

# 2. Luau scripts & shared libs
$luauMain = Get-ChildItem (Join-Path $RepoRoot 'src\scripts\*.luau')
$luauLib  = Get-ChildItem (Join-Path $RepoRoot 'src\scripts\lib\*.luau')
Copy-Item (Join-Path $RepoRoot 'src\scripts\*.luau') $scriptsDst -Force
Copy-Item (Join-Path $RepoRoot 'src\scripts\lib\*.luau') $libDst -Force
# Retire legacy duplicate Boat Hoes phone tile (Marine + unified Sunshine cover all boats & marinas cleanly!)
$disScripts = Join-Path $scriptsDst '.disabled'
foreach ($dup in @('vicegarageboats_hoes.luau')) {
  $p = Join-Path $scriptsDst $dup
  if (Test-Path $p) {
    New-Item -ItemType Directory -Force -Path $disScripts | Out-Null
    Move-Item $p (Join-Path $disScripts $dup) -Force
  }
}
Write-Host "[Deploy] Synced $($luauMain.Count + $luauLib.Count) Luau scripts & libraries."

# 3. Exact 5 Sunshine-Grammar 3D Phone Apps (Sunshine + Realty + Motors + Marine + Aviation)
foreach ($app in @('leonida-realty', 'leonida-motors', 'leonida-marine', 'leonida-aviation')) {
  $srcApp = Join-Path $RepoRoot "src\phone\apps\$app"
  $dstApp = Join-Path $appsDst $app
  $dstPics = Join-Path $dstApp 'pics'
  New-Item -ItemType Directory -Force -Path $dstPics | Out-Null
  # Clear stale split pics inside runner destination so Motors doesn't keep old boat/plane JPGs
  Get-ChildItem $dstPics -Filter '*.jpg' -ErrorAction SilentlyContinue | Remove-Item -Force -ErrorAction SilentlyContinue
  Copy-Item (Join-Path $srcApp 'app.json'), (Join-Path $srcApp 'icon.png'), (Join-Path $srcApp 'index.html') $dstApp -Force
  Copy-Item (Join-Path $srcApp 'pics\*.jpg') $dstPics -Force -ErrorAction SilentlyContinue
}
$sunshineDir = Join-Path $appsDst 'sunshine'
if (Test-Path $sunshineDir) {
  Copy-Item (Join-Path $RepoRoot 'src\phone\apps\sunshine-patch\index.html') (Join-Path $sunshineDir 'index.html') -Force
  Write-Host "[Deploy] Applied unified Sunshine v0.23.0 + Mega-Lots bridge and 4 Sunshine-clone apps (Realty, Motors, Marine, Aviation)."
}

# 4. Custom map icons & fallback studio voices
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

Write-Host "[ViceFix] Deployment to $RunnerDir complete."
