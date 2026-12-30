# ViceFix Autonomous Headless & Silent Background Testing Lab

**Purpose:** Eliminate slow, focus-stealing manual keyboard/mouse testing loops by providing a two-tier programmatic verification harness that lets engineers and agents render UI, control world state, trigger focus prompts, inspect engine memory, and capture lossless screenshots **without ever stealing user focus or playing game audio**.

---

## Tier 1 — 100% Headless Zero-GTA-VI UI & Subsystem Lab (`~1.5s`)

- **Source:** [tools/headless_lab/vicefix_headless_lab.cpp](../../tools/headless_lab/vicefix_headless_lab.cpp)
- **Builder:** [tools/build-headless-lab.ps1](../../tools/build-headless-lab.ps1)
- **CLI:** `python .\tools\lab\vicefix_lab.py headless [--rebuild] [--input kbm|xbox|ps]`
- **MCP Tool:** `vicefix_lab_headless`

Directly compiles ViceFix's real C++20 `Gta6Compositor` (Direct2D + DirectWrite + WIC) alongside `vicefix_gfx`, `vicefix_ctrl`, `vicefix_audio`, `vicefix_ach`, `vicefix_mods`, `vicefix_saves`, `vicefix_compat`, and `vicefix_i18n` into a standalone headless executable (`build/tools/vicefix_headless_lab.exe`).

**Capabilities:**
- Renders pixel-exact lossless PNGs at **21:9 (`2560x1080`)** and **16:9 (`1920x1080`)** into `%LOCALAPPDATA%\ViceFix-Workbench\headless_captures\` with **zero GTA VI launch**.
- Runs **22 automated assertions** covering Settings tabs (`Display`, `Graphics` w/ live VRAM telemetry, `Controls` w/ Desktop PPI calibration & rebinds, `Audio` w/ live WASAPI devices, `Game` w/ Online/SixM safety), Achievements (55 Xbox/PS5 + ViceFix milestones), Mods Browser (search bar clearance, Trusted Sources, custom URL validation), First-Time Discovery Cards, Achievement Toasts, Multi-Port discovery, and 12-language i18n coverage.

---

## Tier 2 — Silent, Zero-Focus Background Engine Lab (`~80s` Full E2E)

- **In-Process Bridge:** [src/plugins/mod_manager_bridge/vicefix_lab.hpp](../../src/plugins/mod_manager_bridge/vicefix_lab.hpp)
- **Dev-Only World Agent:** [tools/lab/_vicefix_lab_agent.luau](../../tools/lab/_vicefix_lab_agent.luau)
- **CLI / Orchestrator:** [tools/lab/vicefix_lab.py](../../tools/lab/vicefix_lab.py)
- **MCP Tools:** `vicefix_lab_session`, `vicefix_lab_rpc`, `vicefix_live_screenshot`

**Zero Player Impact Guarantee:**
- `vicefix_lab.hpp` stays completely dormant unless `%LOCALAPPDATA%\ViceFix-Workbench\lab_mode.json` exists on disk (zero background threads, zero named pipes, zero overhead for players).
- `_vicefix_lab_agent.luau` is staged into runner `scripts/` only during a Lab run and automatically removed on `stop`.
- `vise.ini` (`auto_skip_intro` / `skip_intro_videos`) is backed up before launch and restored verbatim on `stop`.

**How Zero-Focus Silent Execution Works:**
1. **Unfocused Launch & Window Guard:** Spawns `larp.exe` with `SW_SHOWNOACTIVATE`, `LARP_UNFOCUSED_FPS=60`, `LARP_DATA_DIR`, and parks the HWND behind all user windows (`HWND_BOTTOM | SWP_NOACTIVATE`) without minimizing (keeping DX12 swapchain rendering live).
2. **Per-Process Silent Audio:** Uses WASAPI `ISimpleAudioVolume::SetMute(TRUE)` strictly on the GTA VI process PID (user's desktop audio remains untouched).
3. **Unfocused Title-Screen Entry:** Uses `larp-hle`'s built-in virtual gamepad slot-0 input script (`LARP_INPUT_SCRIPT` + `LARP_INPUT_SCRIPT_ISOLATE_HOST_PAD=1`) to pass the Scarlett Account Picker automatically inside the emulation layer — zero OS keyboard/mouse events.
4. **Sub-5ms Local Named Pipe RPC (`\\.\pipe\ViceFixLab`, `PIPE_REJECT_REMOTE_CLIENTS`):**
   - Off-thread immediate commands (even while paused!): `ping`, `capture` (unfocused `PrintWindow(PW_RENDERFULLCONTENT)` -> WIC PNG), `window`, `pause.state`, `pause.close`, `discovery`, `ui`, `world`.
   - Script-thread commands: `pause.open`, `phone` (`open`, `close`, `page_down`, `open_app`, `list`), `control` (`PAD::SET_CONTROL_VALUE_NEXT_FRAME`), `focus` (`hold`, `release`, `list`, `trigger`).
   - Luau world agent commands (`vicefix:lab_action` -> `vicefix:lab_reply`): `inspect`, `teleport`, `set_env`, `camera`, `set_stats`, `story_progress`, `spawn_vehicle`, `clear_tasks`, `emit`, `cleanup`.

### Quick Commands
```powershell
# 1. Instant headless UI & subsystem regression check (~1.5s, zero GTA VI)
python .\tools\lab\vicefix_lab.py headless

# 2. Full unattended silent background GTA VI verification suite (~80s, zero focus steal)
python .\tools\lab\vicefix_lab.py run-all --suite list4
```
