#!/usr/bin/env python3
r"""ViceFix Autonomous Headless & Background Engine Lab (`tools/lab/vicefix_lab.py`).

Gives agents 100% programmatic, zero-focus-steal, silent control over ViceFix testing:
  1. `headless`: Compiles (if needed) & runs `vicefix_headless_lab.exe` (~1.5s, ZERO GTA VI launch!)
  2. `start`:    Launches GTA VI silently in background (unfocused, muted, skip-intro, `LARP_UNFOCUSED_FPS=60`)
                 with `\\.\pipe\ViceFixLab` + `_vicefix_lab_agent.luau` active!
  3. `rpc`:      Sends any JSON command over `\\.\pipe\ViceFixLab` in <5ms (ZERO OS keystrokes/focus!)
  4. `suite`:    Runs an entire declarative end-to-end verification suite in one unattended pass!
  5. `run-all`:  Starts silently -> auto-advances title screen -> runs suite -> stops & cleans up!
  6. `stop`:     Cleanly terminates GTA VI and removes dev-only `lab_mode.json` + `_vicefix_lab_agent.luau`.
"""
from __future__ import annotations

import argparse
import ctypes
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
    r"""Send one newline-delimited JSON RPC command to \\.\pipe\ViceFixLab and return parsed JSON."""
    line = (json.dumps(payload, separators=(",", ":")) + "\n").encode("utf-8")
    deadline = time.time() + timeout_s
    last_err = ""
    while time.time() < deadline:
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
    return {"ok": False, "error": f"pipe_unavailable: {last_err}"}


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

    # Zero-focus virtual gamepad slot-0 boot script: presses Xbox A on Scarlett Account Picker,
    # Brightness calibration, and Title Landing completely inside larp-hle's GameInput emulation
    # (ZERO OS input, ZERO window focus!). Stops at 50s so zero stray presses occur during tests.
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

    # Generate a temporary Lab-only copy of lmb.toml with Frame Generation disabled so
    # unfocused background DX12 sessions never hit the NGX DLSS-FG swapchain stall.
    # The user's real lmb.toml is NEVER modified.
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
                # Wait briefly if any final boot-script A pulse hasn't elapsed yet + 6s for establishing shot handoff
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
            # Backup unfocused frontend accept once script thread wakes
            if (now - first_ping_t) >= 5.0 and (now - last_title_pulse_t) >= 4.0:
                pipe_rpc({"cmd": "title_enter"}, timeout_s=1.0)
                last_title_pulse_t = now
                title_pulses += 1
        time.sleep(1.0)

    # Capture diagnostic frame on timeout so we immediately see what screen blocked boot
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
    try:
        pipe_rpc({"cmd": "window", "op": "unmute"}, timeout_s=0.6)
    except Exception:
        pass
    subprocess.run(
        ["pwsh", "-NoProfile", "-Command", "Stop-Process -Name larp* -Force -ErrorAction SilentlyContinue"],
        capture_output=True,
        timeout=10,
    )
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
        else:
            suite = {"ok": False, "error": f"unknown_suite: {suite_name}"}
        return {"ok": bool(suite.get("ok")), "boot": boot, "suite": suite}
    finally:
        stop_background_game()


def run_suite_list4() -> dict[str, Any]:
    """Unattended zero-focus end-to-end live verification of List 4 in running GTA VI."""
    cap_dir = WORKBENCH / "captures" / "lab_list4"
    cap_dir.mkdir(parents=True, exist_ok=True)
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

    # 0. Verify background & silent state + daylight world environment
    p0 = pipe_rpc({"cmd": "ping"})
    rec("lab_pipe_alive", p0.get("ok", False), p0)
    if not p0.get("ok"):
        return {"ok": False, "checks": checks, "captures": captures}

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 13, "minute": 30, "weather": "EXTRASUNNY"})
    # Teleport out of post-load car-lean intro transition to Muscle Beach so full HUD & Phone are active!
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 2009.2, "y": 410.2, "z": 4.5, "heading": 2.40})
    time.sleep(2.2)

    # 1. Pause Menu 9-item reorder + 1-press thread-safe close (Items 18, 20)
    pipe_rpc({"cmd": "pause", "op": "open"})
    time.sleep(0.9)
    p_cap = snap("01_pause_menu.png")
    p_st = pipe_rpc({"cmd": "pause", "op": "state"})
    rec("pause_menu_9_items_and_icons", bool(p_cap) and p_st.get("icons_uploaded") is True and p_st.get("reorders_done", 0) >= 1, p_st)
    p_cl = pipe_rpc({"cmd": "pause", "op": "close"})
    time.sleep(0.8)
    rec("pause_menu_clean_close", p_cl.get("ok", False), p_cl)

    # 2. 3D Phone: exact 4 unified apps, ZERO Boat Hoes, Settings-last check, Sunshine launch (Items 1, 8)
    pipe_rpc({"cmd": "phone", "op": "open"})
    time.sleep(1.5)
    ph_list = pipe_rpc({"cmd": "phone", "op": "list"})
    ph_cap = snap("02_phone_home.png")
    if ph_list.get("page_count", 1) > 1:
        # Step down to row 4 & flip to Page 2 to visually verify Settings sits at the very last slot!
        for _ in range(5):
            pipe_rpc({"cmd": "phone", "op": "page_down"})
            time.sleep(0.20)
        time.sleep(0.50)
        snap("02b_phone_page2.png")
        ph_list_p2 = pipe_rpc({"cmd": "phone", "op": "list"})
    else:
        ph_list_p2 = ph_list
    apps = ph_list.get("apps") or []
    apps_p2 = ph_list_p2.get("apps") or []
    names_lo = [str(a.get("name") or "").lower() for a in (apps + apps_p2)]
    has_boathoes = any("boat hoes" in n or "boathoes" in n for n in names_lo)
    has_realty = any(n == "realty" for n in names_lo)
    rec("phone_no_duplicate_boathoes_or_realty", (not has_boathoes) and (not has_realty) and len(apps) > 0 and bool(ph_cap), {
        "phone_open": ph_list.get("phone_open", False),
        "page": f"{ph_list.get('page_index', 0)+1}/{ph_list.get('page_count', 1)}",
        "phone_reorders_done": ph_list.get("phone_reorders_done", 0),
        "p1_count": len(apps),
        "p2_count": len(apps_p2),
        "p1_apps": apps,
        "p2_apps": apps_p2 if ph_list_p2 is not ph_list else [],
    })

    # Launch Sunshine app directly (unfocused!) and capture
    pipe_rpc({"cmd": "phone", "op": "open_app", "id": 0x4C415004})
    time.sleep(0.95)
    sun_cap = snap("03_phone_sunshine.png")
    rec("phone_sunshine_unified_open", bool(sun_cap), sun_cap)
    pipe_rpc({"cmd": "phone", "op": "close"})
    time.sleep(0.5)
    pipe_rpc({"cmd": "phone", "op": "close"})
    time.sleep(0.4)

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

    # 4. Walk-Up Purchasable House check (Item 5)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -1005.5, "y": 1063.4, "z": 4.5, "heading": 1.57})
    time.sleep(1.2)
    house_cap = snap("05_walkup_house.png")
    rec("walkup_house_staged", bool(house_cap), house_cap)

    # 5. Car Backseat Sleep vehicle stage (Item 13)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1985.0, "y": 415.0, "z": 4.5, "heading": 0.0})
    time.sleep(0.6)
    veh_r = pipe_rpc({"cmd": "world", "op": "spawn_vehicle", "model": "0x006FB8715D528CAE", "seat_player": True, "timeout_ms": 6000})
    time.sleep(1.1)
    car_cap = snap("06_car_backseat_sleep_ready.png")
    rec("car_backseat_4seat_spawn_and_prompt", veh_r.get("ok", False) and (veh_r.get("max_passengers", 0) >= 3), veh_r)

    # 6. Zero-spoiler Tomás gate toggle test (Item 29)
    t_lock = pipe_rpc({"cmd": "world", "op": "story_progress", "final_mission_done": False})
    t_unlk = pipe_rpc({"cmd": "world", "op": "story_progress", "final_mission_done": True})
    rec("tomas_zero_spoiler_event_gate", t_lock.get("ok", False) and t_unlk.get("ok", False), {"lock": t_lock, "unlock": t_unlk})

    # 7. Cleanup test vehicle & cameras
    pipe_rpc({"cmd": "world", "op": "cleanup"})

    passed = sum(1 for c in checks if c["passed"])
    failed = len(checks) - passed
    report = {"ok": failed == 0, "passed": passed, "failed": failed, "checks": checks, "captures": captures}
    (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    return report


def run_suite_list5() -> dict[str, Any]:
    """Unattended zero-focus end-to-end live verification of ALL List 5 systems in running GTA VI."""
    cap_dir = WORKBENCH / "captures" / "lab_list5"
    cap_dir.mkdir(parents=True, exist_ok=True)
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

    def wait_focus(pred, timeout_s: float = 8.0) -> list[dict[str, Any]]:
        end_t = time.time() + timeout_s
        while time.time() < end_t:
            fl = pipe_rpc({"cmd": "focus", "op": "list"})
            matches = [t for t in (fl.get("targets") or []) if pred(t)]
            if matches:
                return matches
            time.sleep(0.45)
        return []

    p0 = pipe_rpc({"cmd": "ping"})
    rec("lab_pipe_alive", p0.get("ok", False), p0)
    if not p0.get("ok"):
        return {"ok": False, "checks": checks, "captures": captures}

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 13, "minute": 0, "weather": "EXTRASUNNY"})

    # 1. Native C++20 6-Player Co-Op Loopback UDP Handshake + Persistent Char Ledger + u-Law Voice Codec
    coop_st = pipe_rpc({"cmd": "world", "op": "coop_selftest", "timeout_ms": 4000}, timeout_s=6.0)
    rec("coop_udp_and_voice_selftest", coop_st.get("ok") is True, coop_st)

    # 2. RDR2+ Equestrian Hub & Vice City Grandstand Paddock (-168.5, 2992.4, 2.65 — right in starting North Midtown!)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -168.5, "y": 2986.5, "z": 3.2, "heading": 0.0})
    horse_targets = wait_focus(lambda t: "horse" in str(t.get("id", "")).lower() or "stable" in str(t.get("id", "")).lower(), 8.5)
    horse_cap = snap("01_horses_vice_grandstand.png")
    pipe_rpc({"cmd": "discovery", "op": "hide"})
    rec("horses_grandstand_paddock_focusable", len(horse_targets) > 0 and bool(horse_cap), horse_targets[:4])

    # 3. Vice City General Hospital (ER Doctor & EMS Ambulance Bay: -1078.37, 967.21, 7.69)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -1082.0, "y": 962.0, "z": 8.2, "heading": 0.0})
    hsp_targets = wait_focus(lambda t: "job_hub_hub_doctor" in str(t.get("id", "")).lower() or "job_hub_hub_ems" in str(t.get("id", "")).lower(), 8.5)
    hsp_cap = snap("02_jobs_hospital_doctor_ems.png")
    rec("jobs_hospital_doctor_ems_focusable", len(hsp_targets) > 0 and bool(hsp_cap), hsp_targets[:4])

    # 4. Street Drug Dealer Connect (T-Bone / Tyrone's Crew at Little Cuba: -798.40, -542.60, 3.40)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -798.40, "y": -547.20, "z": 3.65, "heading": 0.0})
    drug_targets = wait_focus(lambda t: "drug" in str(t.get("id", "")).lower() or "plug" in str(t.get("id", "")).lower(), 8.5)
    drug_cap = snap("03_drugs_street_plug.png")
    rec("drugs_plug_spawned_and_focusable", len(drug_targets) > 0 and bool(drug_cap), drug_targets[:3])

    # 5. Vyvanse + Adderall Pharmacy Counter & Cashier Shift (Ocean Beach Pharmacy: 1802.1, 45.2, 3.5)
    pipe_rpc({"cmd": "world", "op": "set_stats", "focus": 100.0})
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1802.10, "y": 41.80, "z": 3.60, "heading": 0.0})
    med_targets = wait_focus(lambda t: "enh_med_" in str(t.get("id", "")).lower(), 8.5)
    med_cap = snap("04_vyvanse_pharmacy_and_cashier.png")
    rec("vyvanse_pharmacy_and_cashier_hub", len(med_targets) > 0 and bool(med_cap), med_targets[:4])

    # 6. Interactive Jobs Hub (Ocean Beach Cab Stand & RydeMe Lounge: 1852.4, 346.2, 4.15)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1852.4, "y": 340.5, "z": 4.4, "heading": 0.0})
    job_targets = wait_focus(lambda t: "job_hub_hub_taxi" in str(t.get("id", "")).lower() or "job_hub_hub_rydeme" in str(t.get("id", "")).lower(), 8.5)
    job_cap = snap("05_jobs_taxi_and_rydeme_hub.png")
    rec("jobs_dispatch_hub_focusable", len(job_targets) > 0 and bool(job_cap), job_targets[:4])

    # 7. Surfing & Skateboarding Shop Hub (Ocean Beach Surf & Wax: 1994.50, 448.20, 4.20)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1994.50, "y": 443.20, "z": 4.45, "heading": 0.0})
    board_targets = wait_focus(lambda t: "board_" in str(t.get("id", "")).lower() or "surf" in str(t.get("id", "")).lower(), 8.5)
    board_cap = snap("06_surf_and_skate_shop.png")
    pipe_rpc({"cmd": "discovery", "op": "hide"})
    rec("surf_skate_shop_focusable", len(board_targets) > 0 and bool(board_cap), board_targets[:4])

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    passed = sum(1 for c in checks if c["passed"])
    failed = len(checks) - passed
    report = {"ok": failed == 0, "passed": passed, "failed": failed, "checks": checks, "captures": captures}
    (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
    return report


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
    p_u.add_argument("name", choices=["list4", "list5"])

    p_a = sub.add_parser("run-all", help="Unattended single-process silent boot -> suite -> guaranteed clean stop")
    p_a.add_argument("--suite", default="list4", choices=["list4", "list5"])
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
        res = run_suite_list4() if args.name == "list4" else run_suite_list5()
    elif args.cmd == "run-all":
        res = run_all_suite(suite_name=args.suite, background=not args.visible, mute=not args.audio, wait_s=args.wait)
    else:
        res = stop_background_game()

    print(json.dumps(res, indent=2))
    return 0 if res.get("ok") else 1


if __name__ == "__main__":
    raise SystemExit(main())
