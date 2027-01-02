<#
.SYNOPSIS
  Runs the full ViceFix local & CI validation suite:
    1. Embedded JS syntax checks (`node --check`) on all 3D phone apps
    2. JSON validity checks across phone manifests and AC Tech docs
    3. HD photo resolution check (all 4-app Sunshine/Motors/Marine/Aviation photos must be >= 960x540)
    4. Strict Luau native/syntax validation (uses VISE validate-luau-scripts.py when RunnerDir available)
    5. AC Tech zero-secret & zero-personal-path scan across all tracked/source files
#>
[CmdletBinding()]
param(
  [string]$RunnerDir = $(if ($env:VICEFIX_RUNNER_DIR) { $env:VICEFIX_RUNNER_DIR } elseif ($env:LOCALAPPDATA) { Join-Path $env:LOCALAPPDATA 'larp-more-better\bin' } else { '' })
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$RepoRoot = (Resolve-Path (Join-Path $PSScriptRoot '..')).Path
$failures = 0

Write-Host "=== [1/5] Phone App Embedded JavaScript Syntax Check ==="
$jsResult = python -c @"
import os, re, subprocess, tempfile, sys
root = r'$RepoRoot'
apps = [
    os.path.join(root, 'src', 'phone', 'apps', 'sunshine', 'index.html'),
    os.path.join(root, 'src', 'phone', 'apps', 'leonida-realty', 'index.html'),
    os.path.join(root, 'src', 'phone', 'apps', 'leonida-motors', 'index.html'),
    os.path.join(root, 'src', 'phone', 'apps', 'leonida-marine', 'index.html'),
    os.path.join(root, 'src', 'phone', 'apps', 'leonida-aviation', 'index.html'),
    os.path.join(root, 'src', 'phone', 'apps', 'sunshine-patch', 'index.html'),
]
bad = 0
for p in apps:
    html = open(p, encoding='utf-8').read()
    m = re.search(r'<script>(.*)</script>', html, re.S)
    if not m:
        print('FAIL: no <script> block in', p); bad += 1; continue
    tf = tempfile.NamedTemporaryFile(suffix='.js', delete=False, mode='w', encoding='utf-8')
    tf.write(m.group(1)); tf.close()
    try:
        r = subprocess.run(['node', '--check', tf.name], capture_output=True, text=True)
        if r.returncode != 0:
            print('FAIL:', p, r.stderr); bad += 1
        else:
            print('  OK:', os.path.relpath(p, root))
    finally:
        os.unlink(tf.name)
hub_js = os.path.join(root, 'apps', 'vicefix_hub', 'ui', 'app.js')
if os.path.isfile(hub_js):
    r = subprocess.run(['node', '--check', hub_js], capture_output=True, text=True)
    if r.returncode != 0:
        print('FAIL:', hub_js, r.stderr); bad += 1
    else:
        print('  OK:', os.path.relpath(hub_js, root))
sys.exit(bad)
"@
Write-Host $jsResult
if ($LASTEXITCODE -ne 0) { $failures++ }

Write-Host "=== [2/5] JSON Manifest & AC Tech Governance Schema Check ==="
$jsonResult = python -c @"
import glob, json, os, sys
root = r'$RepoRoot'
targets = (
    glob.glob(os.path.join(root, 'src', 'phone', 'apps', '*', 'app.json')) +
    glob.glob(os.path.join(root, 'src', 'configs', '*.json')) +
    glob.glob(os.path.join(root, 'src', 'configs', 'i18n', '*.json')) +
    glob.glob(os.path.join(root, 'docs', '**', '*.json'), recursive=True)
)
bad = 0
i18n_keys = {}
for p in sorted(targets):
    try:
        data = json.load(open(p, encoding='utf-8'))
        rel = os.path.relpath(p, root)
        if rel.replace(os.sep, '/').startswith('src/configs/i18n/'):
            strs = data.get('strings')
            if not isinstance(strs, dict) or len(strs) < 250:
                print('FAIL: incomplete i18n pack', rel); bad += 1; continue
            i18n_keys[os.path.basename(p)] = set(strs.keys())
        print('  OK:', rel)
    except Exception as e:
        print('FAIL:', p, e); bad += 1
if len(i18n_keys) != 12:
    print(f'FAIL: expected 12 i18n packs in src/configs/i18n/, found {len(i18n_keys)}'); bad += 1
elif i18n_keys:
    ref = i18n_keys.get('en.json') or next(iter(i18n_keys.values()))
    for fn, ks in sorted(i18n_keys.items()):
        if ks != ref:
            print(f'FAIL: i18n key mismatch in {fn}: missing={len(ref-ks)} extra={len(ks-ref)}'); bad += 1
sys.exit(bad)
"@
Write-Host $jsonResult
if ($LASTEXITCODE -ne 0) { $failures++ }

Write-Host "=== [3/5] HD Photo Quality Gate (>= 960x540) ==="
$picResult = python -c @"
import glob, os, sys
try:
    from PIL import Image
except ImportError:
    print('  SKIP: Pillow not installed in Python environment')
    sys.exit(0)
root = r'$RepoRoot'
bad = 0
total = 0
for app in ('sunshine', 'leonida-realty', 'leonida-motors', 'leonida-marine', 'leonida-aviation'):
    fs = sorted(glob.glob(os.path.join(root, 'src', 'phone', 'apps', app, 'pics', '*.jpg')))
    for f in fs:
        total += 1
        w, h = Image.open(f).size
        if w < 960 or h < 540:
            print(f'FAIL: low-res photo {os.path.relpath(f, root)} ({w}x{h})')
            bad += 1
print(f'  OK: verified {total} HD photos (>= 960x540)')
sys.exit(bad)
"@
Write-Host $picResult
if ($LASTEXITCODE -ne 0) { $failures++ }

Write-Host "=== [4/5] Strict Luau Script Validation ==="
$luauFiles = @(Get-ChildItem (Join-Path $RepoRoot 'src\scripts') -Recurse -Filter '*.luau' | Select-Object -ExpandProperty FullName)
$validator = if ($RunnerDir) { Join-Path $RunnerDir 'tools\validate-luau-scripts.py' } else { '' }
if ($validator -and (Test-Path $validator)) {
  # Stage our repo scripts alongside the runner's built-in VISE stdlib (`ui_kit`, `game_ui`, etc.) in a temp dir
  $tmpStage = Join-Path ([System.IO.Path]::GetTempPath()) ("vicefix-validate-" + [System.Guid]::NewGuid().ToString("N"))
  try {
    $tmpScripts = Join-Path $tmpStage 'scripts'
    $tmpLib     = Join-Path $tmpScripts 'lib'
    New-Item -ItemType Directory -Force -Path $tmpLib | Out-Null
    $runnerLib = Join-Path $RunnerDir 'scripts\lib'
    if (Test-Path $runnerLib) { Copy-Item (Join-Path $runnerLib '*.luau') $tmpLib -Force }
    Copy-Item (Join-Path $RepoRoot 'src\scripts\*.luau') $tmpScripts -Force
    Copy-Item (Join-Path $RepoRoot 'src\scripts\lib\*.luau') $tmpLib -Force
    $targets = @()
    foreach ($f in (Get-ChildItem (Join-Path $RepoRoot 'src\scripts') -File -Filter '*.luau')) {
      $targets += (Join-Path $tmpScripts $f.Name)
    }
    foreach ($f in (Get-ChildItem (Join-Path $RepoRoot 'src\scripts\lib') -File -Filter '*.luau')) {
      $targets += (Join-Path $tmpLib $f.Name)
    }
    & python $validator --strict @targets
    if ($LASTEXITCODE -ne 0) { $failures++ }
  } finally {
    Remove-Item $tmpStage -Recurse -Force -ErrorAction SilentlyContinue
  }
} else {
  Write-Host "  INFO: VISE validator not present at RunnerDir; running baseline Luau file check ($($luauFiles.Count) files)..."
  foreach ($lf in $luauFiles) {
    $txt = Get-Content $lf -Raw
    if (-not $txt.StartsWith('--!strict')) {
      Write-Host "FAIL: missing --!strict header in $lf"; $failures++
    }
  }
  if ($failures -eq 0) { Write-Host "  OK: all $($luauFiles.Count) Luau files present with --!strict" }
}
# Mechanical regression guard: forbid legacy broken protagonist hashes & leaking _DELETE_ENTITY_DEFERRED!
$luauGuard = python -c @"
import glob, os, re, sys
root = r'$RepoRoot'
bad = 0
FORBIDDEN = [
    ('ENTITY::_DELETE_ENTITY_DEFERRED', 'Use Cleanup.delete_entity/delete_ped/delete_object/delete_vehicle instead'),
    ('0xC2EF4E3028B7EF11', 'Invalid legacy Jason hash — use Protagonist.JASON_MODEL (0xFBF1DAE41545B75D)'),
    ('0x0D55AC9A19F4487A', 'Invalid legacy Lucia hash — use Protagonist.LUCIA_MODEL (0x6B13B6B43F959856)'),
    ('GameUI.hint', 'Giant full-width bottom hint box banned per NR-01/List 2 — use GameUI.notice("tip", ...) instead'),
]
for fp in sorted(glob.glob(os.path.join(root, 'src', 'scripts', '**', '*.luau'), recursive=True)):
    rel = os.path.relpath(fp, root)
    for ln_no, raw_line in enumerate(open(fp, encoding='utf-8'), 1):
        code_part = raw_line.split('--', 1)[0]
        # Director.cleanup accepts a disposal mode only. Passing a tag
        # silently destroys every clerk managed by the same director.
        if re.search(r'\b\w+_cast:cleanup_all\s*\(|\b\w+_cast:cleanup\s*\(\s*["\'](?!delete["\']|release["\'])', code_part):
            print(f'FAIL: invalid director cleanup in {rel}:{ln_no}')
            bad += 1
        for token, hint in FORBIDDEN:
            if token.lower() in code_part.lower():
                print(f'FAIL: forbidden token {token} in {rel}:{ln_no} ({hint})')
                bad += 1
if bad == 0:
    print('  OK: Luau hygiene guard passed (0 deferred-delete leaks, 0 stale protagonist hashes)')
sys.exit(bad)
"@
Write-Host $luauGuard
if ($LASTEXITCODE -ne 0) { $failures++ }

Write-Host "=== [5/5] AC Tech Secret & Personal-Path Hygiene Scan ==="
$scanResult = python -c @"
import os, re, sys
root = r'$RepoRoot'
PATTERNS = [
    (r'ghp_[A-Za-z0-9]{20,}', 'GitHub PAT'),
    (r'gho_[A-Za-z0-9]{20,}', 'GitHub OAuth token'),
    (r'sk_[A-Za-z0-9]{20,}', 'API secret key'),
    (r'AIza[0-9A-Za-z\-_]{35}', 'Google API key'),
    (r'-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----', 'Private key block'),
    (r'API Key\.txt', 'Personal API key file path'),
    (r'C:\\\\Users\\\\[A-Za-z0-9._-]+\\\\AppData\\\\Local\\\\larp', 'Hardcoded local workstation runner path'),
]
EXTS = {'.cpp','.hpp','.h','.rs','.luau','.html','.js','.json','.ini','.md','.toml','.txt','.ps1','.py','.yml','.yaml'}
bad = 0
checked = 0
for dirpath, dirnames, filenames in os.walk(root):
    dirnames[:] = [d for d in dirnames if d not in ('.git', 'build', 'target', 'node_modules')]
    for fn in filenames:
        if os.path.splitext(fn)[1].lower() not in EXTS: continue
        p = os.path.join(dirpath, fn)
        rel = os.path.relpath(p, root)
        if rel.replace(os.sep, '/') == 'tools/validate.ps1': continue
        checked += 1
        txt = open(p, encoding='utf-8', errors='ignore').read()
        for pat, label in PATTERNS:
            if re.search(pat, txt):
                print(f'FAIL: {label} pattern matched in {rel}')
                bad += 1
print(f'  OK: scanned {checked} source/doc files — {bad} hygiene hit(s)')
sys.exit(bad)
"@
Write-Host $scanResult
if ($LASTEXITCODE -ne 0) { $failures++ }

if ($failures -gt 0) {
  Write-Error "ViceFix validation failed ($failures failing stage(s))."
  exit 1
}
Write-Host "=== ALL VICEFIX VALIDATION GATES PASSED (0 errors) ==="
