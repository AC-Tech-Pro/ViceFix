<#
.SYNOPSIS
  Builds all ViceFix native plugins (C++20 + Rust) from source into build/plugins/.
.DESCRIPTION
  Compiles:
    - mod_manager_bridge.asi  (MSVC C++20 + Direct2D/DirectWrite + VISE 1.2.0 SDK)
    - boat-dealer-helper.asi  (MSVC C++20 + VISE 1.2.0 SDK)
    - classic_mode_vise.asi   (Rust Cargo release cdylib)
  Zero hardcoded user paths; auto-discovers Visual Studio via vswhere.exe.
#>
[CmdletBinding()]
param(
  [switch]$SkipRust,
  [switch]$SkipCpp
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$OutDir   = Join-Path $RepoRoot 'build\plugins'
$ObjDir   = Join-Path $RepoRoot 'build\obj'
$ViseSdk  = Join-Path $RepoRoot 'third_party\vise-sdk'

New-Item -ItemType Directory -Force -Path $OutDir, $ObjDir | Out-Null

function Find-VcVars64 {
  $vswhere = Join-Path ${env:ProgramFiles(x86)} 'Microsoft Visual Studio\Installer\vswhere.exe'
  if (Test-Path $vswhere) {
    $inst = & $vswhere -latest -prerelease -products * -requires Microsoft.VisualStudio.Component.VC.Tools.x86.x64 -property installationPath 2>$null
    if ($inst) {
      $cand = Join-Path $inst 'VC\Auxiliary\Build\vcvars64.bat'
      if (Test-Path $cand) { return $cand }
    }
  }
  foreach ($year in @('18', '2022', '2019')) {
    foreach ($ed in @('Insiders', 'Enterprise', 'Professional', 'Community', 'BuildTools')) {
      $cand = "C:\Program Files\Microsoft Visual Studio\$year\$ed\VC\Auxiliary\Build\vcvars64.bat"
      if (Test-Path $cand) { return $cand }
    }
  }
  throw "Could not find Visual Studio vcvars64.bat. Install Visual Studio C++ Build Tools (x64)."
}

if (-not $SkipCpp) {
  $vcvars = Find-VcVars64
  Write-Host "[ViceFix] Using MSVC environment: $vcvars"

  $bridgeSrc = Join-Path $RepoRoot 'src\plugins\mod_manager_bridge'
  $helperSrc = Join-Path $RepoRoot 'src\plugins\boat_dealer_helper'

  $cmdBridge = "call `"$vcvars`" >nul && cl /nologo /LD /O2 /EHsc /std:c++20 /I`"$ViseSdk\include`" /I`"$bridgeSrc`" `"$bridgeSrc\mod_manager_bridge.cpp`" `"$ViseSdk\src\game_files.cpp`" `"$ViseSdk\src\swf_raster.cpp`" /Fe:`"$OutDir\mod_manager_bridge.asi`" /Fo:`"$ObjDir\\`" user32.lib gdi32.lib shell32.lib ole32.lib windowscodecs.lib d2d1.lib dwrite.lib dxgi.lib winhttp.lib bcrypt.lib"
  Write-Host "[ViceFix] Building mod_manager_bridge.asi..."
  & cmd.exe /c $cmdBridge
  if ($LASTEXITCODE -ne 0) { throw "mod_manager_bridge.asi build failed (exit $LASTEXITCODE)" }

  $cmdHelper = "call `"$vcvars`" >nul && cl /nologo /LD /O2 /EHsc /std:c++20 /I`"$ViseSdk\include`" `"$helperSrc\helper.cpp`" /Fe:`"$OutDir\boat-dealer-helper.asi`" /Fo:`"$ObjDir\\`""
  Write-Host "[ViceFix] Building boat-dealer-helper.asi..."
  & cmd.exe /c $cmdHelper
  if ($LASTEXITCODE -ne 0) { throw "boat-dealer-helper.asi build failed (exit $LASTEXITCODE)" }

  $coopSrc = Join-Path $RepoRoot 'src\plugins\vicefix_coop'
  $cmdCoop = "call `"$vcvars`" >nul && cl /nologo /LD /O2 /EHsc /std:c++20 /I`"$ViseSdk\include`" `"$coopSrc\vicefix_coop.cpp`" /Fe:`"$OutDir\vicefix_coop.asi`" /Fo:`"$ObjDir\\`" ws2_32.lib winmm.lib user32.lib"
  Write-Host "[ViceFix] Building vicefix_coop.asi..."
  & cmd.exe /c $cmdCoop
  if ($LASTEXITCODE -ne 0) { throw "vicefix_coop.asi build failed (exit $LASTEXITCODE)" }

  $phoneSrc = Join-Path $RepoRoot 'src\plugins\vicefix_phone'
  $cmdPhone = "call `"$vcvars`" >nul && cl /nologo /LD /O2 /EHsc /std:c++20 /I`"$ViseSdk\include`" `"$phoneSrc\vicefix_phone.cpp`" /Fe:`"$OutDir\vicefix_phone.asi`" /Fo:`"$ObjDir\\`" user32.lib xinput.lib"
  Write-Host "[ViceFix] Building vicefix_phone.asi..."
  & cmd.exe /c $cmdPhone
  if ($LASTEXITCODE -ne 0) { throw "vicefix_phone.asi build failed (exit $LASTEXITCODE)" }
}

if (-not $SkipRust) {
  $vcvars = Find-VcVars64
  $rustPlugins = @(
    @{ Dir = 'src\plugins\classic_mode_vise';   Dll = 'classic_mode_vise.dll';   Out = 'classic_mode_vise.asi' },
    @{ Dir = 'src\plugins\native_first_person'; Dll = 'NativeFirstPerson.dll';   Out = 'NativeFirstPerson.asi' },
    @{ Dir = 'src\plugins\native_quit';         Dll = 'NativeQuit.dll';          Out = 'NativeQuit.asi' }
  )
  foreach ($rp in $rustPlugins) {
    $crateDir = Join-Path $RepoRoot $rp.Dir
    Write-Host "[ViceFix] Building $($rp.Out) (Cargo release)..."
    $cmdRust = "call `"$vcvars`" >nul && cd /d `"$crateDir`" && cargo build --release"
    & cmd.exe /c $cmdRust
    if ($LASTEXITCODE -ne 0) { throw "$($rp.Out) Cargo build failed (exit $LASTEXITCODE)" }
    Copy-Item (Join-Path $crateDir "target\release\$($rp.Dll)") (Join-Path $OutDir $rp.Out) -Force
  }

  $hubDir = Join-Path $RepoRoot 'apps\vicefix_hub'
  if (Test-Path (Join-Path $hubDir 'crates\vicefix-phone-host\Cargo.toml')) {
    Write-Host "[ViceFix] Building vicefix_phone_host.exe (Cargo release)..."
    $cmdPhoneHost = "call `"$vcvars`" >nul && cd /d `"$hubDir`" && cargo build --release -p vicefix_phone_host"
    & cmd.exe /c $cmdPhoneHost
    if ($LASTEXITCODE -ne 0) { throw "vicefix_phone_host.exe Cargo build failed (exit $LASTEXITCODE)" }
    Copy-Item (Join-Path $hubDir 'target\release\vicefix_phone_host.exe') (Join-Path $OutDir 'vicefix_phone_host.exe') -Force
  }
}

Write-Host "[ViceFix] Build complete! Artifacts in ${OutDir}:"
Get-ChildItem $OutDir | Where-Object { $_.Extension -in @('.asi', '.exe') } | Select-Object Name, Length, LastWriteTime | Format-Table -AutoSize
