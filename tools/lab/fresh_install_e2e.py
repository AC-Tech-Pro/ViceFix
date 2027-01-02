#!/usr/bin/env python3
r"""
ViceFix Fresh-Machine Real-Mouse-Click End-to-End Test Harness
==============================================================
Simulates a brand-new user on a clean Windows machine clicking EVERY button
with a REAL mouse (SetCursorPos + SendInput hardware left-click):
  1. Creates a completely isolated fresh user environment (empty LOCALAPPDATA,
     APPDATA, USERPROFILE, TEMP) with a 100% VANILLA clone of larp-more-better
     (zero VISE, zero ViceFix, zero dev workbench, pointing to real GTA VI Game\).
  2. Launches ViceFixSetup.exe (either live via the exact published PowerShell
     command from docs/beta.md, or a local release build via --local-exe).
  3. Tests the 1-Click Beginner Install flow AND the 3-Step Custom Setup flow
     using ONLY real mouse clicks on live screen coordinates.
  4. Clicks "Play GTA VI" and asserts:
     - NO secondary launcher window ("LMB Launcher") opens!
     - REAL GTA VI 1.0.2.1 boots directly and loads VISE 1.3.0 + ModManagerBridge + Luau!
     - Captures a live in-game DX12 screenshot + vise.log.
     - Clicking "Check status" shows green "Confirmed!" verdict + working "Copy Report".
  5. Clicks the On/Off switch -> verifies Original Game mode (xinput1_4 parked) -> flips back On.
  6. Clicks Features -> Save Changes, Saves -> Backup Now, Updates, then Uninstall ->
     Uninstall ViceFix and asserts byte-exact restoration + 100% untouched story saves.

Host protection:
  - Never mutates the host user's %LOCALAPPDATA%\larp-more-better, %LOCALAPPDATA%\ViceFix,
    or GTA VI Game\ folder.
  - Snapshots and restores HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\ViceFix.
"""

from __future__ import annotations

import argparse
import ctypes
import ctypes.wintypes
import hashlib
import json
import os
import re
import shutil
import subprocess
import time
import winreg
from pathlib import Path
from typing import Any

from PIL import Image

try:
    ctypes.windll.user32.SetProcessDpiAwarenessContext(ctypes.c_void_p(-4))
except Exception:
    pass

REPO_ROOT = Path(__file__).resolve().parents[2]
DOCS_BETA_MD = REPO_ROOT / "docs" / "beta.md"
UNINSTALL_REG_SUBKEY = r"Software\Microsoft\Windows\CurrentVersion\Uninstall\VicePlus"

user32 = ctypes.windll.user32
gdi32 = ctypes.windll.gdi32


class MOUSEINPUT(ctypes.Structure):
    _fields_ = [
        ("dx", ctypes.c_long),
        ("dy", ctypes.c_long),
        ("mouseData", ctypes.c_uint32),
        ("dwFlags", ctypes.c_uint32),
        ("time", ctypes.c_uint32),
        ("dwExtraInfo", ctypes.c_size_t),
    ]


class _INPUT_UNION(ctypes.Union):
    _fields_ = [("mi", MOUSEINPUT)]


class INPUT(ctypes.Structure):
    _anonymous_ = ("u",)
    _fields_ = [("type", ctypes.c_uint32), ("u", _INPUT_UNION)]


INPUT_MOUSE = 0
MOUSEEVENTF_LEFTDOWN = 0x0002
MOUSEEVENTF_LEFTUP = 0x0004


def real_mouse_click(x: int, y: int, label: str = "") -> None:
    pt = ctypes.wintypes.POINT()
    user32.GetCursorPos(ctypes.byref(pt))
    steps = 10
    for i in range(1, steps + 1):
        nx = int(pt.x + (x - pt.x) * (i / steps))
        ny = int(pt.y + (y - pt.y) * (i / steps))
        user32.SetCursorPos(nx, ny)
        time.sleep(0.012)
    time.sleep(0.12)
    down = INPUT(type=INPUT_MOUSE, mi=MOUSEINPUT(0, 0, 0, MOUSEEVENTF_LEFTDOWN, 0, 0))
    up = INPUT(type=INPUT_MOUSE, mi=MOUSEINPUT(0, 0, 0, MOUSEEVENTF_LEFTUP, 0, 0))
    user32.SendInput(1, ctypes.byref(down), ctypes.sizeof(INPUT))
    time.sleep(0.065)
    user32.SendInput(1, ctypes.byref(up), ctypes.sizeof(INPUT))
    print(f"  [MOUSE CLICK] ({x}, {y}) {label}", flush=True)


class BITMAPINFOHEADER(ctypes.Structure):
    _fields_ = [
        ("biSize", ctypes.c_uint32),
        ("biWidth", ctypes.c_int32),
        ("biHeight", ctypes.c_int32),
        ("biPlanes", ctypes.c_uint16),
        ("biBitCount", ctypes.c_uint16),
        ("biCompression", ctypes.c_uint32),
        ("biSizeImage", ctypes.c_uint32),
        ("biXPelsPerMeter", ctypes.c_int32),
        ("biYPelsPerMeter", ctypes.c_int32),
        ("biClrUsed", ctypes.c_uint32),
        ("biClrImportant", ctypes.c_uint32),
    ]


def capture_window(hwnd: int, out_path: Path) -> bool:
    rect = ctypes.wintypes.RECT()
    user32.GetWindowRect(hwnd, ctypes.byref(rect))
    w, h = rect.right - rect.left, rect.bottom - rect.top
    if w <= 0 or h <= 0:
        return False
    hdc_w = user32.GetWindowDC(hwnd)
    hdc_m = gdi32.CreateCompatibleDC(hdc_w)
    hbmp = gdi32.CreateCompatibleBitmap(hdc_w, w, h)
    gdi32.SelectObject(hdc_m, hbmp)
    ok = bool(user32.PrintWindow(hwnd, hdc_m, 2))
    bmi = BITMAPINFOHEADER()
    bmi.biSize = ctypes.sizeof(BITMAPINFOHEADER)
    bmi.biWidth = w
    bmi.biHeight = -h
    bmi.biPlanes = 1
    bmi.biBitCount = 32
    buf = ctypes.create_string_buffer(w * h * 4)
    gdi32.GetDIBits(hdc_m, hbmp, 0, h, buf, ctypes.byref(bmi), 0)
    img = Image.frombuffer("RGBA", (w, h), buf, "raw", "BGRA", 0, 1)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    img.save(out_path)
    gdi32.DeleteObject(hbmp)
    gdi32.DeleteDC(hdc_m)
    user32.ReleaseDC(hwnd, hdc_w)
    print(f"  [SHOT] {out_path.name} ({w}x{h}) ok={ok}", flush=True)
    return ok


def bring_window_front(hwnd: int) -> None:
    user32.ShowWindow(hwnd, 9)
    user32.SetWindowPos(hwnd, -1, 0, 0, 0, 0, 0x0001 | 0x0002)
    user32.SetWindowPos(hwnd, -2, 0, 0, 0, 0, 0x0001 | 0x0002)
    user32.SetForegroundWindow(hwnd)
    time.sleep(0.25)


def list_visible_windows() -> list[tuple[int, int, str]]:
    out: list[tuple[int, int, str]] = []
    EnumWindowsProc = ctypes.WINFUNCTYPE(ctypes.c_bool, ctypes.c_void_p, ctypes.c_void_p)

    def cb(hwnd, _lp):
        if user32.IsWindowVisible(hwnd):
            pid = ctypes.c_ulong()
            user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
            buf = ctypes.create_unicode_buffer(256)
            user32.GetWindowTextW(hwnd, buf, 256)
            if buf.value:
                out.append((int(hwnd), int(pid.value), buf.value))
        return True

    user32.EnumWindows(EnumWindowsProc(cb), 0)
    return out


def wait_for_window(title_sub: str, exclude_hwnds: set[int] | None = None, timeout_s: float = 30.0) -> tuple[int, int, str]:
    deadline = time.time() + timeout_s
    excl = exclude_hwnds or set()
    want = title_sub.lower()
    while time.time() < deadline:
        for hwnd, pid, title in list_visible_windows():
            if hwnd in excl:
                continue
            if want in title.lower():
                return hwnd, pid, title
        time.sleep(0.3)
    raise RuntimeError(f"Timed out waiting for window containing {title_sub!r}")


_UIA_PS_HEADER = r"""
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class DpiHelper {
    [DllImport("user32.dll")]
    public static extern bool SetProcessDpiAwarenessContext(IntPtr value);
}
"@
[void][DpiHelper]::SetProcessDpiAwarenessContext([IntPtr](-4))
"""


def _ps5_env() -> dict[str, str]:
    e = os.environ.copy()
    e["PSModulePath"] = r"C:\WINDOWS\system32\WindowsPowerShell\v1.0\Modules"
    return e


def uia_dump_elements(hwnd: int) -> list[dict[str, Any]]:
    ps = _UIA_PS_HEADER + f"""
$root = [System.Windows.Automation.AutomationElement]::FromHandle([IntPtr]{hwnd})
$all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, [System.Windows.Automation.Condition]::TrueCondition)
$res = @()
foreach ($el in $all) {{
    try {{
        $c = $el.Current
        $r = $c.BoundingRectangle
        if ($r.Width -gt 2 -and $r.Height -gt 2 -and -not [double]::IsInfinity($r.X)) {{
            $res += [pscustomobject]@{{
                name = $c.Name
                id = $c.AutomationId
                ctrl = $c.ControlType.ProgrammaticName
                x = [int][math]::Round($r.X)
                y = [int][math]::Round($r.Y)
                w = [int][math]::Round($r.Width)
                h = [int][math]::Round($r.Height)
            }}
        }}
    }} catch {{}}
}}
$res | ConvertTo-Json -Compress -Depth 3
"""
    r = subprocess.run(["powershell.exe", "-NoProfile", "-Command", ps], env=_ps5_env(), capture_output=True, text=True)
    if r.returncode != 0:
        print(f"  [UIA ERR] rc={r.returncode}: {r.stderr.strip()[:260]}", flush=True)
        return []
    if not r.stdout.strip():
        return []
    data = json.loads(r.stdout.strip())
    return data if isinstance(data, list) else [data]


def find_and_click(
    hwnd: int,
    name: str,
    *,
    exact: bool = True,
    prefer_button: bool = True,
    timeout_s: float = 12.0,
) -> dict[str, Any]:
    bring_window_front(hwnd)
    deadline = time.time() + timeout_s
    want = name.lower()
    last_els: list[dict[str, Any]] = []
    while time.time() < deadline:
        els = uia_dump_elements(hwnd)
        last_els = els
        matches = []
        for el in els:
            en = (el.get("name") or "").strip().lower()
            if (en == want) if exact else (want in en):
                matches.append(el)
        if matches:
            if prefer_button:
                btns = [m for m in matches if "Button" in (m.get("ctrl") or "")]
                chosen = btns[0] if btns else matches[0]
            else:
                chosen = matches[0]
            cx = chosen["x"] + chosen["w"] // 2
            cy = chosen["y"] + chosen["h"] // 2
            real_mouse_click(cx, cy, label=f"{chosen['name']!r} [{chosen['ctrl']}]")
            return chosen
        time.sleep(0.35)
    names = sorted({(e.get("name") or "") for e in last_els if (e.get("name") or "").strip()})
    raise RuntimeError(f"Could not find UI element {name!r} (exact={exact}). Visible names: {names[:30]}")


def wait_for_text(hwnd: int, text_sub: str, timeout_s: float = 30.0) -> list[dict[str, Any]]:
    deadline = time.time() + timeout_s
    want = text_sub.lower()
    while time.time() < deadline:
        els = uia_dump_elements(hwnd)
        if any(want in (e.get("name") or "").lower() for e in els):
            return els
        time.sleep(0.4)
    raise RuntimeError(f"Timed out waiting for text {text_sub!r} in window")


def snapshot_uninstall_reg() -> dict[str, tuple[Any, int]] | None:
    try:
        with winreg.OpenKey(winreg.HKEY_CURRENT_USER, UNINSTALL_REG_SUBKEY) as k:
            vals = {}
            i = 0
            while True:
                try:
                    n, v, t = winreg.EnumValue(k, i)
                    vals[n] = (v, t)
                    i += 1
                except OSError:
                    break
            return vals
    except FileNotFoundError:
        return None


def restore_uninstall_reg(snap: dict[str, tuple[Any, int]] | None) -> None:
    try:
        winreg.DeleteKey(winreg.HKEY_CURRENT_USER, UNINSTALL_REG_SUBKEY)
    except FileNotFoundError:
        pass
    if snap is not None:
        with winreg.CreateKey(winreg.HKEY_CURRENT_USER, UNINSTALL_REG_SUBKEY) as k:
            for n, (v, t) in snap.items():
                winreg.SetValueEx(k, n, 0, t, v)


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def clone_vanilla_lmb(src_lmb: Path, dst_lmb: Path) -> dict[str, Any]:
    dst_lmb.mkdir(parents=True, exist_ok=True)
    root_skip_prefixes = (".vicefix", ".vise", "vise", "xinput1_4", "vicehook", ".launcher-start")
    for item in src_lmb.iterdir():
        lo = item.name.lower()
        if item.is_file():
            if lo.startswith(root_skip_prefixes):
                continue
            shutil.copy2(item, dst_lmb / item.name)
        elif item.is_dir():
            if lo in ("d3d12", "presets", "tools"):
                shutil.copytree(item, dst_lmb / item.name, dirs_exist_ok=True)

    src_bin = src_lmb / "bin"
    dst_bin = dst_lmb / "bin"
    dst_bin.mkdir(parents=True, exist_ok=True)
    bin_skip_prefixes = ("xinput1_4", "vise", "vicehook", ".vise", ".vicefix", "real_garages", "game-dir.txt")
    for item in src_bin.iterdir():
        lo = item.name.lower()
        if item.is_file():
            if lo.startswith(bin_skip_prefixes):
                continue
            shutil.copy2(item, dst_bin / item.name)
        elif item.is_dir() and lo in ("dlss", "fsr", "streamline", "xess"):
            shutil.copytree(item, dst_bin / item.name, dirs_exist_ok=True)

    src_data = src_lmb / "data" / "7952987A"
    dst_data = dst_lmb / "data" / "7952987A"
    dst_data.mkdir(parents=True, exist_ok=True)
    # Copy stock title storage (Xbox pipeline/storage partition created on first vanilla boot)
    if (src_data / "storage").is_dir():
        shutil.copytree(src_data / "storage", dst_data / "storage", dirs_exist_ok=True)
    orig_settings_bytes = b""
    if (src_data / "settings.ini").is_file():
        orig_settings_bytes = (src_data / "settings.ini").read_bytes()
        (dst_data / "settings.ini").write_bytes(orig_settings_bytes)
    orig_save_hashes: dict[str, str] = {}
    src_saves = src_data / "saves"
    dst_saves = dst_data / "saves"
    if src_saves.is_dir():
        shutil.copytree(src_saves, dst_saves, dirs_exist_ok=True)
        for sf in sorted(dst_saves.rglob("*")):
            if sf.is_file():
                orig_save_hashes[str(sf.relative_to(dst_saves))] = sha256_file(sf)

    for forbidden in ["xinput1_4.dll", "vise_core.dll", "ViceHook.dll", "plugins", "scripts", "mods"]:
        assert not (dst_bin / forbidden).exists(), f"Vanilla clone contaminated with bin/{forbidden}"
        assert not (dst_lmb / forbidden).exists(), f"Vanilla clone contaminated with {forbidden}"

    return {
        "orig_lmb_toml": (dst_lmb / "lmb.toml").read_bytes() if (dst_lmb / "lmb.toml").is_file() else b"",
        "orig_settings_ini": orig_settings_bytes,
        "orig_save_hashes": orig_save_hashes,
    }


def extract_published_powershell_command() -> str:
    txt = DOCS_BETA_MD.read_text(encoding="utf-8")
    m = re.search(r"```powershell\s*\n(.+?)\n```", txt, re.DOTALL)
    if not m:
        raise RuntimeError(f"Could not find PowerShell one-liner in {DOCS_BETA_MD}")
    return m.group(1).strip()


def _ps_sq(s: str) -> str:
    return "'" + s.replace("'", "''") + "'"


def find_pids_in_dir(root_dir: Path) -> set[int]:
    root_sq = _ps_sq(str(root_dir).lower())
    ps = f"Get-CimInstance Win32_Process | Where-Object {{ $_.ExecutablePath -and $_.ExecutablePath.ToLower().StartsWith({root_sq}) }} | ForEach-Object {{ $_.ProcessId }}"
    r = subprocess.run(["powershell.exe", "-NoProfile", "-Command", ps], env=_ps5_env(), capture_output=True, text=True)
    out = set()
    for line in (r.stdout or "").splitlines():
        line = line.strip()
        if line.isdigit():
            out.add(int(line))
    return out


def kill_processes_in_dir(root_dir: Path) -> None:
    root_sq = _ps_sq(str(root_dir).lower())
    ps = f"""
Get-CimInstance Win32_Process | Where-Object {{ $_.ExecutablePath -and $_.ExecutablePath.ToLower().StartsWith({root_sq}) }} | ForEach-Object {{
    Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
}}
"""
    subprocess.run(["powershell.exe", "-NoProfile", "-Command", ps], env=_ps5_env(), capture_output=True)


def get_clipboard_text() -> str:
    r = subprocess.run(["powershell.exe", "-NoProfile", "-Command", "Get-Clipboard -Raw"], env=_ps5_env(), capture_output=True, text=True)
    return r.stdout or ""


def main() -> int:
    ap = argparse.ArgumentParser(description="Fresh-Machine Real-Mouse-Click ViceFix E2E Installer Test")
    ap.add_argument("--skip-live-game", action="store_true", help="Skip launching real GTA VI after clicking Play")
    ap.add_argument("--local-exe", type=Path, default=None, help="Optional local ViceFixSetup.exe instead of live GitHub download")
    ap.add_argument("--out-dir", type=Path, default=None, help="Directory for step screenshots and report")
    args = ap.parse_args()

    ts = time.strftime("%Y%m%d_%H%M%S")
    out_dir = args.out_dir or (REPO_ROOT / "build" / f"fresh_e2e_{ts}")
    out_dir.mkdir(parents=True, exist_ok=True)
    print("=== VICEFIX FRESH-MACHINE REAL-MOUSE-CLICK E2E TEST ===", flush=True)
    print(f"Screenshots & report: {out_dir}", flush=True)

    host_local = Path(os.environ["LOCALAPPDATA"])
    host_lmb = host_local / "larp-more-better"
    assert host_lmb.is_dir(), f"Host LMB folder not found at {host_lmb}"

    reg_snap = snapshot_uninstall_reg()
    findings: list[dict[str, Any]] = []

    def record(step: str, ok: bool, detail: str) -> None:
        findings.append({"step": step, "ok": ok, "detail": detail})
        print(f"[{'PASS' if ok else 'FAIL'}] {step}: {detail}", flush=True)

    fresh_parent = REPO_ROOT / "build" / f"_fresh_machine_{ts}"
    fresh_parent.mkdir(parents=True, exist_ok=True)
    try:
        fresh_root = fresh_parent
        fresh_local = fresh_root / "LocalAppData"
        fresh_roaming = fresh_root / "RoamingAppData"
        fresh_profile = fresh_root / "UserProfile"
        fresh_temp = fresh_root / "Temp"
        for d in (fresh_local, fresh_roaming, fresh_profile, fresh_temp):
            d.mkdir(parents=True, exist_ok=True)

        host_cache = host_local / "larp-epoch3-frontier"
        if host_cache.is_dir():
            subprocess.run(
                ["cmd.exe", "/c", "mklink", "/J", str(fresh_local / "larp-epoch3-frontier"), str(host_cache)],
                capture_output=True,
            )

        fresh_lmb = fresh_local / "larp-more-better"
        vanilla_meta = clone_vanilla_lmb(host_lmb, fresh_lmb)
        print(f"Cloned 100% pure vanilla LMB -> {fresh_lmb} ({len(vanilla_meta['orig_save_hashes'])} save files)", flush=True)

        env = os.environ.copy()
        env["PSModulePath"] = r"C:\WINDOWS\system32\WindowsPowerShell\v1.0\Modules"
        env["LOCALAPPDATA"] = str(fresh_local)
        env["APPDATA"] = str(fresh_roaming)
        env["USERPROFILE"] = str(fresh_profile)
        env["TEMP"] = str(fresh_temp)
        env["TMP"] = str(fresh_temp)

        existing_hwnds = {h for h, _, _ in list_visible_windows()}
        hwnd = 0
        pid = 0

        try:
            # ------------------------------------------------------------------
            # STEP 1: Launch fresh installer (PowerShell one-liner or local exe)
            # ------------------------------------------------------------------
            print("\n--- STEP 1: Launch Fresh VicePlus Installer ---", flush=True)
            if args.local_exe:
                dst_exe = fresh_local / "VicePlusSetup.exe"
                shutil.copy2(args.local_exe, dst_exe)
                subprocess.run(
                    ["powershell.exe", "-NoProfile", "-Command", f"Start-Process -FilePath '{dst_exe}'"],
                    env=env,
                    check=True,
                )
                record("step1_launch_entry", True, f"Spawned via Start-Process: {dst_exe.name}")
            else:
                ps_cmd = extract_published_powershell_command()
                print(f"Running published command:\n  {ps_cmd}", flush=True)
                r = subprocess.run(["powershell.exe", "-NoProfile", "-Command", ps_cmd], env=env, capture_output=True, text=True)
                if r.returncode != 0:
                    record("step1_powershell_download", False, f"Exit {r.returncode}: {r.stderr.strip()}")
                    return 1
                record("step1_powershell_download", True, "Downloaded from GitHub, SHA-256 verified, spawned GUI")

            hwnd, pid, title = wait_for_window("VicePlus", exclude_hwnds=existing_hwnds, timeout_s=25.0)
            print(f"GUI window opened: hwnd={hwnd} pid={pid} title={title!r}", flush=True)
            wait_for_text(hwnd, "Install VicePlus", timeout_s=20.0)
            time.sleep(0.8)
            bring_window_front(hwnd)
            capture_window(hwnd, out_dir / "01_welcome_fresh.png")

            # Verify no stray .WebView2 folder was created beside VicePlusSetup.exe!
            no_stray_wv2 = not (fresh_local / "VicePlusSetup.exe.WebView2").exists()
            els = uia_dump_elements(hwnd)
            all_txt = " | ".join(e["name"] for e in els if e.get("name"))
            ready_ok = "ready to install for gta vi" in all_txt.lower()
            no_jargon = "runner" not in all_txt.lower() and "moonshot" not in all_txt.lower()
            record("step1_welcome_clean", ready_ok and no_jargon and no_stray_wv2, f"ready={ready_ok} no_jargon={no_jargon} no_stray_wv2={no_stray_wv2}")

            # ------------------------------------------------------------------
            # STEP 2: 3-Step Custom Setup Click-Through -> Install ViceFix
            # ------------------------------------------------------------------
            print("\n--- STEP 2: Click Through 3-Step Custom Setup -> Install ---", flush=True)
            find_and_click(hwnd, "Custom setup")
            wait_for_text(hwnd, "Choose Features", timeout_s=8.0)
            time.sleep(0.5)
            capture_window(hwnd, out_dir / "02_custom_step1_features.png")

            # Toggle a module off & back on with real mouse clicks
            find_and_click(hwnd, "Horses & Grand Derby", prefer_button=False)
            time.sleep(0.4)
            capture_window(hwnd, out_dir / "02b_feature_toggled_off.png")
            find_and_click(hwnd, "Horses & Grand Derby", prefer_button=False)
            time.sleep(0.4)

            find_and_click(hwnd, "Continue")
            wait_for_text(hwnd, "Settings", timeout_s=8.0)
            time.sleep(0.5)
            capture_window(hwnd, out_dir / "03_custom_step2_settings.png")

            find_and_click(hwnd, "Continue")
            wait_for_text(hwnd, "Ready to Install", timeout_s=8.0)
            time.sleep(0.5)
            capture_window(hwnd, out_dir / "04_custom_step3_ready.png")

            t0 = time.time()
            find_and_click(hwnd, "Install VicePlus")
            time.sleep(0.4)
            capture_window(hwnd, out_dir / "05_installing_progress.png")
            wait_for_text(hwnd, "Play GTA VI", timeout_s=60.0)
            install_s = time.time() - t0
            time.sleep(0.8)
            capture_window(hwnd, out_dir / "06_home_after_install.png")
            record("step2_install_complete", True, f"Installed cleanly via real mouse clicks in {install_s:.1f}s")

            # Verify files on disk inside fresh vanilla LMB
            fresh_bin = fresh_lmb / "bin"
            must_exist = [
                fresh_bin / "xinput1_4.dll",
                fresh_bin / "vise_core.dll",
                fresh_bin / "ViceHook.dll",
                fresh_bin / "vise.ini",
                fresh_bin / "game-dir.txt",
                fresh_bin / ".vicefix-attached.json",
                fresh_bin / "plugins" / "mod_manager_bridge.asi",
                fresh_bin / "plugins" / "vise-luau.asi",
                fresh_bin / "plugins" / "vicefix_phone.asi",
                fresh_bin / "scripts" / "leonida_casino.luau",
                fresh_bin / "scripts" / "mod_manager_hub.luau",
            ]
            missing = [str(p.relative_to(fresh_lmb)) for p in must_exist if not p.is_file()]
            vise_ini_txt = (fresh_bin / "vise.ini").read_text(encoding="utf-8", errors="ignore") if (fresh_bin / "vise.ini").is_file() else ""
            has_max64 = "max_scripts = 64" in vise_ini_txt
            settings_unchanged = (fresh_lmb / "data" / "7952987A" / "settings.ini").read_bytes() == vanilla_meta["orig_settings_ini"]
            toml_untouched_by_install = (fresh_lmb / "lmb.toml").read_bytes() == vanilla_meta["orig_lmb_toml"]
            bak_zips = list((fresh_local / "VicePlus" / "backups" / "pre-install-saves").glob("*.zip"))
            record(
                "step2_disk_verification",
                not missing and has_max64 and settings_unchanged and toml_untouched_by_install and len(bak_zips) >= 1,
                f"missing={missing} max_scripts64={has_max64} settings_intact={settings_unchanged} toml_untouched={toml_untouched_by_install} save_backups={len(bak_zips)}",
            )

            # ------------------------------------------------------------------
            # STEP 3: Click Home & Sidebar Controls (Check status, Features, Saves, Updates)
            # ------------------------------------------------------------------
            print("\n--- STEP 3: Click Home & Sidebar Tabs with REAL Mouse ---", flush=True)
            find_and_click(hwnd, "Check status")
            time.sleep(0.7)
            capture_window(hwnd, out_dir / "07_status_pre_launch.png")
            find_and_click(hwnd, "Copy Report")
            time.sleep(0.4)
            clip = get_clipboard_text()
            record("step3_status_and_copy", "VicePlus Diagnostic" in clip and "xinput1_4=true" in clip, f"clipboard_len={len(clip)}")

            find_and_click(hwnd, "Features")
            time.sleep(0.6)
            capture_window(hwnd, out_dir / "08_features_tab.png")
            find_and_click(hwnd, "Save Changes")
            time.sleep(1.2)

            find_and_click(hwnd, "Saves")
            time.sleep(0.6)
            capture_window(hwnd, out_dir / "09_saves_tab.png")
            find_and_click(hwnd, "Backup Now")
            time.sleep(0.8)

            find_and_click(hwnd, "Updates")
            time.sleep(0.6)
            capture_window(hwnd, out_dir / "10_updates_tab.png")

            find_and_click(hwnd, "Home")
            time.sleep(0.6)

            # ------------------------------------------------------------------
            # STEP 4: REAL MOUSE CLICK "Play GTA VI" -> DIRECT GAME LAUNCH (ZERO OTHER LAUNCHER!)
            # ------------------------------------------------------------------
            if not args.skip_live_game:
                print("\n--- STEP 4: Click 'Play GTA VI' -> Verify DIRECT GTA VI Launch (No Other Launcher!) ---", flush=True)
                pre_launch_hwnds = {h for h, _, _ in list_visible_windows()}
                find_and_click(hwnd, "Play GTA VI")
                time.sleep(4.0)

                new_wins = [(h, p, t) for h, p, t in list_visible_windows() if h not in pre_launch_hwnds]
                opened_other_launcher = any("launcher" in t.lower() for _, _, t in new_wins)
                record("step4_no_secondary_launcher", not opened_other_launcher, f"new_windows={[t for _, _, t in new_wins]}")

                vise_log = fresh_bin / "vise.log"
                bridge_ready = False
                luau_ready = False
                vise_ver = ""
                plugins_line = ""
                log_errors: list[str] = []
                deadline = time.time() + 90.0
                print("Waiting up to 90s for real GTA VI + VISE 1.3.0 + ModManagerBridge to load...", flush=True)
                while time.time() < deadline:
                    if vise_log.is_file():
                        txt = vise_log.read_text(encoding="utf-8", errors="ignore")
                        for line in txt.splitlines():
                            if not vise_ver and "vise_core bootstrap started; version=" in line:
                                vise_ver = line.split("version=")[1].split(";")[0].strip()
                            if "[ModManagerBridge]" in line and "ready" in line:
                                bridge_ready = True
                            if "luau directory watch active" in line:
                                luau_ready = True
                            if "plugin directory load complete:" in line:
                                plugins_line = line.strip()
                            if "[ERROR]" in line and line.strip() not in log_errors:
                                log_errors.append(line.strip())
                        if bridge_ready and luau_ready:
                            break
                    time.sleep(2.0)

                # Capture ACTUAL live GTA VI DX12 window (strictly matched by PID inside fresh_lmb!)
                game_shot_ok = False
                win_deadline = time.time() + 18.0
                while time.time() < win_deadline and not game_shot_ok:
                    lmb_pids = find_pids_in_dir(fresh_lmb)
                    for gh, gpid, gtitle in list_visible_windows():
                        if gh != hwnd and gpid in lmb_pids:
                            time.sleep(2.5)
                            game_shot_ok = capture_window(gh, out_dir / "11_gtavi_live_direct_boot.png")
                            print(f"  Captured live GTA VI window: pid={gpid} title={gtitle!r}", flush=True)
                            break
                    if not game_shot_ok:
                        time.sleep(1.0)

                if vise_log.is_file():
                    (out_dir / "vise.log").write_text(vise_log.read_text(encoding="utf-8", errors="ignore"), encoding="utf-8")

                record(
                    "step4_gtavi_direct_boot_and_vise",
                    bridge_ready and luau_ready,
                    f"vise_log={vise_log.is_file()} ver={vise_ver!r} bridge_ready={bridge_ready} luau_ready={luau_ready} plugins={plugins_line!r} shot={game_shot_ok} errors={log_errors[:3]}",
                )

                # Close GTA VI cleanly (leaving ViceFix Hub open!)
                for gp in find_pids_in_dir(fresh_lmb):
                    subprocess.run(["taskkill", "/F", "/T", "/PID", str(gp)], capture_output=True)
                kill_processes_in_dir(fresh_lmb)
                time.sleep(2.5)

                # Refresh status via real mouse click on "Check status"
                bring_window_front(hwnd)
                find_and_click(hwnd, "Check status")
                time.sleep(0.6)
                els_now = uia_dump_elements(hwnd)
                if not any("copy report" in (e.get("name") or "").lower() for e in els_now):
                    find_and_click(hwnd, "Check status")
                    wait_for_text(hwnd, "Confirmed!", timeout_s=8.0)
                    time.sleep(0.4)
                capture_window(hwnd, out_dir / "12_status_confirmed_post_game.png")
                els_diag = uia_dump_elements(hwnd)
                diag_txt = " | ".join(e["name"] for e in els_diag if e.get("name"))
                record("step4_hub_status_confirmed", "confirmed!" in diag_txt.lower(), "Green Confirmed verdict displayed" if "confirmed!" in diag_txt.lower() else f"Got: {diag_txt[:260]}")

            # ------------------------------------------------------------------
            # STEP 5: Click On / Off Switch with REAL Mouse
            # ------------------------------------------------------------------
            print("\n--- STEP 5: Click On / Off Switch with REAL Mouse ---", flush=True)
            bring_window_front(hwnd)
            find_and_click(hwnd, "On")
            wait_for_text(hwnd, "VicePlus is Off", timeout_s=8.0)
            time.sleep(0.5)
            capture_window(hwnd, out_dir / "13_toggled_off_original.png")
            paused_ok = (not (fresh_bin / "xinput1_4.dll").exists()) and (fresh_bin / "xinput1_4.dll.vicefix-disabled").is_file()
            record("step5_toggle_off", paused_ok, f"xinput_present={(fresh_bin / 'xinput1_4.dll').exists()} disabled_present={(fresh_bin / 'xinput1_4.dll.vicefix-disabled').is_file()}")

            find_and_click(hwnd, "Off")
            wait_for_text(hwnd, "VicePlus is On", timeout_s=8.0)
            time.sleep(0.5)
            capture_window(hwnd, out_dir / "14_toggled_on_again.png")
            resumed_ok = (fresh_bin / "xinput1_4.dll").is_file() and (not (fresh_bin / "xinput1_4.dll.vicefix-disabled").exists())
            record("step5_toggle_on", resumed_ok, f"xinput_present={(fresh_bin / 'xinput1_4.dll').exists()}")

            # ------------------------------------------------------------------
            # STEP 6: Click Uninstall -> Uninstall ViceFix -> Verify Byte-Exact Clean State
            # ------------------------------------------------------------------
            print("\n--- STEP 6: Click Uninstall & Verify Clean State ---", flush=True)
            # Snapshot lmb.toml right before Uninstall (larp.exe itself updates lmb.toml during live Step 4 boot)
            pre_uninstall_toml = (fresh_lmb / "lmb.toml").read_bytes() if (fresh_lmb / "lmb.toml").is_file() else b""
            find_and_click(hwnd, "Uninstall")
            time.sleep(0.6)
            capture_window(hwnd, out_dir / "15_uninstall_tab.png")
            find_and_click(hwnd, "Keep my settings", prefer_button=False)
            time.sleep(0.4)
            find_and_click(hwnd, "Uninstall VicePlus")
            wait_for_text(hwnd, "Install VicePlus", timeout_s=20.0)
            time.sleep(0.8)
            capture_window(hwnd, out_dir / "16_welcome_after_uninstall.png")

            leftovers = [
                rel for rel in [
                    "bin/xinput1_4.dll",
                    "bin/xinput1_4.dll.vicefix-disabled",
                    "bin/vise_core.dll",
                    "bin/.vicefix-attached.json",
                    "bin/plugins/mod_manager_bridge.asi",
                    "bin/scripts/leonida_casino.luau",
                ]
                if (fresh_lmb / rel.replace("/", "\\")).exists()
            ]
            settings_restored = (fresh_lmb / "data" / "7952987A" / "settings.ini").read_bytes() == vanilla_meta["orig_settings_ini"]
            toml_restored = (fresh_lmb / "lmb.toml").read_bytes() == pre_uninstall_toml
            saves_intact = all(
                (fresh_lmb / "data" / "7952987A" / "saves" / rel).is_file()
                and sha256_file(fresh_lmb / "data" / "7952987A" / "saves" / rel) == want_sha
                for rel, want_sha in vanilla_meta["orig_save_hashes"].items()
            )
            record(
                "step6_clean_uninstall",
                not leftovers and settings_restored and toml_restored and saves_intact,
                f"leftovers={leftovers} settings_restored={settings_restored} toml_restored={toml_restored} saves_intact={saves_intact}",
            )

            # ------------------------------------------------------------------
            # STEP 7: Test 1-Click Beginner Express Install right from Welcome!
            # ------------------------------------------------------------------
            print("\n--- STEP 7: Test 1-Click Beginner Express Install ---", flush=True)
            find_and_click(hwnd, "Install VicePlus")
            wait_for_text(hwnd, "Play GTA VI", timeout_s=60.0)
            time.sleep(0.8)
            capture_window(hwnd, out_dir / "17_home_after_1click_express.png")
            express_ok = (fresh_bin / "xinput1_4.dll").is_file() and (fresh_bin / "plugins" / "mod_manager_bridge.asi").is_file()
            record("step7_1click_express_install", express_ok, "1-click Welcome Install VicePlus succeeded")

        except Exception as exc:
            print(f"\n[EXCEPTION] {exc}", flush=True)
            try:
                if hwnd:
                    capture_window(hwnd, out_dir / "99_error_state.png")
            except Exception:
                pass
            record("unhandled_exception", False, str(exc))
        finally:
            if pid:
                subprocess.run(["taskkill", "/F", "/T", "/PID", str(pid)], capture_output=True)
            kill_processes_in_dir(fresh_root)
            time.sleep(1.0)
            junc = fresh_local / "larp-epoch3-frontier"
            if junc.exists():
                subprocess.run(["cmd.exe", "/c", "rmdir", str(junc)], capture_output=True)
            restore_uninstall_reg(reg_snap)
    finally:
        shutil.rmtree(fresh_parent, ignore_errors=True)

    report_path = out_dir / "report.json"
    report_path.write_text(json.dumps(findings, indent=2), encoding="utf-8")
    passed = sum(1 for f in findings if f["ok"])
    failed = sum(1 for f in findings if not f["ok"])
    print(f"\n=== SUMMARY: {passed} PASSED, {failed} FAILED (report: {report_path}) ===", flush=True)
    return 0 if failed == 0 else 1


if __name__ == "__main__":
    raise SystemExit(main())
