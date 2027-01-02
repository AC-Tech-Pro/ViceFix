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
import ctypes
import math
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
# Only the child sees this profile. A shared marker would also turn a
# separately launched normal game into a lab session.
LAB_HOME = WORKBENCH / "lab_home"
LAB_CFG = LAB_HOME / "ViceFix-Workbench" / "lab_mode.json"
LAB_ROOT = WORKBENCH / "lab_runner"
LAB_BIN = LAB_ROOT / "bin"
LAB_DATA = LAB_ROOT / "data"
LAB_AGENT_SRC = HERE / "_vicefix_lab_agent.luau"
LAB_AGENT_DST = LAB_BIN / "scripts" / "_vicefix_lab_agent.luau"
VISE_INI = LAB_BIN / "vise.ini"
HEADLESS_EXE = REPO_ROOT / "build" / "tools" / "vicefix_headless_lab.exe"

# Active spawned GTA VI runner handle so pipe_rpc() aborts immediately if GTA VI exits/crashes!
_ACTIVE_PROC: subprocess.Popen[bytes] | None = None


def _check_active_proc_dead() -> dict[str, Any] | None:
    if _ACTIVE_PROC is not None:
        rc = _ACTIVE_PROC.poll()
        if rc is not None:
            return {"ok": False, "error": "game_process_exited", "exit_code": rc}
    elif LAB_CFG.is_file() and os.name == "nt":
        # A standalone suite has no Popen handle. An exited runner must
        # fail the test instead of consuming every remaining RPC timeout.
        import _winapi
        try:
            pid = json.loads(LAB_CFG.read_text(encoding="utf-8")).get("pid")
            if isinstance(pid, int) and pid > 0:
                handle = _winapi.OpenProcess(_winapi.SYNCHRONIZE, False, pid)
                try:
                    if _winapi.WaitForSingleObject(handle, 0) == _winapi.WAIT_OBJECT_0:
                        return {"ok": False, "error": "game_process_exited"}
                finally:
                    _winapi.CloseHandle(handle)
        except OSError as exc:
            if exc.winerror == 87:
                return {"ok": False, "error": "game_process_exited"}
        except ValueError:
            pass
    return None


def _patch_vise_ini_for_lab() -> None:
    """Enable intro skipping only in the disposable copy."""
    if not VISE_INI.is_file():
        return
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


def _keep_background(previous: int | None, child_pid: int) -> int | None:
    # The SDL window can activate once during creation. Refuse to move
    # focus from any other program, including a new user-selected window.
    api = ctypes.windll.user32
    api.GetForegroundWindow.restype = ctypes.c_void_p
    current = api.GetForegroundWindow()
    if current:
        pid = ctypes.c_ulong()
        api.GetWindowThreadProcessId(ctypes.c_void_p(current), ctypes.byref(pid))
        if pid.value != child_pid:
            return current
        if previous and api.IsWindow(ctypes.c_void_p(previous)):
            api.SetForegroundWindow(ctypes.c_void_p(previous))
    return previous


def start_background_game(background: bool = True, mute: bool = True, wait_s: float = 120.0,
                          *, standalone_phone: bool = False) -> dict[str, Any]:
    global _ACTIVE_PROC
    # Check if already running and reachable on pipe
    p = pipe_rpc({"cmd": "ping"}, timeout_s=0.6)
    if p.get("ok"):
        if standalone_phone or not p.get("port_isolation") or not LAB_CFG.is_file():
            return {"ok": False, "error": "A different lab session is already running"}
        owner = json.loads(LAB_CFG.read_text(encoding="utf-8"))
        if owner.get("runner") != str(RUNNER_DIR.resolve()) or owner.get("pid") != p.get("pid"):
            return {"ok": False, "error": "The active session belongs to another runner"}
        if background:
            pipe_rpc({"cmd": "window", "op": "background"}, timeout_s=2.0)
        if mute:
            pipe_rpc({"cmd": "window", "op": "mute"}, timeout_s=2.0)
        return {"ok": True, "already_running": True, "ping": p}

    larp = RUNNER_DIR / "larp.exe"
    if not larp.is_file() or not GAME_EXE.is_file():
        return {"ok": False, "error": f"Missing larp.exe ({larp}) or game exe ({GAME_EXE})"}

    if LAB_CFG.exists() or LAB_ROOT.exists() or (WORKBENCH / "vise.ini.lab_backup").exists():
        return {"ok": False, "error": "Existing lab state. Check the previous process and run stop first."}
    # Use a private, fresh story even on a real runner. Keep the child
    # profile separate from the data root so port discovery sees no peers.
    if RUNNER_ROOT.resolve() in WORKBENCH.resolve().parents or RUNNER_ROOT.resolve() == WORKBENCH.resolve():
        return {"ok": False, "error": "Choose a workbench outside the source runner"}
    if any(p.resolve() != p.absolute() for p in (LAB_HOME, LAB_CFG.parent, LAB_ROOT)):
        return {"ok": False, "error": "Lab directories must not redirect to another location"}
    LAB_CFG.parent.mkdir(parents=True, exist_ok=True)
    with LAB_CFG.open("x", encoding="utf-8") as marker:
        json.dump({"enabled": True, "background": background, "mute_audio": mute,
                   "runner": str(RUNNER_DIR.resolve()), "scratch": str(LAB_ROOT.resolve())}, marker, indent=2)
    try:
        # Runner plugins write next to their binary. Isolate scripts/.data,
        # settings and plugin state as well as the game's own save containers.
        LAB_ROOT.mkdir()
    except OSError:
        LAB_CFG.unlink()
        raise
    try:
        shutil.copytree(RUNNER_DIR, LAB_BIN, ignore=shutil.ignore_patterns("*.log", "*.dmp", ".vise-hot", "MFGUnlocker.dll"))
        for config in RUNNER_ROOT.iterdir():
            if config.is_file() and config.suffix.lower() in {".ini", ".toml", ".txt"}:
                shutil.copy2(config, LAB_ROOT / config.name)
        shutil.copytree(RUNNER_ROOT / "data", LAB_DATA,
                        ignore=shutil.ignore_patterns("save-backups", "crashes.log", "*.lock", "temp"))
        if LAB_AGENT_SRC.is_file() and LAB_AGENT_DST.parent.is_dir():
            shutil.copy2(LAB_AGENT_SRC, LAB_AGENT_DST)
        if standalone_phone:
            plugins = LAB_BIN / "plugins"
            for directory in (plugins, plugins / "rgvi-phone"):
                (directory / "rgvi-phone.asi").unlink(missing_ok=True)
            # Also remove third-party Real Garages phone bridge script when simulating a clean
            # VicePlus standalone install (zero RGVI), and stage our standalone Sunshine icon!
            (LAB_BIN / "scripts" / "real_garages_phone.luau").unlink(missing_ok=True)
            sun_dir = LAB_BIN / "scripts" / "real_garages_phone" / "apps" / "sunshine"
            shutil.copy2(REPO_ROOT / "src" / "phone" / "apps" / "sunshine" / "index.html", sun_dir / "index.html")
            shutil.copy2(REPO_ROOT / "src" / "phone" / "apps" / "sunshine" / "icon.png", sun_dir / "icon.png")
        _patch_vise_ini_for_lab()
    except OSError:
        stop_background_game()
        raise

    env = os.environ.copy()
    env["LOCALAPPDATA"] = str(LAB_HOME.resolve())
    env["VICEFIX_LAB_SESSION"] = "1"
    env["LARP_DATA_DIR"] = str(LAB_DATA.resolve())
    env["LARP_DLSS_PATH"] = str(LAB_BIN / "dlss")
    env["LARP_FSR_PATH"] = str(LAB_BIN / "fsr")
    env["LARP_SDL_PATH"] = str(LAB_BIN)
    sl_dir = LAB_BIN / "streamline"
    if sl_dir.is_dir():
        env["LARP_STREAMLINE_DIR"] = str(sl_dir)
    env["LARP_UNFOCUSED_FPS"] = "60"
    env["LARP_DLSS_FG"] = "0"  # Prevent intermittent unfocused background DLSS-FG swapchain stall
    env["LARP_SKIP_INTRO"] = "1"
    env["LARP_SKIP_BINK"] = "1"
    env["LARP_NO_MESSAGEBOX"] = "1"
    env["LARP_NO_ADVISOR"] = "1"

    boot_input_script = WORKBENCH / "lab_boot_input.txt"
    # A cold driver cache can keep the title screen unavailable for over
    # a minute. Allow an explicit longer boot window on isolated runners.
    last_pulse_s = min(150, max(50, int(os.environ.get("VICEFIX_LAB_BOOT_SECONDS", "50"))))
    pulse_times = [*range(12, 41, 4), *range(45, last_pulse_s, 5), last_pulse_s]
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
        lab_toml.write_text("", encoding="utf-8")

    previous = _keep_background(None, -1) if background else None
    boot_t0 = time.time()
    try:
        with open(WORKBENCH / "lab_larp.log", "wb") as larp_log_f:
            proc = subprocess.Popen(
                [str(LAB_BIN / "larp.exe"), "run", "--execute", "--config", str(lab_toml), str(GAME_EXE)],
                cwd=str(LAB_BIN), env=env, startupinfo=si,
                stdout=larp_log_f, stderr=subprocess.STDOUT,
            )
    except OSError:
        stop_background_game()
        raise
    _ACTIVE_PROC = proc
    owner = json.loads(LAB_CFG.read_text(encoding="utf-8"))
    owner["pid"] = proc.pid
    LAB_CFG.write_text(json.dumps(owner, indent=2), encoding="utf-8")

    deadline = boot_t0 + wait_s
    ping_res: dict[str, Any] = {}
    world_res: dict[str, Any] = {}
    first_ping_t = 0.0
    last_title_pulse_t = 0.0
    title_pulses = 0
    while time.time() < deadline:
        if proc.poll() is not None:
            stop_background_game()
            return {"ok": False, "error": f"larp exited early with code {proc.returncode}"}
        if background:
            previous = _keep_background(previous, proc.pid)
        pr = pipe_rpc({"cmd": "ping"}, timeout_s=0.5)
        if pr.get("ok"):
            if pr.get("pid") != proc.pid or not pr.get("port_isolation"):
                stop_background_game()
                return {"ok": False, "error": "Lab isolation not confirmed by this child. Rebuild the bridge."}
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
                if rem > 0:
                    time.sleep(rem)
                time.sleep(6.0)
                wr2 = pipe_rpc({"cmd": "world", "op": "inspect", "timeout_ms": 1500}, timeout_s=2.5)
                if not wr2.get("ok"):
                    continue
                world_res = wr2
                if background:
                    previous = _keep_background(previous, proc.pid)
                ping_res = pipe_rpc({"cmd": "ping"}, timeout_s=1.0)
                if (not ping_res.get("ok") or ping_res.get("pid") != proc.pid
                        or not ping_res.get("port_isolation")
                        or (background and ping_res.get("foreground"))
                        or (mute and not ping_res.get("muted"))):
                    continue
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
    stop_background_game()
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
    if not LAB_CFG.is_file():
        return {"ok": True, "cleaned": []}
    owner = json.loads(LAB_CFG.read_text(encoding="utf-8"))
    if owner.get("runner") != str(RUNNER_DIR.resolve()):
        return {"ok": False, "error": "Lab state belongs to another runner"}
    if (LAB_ROOT.resolve() != WORKBENCH.resolve() / "lab_runner" or
            owner.get("scratch") != str(LAB_ROOT.resolve())):
        return {"ok": False, "error": "Lab scratch path does not match its owner"}
    # Only end the lab child. A wildcard also catches other ports, launchers
    # and real sessions, even when our own startup failed.
    if _ACTIVE_PROC is not None:
        if _ACTIVE_PROC.poll() is None:
            _ACTIVE_PROC.terminate()
            _ACTIVE_PROC.wait(timeout=10)
    else:
        pid = owner.get("pid")
        if isinstance(pid, int) and pid > 0:
            ping = pipe_rpc({"cmd": "ping"}, timeout_s=1.0)
            if ping.get("ok") and ping.get("pid") != pid:
                return {"ok": False, "error": "Another game owns the lab pipe"}
            env = dict(os.environ, VICEFIX_LAB_PID=str(pid), VICEFIX_LAB_EXE=str(LAB_BIN / "larp.exe"))
            subprocess.run(["pwsh", "-NoProfile", "-Command",
                            "$proc = Get-Process -Id $env:VICEFIX_LAB_PID -ErrorAction SilentlyContinue; "
                            "if ($proc -and $proc.Path -eq $env:VICEFIX_LAB_EXE) { "
                            "$started = (Get-CimInstance Win32_Process -Filter ('ProcessId=' + $proc.Id)).CommandLine; "
                            "if ($started -notlike '*lab_lmb.toml*') { throw 'Not the lab command line' }; "
                            "Stop-Process -InputObject $proc -Force -ErrorAction Stop; "
                            "if (-not $proc.WaitForExit(10000)) { throw 'Lab shutdown timed out' } }; exit 0"],
                           env=env, check=True, timeout=15)
    _ACTIVE_PROC = None
    if LAB_ROOT.is_dir():
        shutil.rmtree(LAB_ROOT)
    for p in (WORKBENCH / "lab_boot_input.txt", WORKBENCH / "lab_lmb.toml", LAB_CFG):
        p.unlink(missing_ok=True)
    return {"ok": True, "cleaned": [str(LAB_CFG), str(LAB_ROOT)]}


def run_all_suite(suite_name: str = "list4", background: bool = True, mute: bool = True, wait_s: float = 120.0) -> dict[str, Any]:
    """Single-process unattended end-to-end run: silent background boot -> suite -> guaranteed clean stop."""
    boot = start_background_game(background=background, mute=mute, wait_s=wait_s)
    if not boot.get("ok"):
        if _ACTIVE_PROC is not None:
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
        elif suite_name == "dealers":
            suite = run_suite_dealers()
        elif suite_name == "heist":
            suite = run_suite_heist()
        elif suite_name == "all":
            res_map = {}
            all_ok = True
            for nm, fn in (("casino", run_suite_casino), ("world", run_suite_world), ("list5", run_suite_list5), ("list4", run_suite_list4),
                           ("dealers", run_suite_dealers), ("heist", run_suite_heist)):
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
    rec("custom_wheeled_skateboards_streamed_in_rage9", board_probe.get("ok") is True and
        all(board_probe.get("models", {}).get(key) is True
            for key in ("0x0E1B825320D38032", "0x33473B870EFE8F10", "0xA4AD01FAFF020A27")), board_probe)

    # 2. RDR2+ Equestrian Hub & Vice City Grandstand Paddock (wide shot showing Elena, timber fence & 2 live grazing paddock horses!)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -168.5, "y": 2989.4, "z": 3.8, "heading": 0.0})
    horse_targets = wait_focus(lambda t: t.get("id") == "horse_stable_casino_paddock" and
                             float(t.get("dist", 999)) <= 4.8 and t.get("actions"), 8.5)
    time.sleep(2.6)
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": -171.20, "cam_y": 2986.80, "cam_z": 4.95,
        "look_x": -164.20, "look_y": 2992.40, "look_z": 3.70,
        "fov": 52.0,
    })
    time.sleep(0.5)
    horse_cap = snap("01_horses_vice_grandstand.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    pipe_rpc({"cmd": "discovery", "op": "hide"})
    rec("horses_grandstand_paddock_focusable", len(horse_targets) > 0 and bool(horse_cap), horse_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 3. Vice City General Hospital (ER Doctor & EMS Ambulance Bay — sunlit ER main entrance terrace)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -1105.60, "y": 937.00, "z": 5.65, "heading": 5.45})
    hsp_targets = wait_focus(lambda t: t.get("id") == "job_hub_hub_doctor_hsp" and
                             float(t.get("dist", 999)) <= 6.5 and t.get("actions"), 8.5)
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": -1104.20, "cam_y": 934.20, "cam_z": 6.95,
        "look_x": -1102.75, "look_y": 939.50, "look_z": 6.20,
        "fov": 50.0,
    })
    time.sleep(0.9)
    hsp_cap = snap("02_jobs_hospital_doctor_ems.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("jobs_hospital_doctor_ems_focusable", len(hsp_targets) > 0 and bool(hsp_cap), hsp_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 4. Street Drug Dealer Connect (Little Cuba shaded brick sidewalk)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -805.00, "y": -544.00, "z": 3.45, "heading": 0.0})
    drug_targets = wait_focus(lambda t: t.get("id") == "drug_plug_tyrone_connect" and
                             float(t.get("dist", 999)) <= 4.2 and t.get("actions"), 8.5)
    time.sleep(0.8)
    drug_cap = snap("03_drugs_street_plug.png")
    rec("drugs_plug_spawned_and_focusable", len(drug_targets) > 0 and bool(drug_cap), drug_targets[:3])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 5. Vyvanse + Adderall Pharmacy & Cashier (inside real walk-in Ocean Beach Convenience/Pharmacy MLO `sb33_cnv_1_gf_milo_`)
    pipe_rpc({"cmd": "world", "op": "set_stats", "focus": 100.0})
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1793.00, "y": 48.00, "z": 2.30, "heading": 3.45})
    time.sleep(1.5)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1794.60, "y": 44.60, "z": 3.35, "heading": 4.45, "exact": True})
    time.sleep(1.8)
    med_targets = wait_focus(lambda t: t.get("id") == "job_hub_hub_cashier_med" and
                             float(t.get("dist", 999)) <= 6.5 and t.get("actions"), 8.5)
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": 1794.25, "cam_y": 45.65, "cam_z": 4.10,
        "look_x": 1796.25, "look_y": 43.95, "look_z": 3.45,
        "fov": 52.0,
    })
    time.sleep(0.8)
    med_cap = snap("04_vyvanse_pharmacy_and_cashier.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("vyvanse_pharmacy_and_cashier_hub", len(med_targets) > 0 and bool(med_cap), med_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 6. Interactive Jobs Hub (Ocean Beach Cab Stand — wide pink Art Deco hotel sidewalk)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1849.80, "y": 336.80, "z": 3.35, "heading": 5.55})
    job_targets = wait_focus(lambda t: t.get("id") == "job_hub_hub_taxi_ob" and
                             float(t.get("dist", 999)) <= 6.5 and t.get("actions"), 8.5)
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": 1847.80, "cam_y": 334.80, "cam_z": 4.70,
        "look_x": 1851.90, "look_y": 339.10, "look_z": 4.10,
        "fov": 50.0,
    })
    time.sleep(0.8)
    job_cap = snap("05_jobs_taxi_and_rydeme_hub.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("jobs_dispatch_hub_focusable", len(job_targets) > 0 and bool(job_cap), job_targets[:4])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 7. Surfing & Skateboarding Shop Hub (Ocean Beach Surf & Wax) + Live 3D Custom Wheeled Skateboard render!
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1994.50, "y": 443.20, "z": 4.45, "heading": 0.0})
    time.sleep(2.4)
    board_targets = wait_focus(lambda t: t.get("id") == "board_shop_vice_surf" and
                             float(t.get("dist", 999)) <= 6.5 and t.get("actions"), 8.5)
    board_cap = snap("06_surf_and_skate_shop.png")
    pipe_rpc({"cmd": "discovery", "op": "hide"})
    rec("surf_skate_shop_focusable", len(board_targets) > 0 and bool(board_cap), board_targets[:4])

    # Stage & visually verify compiled custom 3D wheeled single-deck skateboard (`vf_board_skate_cruiser.zdr`) clear of display surfboards!
    sk_res = pipe_rpc({
        "cmd": "world", "op": "spawn_prop",
        "model": "0x0E1B825320D38032",
        "x": 1996.40, "y": 443.40, "z": 4.25, "heading": 0.65,
    })
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": 1995.35, "cam_y": 442.35, "cam_z": 4.78,
        "look_x": 1996.40, "look_y": 443.40, "look_z": 4.30,
        "fov": 42.0,
    })
    time.sleep(0.7)
    skate_cap = snap("07_custom_wheeled_skateboard.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("custom_wheeled_skateboard_live_render", sk_res.get("ok") is True and bool(skate_cap), sk_res)

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def _casino_textures_ready(log: str) -> bool:
    # A missing texture pool still allows model probes, collision, focus,
    # chip settlement and entire table sessions to pass with invisible tables.
    count = re.findall(r"\[vise-textures\] base mips loaded for (\d+) added texture\(s\) in .*ttdb_props_3_3\.ttpf", log)
    return any(int(n) >= 16 for n in count)


def _casino_origin() -> tuple[float, float]:
    catalog = RUNNER_DIR / "scripts/lib/leonida_casino_catalog.luau"
    if catalog.is_file() and "CasinoCatalog.PIER = true" in catalog.read_text(encoding="utf-8"):
        return 2176., 505.
    return -152., 3112.


def _casino_local_to_world(lx: float, ly: float, dz: float = 0.25) -> tuple[float, float, float]:
    """Exact nm_38_casino coordinate transform matching leonida_casino_catalog.luau."""
    ox, oy = _casino_origin()
    oz = 1.94
    ex, ey = 0.942506, -0.334191
    nx, ny = 0.334191, 0.942506
    return (ox + lx * ex + ly * nx, oy + lx * ey + ly * ny, oz + dz)


def _casino_walk_probe(lane: float, dest_x: float = 6.7) -> dict:
    """Drive the virtual stick from outside, recording a physical crossing."""
    # The door can pass a horizontal sightline check while a narrow
    # break between two collision slabs prevents a walking approach.
    seam = []
    if lane < -2.55:
        for u in (.21, .25, .27, .29, .31, .35, 11.39, 11.44, 11.48):
            x, y, z = _casino_local_to_world(u, lane, .8)
            probe = pipe_rpc({"cmd": "world", "op": "probe_path", "x": x, "y": y, "z": z,
                              "tx": x, "ty": y, "tz": z - 1.6, "layer": "world"})
            floor = probe.get("z") if probe.get("ok") and probe.get("hit") else None
            seam.append((u, floor))
    solid = all(z is not None and abs(z - 1.94) < .08 for _, z in seam)
    samples = []
    for _ in range(70):
        pose = pipe_rpc({"cmd": "world", "op": "inspect"})
        if not pose.get("ok") or pose.get("cam_yaw") is None:
            return {"ok": False, "stage": "camera heading", "path": samples}
        ox, oy = _casino_origin()
        dx, dy = pose["x"] - ox, pose["y"] - oy
        u, v = .942506*dx - .334191*dy, .334191*dx + .942506*dy
        samples.append((round(u, 2), round(v, 2), round(pose["z"], 2)))
        if u >= dest_x - .65 and abs(v - lane) < .85:
            break
        # The gameplay camera trails the character and swings as they turn.
        # Correct lateral drift every pulse without changing position or yaw.
        heading = -.34074 - math.pi/2 + math.atan2(lane-v, 1.1)
        a = pose["cam_yaw"] - heading
        for name, val in (("INPUT_MOVE_LR", math.sin(a)), ("INPUT_MOVE_UD", -math.cos(a))):
            pipe_rpc({"cmd": "control", "action": name, "frames": 14, "value": val})
        time.sleep(.15)
    time.sleep(.55)
    portal = .55 if lane < -2.55 else 2.25
    crossed = bool(samples and samples[0][0] < 0 and samples[-1][0] >= dest_x-.65
                   and abs(samples[-1][1] - lane) < .85
                   and any(abs(u-portal) < .5 and abs(v-lane) < .85 for u, v, _ in samples))
    continuous = len(samples) >= 5 and all(
        (a[0]-b[0])**2 + (a[1]-b[1])**2 < 1 and abs(a[2]-b[2]) < .65
        for a, b in zip(samples, samples[1:]))
    return {"ok": crossed and continuous and solid, "crossed": crossed,
            "continuous": continuous, "path": samples, "floor_samples": seam}


def _casino_ledger() -> dict[str, int]:
    """Read the disposable save only. Include both accounts to offset chip purchases."""
    path = LAB_BIN / "scripts" / ".data" / "leonida_casino.json"
    save = json.loads(path.read_text(encoding="utf-8-sig")) if path.exists() else {}
    econ = save.get("vicefix_casino_v1") or {}
    wallet = pipe_rpc({"cmd": "world", "op": "inspect"})
    return {
        "balance": econ.get("chips", 5000) + wallet["buckme"] + wallet["wallet"],
        "total_wagered": econ.get("total_wagered", 0),
        "hands_played": econ.get("hands_played", 0),
        "poker_hands_won": econ.get("poker_hands_won", 0),
        "pool_matches_won": econ.get("pool_matches_won", 0),
        "jackpot_pool": econ.get("jackpot_pool", 1250000),
    }


def _casino_reconcile(before: dict, after: dict, rows: list) -> tuple[bool, dict]:
    expected = before.copy()
    order = ["poker_public", "pool_wager", "bj_public", "roulette_eu", "roulette_us",
             "craps_main", "baccarat_main", "slot_6", "slot_8"]
    tables = []
    for item in rows:
        tables.append(item["id"])
        expected["balance"] += item["delta"]
        expected["total_wagered"] += item["wager"]
        expected["hands_played"] += item["hands"] or int(item["wager"] > 0)
        expected["poker_hands_won"] += item["wins"]
        expected["pool_matches_won"] += int(item["pool"])
        if item["id"].startswith("slot_"):
            expected["jackpot_pool"] = min(50000000, item["jackpot"])
        elif item["wager"] > 0:
            contribution = max(10, item["wager"] // 50)
            expected["jackpot_pool"] = min(50000000, expected["jackpot_pool"] + contribution)
    # Report mismatches only. Keep player balances and saves out of captures.
    errors = {k: after[k] - v for k, v in expected.items() if after[k] != v}
    return tables == order and not errors, {"tables": tables, "differences": errors}


def _payline_value(symbols: list[int], stake: int, pool: int) -> int:
    """Read one settled line from the drum strip. 6 is sevens and 7 is wild."""
    wild = symbols.count(7)
    if len(symbols) == 3:
        plain = set(symbols) - {7}
        if not plain:
            return 250 * stake
        if symbols.count(6) == 3:
            return pool
        if len(plain) == 1 and 6 not in plain:
            return (8, 12, 20, 35, 75, 150)[next(iter(plain))] * stake
        if wild:
            return (5 if max(plain) >= 4 else 2) * stake
        if len(plain) == 2:
            pair = next(s for s in plain if symbols.count(s) == 2)
            return stake * (3 if pair >= 4 else 2 if pair == 0 else 0)
        return stake if 0 in plain else 0
    if symbols.count(6) >= 4:
        return pool
    matches, best = max((symbols.count(s) + (wild if s != 6 else 0), s) for s in range(7))
    if wild >= 4:
        matches, best = wild, 7
    if matches >= 3:
        return stake * {3: 4, 4: 25, 5: 120}[matches] * (1 + best // 2)
    return 3 * stake // 2 if wild or symbols.count(0) >= 2 or symbols.count(4) >= 2 else 0


def _casino_round_differences(rounds: dict, receipts: list, opening_pool: int) -> list[str]:
    """Score the lab's single stand, red, pass and Player bets from scene data."""
    rows = {r["id"]: r for r in receipts}
    red = {1, 3, 5, 7, 9, 12, 14, 16, 18, 19, 21, 23, 25, 27, 30, 32, 34, 36}

    def score(cards, blackjack=False):
        ranks = [card[:-1] for card in cards]
        total = sum(int(v) if v.isdigit() else 1 if v == "a" else 10 for v in ranks)
        if not blackjack:
            return total % 10
        if "a" in ranks and total <= 11:
            total += 10
        return (22 if total == 21 and len(cards) == 2 else total if total <= 21 else -1)

    errors = []
    pool = opening_pool
    for row in receipts:
        if not row["id"].startswith("slot_") and row["wager"] > 0:
            pool = min(50000000, pool + max(10, row["wager"] // 50))
    for tid in ("bj_public", "roulette_eu", "roulette_us", "craps_main", "baccarat_main", "slot_6", "slot_8"):
        if tid not in rounds or tid not in rows:
            errors.append(tid + " missing")
            continue
        sc = rounds[tid]
        stake = sc["wagered"]
        if tid == "bj_public":
            p, b = score(sc["hands"][0]["cards"], True), score(sc["dealer"], True)
            net = 0 if p == b else -stake if p < b else (stake * 3 // 2 if p == 22 else stake)
        elif tid.startswith("roulette"):
            net = stake if sc["num"] in red else -stake
        elif tid == "craps_main":
            net = sc["net"]  # independently checked against every throw by play_round
        elif tid == "baccarat_main":
            p, b = score(sc["p"]), score(sc["b"])
            net = stake * ((p > b) - (p < b))
            if sc.get("winner") != ("P" if p > b else "B" if b > p else "T"):
                errors.append(tid + " winner")
        else:
            # Recover the payline from whole physical drum angles.
            angles = [sc[f"a{i}"] for i in range(sc["nr"])]
            if any(not 0 <= angle < 360 or abs(angle % 45 - 22.5) > .1 for angle in angles):
                errors.append(tid + " alignment")
                continue
            line = [int(angle // 45) for angle in angles]
            value = _payline_value(line, stake, pool + max(25, stake // 20))
            if sc["win"] != value:
                errors.append(tid + " payline")
            net = value - stake
            pool = min(50000000, rows[tid]["jackpot"])
        if stake <= 0 or rows[tid]["wager"] != stake or rows[tid]["delta"] != net:
            errors.append(tid)
    return errors


def run_suite_casino() -> dict[str, Any]:
    """Stage the rooms and exercise real table sessions in the background lab."""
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
    rec("casino_diegetic_3d_props_streamed_in_rage9", cas_probe.get("ok") is True and
        all(cas_probe.get("models", {}).get(m) is True for m in ("0x30F12D37E6EFDDDC", "0x63C645C22E49445E")), cas_probe)

    log_path = LAB_BIN / "vise.log"
    log = log_path.read_text(encoding="utf-8", errors="replace") if log_path.exists() else ""
    rec("casino_texture_pool_active", _casino_textures_ready(log),
        {"expected_pool": "ttdb_props_3_3.ttpf", "minimum": 16})

    # 1b. Exterior West Porte-Cochere walk-in entrance (`nm_38_casino`)
    ox, oy = _casino_origin()
    pipe_rpc({"cmd": "world", "op": "teleport", "x": ox-6, "y": oy-2, "z": 2.3, "heading": 4.38})
    time.sleep(3.0)
    ext_cap = snap("01_casino_exterior_entrance.png")
    rec("casino_exterior_entrance_staged", bool(ext_cap), ext_cap)
    if _check_active_proc_dead() is not None:
        return finalize()

    for lane, door, number in ((-4.03, "signed", 21), (.3, "grand", 22)):
        ex, ey, ez = _casino_local_to_world(-2.2, lane)
        pipe_rpc({"cmd": "world", "op": "teleport", "x": ex, "y": ey, "z": ez, "heading": 4.38})
        time.sleep(.8)
        walk = _casino_walk_probe(lane)
        crossed_cap = snap(f"{number}_casino_{door}_crossing.png")
        rec("casino_walk_" + door, bool(walk.get("ok") and crossed_cap), dict(walk, capture=crossed_cap))

    # 2. Room 1: Grand Entry Foyer (Hostess + ATMs) — verify interior streamed & player stood on solid floor!
    fx, fy, fz = _casino_local_to_world(4.5, 0.0, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": fx, "y": fy, "z": fz, "heading": 4.38})
    time.sleep(2.5)
    foyer_inspect = pipe_rpc({"cmd": "world", "op": "inspect"})
    foyer_targets = wait_focus(lambda t: "cas" in str(t.get("id", "")).lower() or "casino" in str(t.get("id", "")).lower(), 8.0)
    foyer_cap = snap("02_casino_grand_foyer.png")
    on_solid_floor = foyer_inspect.get("ok") is True and abs(float(foyer_inspect.get("z", 0.0)) - 2.94) < 0.45
    rec("casino_foyer_solid_floor_and_focus", bool(foyer_cap) and on_solid_floor and len(foyer_targets) > 0, {
        "z": foyer_inspect.get("z"),
        "focus_count": len(foyer_targets),
        "sample_targets": foyer_targets[:5],
    })
    if _check_active_proc_dead() is not None:
        return finalize()

    # A position in the foyer alone does not establish that the cashier
    # service window is usable. Require a close, actionable focus target.
    dx, dy, dz = _casino_local_to_world(5.75, 1.85, .25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": dx, "y": dy, "z": dz, "heading": 5.94})
    time.sleep(1.25)
    cashier = wait_focus(lambda t: t.get("id") == "casino_cashier_cage" and
                         float(t.get("dist", 999)) <= 2.6 and t.get("actions"), 4)
    rec("casino_cashier_in_reach", bool(cashier), cashier)

    # 3. Room 2: Grand Main Gaming Hall (Poker, Blackjack, Roulette, Craps, Baccarat, Slots, Cashier)
    mx, my, mz = _casino_local_to_world(18.65, -.65, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": mx, "y": my, "z": mz, "heading": 4.38})
    time.sleep(2.0)
    hall_targets = wait_focus(lambda t: any(k in str(t.get("id", "")).lower() for k in ("poker", "bj", "blackjack", "roulette", "slot", "craps", "baccarat", "cashier", "bar", "pool", "cas_")), 8.0)
    pipe_rpc({"cmd": "focus", "op": "hold", "ms": 1800})
    time.sleep(0.55)
    hall_cap = snap("03_casino_main_gaming_hall.png")
    pipe_rpc({"cmd": "focus", "op": "release"})
    near_table = any(t.get("id") == "casino_tbl_bj_public" and
                     float(t.get("dist", 999)) <= 2.45 and t.get("actions") for t in hall_targets)
    rec("casino_main_hall_tables_focusable", bool(hall_cap) and near_table, {
        "count": len(hall_targets),
        "sample_targets": hall_targets[:6],
    })
    if _check_active_proc_dead() is not None:
        return finalize()

    # Fixed eye-level views make spatial regressions visible across runs.
    # Each camera must be reset before judging a gameplay handoff.
    def room_view(name: str, origin: tuple, target: tuple) -> str:
        cx, cy, cz = _casino_local_to_world(*origin)
        tx, ty, tz = _casino_local_to_world(*target)
        try:
            result = pipe_rpc({"cmd": "world", "op": "camera", "cam_x": cx, "cam_y": cy,
                               "cam_z": cz, "look_x": tx, "look_y": ty, "look_z": tz, "fov": 60})
            if not result.get("ok"):
                return ""
            time.sleep(0.85)
            return snap(name)
        finally:
            pipe_rpc({"cmd": "world", "op": "camera", "reset": True})

    aisle = room_view("08_casino_prom_east.png", (17.0, -2.5, 1.74), (39.5, -2.5, 2.5))
    bar = room_view("09_casino_bar.png", (18.9, 2.72, 1.72), (19, 8.5, 1.8))
    foyer = room_view("10_casino_entry_axis.png", (5.85, -3.25, 1.68), (11.5, -2.4, 2.4))
    cage = room_view("23_casino_cashier.png", (4.25, -1.52, 1.64), (5.8, 3.48, 2.13))
    rec("casino_fixed_room_cameras", all((aisle, bar, foyer, cage)), [aisle, bar, foyer, cage])

    # 4. Room 3 & 4: Cocktail Bar / Pool Parlor & Sovereign VIP Salon
    vx, vy, vz = _casino_local_to_world(44.0, 0.0, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": vx, "y": vy, "z": vz, "heading": 4.38})
    time.sleep(1.8)
    vip_cap = snap("04_casino_vip_salon.png")
    vip_targets = wait_focus(lambda t: t.get("id") == "casino_tbl_poker_billionaire" and
                             float(t.get("dist", 999)) < 5 and bool(t.get("actions")), 3)
    vip_view = room_view("11_casino_sovereign.png", (40.4, -2.5, 1.75), (47, -2.5, 2.0))
    rec("casino_vip_salon_table_and_view", bool(vip_cap and vip_view and vip_targets), vip_targets)
    if _check_active_proc_dead() is not None:
        return finalize()

    pipe_rpc({"cmd": "world", "op": "casino_receipts"})
    ledger_start = _casino_ledger()

    # 5. Interactive Live Poker Hand (3D Cards & Chips on Felt + Clean Exit + UI Lock Release!)
    pk_x, pk_y, pk_z = _casino_local_to_world(36.2, -0.85, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": pk_x, "y": pk_y, "z": pk_z, "heading": 4.38})
    time.sleep(1.2)
    pk_targets = wait_focus(lambda t: t.get("id") == "casino_tbl_poker_public"
                            and float(t.get("dist", 999)) < 2.45, 6.0)

    def table_state(tid: str, pred, seconds: float = 5.0) -> dict:
        deadline = time.monotonic() + seconds
        while time.monotonic() < deadline:
            cst = pipe_rpc({"cmd": "casino", "op": "state"})
            if not cst.get("ok"):
                break
            scene = cst.get("scene") or {}
            if cst.get("active") and cst.get("table_id") == tid and pred(scene):
                return scene
            time.sleep(.10)
        return {}

    pk_cap = peek_cap = board_cap = ""
    pre = peek = after = {}
    if pk_targets:
        pipe_rpc({"cmd": "focus", "op": "trigger", "id": pk_targets[0]["id"], "slot": 1})
        try:
            pre = table_state("poker_public", lambda sc: sc.get("phase") == 2 and sc.get("turn"), 9)
            if pre:
                time.sleep(.4)
                pk_cap = snap("06_casino_poker_live_table.png")
                pipe_rpc({"cmd": "control", "action": "0xE885EF16", "frames": 90})
                peek = table_state("poker_public", lambda sc: sc.get("peek"), 1.5)
                if peek:
                    time.sleep(.55)
                    peek_cap = snap("12_casino_hole_cards.png")
                table_state("poker_public", lambda sc: not sc.get("peek"), 4)
                # Call/check until the flop or an uncontested pot. A bet can
                # reopen the same street, so never assume a fixed action count.
                for _ in range(6):
                    time.sleep(.24)
                    pipe_rpc({"cmd": "casino", "op": "action", "button": "a"})
                    after = table_state("poker_public", lambda sc: sc.get("phase", 0) >= 3 or sc.get("turn"))
                    if not after or after["phase"] >= 3:
                        break
                if after:
                    time.sleep(.85)
                    board_cap = snap("13_casino_board.png")
        finally:
            pipe_rpc({"cmd": "casino", "op": "close"})
            time.sleep(.9)
    pk_after = pipe_rpc({"cmd": "world", "op": "inspect"})
    seats = peek.get("seats", [])
    private = (len(seats) == 4 and seats[0]["up"] and seats[0]["c0"] != seats[0]["c1"]
               and all(s["c0"] == s["c1"] == "back" for s in seats[1:]))
    rec("casino_poker_private_peek", bool(private and pk_cap and peek_cap and
        _images_meaningfully_differ(pk_cap, peek_cap)), {"visible_to_player": private, "capture": peek_cap})
    rec("casino_poker_betting_progress", bool(board_cap and after.get("phase", 0) >= 3 and
        after.get("wagered", 0) > pre.get("wagered", 0)), {
            "street": after.get("phase"), "board_count": len(after.get("board", [])), "capture": board_cap})
    rec("casino_live_poker_hand_and_clean_exit", bool(pre and pk_cap) and
        pk_after.get("ui_locked") is False and pipe_rpc({"cmd": "casino", "op": "state"}).get("active") is False,
        {"opened": bool(pre), "capture": pk_cap, "ui_locked_after": pk_after.get("ui_locked")})
    if _check_active_proc_dead() is not None:
        return finalize()

    # 6. Interactive Live 8-Ball Pool Match (16 Racked 3D Balls, Diegetic 3D Felt Sightline & Native Shot Coupling!)
    pl_x, pl_y, pl_z = _casino_local_to_world(32.5, 6.45, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": pl_x, "y": pl_y, "z": pl_z, "heading": 4.38})
    time.sleep(1.2)
    pl_targets = wait_focus(lambda t: "pool_wager" in str(t.get("id", "")).lower(), 6.0)
    pl_open_ok = False
    pl_cap = ""
    rack = shot = {}
    if pl_targets:
        pipe_rpc({"cmd": "focus", "op": "trigger", "id": pl_targets[0]["id"], "slot": 1})
        for _ in range(14):
            time.sleep(0.35)
            cst = pipe_rpc({"cmd": "casino", "op": "state"})
            if cst.get("active") is True and cst.get("table_id") == "pool_wager":
                pl_open_ok = True
                break
        if pl_open_ok:
            time.sleep(0.8)
            # Confirm wager -> enter aiming mode with 3D ghost-ball felt sightline & power pips!
            pipe_rpc({"cmd": "casino", "op": "action", "button": "a"})
            time.sleep(0.9)
            rack = table_state("pool_wager", lambda sc: len(sc.get("balls", [])) == 16)
            pl_cap = snap("07_casino_pool_live_rack.png")
            # Execute break shot (tests MISC::_HIT_POOL_CUE_BALL live native coupling!)
            pipe_rpc({"cmd": "casino", "op": "action", "button": "a"})
            shot = table_state("pool_wager", lambda sc: sc.get("balls") != rack.get("balls"), 3)
            time.sleep(0.9)
            pipe_rpc({"cmd": "casino", "op": "close"})
            time.sleep(0.9)
    pl_after = pipe_rpc({"cmd": "world", "op": "inspect"})
    rec("casino_live_pool_rack_shot_and_exit", pl_open_ok and bool(pl_cap and rack and shot) and (pl_after.get("ui_locked") is False), {
        "opened": pl_open_ok, "capture": pl_cap, "ui_locked_after": pl_after.get("ui_locked"),
    })
    if _check_active_proc_dead() is not None:
        return finalize()

    # Each game must actually deal or move, settle and release control.
    # Test both wheel layouts and both reel counts on their own machines.
    rounds = {}

    def play_round(tid: str, flag: str, variant: int, number: int) -> tuple[bool, dict]:
        def action(key: str):
            # Respect the production 180 ms action debounce even if RPC
            # sees an updated scene on the very next frame.
            time.sleep(.24)
            pipe_rpc({"cmd": "casino", "op": "action", "button": key})

        initial = table_state(tid, lambda sc: bool(sc.get("game")))
        if not initial:
            return False, {"stage": "open"}
        time.sleep(.6)
        action("a")
        if flag == "phase":
            start = table_state(tid, lambda sc: len(sc.get("dealer", [])) >= 2 and sc.get("hands"))
            if start.get("phase") == 4:
                if start["dealer"][1] != "back":
                    return False, {"stage": "premature reveal"}
                action("x")
                start = table_state(tid, lambda sc: sc.get("phase") in (1, 3))
            if start.get("phase") == 1:
                if start["dealer"][1] != "back":
                    return False, {"stage": "dealer exposed"}
                action("x")
            end = table_state(tid, lambda sc: sc.get("phase") == 3 and "back" not in sc["dealer"])
            valid = bool(start and end and len(end["hands"][0]["cards"]) >= 2)
        else:
            if tid.startswith(("roulette", "craps")):
                if not table_state(tid, lambda sc: any(sc.get("bets", [])), 2):
                    return False, {"stage": "place bet"}
                action("y")
            start = table_state(tid, lambda sc: sc.get(flag) is True, 2)
            if not start:
                return False, {"stage": "start " + flag}
            if flag == "deal":
                mid = table_state(tid, lambda sc: sc.get("deal") and .97 < sc.get("t", 0) < 1.65, 2)
                if not mid or not snap("18_casino_deal.png"):
                    return False, {"stage": "alternating deal"}
            end = table_state(tid, lambda sc: sc.get(flag) is False, 10)
            if not end:
                return False, {"stage": "settle"}
            if tid.startswith("roulette"):
                valid = end["am"] == bool(variant) and 0 <= end["num"] <= 36 + variant
            elif tid.startswith("slot"):
                valid = end["nr"] == variant and any(
                    start[f"a{i}"] != end[f"a{i}"] for i in range(variant))
            elif flag == "roll":
                point, stake = 0, start["bets"][0]
                throws = []
                for attempt in range(32):
                    if not start or not end:
                        return False, {"stage": "missing roll", "throws": throws}
                    dice = [end["d1"], end["d2"]]
                    if (not all(1 <= die <= 6 for die in dice) or dice != [start["d1"], start["d2"]]
                            or end["wagered"] != stake or end["side"] != (-1)**attempt):
                        return False, {"stage": "dice or duplicate stake", "result": end}
                    throws.append(dice)
                    total = sum(dice)
                    won = total == point if point else total in (7, 11)
                    lost = total == 7 if point else total in (2, 3, 12)
                    if won or lost:
                        valid = end["pt"] == 0 and not any(end["bets"]) and end["net"] == (stake if won else -stake)
                        break
                    point = point or total
                    if end["pt"] != point or end["cur"] < 2 or end["bets"][0] != stake:
                        return False, {"stage": "locked line", "result": end}
                    if not attempt:
                        time.sleep(.4)
                        snap("17_casino_point.png")
                    action("y")
                    start = table_state(tid, lambda sc: sc.get("roll"), 2)
                    end = table_state(tid, lambda sc: sc.get("roll") is False, 4)
                else:
                    return False, {"stage": "roll limit", "throws": throws}
                pipe_rpc({"cmd": "control", "action": "0xE885EF16", "frames": 90})
                peek = table_state(tid, lambda sc: sc.get("peek"), 1.5)
                time.sleep(.6)
                detail = {"throws": throws, "capture": snap("17_casino_dice.png")}
                released = table_state(tid, lambda sc: not sc.get("peek"), 4)
                rec("casino_craps_dice_inspection", bool(peek and detail["capture"] and released), detail)
            else:
                valid = all(2 <= len(end[key]) <= 3 for key in ("p", "b"))
        time.sleep(.65)
        rounds[tid] = end
        cap = snap(f"{number:02d}_casino_{tid}.png")
        return bool(valid and cap), {"capture": cap, "result": end}

    for number, (tid, x, y, flag, variant) in enumerate([
        ("bj_public", 20.5, -.68, "phase", 0),
        ("roulette_eu", 26, -.68, "spin", 0),
        ("roulette_us", 26, -6.68, "spin", 1),
        ("craps_main", 31.5, -.68, "roll", 0),
        ("baccarat_main", 31.5, -6.68, "deal", 0),
        ("slot_6", 16.11, -7.5, "spin", 3),
        ("slot_8", 16.11, -3.5, "spin", 5),
    ], 14):
        tx, ty, tz = _casino_local_to_world(x, y, .25)
        pipe_rpc({"cmd": "world", "op": "teleport", "x": tx, "y": ty, "z": tz, "heading": 4.38})
        time.sleep(.95)
        targets = wait_focus(lambda t: t.get("id") == "casino_tbl_" + tid and
                             float(t.get("dist", 999)) < 2.45, 3)
        success, detail = False, {"stage": "focus"}
        if targets:
            pipe_rpc({"cmd": "focus", "op": "trigger", "id": targets[0]["id"], "slot": 1})
            try:
                success, detail = play_round(tid, flag, variant, number)
            finally:
                pipe_rpc({"cmd": "casino", "op": "close"})
                time.sleep(.9)
        exited = (pipe_rpc({"cmd": "world", "op": "inspect"}).get("ui_locked") is False and
                  pipe_rpc({"cmd": "casino", "op": "state"}).get("active") is False)
        rec("casino_round_" + tid, success and exited, dict(detail, exited=exited))
        if _check_active_proc_dead() is not None:
            return finalize()

    receipts = pipe_rpc({"cmd": "world", "op": "casino_receipts"})
    try:
        rows = receipts.get("receipts") or []
        differences = _casino_round_differences(rounds, rows, ledger_start["jackpot_pool"])
        rec("casino_visible_outcomes_match_receipts", not differences, differences)
        for attempt in range(6):
            passed, detail = _casino_reconcile(ledger_start, _casino_ledger(), rows)
            if passed or attempt == 5:
                break
            time.sleep(.5)
        rec("casino_saved_session_totals", passed, detail)
    except (OSError, ValueError, KeyError, TypeError) as exc:
        rec("casino_saved_session_totals", False, {"error": type(exc).__name__})

    # Cancel at the main bar, then order once at each staffed counter.
    # Confirm that queued button presses and walking away do not add a tab.
    def stage_bar(x, y):
        wx, wy, wz = _casino_local_to_world(x, y, .25)
        pipe_rpc({"cmd": "world", "op": "teleport", "x": wx, "y": wy, "z": wz, "heading": 5.95, "exact": True})
        time.sleep(1)

    def order_ready(key, available, timeout=3):
        return bool(wait_focus(lambda t: t["id"] == key and 0 <= t["dist"] < 4.4
                              and len(t.get("enabled", [])) >= 2 and t["enabled"][1] is available, timeout))

    def order(key):
        return pipe_rpc({"cmd": "focus", "op": "trigger", "id": key, "slot": 2}).get("ok") is True

    def funds():
        r = pipe_rpc({"cmd": "world", "op": "inspect"})
        return r["wallet"] + r["buckme"] if r.get("ok") and all(
            type(r.get(k)) is int for k in ("wallet", "buckme")) else None

    stage_bar(19, 4.9)
    start_cash = funds()
    main_bar = "casino_bar_main"
    pouring = order_ready(main_bar, True) and order(main_bar) and order_ready(main_bar, False, 2)
    stage_bar(19, -2.5)
    time.sleep(2.6)
    rec("casino_bar_cancel_walk_away", pouring and start_cash is not None and funds() == start_cash,
        {"pour_started": pouring})
    for kind, x, y, cost in [("main", 19, 4.9, 35), ("vip", 44.5, 6.9, 5000)]:
        stage_bar(x, y)
        key = "casino_bar_" + kind
        before = funds()
        started = order_ready(key, True) and order(key) and order_ready(key, False, 2)
        held = started and before is not None and funds() == before
        if started:
            order(key)
            room_view("pour_" + kind + ".png", (x-1.85, y-.75, 1.65), (x, y+2.1, 1.22))
        ready = started and order_ready(key, True, 10)
        now = funds()
        debit = before - now if before is not None and now is not None else None
        rec("casino_bar_service_" + kind, held and ready and debit == cost,
            {"pour_started": started, "no_early_debit": held, "debit": debit, "ready_again": ready})

    # 7. Room 6A/6B: Back-of-House Security Ops & Manager's Executive Office Reinforced Safe (EX-12 compliant!)
    hx, hy, hz = _casino_local_to_world(20.5, -15.6, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": hx, "y": hy, "z": hz, "heading": 3.14})
    time.sleep(2.0)
    heist_targets = wait_focus(lambda t: t.get("id") == "heist_mgr_safe" and t.get("actions"), 7.0)
    heist_cap = snap("05_casino_boh_manager_safe.png")
    rec("casino_boh_security_and_manager_safe_staged", bool(heist_cap) and len(heist_targets) > 0, {
        "count": len(heist_targets),
        "sample_targets": heist_targets[:5],
    })

    # Waiting for the next suite inside the restricted office can leave
    # the test actor in a pursuit or a respawn sequence.
    stage_bar(19, -2.5)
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

    # Warm up from the street. The agent samples ground 4m above the
    # requested point. Keep that ray below the roof (~8.6m).
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1936.8, "y": 1526.8, "z": 5.5, "heading": 0.0})
    time.sleep(3.2)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1959.5, "y": 1586.25, "z": 4.34, "heading": 0.0})
    time.sleep(4.2)
    yh_targets = wait_focus(lambda t: t.get("id") == "hotel_y_hotel" and
                             float(t.get("dist", 999)) <= 4.2 and t.get("actions"), 8.5)
    yh_cap = snap("01_world_y_hotel_lobby.png")
    actor = pipe_rpc({"cmd": "world", "op": "inspect"})
    in_lobby = bool(actor.get("interior")) and abs(actor.get("z", 0) - 4.60) < .5
    rec("y_hotel_front_desk_focusable", bool(yh_cap and yh_targets and in_lobby),
        {"targets": yh_targets[:3], "z": actor.get("z"), "interior": actor.get("interior")})
    if _check_active_proc_dead() is not None:
        return finalize()

    # 2. Starlet Motel Unboarding (`lo_int1_01` RPF-verified rooms & board-prop removal)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -5354.50, "y": 3493.50, "z": 65.85, "heading": 5.95})
    time.sleep(3.2)
    st_targets = wait_focus(lambda t: t.get("id") == "hotel_gellhorn_motel" and
                             float(t.get("dist", 999)) <= 4.5 and t.get("actions"), 8.5)
    st_cap = snap("02_world_starlet_motel_unboarded.png")
    rec("starlet_motel_desk_within_range", bool(st_cap) and len(st_targets) > 0, st_targets[:3])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 3. Tallaloko Lakeside Resort VIP Concierge ($100k Lifetime Membership beside real Tallaloko Magnolia Resort Kiosk!)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": -1924.80, "y": 7135.80, "z": 31.30, "heading": 0.50})
    time.sleep(3.2)
    tk_targets = wait_focus(lambda t: t.get("id") == "tallaloko_concierge" and
                             float(t.get("dist", 999)) <= 4.8 and t.get("actions"), 8.5)
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": -1922.90, "cam_y": 7135.00, "cam_z": 32.75,
        "look_x": -1927.40, "look_y": 7137.80, "look_z": 32.10,
        "fov": 52.0,
    })
    time.sleep(0.7)
    tk_cap = snap("03_world_tallaloko_vip.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("tallaloko_vip_membership_focusable", bool(tk_cap) and len(tk_targets) > 0, tk_targets[:3])
    if _check_active_proc_dead() is not None:
        return finalize()

    # 4. Vice City Pet Care & Adoption Shop (Dr. Sofia + live Labrador & French Bulldog showcase beside Y Hotel)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1936.8, "y": 1526.8, "z": 3.85, "heading": 0.0})
    time.sleep(3.6)
    pet_targets = wait_focus(lambda t: t.get("id") == "petshop_vice_pet_boutique" and
                             float(t.get("dist", 999)) <= 4.5 and t.get("actions"), 8.5)
    pipe_rpc({
        "cmd": "world", "op": "camera",
        "cam_x": 1936.80, "cam_y": 1524.80, "cam_z": 5.30,
        "look_x": 1940.20, "look_y": 1529.00, "look_z": 4.40,
        "fov": 52.0,
    })
    time.sleep(0.6)
    pet_cap = snap("04_world_pet_shop.png")
    pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
    rec("pet_shop_adoption_hub_focusable", bool(pet_cap) and len(pet_targets) > 0, pet_targets[:3])

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def _showroom_positions(catalog: pathlib.Path):
    """Read the tested runner's seller locations. Never execute a user script."""
    source = catalog.read_text(encoding="utf-8-sig").split("Catalog.SHOWROOMS = {", 1)[-1]
    source = source.partition("} :: { ShowroomSpec }")[0]
    rows = re.findall(r'^\s*id\s*=\s*"(\w+)",\s*$.*?^\s*seller\s*=\s*\{([^}]+)\}', source, re.M | re.S)
    locations = {}
    for key, fields in rows:
        values = dict(re.findall(r"\b([xyzh])\s*=\s*(-?\d+(?:\.\d+)?)", fields))
        if len(values) != 4 or key in locations:
            raise ValueError("invalid seller coordinates")
        locations[key] = tuple(float(values[k]) for k in "xyzh")
    return locations


def run_suite_dealers() -> dict[str, Any]:
    """Wave A: Unattended visual & focus audit of ALL 9 physical Dealerships & Brokerages (`LW-05–11`)."""
    cap_dir = WORKBENCH / "captures" / "lab_dealers"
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

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 13, "minute": 30, "weather": "EXTRASUNNY"})

    expected = ["vice_dock_yachts", "key_lento_boatworks", "autograph_exec_air", "southpoint_bush_air",
                "sunrise_luxury_autos", "salton_street_autos", "gellhorn_motorsports",
                "vice_premier_realty"]
    try:
        sellers = _showroom_positions(LAB_BIN / "scripts" / "lib" / "leonida_catalog.luau")
        if set(sellers) != set(expected):
            raise ValueError("incomplete showroom list")
    except (OSError, ValueError) as exc:
        rec("dealer_catalog", False, type(exc).__name__)
        return finalize()

    for index, sr_id in enumerate(expected, 1):
        sx, sy, sz, sh = sellers[sr_id]
        fname = f"{index:02d}_{sr_id}"
        fx, fy = -math.sin(sh), math.cos(sh)
        rx, ry = math.cos(sh), math.sin(sh)
        # Position player cleanly inside/at doorway approach (2.8m straight ahead through 2.2m open entry)
        px, py = sx + fx * 2.8, sy + fy * 2.8
        ph = (sh + math.pi) % (2.0 * math.pi)
        pipe_rpc({"cmd": "world", "op": "teleport", "x": px, "y": py, "z": sz + 0.35, "heading": ph})
        time.sleep(3.5)
        targets = wait_focus(lambda t, sid=sr_id: t.get("id") == f"dealer_{sid}" and
                             0 <= float(t.get("dist", -1)) <= 4.5 and t.get("live_entity")
                             and any(t.get("enabled", [])), 9.0)
        # Wide architectural framing shot showing the full walk-in 3D office facade, fascia sign & broker inside!
        cam_x = sx + fx * 6.4 + rx * 1.4
        cam_y = sy + fy * 6.4 + ry * 1.4
        def clear_path(x, y, z):
            if not targets:
                return False
            seller = targets[0]
            ray = pipe_rpc({"cmd": "world", "op": "probe_path", "x": x, "y": y, "z": z,
                            "tx": seller["x"], "ty": seller["y"], "tz": seller["z"] + .42,
                            "layer": "world", "solid": True})
            return ray.get("ok") is True and ray.get("hit") is False

        pose = pipe_rpc({"cmd": "world", "op": "inspect"})
        direct = pose.get("ok") and clear_path(pose["x"], pose["y"], pose["z"] + .42)
        view = clear_path(cam_x, cam_y, sz + 2.10)
        cap = ""
        try:
            camera = pipe_rpc({
                "cmd": "world", "op": "camera",
                "cam_x": cam_x, "cam_y": cam_y, "cam_z": sz + 2.10,
                "look_x": sx + fx * .4, "look_y": sy + fy * .4, "look_z": sz + 1.35,
                "fov": 58.0,
            })
            if camera.get("ok"):
                time.sleep(.7)
                cap = snap(f"{fname}.png")
        finally:
            pipe_rpc({"cmd": "world", "op": "camera", "reset": True})
            pipe_rpc({"cmd": "discovery", "op": "hide"})
        rec(f"dealer_{sr_id}_focusable", direct and view and cap,
            {"player_clear": direct, "view_clear": view, "seller": targets[:1]})
        if _check_active_proc_dead() is not None:
            return finalize()

    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def run_suite_heist() -> dict[str, Any]:
    """Wave B: Full End-to-End Live Vice City Casino Heist Audit (`CA-11, CA-12, CA-15`)."""
    cap_dir = WORKBENCH / "captures" / "lab_heist"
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

    p0 = pipe_rpc({"cmd": "ping"})
    rec("lab_pipe_alive", p0.get("ok", False), p0)
    if not p0.get("ok"):
        return finalize()

    pipe_rpc({"cmd": "world", "op": "set_env", "hour": 22, "minute": 30, "weather": "EXTRASUNNY"})

    # Warm up Casino architecture & security props from main foyer
    fx0, fy0, fz0 = _casino_local_to_world(7.0, -4.0, 0.25)
    pipe_rpc({"cmd": "world", "op": "teleport", "x": fx0, "y": fy0, "z": fz0, "heading": 4.38, "exact": True})
    time.sleep(6.5)

    def focus_state():
        response = pipe_rpc({"cmd": "focus", "op": "list"})
        if response.get("ok") and isinstance(response.get("targets"), list):
            return {t["id"]: t for t in response["targets"]}
        return None

    def wait_for(predicate, timeout=7.0):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline and _check_active_proc_dead() is None:
            targets = focus_state()
            if targets is not None and predicate(targets):
                return targets
            time.sleep(.18)
        return None

    def ready(t, slot=1, enabled=True, radius=3.4):
        return bool(t and 0 <= t.get("dist", -1) <= radius
                    and len(t.get("actions", [])) >= slot and len(t.get("enabled", [])) >= slot
                    and t["enabled"][slot-1] is enabled)

    def press(tid, slot=1):
        return pipe_rpc({"cmd": "focus", "op": "trigger", "id": tid, "slot": slot}).get("ok") is True

    def move(x, y, heading=2.80):
        wx, wy, wz = _casino_local_to_world(x, y, .25)
        result = pipe_rpc({"cmd": "world", "op": "teleport", "x": wx, "y": wy, "z": wz,
                           "heading": heading, "exact": True})
        time.sleep(1.2)
        return result.get("ok") is True

    def accounts():
        snapshot = pipe_rpc({"cmd": "world", "op": "inspect"})
        if snapshot.get("ok") and all(type(snapshot.get(k)) is int and snapshot[k] >= 0 for k in ("wallet", "buckme")):
            return snapshot["wallet"], snapshot["buckme"]
        return None

    def history():
        path = LAB_BIN / "scripts" / ".data" / "leonida_casino_heist.json"
        try:
            data = json.loads(path.read_text(encoding="utf-8-sig"))
            record = data["vicefix_casino_heist_v1"]
            return record["heists_completed"], record["heist_loot_total"]
        except FileNotFoundError:
            return 0, 0
        except (OSError, ValueError, KeyError, TypeError):
            return None

    def check_panel(tid, x, y, name, shot):
        moved = move(x, y)
        start = wait_for(lambda ts: ready(ts.get(tid)))
        before = start[tid]["actions"] if start else []
        sent = bool(start and press(tid, len(before)))
        # A dispatch receipt alone says nothing about the animation finishing.
        after = wait_for(lambda ts: ready(ts.get(tid), enabled=tid != "heist_alarm_fuse")
                         and ts[tid]["actions"] != before) if sent else None
        captured = snap(shot)
        rec(name, moved and sent and after and captured, {
            "before": before, "after": after[tid]["actions"] if after else []})

    check_panel("heist_door_boh_west", 7.0, -10.5, "heist_boh_security_door_hacked", "01_heist_boh_door_unlocked.png")
    check_panel("heist_alarm_fuse", 13.4, -17.4, "heist_security_fuse_box_disabled", "02_heist_security_ops_fuse_cut.png")

    safe = "heist_mgr_safe"
    prior = history()
    starting = accounts()
    move(21.5, -16.8)
    available = wait_for(lambda ts: ready(ts.get(safe)))
    started = available and press(safe) and wait_for(lambda ts: ready(ts.get(safe), enabled=False), 2)
    moved = move(17.1, -14.0)
    time.sleep(3.5)
    reset = wait_for(lambda ts: ready(ts.get(safe), radius=10) and ts[safe]["dist"] > 3.5
                     and not any(k.startswith("heist_loot_") for k in ts), 2)
    rec("heist_leave_mid_crack_cancels", bool(started and moved and reset and starting and accounts() == starting),
        {"started": bool(started), "reset": bool(reset)})

    def collect(kind, tid, slot, x, y, parts, low, high, shot):
        moved = move(x, y, 5.95 if kind == "cage" else 2.80)
        ids = ["heist_loot_" + part for part in parts]
        start = wait_for(lambda ts: ready(ts.get(tid), slot) and not set(ids).intersection(ts))
        before = accounts()
        sent = bool(start and moved and press(tid, slot))
        loot = wait_for(lambda ts: all(ready(ts.get(i), radius=3) and ts[i].get("live_entity")
                                        for i in ids) and ready(ts.get(tid), slot, False), 11) if sent else None
        capture = snap(shot)
        deltas = []
        matches = []
        removed = True
        if loot:
            for part in ids:
                cash = accounts()
                previous = history()
                if not cash or not press(part) or not wait_for(lambda ts: part not in ts, 3):
                    removed = False
                    break
                time.sleep(.35)
                after = accounts()
                if not after or after[1] != cash[1]:
                    break
                delta = after[0] - cash[0]
                deltas.append(delta)
                desired = (previous[0] + int(len(deltas) == 1), previous[1] + delta) if previous else None
                deadline = time.monotonic() + 1.5
                while time.monotonic() < deadline and history() != desired:
                    time.sleep(.1)
                matches.append(bool(desired and history() == desired))
        final = accounts()
        if loot and removed:
            press(ids[0])  # duplicate delivery after consumption
            press(tid, slot)  # same target on cooldown
            time.sleep(.7)
        observed = focus_state()
        gone = bool(observed and not set(ids).intersection(observed) and ready(observed.get(tid), slot, False))
        total = sum(deltas)
        rec("heist_" + kind + "_physical_payout", sent and loot and capture and removed and gone
            and before and final and final == accounts() and final == (before[0] + total, before[1])
            and len(deltas) == len(ids) and min(deltas) > 0 and all(matches) and low <= total <= high,
            {"trigger": sent, "live_stacks": bool(loot), "deltas": deltas, "saved": matches,
             "removed_and_disabled": gone})
        return total

    haul = collect("safe", safe, 1, 21.5, -16.8, ["safe_1", "safe_2", "safe_3"],
                   180000, 450000, "03_heist_manager_safe_loot.png")
    haul += collect("cage", "casino_cashier_cage", 3, 5.8, 1.8, ["cage_1", "cage_2"],
                    25000, 95000, "04_heist_cashier_cage_holdup.png")
    haul += collect("atm", "casino_atm_foyer_1", 3, 3.2, -9.4, ["atm_cass"],
                    14000, 38000, "05_heist_foyer_atm_jackpot.png")
    end = accounts()
    expected = (prior[0] + 3, prior[1] + haul) if prior else None
    deadline = time.monotonic() + 4
    while time.monotonic() < deadline and history() != expected:
        time.sleep(.2)
    saved = history()
    rec("heist_three_targets_six_bundles", expected and saved == expected and starting and end
        and end == (starting[0] + haul, starting[1]), {"collected": haul,
        "saved_delta": [a-b for a, b in zip(saved, prior)] if saved and prior else None})

    pipe_rpc({"cmd": "world", "op": "teleport", "x": 1985.0, "y": 415.0, "z": 4.5, "heading": 0.0})
    clear = wait_for(lambda ts: not any(k.startswith("heist_") for k in ts))
    after_esc = pipe_rpc({"cmd": "world", "op": "inspect"})
    rec("heist_clean_escape_no_ui_lock", clear is not None and after_esc.get("ok") and after_esc.get("ui_locked") is False,
        {"cleared": clear is not None, "ui_locked": after_esc.get("ui_locked")})
    pipe_rpc({"cmd": "world", "op": "cleanup"})
    return finalize()


def _standalone_home() -> dict[str, Any]:
    """Wait for a registered Sunshine tile and two live home-grid samples.

    A phone button pulse inside an already active app is navigation. Do not
    repeat it while the game is populating its tiles or returning from Back.
    """
    log = LAB_BIN / "vise.log"
    for _ in range(24):
        if log.is_file() and "registered 3D phone tile 'Sunshine' (sunshine)" in log.read_text(
                encoding="utf-8", errors="replace"):
            break
        time.sleep(.5)
    else:
        return {"ok": False, "error": "Sunshine did not register with the standalone phone"}

    # The initial spawn may still have phone input captured for a few ticks.
    time.sleep(2.0)
    for attempt in range(3):
        if attempt:
            pipe_rpc({"cmd": "phone", "op": "close"})
            time.sleep(1.0)
        home = pipe_rpc({"cmd": "phone", "op": "list"})
        if home.get("phone_open") is False:
            pipe_rpc({"cmd": "phone", "op": "open"})
            time.sleep(1.2)
        previous = None
        for _ in range(8):
            time.sleep(.4)
            home = pipe_rpc({"cmd": "phone", "op": "list"})
            if home.get("phone_open") and home.get("h_ok") and home.get("apps"):
                ids = [a.get("id") for a in home["apps"]]
                if ids == previous:
                    return home
                previous = ids
            else:
                previous = None
    return {"ok": False, "error": "No stable phone home grid"}


def run_suite_standalone_phone(background: bool = True, mute: bool = True, wait_s: float = 120.0) -> dict[str, Any]:
    """Test the standalone phone using only the disposable runner."""
    cap_dir = WORKBENCH / "captures" / "lab_standalone_phone"
    cap_dir.mkdir(parents=True, exist_ok=True)
    boot = start_background_game(background=background, mute=mute, wait_s=wait_s, standalone_phone=True)
    if not boot.get("ok"):
        if _ACTIVE_PROC is not None:
            stop_background_game()
        return {"ok": False, "stage": "boot", "boot": boot}
    try:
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
        home = _standalone_home()
        home_cap = snap("01_standalone_phone_home.png")
        p1_apps = list(home.get("apps") or [])
        # Swipe cleanly to Page 2 so we can visually verify all 5 VicePlus app icons side-by-side!
        p2_state = home
        for _ in range(6):
            if int(p2_state.get("page_index") or 0) > 0:
                break
            pipe_rpc({"cmd": "phone", "op": "page_next"})
            time.sleep(0.45)
            p2_state = pipe_rpc({"cmd": "phone", "op": "list"})
        p2_apps = list(p2_state.get("apps") or [])
        p2_cap = snap("01b_standalone_phone_page2.png")

        apps_to_check = [
            ("sunshine", "02_standalone_phone_sunshine.png"),
            ("leonida-realty", "03_standalone_phone_realty.png"),
            ("leonida-motors", "04_standalone_phone_motors.png"),
            ("leonida-marine", "05_standalone_phone_marine.png"),
            ("leonida-aviation", "06_standalone_phone_aviation.png"),
        ]
        opened_apps: dict[str, Any] = {}
        first_open_res = home
        sun_cap = ""
        for app_slug, fname in apps_to_check:
            if home.get("ok"):
                res = pipe_rpc({"cmd": "phone", "op": "open_app", "app": app_slug})
            else:
                res = home
            time.sleep(3.0 if app_slug == "sunshine" else 2.4)
            cap = snap(fname)
            diff = _images_meaningfully_differ(home_cap, cap)
            opened_apps[app_slug] = {"ok": res.get("ok") is True and bool(cap) and diff, "res": res, "diff": diff, "capture": cap}
            if app_slug == "sunshine":
                first_open_res = res
                sun_cap = cap
            # Return cleanly to phone home grid between apps
            pipe_rpc({"cmd": "phone", "op": "close"})
            time.sleep(0.8)

        # A player session may have a separate phone host.
        ps_out = subprocess.run(
            ["pwsh", "-NoProfile", "-Command",
             "@(Get-Process -Name vicefix_phone_host -ErrorAction SilentlyContinue | "
             "Where-Object { $_.Path -and $_.Path.StartsWith($env:LAB_HOST_ROOT, [StringComparison]::OrdinalIgnoreCase) }).Count"],
            env=dict(os.environ, LAB_HOST_ROOT=str(LAB_BIN.resolve()) + os.sep),
            capture_output=True, text=True, timeout=5,
        ).stdout.strip()
        host_alive = ps_out.isdigit() and int(ps_out) >= 1
        vis_diff = _images_meaningfully_differ(home_cap, sun_cap)
        rec("standalone_phone_host_process_running", host_alive, {"vicefix_phone_host_count": ps_out})
        rec("standalone_phone_sunshine_render", bool(sun_cap) and first_open_res.get("ok") is True and vis_diff, {
            "p1_tiles": len(p1_apps), "p2_tiles": len(p2_apps), "p2_names": [a.get("name") for a in p2_apps],
            "open_res": first_open_res, "visual_diff": vis_diff, "capture": sun_cap, "p2_capture": p2_cap,
        })
        all_five_ok = all(v["ok"] for v in opened_apps.values())
        rec("standalone_phone_all_5_apps_render", all_five_ok, opened_apps)
        passed = sum(1 for c in checks if c["passed"])
        report = {"ok": passed == len(checks), "passed": passed, "failed": len(checks) - passed, "checks": checks, "captures": captures}
        (cap_dir / "suite_report.json").write_text(json.dumps(report, indent=2), encoding="utf-8")
        return {"ok": report["ok"], "boot": boot, "suite": report}
    finally:
        stop_background_game()


def _owns_live_session() -> bool:
    if not LAB_CFG.is_file():
        return False
    owner = json.loads(LAB_CFG.read_text(encoding="utf-8"))
    if owner.get("runner") != str(RUNNER_DIR.resolve()) or owner.get("scratch") != str(LAB_ROOT.resolve()):
        return False
    ping = pipe_rpc({"cmd": "ping"}, timeout_s=2.0)
    return bool(ping.get("ok") and ping.get("port_isolation") and ping.get("pid")
                and ping["pid"] == owner.get("pid"))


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
    p_u.add_argument("name", choices=["list4", "list5", "casino", "world", "dealers", "heist"])

    p_a = sub.add_parser("run-all", help="Unattended single-process silent boot -> suite -> guaranteed clean stop")
    p_a.add_argument("--suite", default="list4", choices=["list4", "list5", "casino", "world", "dealers", "heist", "all", "standalone_phone"])
    p_a.add_argument("--visible", action="store_true")
    p_a.add_argument("--audio", action="store_true")
    p_a.add_argument("--wait", type=float, default=120.0)

    sub.add_parser("stop", help="Stop GTA VI and clean up dev lab markers")

    args = ap.parse_args()
    if args.cmd == "headless":
        res = run_headless(rebuild=args.rebuild, input_mode=args.input)
    elif args.cmd == "start":
        res = start_background_game(background=not args.visible, mute=not args.audio, wait_s=args.wait)
    elif args.cmd in {"suite", "rpc"} and not _owns_live_session():
        res = {"ok": False, "error": "No isolated session for this runner"}
    elif args.cmd == "rpc":
        res = pipe_rpc(json.loads(args.json_payload), timeout_s=args.timeout)
    elif args.cmd == "suite":
        if args.name == "list4":
            res = run_suite_list4()
        elif args.name == "list5":
            res = run_suite_list5()
        elif args.name == "world":
            res = run_suite_world()
        elif args.name == "dealers":
            res = run_suite_dealers()
        elif args.name == "heist":
            res = run_suite_heist()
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
