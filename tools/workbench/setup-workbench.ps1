<#
.SYNOPSIS
    Sets up or refreshes the persistent local ViceFix Reverse-Engineering &
    GTA VI 1.0.2.1 Workbench (%LOCALAPPDATA%\ViceFix-Workbench) and wires both
    the `gtavi-rpf` (vicerpf MCP) and `vicefix-engine` MCP servers into
    ~/.gemini/antigravity/mcp_config.json.
#>
[CmdletBinding()]
param(
    [string]$GameDir      = "C:\Games\Rockstar Games\Grand Theft Auto VI\Game",
    [string]$RunnerDir    = (Join-Path $env:LOCALAPPDATA "larp-more-better\bin"),
    [string]$WorkbenchDir = (Join-Path $env:LOCALAPPDATA "ViceFix-Workbench"),
    [switch]$SkipRpfIndex
)

$ErrorActionPreference = "Stop"
$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot "..\..")).Path

Write-Host "=== [1/4] Ensuring persistent workbench directories ==="
foreach ($sub in @("bin", "data", "extracted", "captures", "vise-upstream", "donors", "casino_shell")) {
    New-Item -ItemType Directory -Force -Path (Join-Path $WorkbenchDir $sub) | Out-Null
}

Write-Host "=== [2/4] Building SQLite FTS5 GTA VI 1.0.2.1 Master Catalog (catalog.db) ==="
python (Join-Path $RepoRoot "tools\vicefix_mcp\build_index.py") `
    --repo $RepoRoot `
    --workbench $WorkbenchDir `
    --runner $RunnerDir

$vicerpf = Join-Path $WorkbenchDir "bin\vicerpf.exe"
$namesTxt = Join-Path $WorkbenchDir "data\names.txt"

if (-not $SkipRpfIndex -and (Test-Path $vicerpf) -and (Test-Path $GameDir)) {
    Write-Host '=== [3/4] Indexing GTA VI RPF9 archives for instant vicerpf find ==='
    $vrArgs = @("index", $GameDir)
    if (Test-Path $namesTxt) { $vrArgs = @("--names", $namesTxt) + $vrArgs }
    & $vicerpf @vrArgs
} else {
    Write-Host "=== [3/4] Skipping RPF9 index (use without -SkipRpfIndex when vicerpf & game dir exist) ==="
}

Write-Host '=== [4/4] Registering gtavi-rpf and vicefix-engine MCP servers ==='
$mcpPath = Join-Path $env:USERPROFILE ".gemini\antigravity\mcp_config.json"
$cfg = if (Test-Path $mcpPath) {
    Get-Content $mcpPath -Raw | ConvertFrom-Json -AsHashtable
} else {
    @{ mcpServers = @{} }
}
if (-not $cfg.ContainsKey("mcpServers")) { $cfg["mcpServers"] = @{} }

$pyExe = (Get-Command python).Source
$serverPy = Join-Path $RepoRoot "tools\vicefix_mcp\server.py"

$ghidraHome = if ($env:GHIDRA_HOME) { $env:GHIDRA_HOME } else {
    Get-ChildItem "C:\tools\ghidra" -Directory -Filter "ghidra_*_PUBLIC" -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1 -ExpandProperty FullName
}

$envMap = @{
    VICEFIX_ROOT       = $RepoRoot
    VICEFIX_WORKBENCH  = $WorkbenchDir
    VICEFIX_RUNNER_DIR = $RunnerDir
    VICEFIX_GAME_DIR   = $GameDir
}
if ($ghidraHome) { $envMap["GHIDRA_HOME"] = $ghidraHome }

$cfg["mcpServers"]["vicefix-engine"] = @{
    command = $pyExe
    args    = @($serverPy)
    env     = $envMap
}

if (Test-Path $vicerpf) {
    $mcpArgs = @("mcp", "--out", (Join-Path $WorkbenchDir "extracted"))
    if (Test-Path $namesTxt) { $mcpArgs += @("--names", $namesTxt) }
    $mcpArgs += $GameDir
    $cfg["mcpServers"]["gtavi-rpf"] = @{
        command = $vicerpf
        args    = $mcpArgs
    }
}

$cfg | ConvertTo-Json -Depth 10 | Set-Content -Path $mcpPath -Encoding UTF8
Write-Host "Registered MCP servers in $mcpPath"
Write-Host 'Workbench ready! Restart or reload Antigravity MCP servers to expose gtavi-rpf and vicefix-engine.'
