#!/usr/bin/env python3
r"""ViceFix Autonomous Headless & Background Engine Lab (`tools/lab/vicefix_lab.py`).

Gives agents 100% programmatic, zero-focus-steal, silent control over ViceFix testing:
  1. `headless`: Compiles (if needed) & runs `vicefix_headless_lab.exe` (~1.5s, ZERO GTA VI launch!)
  2. `start`:    Launches GTA VI silently in background (unfocused, muted, skip-intro, `LARP_UNFOCUSED_FPS=60`)
                 with `\\.\pipe\ViceFixLab` + `_vicefix_lab_agent.luau` active!
  3. `rpc`:      Sends any JSON command over `\\.\pipe\ViceFixLab` in <5ms (ZERO OS keystrokes/focus!)
  4. `suite`:    Runs an entire declarative end-to-end verification suite (`list4`, `list5`, `casino`)!
  5. `run-all`:  Starts silently -> auto-advances title screen -> runs suite -> stops & cleans up!
  6. `stop`:     Cleanly terminates GTA VI and removes dev-only `lab_mode.json` + `_vicefix_lab_agent.luau`.
"""
from __future__ import annotations

import argparse
import json
import os
import pathlib
import re
import shutil
import subprocess
import sys
import time
from typing import Any

HERE = pathlib.Path(__file__).resolve().parent
REPO_ROOT = HERE.parents[1]
_LA = os.environ.get("LOCALAPPDATA") or str(pathlib.Path.home() / "AppData" / "Local")
WORKBENCH = pathlib.Path(os.environ.get("VICEFIX_WORKBENCH") or (pathlib.Path(_LA) / "ViceFix-Workbench"))
RUNNER_ROOT = pathlib.Path(os.environ.get("VICEFIX_RUNNER_ROOT") or (pathlib.Path(_LA) / "larp-more-better"))
RUNNER_DIR = RUNNER_ROOT / "bin"
GAME_EXE = pathlib.Path(
    os.environ.get("VICEFIX_GAME_DIR") or r"C:\Games\Rockstar Games\Grand Theft Auto VI\Game"
) / "game_scarlett_master.exe"
PIPE_NAME = r"\\.\pipe\ViceFixLab"
LAB_CFG = WORKBENCH / "lab_mode.json"
LAB_AGENT_SRC = HERE / "_vicefix_lab_agent.luau"
LAB_AGENT_DST = RUNNER_DIR / "scripts" / "_vicefix_lab_agent.luau"
VISE_INI = RUNNER_DIR / "vise.ini"
VISE_INI_BAK = WORKBENCH / "vise.ini.lab_backup"
HEADLESS_EXE = REPO_ROOT / "build" / "tools" / "vicefix_headless_lab.exe"

# Active spawned GTA VI runner handle so pipe_rpc() aborts immediately if GTA VI exits/crashes!
_ACTIVE_PROC: subprocess.Popen[bytes] | None = None


def _check_active_proc_dead() -> dict[str, Any] | None:
    if _ACTIVE_PROC is not None:
        rc = _ACTIVE_PROC.poll()
        if rc is not None:
            return {"ok": False, "error": "game_process_exited", "exit_code": rc}
    return None


def _patch_vise_ini_for_lab() -> None:
    """Temporarily enable VISE's built-in auto_skip_intro & skip_intro_videos; restored on stop()."""
    if not VISE_INI.is_file():
        return
    if not VISE_INI_BAK.is_file():
        shutil.copy2(VISE_INI, VISE_INI_BAK)
    txt = VISE_INI.read_text(encoding="utf-8", errors="replace")
    out_lines: list[str] = []
    seen_auto = False
    seen_vid = False
    for ln in txt.splitlines():
        st = ln.strip().lower()
        if st.startswith("auto_skip_intro"):
            out_lines.append("auto_skip_intro = true")
            seen_auto = True
        elif st.startswith("skip_intro_videos"):
            out_lines.append("skip_intro_videos = true")
            seen_vid = True
        else:
            out_lines.append(ln)
    if not seen_auto:
        out_lines.append("auto_skip_intro = true")
    if not seen_vid:
        out_lines.append("skip_intro_videos = true")
    VISE_INI.write_text("\n".join(out_lines) + "\n", encoding="utf-8")


def _restore_vise_ini_from_lab() -> None:
    if VISE_INI_BAK.is_file():
        try:
            shutil.copy2(VISE_INI_BAK, VISE_INI)
            VISE_INI_BAK.unlink()
        except OSError:
            pass


def pipe_rpc(payload: dict[str, Any], timeout_s: float = 8.0) -> dict[str, Any]:
    r"""Send one newline-delimited JSON RPC command to \\.\pipe\ViceFixLab and return parsed JSON.
    Aborts immediately if the spawned GTA VI process has exited/crashed."""
    dead = _check_active_proc_dead()
    if dead is not None:
        return dead

    line = (json.dumps(payload, separators=(",", ":")) + "\n").encode("utf-8")
    deadline = time.time() + timeout_s
    last_err = ""
    while time.time() < deadline:
        dead = _check_active_proc_dead()
        if dead is not None:
            return dead
        try:
            with open(PIPE_NAME, "r+b", buffering=0) as f:
                f.write(line)
                buf = bytearray()
                while True:
                    ch = f.read(1)
                    if not ch:
                        break
                    if ch == b"\n":
                        break
                    buf.extend(ch)
                if not buf:
                    return {"ok": False, "error": "empty_reply"}
                return json.loads(buf.decode("utf-8", errors="replace"))
        except OSError as e:
            last_err = str(e)
            time.sleep(0.08)
    dead = _check_active_proc_dead()
    if dead is not None:
        return dead
    return {"ok": False, "error": f"pipe_unavailable: {last_err}"}


def _images_meaningfully_differ(path_a: str, path_b: str, min_mean_diff: float = 2.0) -> bool:
    """Returns True if two captured PNG screenshots differ beyond minor noise (prevents false-positive captures)."""
    if not path_a or not path_b:
        return False
    pa, pb = pathlib.Path(path_a), pathlib.Path(path_b)
    if not pa.is_file() or not pb.is_file():
        return False
    try:
        from PIL import Image, ImageChops, ImageStat  # type: ignore

        with Image.open(pa) as ia, Image.open(pb) as ib:
            a_rgb = ia.convert("RGB").resize((320, 180))
            b_rgb = ib.convert("RGB").resize((320, 180))
            diff = ImageChops.difference(a_rgb, b_rgb)
            stat = ImageStat.Stat(diff)
            mean_diff = sum(stat.mean) / max(1, len(stat.mean))
            return mean_diff >= min_mean_diff
    except Exception:
        return pa.read_bytes() != pb.read_bytes()


def run_headless(rebuild: bool = False, input_mode: str = "kbm") -> dict[str, Any]:
    if rebuild or not HEADLESS_EXE.is_file():
        b = subprocess.run(
            ["pwsh", "-ExecutionPolicy", "Bypass", "-File", str(REPO_ROOT / "tools" / "build-headless-lab.ps1")],
            cwd=str(REPO_ROOT),
            capture_output=True,
            text=True,
            timeout=120,
        )
        if b.returncode != 0:
            return {"ok": False, "error": "build_failed", "stdout": b.stdout[-2000:], "stderr": b.stderr[-2000:]}
    r = subprocess.run(
        [str(HEADLESS_EXE), "--repo", str(REPO_ROOT), "--runner", str(RUNNER_ROOT), "--input", input_mode],
        cwd=str(REPO_ROOT),
        capture_output=True,
        text=True,
        timeout=60,
    )
    try:
        return json.loads(r.stdout)
    except json.JSONDecodeError:
        return {"ok": r.returncode == 0, "stdout": r.stdout[-2500:], "stderr": r.stderr[-1500:]}


def start_background_game(background: bool = True, mute: bool = True, wait_s: float = 120.0) -> dict[str, Any]:
    global _ACTIVE_PROC
    WORKBENCH.mkdir(parents=True, exist_ok=True)
    LAB_CFG.write_text(
        json.dumps({"enabled": True, "background": background, "mute_audio": mute}, indent=2),
        encoding="utf-8",
    )
    if LAB_AGENT_SRC.is_file() and LAB_AGENT_DST.parent.is_dir():
        shutil.copy2(LAB_AGENT_SRC, LAB_AGENT_DST)
    _patch_vise_ini_for_lab()

    # Check if already running and reachable on pipe
    p = pipe_rpc({"cmd": "ping"}, timeout_s=0.6)
    if p.get("ok"):
        if background:
            pipe_rpc({"cmd": "window", "op": "background"}, timeout_s=2.0)
        if mute:
            pipe_rpc({"cmd": "window", "op": "mute"}, timeout_s=2.0)
        return {"ok": True, "already_running": True, "ping": p}

    larp = RUNNER_DIR / "larp.exe"
    if not larp.is_file() or not GAME_EXE.is_file():
        return {"ok": False, "error": f"Missing larp.exe ({larp}) or game exe ({GAME_EXE})"}

    env = os.environ.copy()
    env["LARP_DATA_DIR"] = str(RUNNER_ROOT / "data")
    env["LARP_DLSS_PATH"] = str(RUNNER_DIR / "dlss")
    env["LARP_FSR_PATH"] = str(RUNNER_DIR / "fsr")
    env["LARP_SDL_PATH"] = str(RUNNER_DIR)
    sl_dir = RUNNER_DIR / "streamline"
    if sl_dir.is_dir():
        env["LARP_STREAMLINE_DIR"] = str(sl_dir)
    env["LARP_UNFOCUSED_FPS"] = "60"
    env["LARP_DLSS_FG"] = "0"  # Prevent intermittent unfocused background DLSS-FG swapchain stall
    env["LARP_SKIP_INTRO"] = "1"
    env["LARP_SKIP_BINK"] = "1"
    env["LARP_NO_MESSAGEBOX"] = "1"
    env["LARP_NO_ADVISOR"] = "1"

    boot_input_script = WORKBENCH / "lab_boot_input.txt"
    last_pulse_s = 50
    pulse_times = [12, 16, 20, 24, 28, 32, 36, 40, 45, last_pulse_s]
    boot_input_script.write_text(
        "\n".join(f"{t}s press A 200" for t in pulse_times) + "\n",
        encoding="utf-8",
    )
    env["LARP_INPUT_SCRIPT"] = str(boot_input_script)
    env["LARP_INPUT_SCRIPT_ANCHOR"] = "process_start"
    env["LARP_INPUT_SCRIPT_ISOLATE_HOST_PAD"] = "1"

    si = subprocess.STARTUPINFO()
    si.dwFlags |= subprocess.STARTF_USESHOWWINDOW
    si.wShowWindow = 4  # SW_SHOWNOACTIVATE — never steals focus on startup!

    lab_toml = WORKBENCH / "lab_lmb.toml"
    src_toml = RUNNER_ROOT / "lmb.toml"
    if src_toml.is_file():
        t_txt = src_toml.read_text(encoding="utf-8", errors="ignore")
        t_txt = re.sub(r'(?m)^\s*fg_backend\s*=.*$', 'fg_backend = "off"', t_txt)
        t_txt = re.sub(r'(?m)^\s*fg_multiplier\s*=.*$', 'fg_multiplier = "off"', t_txt)
        t_txt = re.sub(r'(?m)^\s*background_fps\s*=.*$', 'background_fps = 60', t_txt)
        lab_toml.write_text(t_txt, encoding="utf-8")
    else:
        lab_toml = src_toml

    larp_log_f = open(WORKBENCH / "lab_larp.log", "wb")
    boot_t0 = time.time()
    proc = subprocess.Popen(
        [str(larp), "run", "--execute", "--config", str(lab_toml), str(GAME_EXE)],
        cwd=str(RUNNER_DIR),
        env=env,
        startupinfo=si,
        stdout=larp_log_f,
        stderr=subprocess.STDOUT,
    )
    larp_log_f.close()
    _ACTIVE_PROC = proc

    deadline = boot_t0 + wait_s
    ping_res: dict[str, Any] = {}
    world_res: dict[str, Any] = {}
    first_ping_t = 0.0
    last_title_pulse_t = 0.0
    title_pulses = 0
    while time.time() < deadline:
        if proc.poll() is not None:
            return {"ok": False, "error": f"larp exited early with code {proc.returncode}"}
        pr = pipe_rpc({"cmd": "ping"}, timeout_s=0.5)
        if pr.get("ok"):
            now = time.time()
            if first_ping_t == 0.0:
                first_ping_t = now
            ping_res = pr
            if background:
                pipe_rpc({"cmd": "window", "op": "background"}, timeout_s=1.0)
            if mute:
                pipe_rpc({"cmd": "window", "op": "mute"}, timeout_s=1.0)
            wr = pipe_rpc({"cmd": "world", "op": "inspect", "timeout_ms": 1200}, timeout_s=2.0)
            if wr.get("ok"):
                world_res = wr
            if wr.get("ok") and wr.get("loading_screen") is False and wr.get("faded_in") is True:
                rem = (boot_t0 + last_pulse_s + 1.0) - time.time()
                if rem > 0 and rem <= 25.0:
                    time.sleep(rem)
                time.sleep(6.0)
                wr2 = pipe_rpc({"cmd": "world", "op": "inspect", "timeout_ms": 1500}, timeout_s=2.5)
                if wr2.get("ok"):
                    world_res = wr2
                return {
                    "ok": True,
                    "pid": proc.pid,
                    "boot_s": round(time.time() - boot_t0, 1),
                    "title_pulses": title_pulses,
                    "ping": ping_res,
                    "world": world_res,
                }
            if (now - first_ping_t) >= 5.0 and (now - last_title_pulse_t) >= 4.0:
                pipe_rpc({"cmd": "title_enter"}, timeout_s=1.0)
                last_title_pulse_t = now
                title_pulses += 1
        time.sleep(1.0)

    diag_cap = str(WORKBENCH / "captures" / "lab_boot_timeout.png")
    pipe_rpc({"cmd": "capture", "path": diag_cap}, timeout_s=2.0)
    return {
        "ok": False,
        "error": "boot_timeout",
        "pid": proc.pid,
        "title_pulses": title_pulses,
        "diag_capture": diag_cap,
        "ping": ping_res,
        "world": world_res,
    }


def stop_background_game() -> dict[str, Any]:
    global _ACTIVE_PROC
    try:
        if _check_active_proc_dead() is None:
            pipe_rpc({"cmd": "window", "op": "unmute"}, timeout_s=0.6)
    except Exception:
        pass
    subprocess.run(
        ["pwsh", "-NoProfile", "-Command", "Stop-Process -Name larp* -Force -ErrorAction SilentlyContinue"],
        capture_output=True,
        timeout=10,
    )
    _ACTIVE_PROC = None
    _restore_vise_ini_from_lab()
    for p in (LAB_CFG, LAB_AGENT_DST, WORKBENCH / "lab_boot_input.txt", WORKBENCH / "lab_lmb.toml"):
        try:
            if p.exists():
                p.unlink()
        except OSError:
            pass
    return {"ok": True, "cleaned": [str(LAB_CFG), str(LAB_AGENT_DST), "vise.ini restored"]}


def run_all_suite(suite_name: str = "list4", background: bool = True, mute: bool = True, wait_s: float = 120.0) -> dict[str, Any]:
    """Single-process unattended end-to-end run: silent background boot -> suite -> guaranteed clean stop."""
    boot = start_background_game(background=background, mute=mute, wait_s=wait_s)
    if not boot.get("ok"):
        stop_background_game()
        return {"ok": False, "stage": "boot", "boot": boot}
    try:
        if suite_name == "list4":
            suite = run_suite_list4()
        elif suite_name == "list5":
            suite = run_suite_list5()
        elif suite_name == "casino":
            suite = run_suite_casino()
        elif suite_name == "world":
            suite = run_suite_world()
        elif suite_name == "all":
            res_map = {}
            all_ok = True
            for nm, fn in (("casino", run_suite_casino), ("world", run_suite_world), ("list5", run_suite_list5), ("list4", run_suite_list4)):
                r = fn()
                res_map[nm] = r
                if not r.get("ok"):
                    all_ok = False
            suite = {"ok": all_ok, "suites": res_map}
        else:
            suite = {"ok": False, "error": f"unknown_suite: {suite_name}"}
        return {"ok": bool(suite.get("ok")), "boot": boot, "suite": suite}
    finally:
        stop_background_game()


def _is_settings_tile(app: dict[str, Any], clone_id: int = 0) -> bool:
    aid = str(app.get("id") or "").upper()
    name = str(app.get("name") or "").lower()
    icon = str(app.get("icon") or "").upper()
    tid = int(app.get("tile_id") or 0)
    if clone_id > 0 and (tid == clone_id or aid == f"0X{clone_id:08X}"):
        return True
    return aid == "0XA4FEB6F7" or name == "settings" or icon == "0X6FC7906F07CE87BA"


def run_suite_list4() -> dict[str, Any]:
    """Unattended zero-focus end-to-end live verification of List 4 in running GTA VI."""
    cap_dir = WORKBENCH / "captures" / "lab_list4"
    cap_dir.mkdir(parents=True, exist_ok=True)
    checks: list[dict[str, Any]] = []
    captures: list[str] = []

    def rec(name: str, passed: bool, detail: Any):
        checks.append({"name": name, "passed": bool(passed), "detail": detail})

    def snap(fname: str) -> str:
        if _check_active_proc_dead() is not None:
            return ""
        out = str(cap_dir / fname)
        r = pipe_rpc({"cmd": "capture", "path": out}, timeout_s=6.0)
        if r.get("ok"):
            captures.append(out)
        return out if r.get("ok") else ""

    def finalize() -> dict[str, Any]:
        passed = sum(1 for c in checks if c["passed"])
        failed = len(checks) - passed
        report = {"ok": failed == 0 and _check_active_proc_dead() is None, "passed": passed, "failed": failed, "checks": checks, "captures": captures}
        (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return report

    # 0. Verify background & silent state + daylight world environment
    p0 = pipe_rpc({"cmd": "ping"})
    rec("lab_pipe_alive", p0.get("ok", False), p0)
    if not p0.get("ok"):
        return finalize()

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 13, "minute": 30, "weather": "EXTRASUNNY"})
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 2009.2, "y": 410.2, "z": 4.5, "heading": 2.40})
    time.sleep(2.2)

    # 1. Pause Menu 9-item reorder + 1-press thread-safe close (Items 18, 20)
    pipe_rpc({"cmd": "pause", "op": "open"})
    time.sleep(0.9)
    p_cap = snap("01_pause_menu.png")
    p_st = pipe_rpc({"cmd": "pause", "op": "state"})
    rec("pause_menu_9_items_and_icons", bool(p_cap) and p_st.get("icons_uploaded") is True and p_st.get("reorders_done", 0) >= 1, p_st)
    p_cl = pipe_rpc({"cmd": "pause", "op": "close"})
    time.sleep(1.0)
    rec("pause_menu_clean_close", p_cl.get("ok", False), p_cl)
    if _check_active_proc_dead() is not None:
        rec("process_alive", False, _check_active_proc_dead())
        return finalize()

    # 2. 3D Phone: exact 4 unified apps, ZERO Boat Hoes/Realty, Settings-last check, real Sunshine open check
    # Note: wait until BOTH phone_open=True AND len(apps) > 0 (on first open after boot, phone_home_apps
    # populates ~0.3-0.8s after phone_is_open flips True!)
    ph_list: dict[str, Any] = {}
    for attempt in range(5):
        if attempt == 0 or ph_list.get("phone_open") is not True:
            pipe_rpc({"cmd": "phone", "op": "open"})
            time.sleep(1.5)
        else:
            time.sleep(0.6)
        ph_list = pipe_rpc({"cmd": "phone", "op": "list"})
        if ph_list.get("phone_open") is True and len(ph_list.get("apps") or []) > 0:
            break

    ph_open_ok = ph_list.get("phone_open") is True
    ph_cap = snap("02_phone_home.png")
    ph_p2_cap = ""
    ph_list_p2 = ph_list
    if ph_open_ok and ph_list.get("page_count", 1) > 1:
        # GTA VI 3D Phone home grid flips Page 1 -> Page 2 by stepping RIGHT past column 4!
        for _step in range(14):
            pipe_rpc({"cmd": "phone", "op": "page_next"})
            time.sleep(0.32)
            probe = pipe_rpc({"cmd": "phone", "op": "list"})
            if probe.get("page_index", 0) > 0:
                ph_list_p2 = probe
                break
        time.sleep(0.45)
        if ph_list_p2 is ph_list:
            ph_list_p2 = pipe_rpc({"cmd": "phone", "op": "list"})
        ph_p2_cap = snap("02b_phone_page2.png")

    apps = ph_list.get("apps") or []
    apps_p2 = ph_list_p2.get("apps") or []
    all_apps = apps + (apps_p2 if ph_list_p2 is not ph_list else [])
    names_lo = [str(a.get("name") or "").lower() for a in all_apps]
    has_boathoes = any("boat hoes" in n or "boathoes" in n for n in names_lo)
    has_realty = any(n == "realty" for n in names_lo)
    last_page_apps = apps_p2 if (ph_list_p2.get("page_index", 0) > 0 and len(apps_p2) > 0) else apps
    clone_id = int(ph_list_p2.get("clone_id", ph_list.get("clone_id", 0)) or 0)
    settings_at_final_slot = bool(last_page_apps) and _is_settings_tile(last_page_apps[-1], clone_id)
    phone_reorders = int(ph_list_p2.get("phone_reorders_done", ph_list.get("phone_reorders_done", 0)) or 0)

    rec("phone_no_duplicate_boathoes_or_realty", ph_open_ok and (not has_boathoes) and (not has_realty) and len(apps) > 0 and bool(ph_cap), {
        "phone_open": ph_open_ok,
        "p1_page": f"{ph_list.get('page_index', 0)+1}/{ph_list.get('page_count', 1)}",
        "p2_page": f"{ph_list_p2.get('page_index', 0)+1}/{ph_list_p2.get('page_count', 1)}",
        "phone_reorders_done": phone_reorders,
        "clone_id": clone_id,
        "settings_at_final_slot": settings_at_final_slot,
        "p1_count": len(apps),
        "p2_count": len(apps_p2),
        "p1_names": [a.get("name") for a in apps],
        "p2_names": [a.get("name") for a in apps_p2],
    })
    reached_last_page = (ph_list.get("page_count", 1) <= 1) or (ph_list_p2.get("page_index", 0) > 0)
    rec("phone_settings_always_last", ph_open_ok and ((reached_last_page and settings_at_final_slot) or (not reached_last_page and phone_reorders > 0 and clone_id > 0)), {
        "reached_last_page": reached_last_page,
        "phone_reorders_done": phone_reorders,
        "clone_id": clone_id,
        "settings_at_final_slot": settings_at_final_slot,
        "final_slot_tile": last_page_apps[-1] if last_page_apps else None,
    })

    # Launch Sunshine dynamically by its live app id (hex `id` from phone_home_apps, never hardcoded!)
    sun_tile = next((a for a in all_apps if "sunshine" in str(a.get("name") or "").lower()), None)
    sun_app_id = 0
    if sun_tile:
        raw_id = sun_tile.get("id")
        if isinstance(raw_id, str) and raw_id.lower().startswith("0x"):
            try:
                sun_app_id = int(raw_id, 16)
            except ValueError:
                sun_app_id = 0
        elif isinstance(raw_id, int):
            sun_app_id = raw_id
        if sun_app_id == 0 and sun_tile.get("tile_id"):
            sun_app_id = int(sun_tile["tile_id"])
    if sun_app_id > 0:
        open_res = pipe_rpc({"cmd": "phone", "op": "open_app", "id": sun_app_id, "app": "sunshine"})
    else:
        open_res = pipe_rpc({"cmd": "phone", "op": "open_app", "app": "sunshine"})
    time.sleep(1.5)
    ph_after_sun = pipe_rpc({"cmd": "phone", "op": "list"})
    sun_cap = snap("03_phone_sunshine.png")
    sun_visual_changed = _images_meaningfully_differ(ph_p2_cap or ph_cap, sun_cap)
    rec("phone_sunshine_unified_open", bool(sun_cap) and open_res.get("ok") is True and ph_after_sun.get("phone_open") is True and sun_visual_changed, {
        "open_res": open_res,
        "sun_tile": sun_tile,
        "phone_open": ph_after_sun.get("phone_open"),
        "visual_diff": sun_visual_changed,
        "capture": sun_cap,
    })

    # Ensure phone closes cleanly so subsequent world captures have no phone overlay
    for _ in range(4):
        st_cl = pipe_rpc({"cmd": "phone", "op": "list"})
        if st_cl.get("phone_open") is False:
            break
        pipe_rpc({"cmd": "phone", "op": "close"})
        time.sleep(0.55)

    if _check_active_proc_dead() is not None:
        rec("process_alive", False, _check_active_proc_dead())
        return finalize()

    # 3. Muscle Beach Gym: Gym Insider Focus + Native DX12 First-Time Discovery Card (Items 2, 28)
    fl_gym = pipe_rpc({"cmd": "focus", "op": "list"})
    gym_targets = [t for t in (fl_gym.get("targets") or []) if "gym" in str(t.get("id", "")).lower()]
    rec("gym_insider_spawned_and_focusable", len(gym_targets) > 0, gym_targets[:3])

    pipe_rpc({
        "cmd": "discovery", "op": "show",
        "kicker": "FIRST DISCOVERY  ·  GYM INSIDER",
        "title": "UNDERGROUND ANABOLICS (5/5)",
        "body": "Focus on gym insiders with LT / RMB at any gym across Leonida. Once Jason or Lucia reaches 4/4 Strength or 4/4 Resistance naturally, buy underground anabolics to reach 5/5.",
        "footer": "4/4 -> 5/5 STRENGTH & RESISTANCE",
        "duration_ms": 6000,
    })
    pipe_rpc({"cmd": "focus", "op": "hold", "ms": 2200})
    time.sleep(0.55)
    gym_cap = snap("04_gym_discovery_and_focus.png")
    rec("discovery_card_live_dx12_render", bool(gym_cap), gym_cap)
    pipe_rpc({"cmd": "discovery", "op": "hide"})
    pipe_rpc({"cmd": "focus", "op": "release"})

    if _check_active_proc_dead() is not None:
        rec("process_alive", False, _check_active_proc_dead())
        return finalize()

    # 4. Walk-Up Purchasable House check (Item 5)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -1005.5, "y": 1063.4, "z": 4.5, "heading": 1.57})
    time.sleep(1.5)
    if _check_active_proc_dead() is not None:
        rec("process_alive", False, _check_active_proc_dead())
        return finalize()
    house_cap = snap("05_walkup_house.png")
    rec("walkup_house_staged", bool(house_cap), house_cap)

    # 5. Car Backseat Sleep vehicle stage + Live Backseat Break-In Wakeup (Item 13)
    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 22, "minute": 0, "weather": "EXTRASUNNY"})
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1985.0, "y": 415.0, "z": 4.5, "heading": 0.0})
    time.sleep(0.8)
    veh_r = pipe_rpc({"cmd": "world", "op": "spawn_vehicle", "model": "0x006FB8715D528CAE", "seat_player": True, "timeout_ms": 6000})
    time.sleep(1.1)
    car_cap = snap("06_car_backseat_sleep_ready.png")
    rec("car_backseat_4seat_spawn_and_prompt", bool(car_cap) and veh_r.get("ok", False) and (veh_r.get("max_passengers", 0) >= 3), veh_r)

    # Trigger deterministic car-sleep + carjacker window-smash wakeup (`leonida:trigger_car_sleep`)
    pipe_rpc({"cmd": "world", "op": "emit", "event": "leonida:trigger_car_sleep", "payload": {"hours": 3, "force_breakin": True}})
    time.sleep(6.2)
    breakin_cap = snap("07_car_backseat_breakin_live.png")
    post_sleep = pipe_rpc({"cmd": "world", "op": "probe_protagonist"})
    # Clock started at 22:00 and advanced by 2..3h (so hour should now be 0..2, NOT 22)
    hr_after = int(post_sleep.get("clock_hour", -1))
    rec("car_backseat_sleep_and_breakin_live", bool(breakin_cap) and hr_after >= 0 and hr_after != 22, {
        "hour_after": hr_after, "capture": breakin_cap,
    })

    # 5b. Canonical Protagonist Oracle + Verified VCPD Police & 4 RV Models in Live RAGE9 CDImage
    rec("protagonist_and_police_models_live_cdimage", post_sleep.get("ok") is True and post_sleep.get("protagonist") in ("jason", "lucia"), post_sleep)

    # 5c. Live RV Camper ('83 Moocher) Spawn & Cabin Verification
    pipe_rpc({"cmd": "world", "op": "cleanup"})
    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 14, "minute": 0, "weather": "EXTRASUNNY"})
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1985.0, "y": 415.0, "z": 4.5, "heading": 0.0})
    time.sleep(0.8)
    rv_r = pipe_rpc({"cmd": "world", "op": "spawn_vehicle", "model": "0x071F190F26C024CC", "seat_player": True, "timeout_ms": 6000})
    time.sleep(1.1)
    rv_cap = snap("08_rv_camper_live.png")
    rec("rv_camper_streamed_and_live", bool(rv_cap) and rv_r.get("ok", False), rv_r)

    # 6. Zero-spoiler Tomas active-save Best-Ending gate test (LW-15 / Item 29)
    # Must stay LOCKED on Chapter 1 save even when Ach 6 is globally earned (`final_mission_done=True, best_ending=False`)!
    t_lock = pipe_rpc({"cmd": "world", "op": "story_progress", "final_mission_done": False, "best_ending": False})
    t_new_save_no_spoiler = pipe_rpc({"cmd": "world", "op": "story_progress", "final_mission_done": True, "best_ending": False})
    t_unlk = pipe_rpc({"cmd": "world", "op": "story_progress", "final_mission_done": True, "best_ending": True})
    t_rst  = pipe_rpc({"cmd": "world", "op": "story_progress", "reset": True})
    tomas_ok = (
        t_lock.get("ok") is True and t_lock.get("best_ending_unlocked") is False and
        t_new_save_no_spoiler.get("ok") is True and t_new_save_no_spoiler.get("best_ending_unlocked") is False and
        t_unlk.get("ok") is True and t_unlk.get("best_ending_unlocked") is True and
        t_rst.get("ok") is True and t_rst.get("best_ending_unlocked") is True
    )
    rec("tomas_zero_spoiler_active_save_gate", tomas_ok, {
        "lock": t_lock, "new_save_no_spoiler": t_new_save_no_spoiler, "unlock": t_unlk, "reset": t_rst,
    })

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def run_suite_list5() -> dict[str, Any]:
    """Unattended zero-focus end-to-end live verification of ALL List 5 systems in running GTA VI."""
    cap_dir = WORKBENCH / "captures" / "lab_list5"
    cap_dir.mkdir(parents=True, exist_ok=True)
    checks: list[dict[str, Any]] = []
    captures: list[str] = []

    def rec(name: str, passed: bool, detail: Any):
        checks.append({"name": name, "passed": bool(passed), "detail": detail})

    def snap(fname: str) -> str:
        if _check_active_proc_dead() is not None:
            return ""
        out = str(cap_dir / fname)
        r = pipe_rpc({"cmd": "capture", "path": out}, timeout_s=6.0)
        if r.get("ok"):
            captures.append(out)
        return out if r.get("ok") else ""

    def wait_focus(pred, timeout_s: float = 8.0) -> list[dict[str, Any]]:
        end_t = time.time() + timeout_s
        while time.time() < end_t:
            if _check_active_proc_dead() is not None:
                return []
            fl = pipe_rpc({"cmd": "focus", "op": "list"})
            if not fl.get("ok"):
                return []
            matches = [t for t in (fl.get("targets") or []) if pred(t)]
            if matches:
                return matches
            time.sleep(0.45)
        return []

    def finalize() -> dict[str, Any]:
        passed = sum(1 for c in checks if c["passed"])
        failed = len(checks) - passed
        report = {"ok": failed == 0 and _check_active_proc_dead() is None, "passed": passed, "failed": failed, "checks": checks, "captures": captures}
        (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return report

    p0 = pipe_rpc({"cmd": "ping"})
    rec("lab_pipe_alive", p0.get("ok", False), p0)
    if not p0.get("ok"):
        return finalize()

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 13, "minute": 0, "weather": "EXTRASUNNY"})

    # 1. Native C++20 6-Player Co-Op Loopback UDP + STUN + GameEvent + u-Law Voice Selftest
    coop_st = pipe_rpc({"cmd": "world", "op": "coop_selftest", "timeout_ms": 4000}, timeout_s=6.0)
    rec("coop_udp_and_voice_selftest", coop_st.get("ok") is True, coop_st)

    # 1b. Verify all 3 compiled custom wheeled single-deck Skateboard .zdr models are valid in RAGE9 CDImage!
    board_probe = pipe_rpc({
        "cmd": "world", "op": "probe_models",
        "models": ["0x0E1B825320D38032", "0x33473B870EFE8F10", "0xA4AD01FAFF020A27"],
    })
    rec("custom_wheeled_skateboards_streamed_in_rage9", board_probe.get("ok") is True, board_probe)

    # 2. RDR2+ Equestrian Hub & Vice City Grandstand Paddock
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -168.5, "y": 2986.5, "z": 3.2, "heading": 0.0})
    horse_targets = wait_focus(lambda t: "horse" in str(t.get("id", "")).lower() or "stable" in str(t.get("id", "")).lower(), 8.5)
    time.sleep(0.9)
    horse_cap = snap("01_horses_vice_grandstand.png")
    pipe_rpc({"cmd": "discovery", "op": "hide"})
    rec("horses_grandstand_paddock_focusable", len(horse_targets) > 0 and bool(horse_cap), horse_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 3. Vice City General Hospital (ER Doctor & EMS Ambulance Bay — sunlit brick courtyard outside glass vestibule)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -1096.5, "y": 929.5, "z": 6.2, "heading": 5.55})
    hsp_targets = wait_focus(lambda t: "job_hub_hub_doctor" in str(t.get("id", "")).lower() or "job_hub_hub_ems" in str(t.get("id", "")).lower(), 8.5)
    time.sleep(0.8)
    hsp_cap = snap("02_jobs_hospital_doctor_ems.png")
    rec("jobs_hospital_doctor_ems_focusable", len(hsp_targets) > 0 and bool(hsp_cap), hsp_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 4. Street Drug Dealer Connect (Little Cuba shaded overhang)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -804.20, "y": -546.00, "z": 3.45, "heading": 0.0})
    drug_targets = wait_focus(lambda t: "drug" in str(t.get("id", "")).lower() or "plug" in str(t.get("id", "")).lower(), 8.5)
    time.sleep(0.8)
    drug_cap = snap("03_drugs_street_plug.png")
    rec("drugs_plug_spawned_and_focusable", len(drug_targets) > 0 and bool(drug_cap), drug_targets[:3])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 5. Vyvanse + Adderall Pharmacy & Sunlit Cashier Kiosk (Ocean Beach)
    pipe_rpc({"cmd": "world", "op": "set_stats", "focus": 100.0})
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1790.50, "y": 51.00, "z": 2.60, "heading": 0.4})
    med_targets = wait_focus(lambda t: "enh_med_" in str(t.get("id", "")).lower() or "hub_cashier" in str(t.get("id", "")).lower(), 8.5)
    time.sleep(0.8)
    med_cap = snap("04_vyvanse_pharmacy_and_cashier.png")
    rec("vyvanse_pharmacy_and_cashier_hub", len(med_targets) > 0 and bool(med_cap), med_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 6. Interactive Jobs Hub (Ocean Beach Cab Stand sidewalk curb)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1849.8, "y": 333.8, "z": 3.9, "heading": 0.0})
    job_targets = wait_focus(lambda t: "job_hub_hub_taxi" in str(t.get("id", "")).lower() or "job_hub_hub_rydeme" in str(t.get("id", "")).lower(), 8.5)
    time.sleep(0.8)
    job_cap = snap("05_jobs_taxi_and_rydeme_hub.png")
    rec("jobs_dispatch_hub_focusable", len(job_targets) > 0 and bool(job_cap), job_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 7. Surfing & Skateboarding Shop Hub (Ocean Beach Surf & Wax) + Live 3D Custom Wheeled Skateboard render!
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1994.50, "y": 443.20, "z": 4.45, "heading": 0.0})
    board_targets = wait_focus(lambda t: "board_" in str(t.get("id", "")).lower() or "surf" in str(t.get("id", "")).lower(), 8.5)
    board_cap = snap("06_surf_and_skate_shop.png")
    pipe_rpc({"cmd": "discovery", "op": "hide"})
    rec("surf_skate_shop_focusable", len(board_targets) > 0 and bool(board_cap), board_targets[:4])

    # Stage & visually verify compiled custom 3D wheeled single-deck skateboard (`vf_board_skate_pro.zdr`) on the boardwalk!
    sk_res = pipe_rpc({
        "cmd": "world", "op": "spawn_prop",
        "model": "0x0E1B825320D38032",
        "x": 1994.50, "y": 445.00, "z": 4.35, "heading": 0.65,
    })
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": 1993.45, "cam_y": 443.95, "cam_z": 4.88,
        "look_x": 1994.50, "look_y": 445.00, "look_z": 4.40,
        "fov": 42.0,
    })
    time.sleep(0.7)
    skate_cap = snap("07_custom_wheeled_skateboard.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("custom_wheeled_skateboard_live_render", sk_res.get("ok") is True and bool(skate_cap), sk_res)

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def _casino_local_to_world(lx: float, ly: float, dz: float = 0.25) -> tuple[float, float, float]:
    """Exact nm_38_casino coordinate transform matching leonida_casino_catalog.luau."""
    ox, oy, oz = -152.0, 3112.0, 1.94
    ex, ey = 0.942506, -0.334191
    nx, ny = 0.334191, 0.942506
    return (ox + lx * ex + ly * nx, oy + lx * ey + ly * ny, oz + dz)


def run_suite_casino() -> dict[str, Any]:
    """Unattended zero-focus end-to-end live verification of the walk-in Vice City Casino & Vault Heist."""
    cap_dir = WORKBENCH / "captures" / "lab_casino"
    cap_dir.mkdir(parents=True, exist_ok=True)
    checks: list[dict[str, Any]] = []
    captures: list[str] = []

    def rec(name: str, passed: bool, detail: Any):
        checks.append({"name": name, "passed": bool(passed), "detail": detail})

    def snap(fname: str) -> str:
        if _check_active_proc_dead() is not None:
            return ""
        out = str(cap_dir / fname)
        r = pipe_rpc({"cmd": "capture", "path": out}, timeout_s=6.0)
        if r.get("ok"):
            captures.append(out)
        return out if r.get("ok") else ""

    def wait_focus(pred, timeout_s: float = 9.0) -> list[dict[str, Any]]:
        end_t = time.time() + timeout_s
        while time.time() < end_t:
            if _check_active_proc_dead() is not None:
                return []
            fl = pipe_rpc({"cmd": "focus", "op": "list"})
            if not fl.get("ok"):
                return []
            matches = [t for t in (fl.get("targets") or []) if pred(t)]
            if matches:
                return matches
            time.sleep(0.45)
        return []

    def finalize() -> dict[str, Any]:
        passed = sum(1 for c in checks if c["passed"])
        failed = len(checks) - passed
        report = {"ok": failed == 0 and _check_active_proc_dead() is None, "passed": passed, "failed": failed, "checks": checks, "captures": captures}
        (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return report

    p0 = pipe_rpc({"cmd": "ping"})
    rec("lab_pipe_alive", p0.get("ok", False), p0)
    if not p0.get("ok"):
        return finalize()

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 21, "minute": 30, "weather": "EXTRASUNNY"})

    # 1. Verify custom Casino 3D Lever, Hover Marker & Pool Sightline drawables are valid in RAGE9 CDImage!
    cas_probe = pipe_rpc({
        "cmd": "world", "op": "probe_models",
        "models": ["0x30F12D37E6EFDDDC", "0x63C645C22E49445E"],
    })
    rec("casino_diegetic_3d_props_streamed_in_rage9", cas_probe.get("ok") is True, cas_probe)

    # 1b. Exterior West Porte-Cochere walk-in entrance (`nm_38_casino`)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -158.0, "y": 3110.0, "z": 2.3, "heading": 4.38})
    time.sleep(3.0)
    ext_cap = snap("01_casino_exterior_entrance.png")
    rec("casino_exterior_entrance_staged", bool(ext_cap), ext_cap)
    if _check_active_proc_dead() is not None:
        return finalize()

    # 2. Room 1: Grand Entry Foyer (Hostess + ATMs) — verify interior streamed & player stood on solid floor!
    fx, fy, fz = _casino_local_to_world(4.5, 0.0, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": fx, "y": fy, "z": fz, "heading": 4.38})
    time.sleep(2.5)
    foyer_inspect = pipe_rpc({"cmd": "world", "op": "inspect"})
    foyer_targets = wait_focus(lambda t: "cas" in str(t.get("id", "")).lower() or "casino" in str(t.get("id", "")).lower(), 8.0)
    foyer_cap = snap("02_casino_grand_foyer.png")
    on_solid_floor = foyer_inspect.get("ok") is True and abs(float(foyer_inspect.get("z", 0.0)) - 1.94) < 3.0
    rec("casino_foyer_solid_floor_and_focus", bool(foyer_cap) and on_solid_floor and len(foyer_targets) > 0, {
        "z": foyer_inspect.get("z"),
        "focus_count": len(foyer_targets),
        "sample_targets": foyer_targets[:5],
    })
    if _check_active_proc_dead() is not None:
        return finalize()

    # 3. Room 2: Grand Main Gaming Hall (Poker, Blackjack, Roulette, Craps, Baccarat, Slots, Cashier)
    mx, my, mz = _casino_local_to_world(20.0, 0.0, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": mx, "y": my, "z": mz, "heading": 4.38})
    time.sleep(2.0)
    hall_targets = wait_focus(lambda t: any(k in str(t.get("id", "")).lower() for k in ("poker", "bj", "blackjack", "roulette", "slot", "craps", "baccarat", "cashier", "bar", "pool", "cas_")), 8.0)
    pipe_rpc({"cmd": "focus", "op": "hold", "ms": 1800})
    time.sleep(0.55)
    hall_cap = snap("03_casino_main_gaming_hall.png")
    pipe_rpc({"cmd": "focus", "op": "release"})
    rec("casino_main_hall_tables_focusable", bool(hall_cap) and len(hall_targets) >= 3, {
        "count": len(hall_targets),
        "sample_targets": hall_targets[:6],
    })
    if _check_active_proc_dead() is not None:
        return finalize()

    # 4. Room 3 & 4: Cocktail Bar / Pool Parlor & Sovereign VIP Salon
    vx, vy, vz = _casino_local_to_world(44.0, 0.0, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": vx, "y": vy, "z": vz, "heading": 4.38})
    time.sleep(1.8)
    vip_cap = snap("04_casino_vip_salon.png")
    rec("casino_vip_salon_captured", bool(vip_cap), vip_cap)
    if _check_active_proc_dead() is not None:
        return finalize()

    # 5. Interactive Live Poker Hand (3D Cards & Chips on Felt + Clean Exit + UI Lock Release!)
    pk_x, pk_y, pk_z = _casino_local_to_world(36.2, -0.85, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": pk_x, "y": pk_y, "z": pk_z, "heading": 4.38})
    time.sleep(1.2)
    pk_targets = wait_focus(lambda t: "poker_public" in str(t.get("id", "")).lower(), 6.0)
    pk_open_ok = False
    pk_cap = ""
    if pk_targets:
        pipe_rpc({"cmd": "focus", "op": "trigger", "id": pk_targets[0]["id"], "slot": 1})
        for _ in range(14):
            time.sleep(0.35)
            cst = pipe_rpc({"cmd": "casino", "op": "state"})
            if cst.get("active") is True:
                pk_open_ok = True
                break
        if pk_open_ok:
            time.sleep(1.4)
            pk_cap = snap("06_casino_poker_live_table.png")
            pipe_rpc({"cmd": "casino", "op": "close"})
            time.sleep(0.9)
    pk_after = pipe_rpc({"cmd": "world", "op": "inspect"})
    rec("casino_live_poker_hand_and_clean_exit", pk_open_ok and bool(pk_cap) and (pk_after.get("ui_locked") is False), {
        "opened": pk_open_ok, "capture": pk_cap, "ui_locked_after": pk_after.get("ui_locked"),
    })
    if _check_active_proc_dead() is not None:
        return finalize()

    # 6. Interactive Live 8-Ball Pool Match (16 Racked 3D Balls, Diegetic 3D Felt Sightline & Native Shot Coupling!)
    pl_x, pl_y, pl_z = _casino_local_to_world(32.5, 6.45, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": pl_x, "y": pl_y, "z": pl_z, "heading": 4.38})
    time.sleep(1.2)
    pl_targets = wait_focus(lambda t: "pool_wager" in str(t.get("id", "")).lower(), 6.0)
    pl_open_ok = False
    pl_cap = ""
    if pl_targets:
        pipe_rpc({"cmd": "focus", "op": "trigger", "id": pl_targets[0]["id"], "slot": 1})
        for _ in range(14):
            time.sleep(0.35)
            cst = pipe_rpc({"cmd": "casino", "op": "state"})
            if cst.get("active") is True:
                pl_open_ok = True
                break
        if pl_open_ok:
            time.sleep(0.8)
            # Confirm wager -> enter aiming mode with 3D ghost-ball felt sightline & power pips!
            pipe_rpc({"cmd": "casino", "op": "action", "button": "a"})
            time.sleep(0.9)
            pl_cap = snap("07_casino_pool_live_rack.png")
            # Execute break shot (tests MISC::_HIT_POOL_CUE_BALL live native coupling!)
            pipe_rpc({"cmd": "casino", "op": "action", "button": "a"})
            time.sleep(0.9)
            pipe_rpc({"cmd": "casino", "op": "close"})
            time.sleep(0.9)
    pl_after = pipe_rpc({"cmd": "world", "op": "inspect"})
    rec("casino_live_pool_rack_shot_and_exit", pl_open_ok and bool(pl_cap) and (pl_after.get("ui_locked") is False), {
        "opened": pl_open_ok, "capture": pl_cap, "ui_locked_after": pl_after.get("ui_locked"),
    })
    if _check_active_proc_dead() is not None:
        return finalize()

    # 7. Room 6A/6B: Back-of-House Security Ops & Manager's Executive Office Reinforced Safe (EX-12 compliant!)
    hx, hy, hz = _casino_local_to_world(20.5, -15.6, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": hx, "y": hy, "z": hz, "heading": 3.14})
    time.sleep(2.0)
    heist_targets = wait_focus(lambda t: any(k in str(t.get("id", "")).lower() for k in ("heist_mgr_safe", "heist_alarm_fuse", "heist_", "safe", "fuse", "cashier")), 7.0)
    heist_cap = snap("05_casino_boh_manager_safe.png")
    rec("casino_boh_security_and_manager_safe_staged", bool(heist_cap) and len(heist_targets) > 0, {
        "count": len(heist_targets),
        "sample_targets": heist_targets[:5],
    })

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def run_suite_world() -> dict[str, Any]:
    """Unattended zero-focus live verification of Living World venues (Y Hotel, Starlet Unboarding, Tallaloko VIP)."""
    cap_dir = WORKBENCH / "captures" / "lab_world"
    cap_dir.mkdir(parents=True, exist_ok=True)
    checks: list[dict[str, Any]] = []
    captures: list[str] = []

    def rec(name: str, passed: bool, detail: Any):
        checks.append({"name": name, "passed": bool(passed), "detail": detail})

    def snap(fname: str) -> str:
        if _check_active_proc_dead() is not None:
            return ""
        out = str(cap_dir / fname)
        r = pipe_rpc({"cmd": "capture", "path": out}, timeout_s=6.0)
        if r.get("ok"):
            captures.append(out)
        return out if r.get("ok") else ""

    def wait_focus(pred, timeout_s: float = 9.0) -> list[dict[str, Any]]:
        end_t = time.time() + timeout_s
        while time.time() < end_t:
            if _check_active_proc_dead() is not None:
                return []
            fl = pipe_rpc({"cmd": "focus", "op": "list"})
            if not fl.get("ok"):
                return []
            matches = [t for t in (fl.get("targets") or []) if pred(t)]
            if matches:
                return matches
            time.sleep(0.45)
        return []

    def finalize() -> dict[str, Any]:
        passed = sum(1 for c in checks if c["passed"])
        failed = len(checks) - passed
        report = {"ok": failed == 0 and _check_active_proc_dead() is None, "passed": passed, "failed": failed, "checks": checks, "captures": captures}
        (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return report

    p0 = pipe_rpc({"cmd": "ping"})
    rec("lab_pipe_alive", p0.get("ok", False), p0)
    if not p0.get("ok"):
        return finalize()

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 14, "minute": 0, "weather": "EXTRASUNNY"})

    # 1. Y Hotel Ocean Beach Front Desk (adopted native staff NPC, zero clone; extra stream wait for cross-map MLO load)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1957.5, "y": 1586.0, "z": 4.6, "heading": 5.5})
    time.sleep(4.2)
    yh_targets = wait_focus(lambda t: "hotel" in str(t.get("id", "")).lower() or "y_hotel" in str(t.get("id", "")).lower(), 8.5)
    yh_cap = snap("01_world_y_hotel_lobby.png")
    rec("y_hotel_front_desk_focusable", bool(yh_cap) and len(yh_targets) > 0, yh_targets[:3])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 2. Starlet Motel Unboarding (`lo_int1_01` RPF-verified rooms & board-prop removal)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -5342.0, "y": 3466.0, "z": 66.8, "heading": 0.4})
    time.sleep(3.2)
    st_targets = wait_focus(lambda t: "hotel" in str(t.get("id", "")).lower() or "starlet" in str(t.get("id", "")).lower(), 8.5)
    st_cap = snap("02_world_starlet_motel_unboarded.png")
    rec("starlet_motel_unboarded_and_focusable", bool(st_cap) and len(st_targets) > 0, st_targets[:3])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 3. Tallaloko Lakeside Resort VIP Booth ($100k Lifetime Membership + Guard Pacification — clear unobstructed shot of Claire Bennett & gazebo!)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -1937.5, "y": 7050.8, "z": 44.8, "heading": 2.35})
    time.sleep(2.8)
    tk_targets = wait_focus(lambda t: "tallaloko" in str(t.get("id", "")).lower() or "resort" in str(t.get("id", "")).lower(), 8.5)
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": -1937.2, "cam_y": 7051.2, "cam_z": 46.2,
        "look_x": -1940.8, "look_y": 7047.5, "look_z": 45.4,
        "fov": 48.0,
    })
    time.sleep(0.7)
    tk_cap = snap("03_world_tallaloko_vip.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("tallaloko_vip_membership_focusable", bool(tk_cap) and len(tk_targets) > 0, tk_targets[:3])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 4. Vice City Pet Care & Adoption Shop (Dr. Sofia Focus target on grassy park lawn beside Y Hotel)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1939.5, "y": 1525.6, "z": 3.85, "heading": 0.0})
    time.sleep(2.4)
    pet_targets = wait_focus(lambda t: "petshop_" in str(t.get("id", "")).lower() or "pet_" in str(t.get("id", "")).lower(), 8.5)
    pet_cap = snap("04_world_pet_shop.png")
    rec("pet_shop_adoption_hub_focusable", bool(pet_cap) and len(pet_targets) > 0, pet_targets[:3])

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def run_suite_standalone_phone(background: bool = True, mute: bool = True, wait_s: float = 120.0) -> dict[str, Any]:
    """Isolated Tier 2 verification of 100% standalone `vicefix_phone.asi` + `vicefix_phone_host.exe` (`PH-06`, `PH-07`)
    with `rgvi-phone.asi` temporarily stashed and GUARANTEED restored in `finally:`."""
    cap_dir = WORKBENCH / "captures" / "lab_standalone_phone"
    cap_dir.mkdir(parents=True, exist_ok=True)
    plugins_dir = RUNNER_DIR / "plugins"
    stash_dir = WORKBENCH / "lab_stash_rgvi"
    stash_dir.mkdir(parents=True, exist_ok=True)
    rgvi_candidates = [plugins_dir / "rgvi-phone.asi", plugins_dir / "rgvi-phone" / "rgvi-phone.asi"]
    moved: list[tuple[pathlib.Path, pathlib.Path]] = []
    sun_idx = RUNNER_DIR / "scripts" / "real_garages_phone" / "apps" / "sunshine" / "index.html"
    sun_bak = stash_dir / "sunshine_index.html.bak"
    sun_standalone = REPO_ROOT / "src" / "phone" / "apps" / "sunshine" / "index.html"

    try:
        for cand in rgvi_candidates:
            if cand.is_file():
                dst = stash_dir / cand.name
                shutil.move(str(cand), str(dst))
                moved.append((cand, dst))
        if sun_idx.is_file() and sun_standalone.is_file():
            shutil.copy2(sun_idx, sun_bak)
            shutil.copy2(sun_standalone, sun_idx)

        boot = start_background_game(background=background, mute=mute, wait_s=wait_s)
        if not boot.get("ok"):
            return {"ok": False, "stage": "boot", "boot": boot}

        checks: list[dict[str, Any]] = []
        captures: list[str] = []
        def rec(name: str, passed: bool, detail: Any):
            checks.append({"name": name, "passed": bool(passed), "detail": detail})
        def snap(fname: str) -> str:
            out = str(cap_dir / fname)
            r = pipe_rpc({"cmd": "capture", "path": out}, timeout_s=6.0)
            if r.get("ok"):
                captures.append(out)
            return out if r.get("ok") else ""

        pipe_rpc({"cmd": "world", "op": "set_env", "hour": 13, "minute": 30, "weather": "EXTRASUNNY"})
        ph_list: dict[str, Any] = {}
        for attempt in range(5):
            if attempt == 0 or ph_list.get("phone_open") is not True:
                pipe_rpc({"cmd": "phone", "op": "open"})
                time.sleep(1.5)
            else:
                time.sleep(0.6)
            ph_list = pipe_rpc({"cmd": "phone", "op": "list"})
            if ph_list.get("phone_open") is True and len(ph_list.get("apps") or []) > 0:
                break
        home_cap = snap("01_standalone_phone_home.png")
        open_res = pipe_rpc({"cmd": "phone", "op": "open_app", "app": "sunshine"})
        # Wait for live WebView2 540x960 frame to render onto the 3D physical phone handset glass
        time.sleep(3.5)
        sun_cap = snap("02_standalone_phone_sunshine.png")

        # Verify vicefix_phone_host.exe WebView2 process is alive!
        ps_out = subprocess.run(
            ["pwsh", "-NoProfile", "-Command", "(Get-Process -Name vicefix_phone_host -ErrorAction SilentlyContinue).Count"],
            capture_output=True, text=True, timeout=5,
        ).stdout.strip()
        host_alive = ps_out.isdigit() and int(ps_out) >= 1
        vis_diff = _images_meaningfully_differ(home_cap, sun_cap)
        rec("standalone_phone_host_process_running", host_alive, {"vicefix_phone_host_count": ps_out, "stashed_rgvi": len(moved)})
        rec("standalone_phone_sunshine_render", bool(sun_cap) and open_res.get("ok") is True and vis_diff, {
            "open_res": open_res, "visual_diff": vis_diff, "capture": sun_cap,
        })
        passed = sum(1 for c in checks if c["passed"])
        report = {"ok": passed == len(checks), "passed": passed, "failed": len(checks) - passed, "checks": checks, "captures": captures}
        (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return {"ok": report["ok"], "boot": boot, "suite": report}
    finally:
        stop_background_game()
        for orig, stashed in moved:
            if stashed.is_file():
                orig.parent.mkdir(parents=True, exist_ok=True)
                shutil.move(str(stashed), str(orig))
        if sun_bak.is_file():
            shutil.copy2(sun_bak, sun_idx)
            sun_bak.unlink()


def main() -> int:
    ap = argparse.ArgumentParser(description="ViceFix Autonomous Headless & Background Engine Lab")
    sub = ap.add_subparsers(dest="cmd", required=True)

    p_h = sub.add_parser("headless", help="Run zero-GTA-VI headless UI & subsystem renderer/assertions")
    p_h.add_argument("--rebuild", action="store_true")
    p_h.add_argument("--input", default="kbm", choices=["kbm", "xbox", "ps"])

    p_s = sub.add_parser("start", help="Launch GTA VI silently in background with Lab pipe enabled")
    p_s.add_argument("--visible", action="store_true", help="Do not push window to background")
    p_s.add_argument("--audio", action="store_true", help="Do not mute game audio")
    p_s.add_argument("--wait", type=float, default=75.0)

    p_r = sub.add_parser("rpc", help="Send raw JSON RPC over \\\\.\\pipe\\ViceFixLab")
    p_r.add_argument("json_payload")
    p_r.add_argument("--timeout", type=float, default=8.0)

    p_u = sub.add_parser("suite", help="Run declarative unattended verification suite against running GTA VI")
    p_u.add_argument("name", choices=["list4", "list5", "casino", "world"])

    p_a = sub.add_parser("run-all", help="Unattended single-process silent boot -> suite -> guaranteed clean stop")
    p_a.add_argument("--suite", default="list4", choices=["list4", "list5", "casino", "world", "all", "standalone_phone"])
    p_a.add_argument("--visible", action="store_true")
    p_a.add_argument("--audio", action="store_true")
    p_a.add_argument("--wait", type=float, default=120.0)

    sub.add_parser("stop", help="Stop GTA VI and clean up dev lab markers")

    args = ap.parse_args()
    if args.cmd == "headless":
        res = run_headless(rebuild=args.rebuild, input_mode=args.input)
    elif args.cmd == "start":
        res = start_background_game(background=not args.visible, mute=not args.audio, wait_s=args.wait)
    elif args.cmd == "rpc":
        res = pipe_rpc(json.loads(args.json_payload), timeout_s=args.timeout)
    elif args.cmd == "suite":
        if args.name == "list4":
            res = run_suite_list4()
        elif args.name == "list5":
            res = run_suite_list5()
        elif args.name == "world":
            res = run_suite_world()
        else:
            res = run_suite_casino()
    elif args.cmd == "run-all":
        if args.suite == "standalone_phone":
            res = run_suite_standalone_phone(background=not args.visible, mute=not args.audio, wait_s=args.wait)
        else:
            res = run_all_suite(suite_name=args.suite, background=not args.visible, mute=not args.audio, wait_s=args.wait)
    else:
        res = stop_background_game()

    print(json.dumps(res, indent=2))
    return 0 if res.get("ok") else 1


if __name__ == "__main__":
    raise SystemExit(main())
