<#
.SYNOPSIS
  Compiles the standalone zero-GTA-VI ViceFix Headless UI & Subsystem Lab (`vicefix_headless_lab.exe`).
#>
[CmdletBinding()]
param()

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot  = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$OutDir    = Join-Path $RepoRoot 'build\tools'
$ObjDir    = Join-Path $RepoRoot 'build\obj_lab'
$BridgeInc = Join-Path $RepoRoot 'src\plugins\mod_manager_bridge'
$ViseSdk   = Join-Path $RepoRoot 'third_party\vise-sdk\include'
$SrcCpp    = Join-Path $RepoRoot 'tools\headless_lab\vicefix_headless_lab.cpp'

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
  throw "Could not find Visual Studio vcvars64.bat."
}

$vcvars = Find-VcVars64
$exePath = Join-Path $OutDir 'vicefix_headless_lab.exe'
$cmd = "call `"$vcvars`" >nul && cl /nologo /O2 /EHsc /std:c++20 /I`"$ViseSdk`" /I`"$BridgeInc`" `"$SrcCpp`" /Fe:`"$exePath`" /Fo:`"$ObjDir\\`" user32.lib shell32.lib ole32.lib windowscodecs.lib d2d1.lib dwrite.lib dxgi.lib winhttp.lib bcrypt.lib"
Write-Host "[ViceFix Lab] Building vicefix_headless_lab.exe..."
& cmd.exe /c $cmd
if ($LASTEXITCODE -ne 0) { throw "vicefix_headless_lab.exe build failed (exit $LASTEXITCODE)" }
Write-Host "[ViceFix Lab] Built: $exePath"
