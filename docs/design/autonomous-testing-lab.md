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
- Runs **36 automated assertions** covering Settings tabs (`Display`, `Graphics` w/ live VRAM telemetry, `Controls` w/ Desktop PPI calibration & rebinds, `Audio` w/ live WASAPI devices, `Game` w/ Online/SixM safety), Achievements (55 Xbox/PS5 + ViceFix milestones), Mods Browser (search bar clearance, Trusted Sources, custom URL validation), First-Time Discovery Cards, Achievement Toasts, Multi-Port discovery, and 12-language i18n coverage.

---

### Offline gameplay checks

Run from the repository root. The two JavaScript checks load their dependencies from a separate directory. Pass its path as the first argument if it is outside the default build folder. Use a local Chromium executable through `VICEFIX_QA_CHROMIUM` or install the browser once with the local Playwright CLI.

```powershell
npm install --prefix build/luau-qa --no-audit --no-fund --ignore-scripts luau-web@1.5.1 playwright
& .\build\luau-qa\node_modules\.bin\playwright.cmd install chromium
node tools/lab/test_gameplay.mjs
node tools/lab/test_phone.mjs
python tools/lab/test_lab_isolation.py
python tools/casino_assets/test_casino_assets.py
```

The gameplay checks compile the Luau sources and exercise selected production functions with native calls stubbed. The browser checks run both Sunshine views and Marine against simulated phone replies, including a late response after an action. The Python checks mock process creation and phone navigation and exercise the independent casino ledger. They verify that the lab waits for registration and a stable grid before launching an app. The casino tests use the same Python helpers as the asset compiler, synthetic door and occlusion buffers, and the wheel order from the native game logic. They do not start the game.

## Tier 2 — Silent, Zero-Focus Background Engine Lab (`~80s` Full E2E)

- **In-Process Bridge:** [src/plugins/mod_manager_bridge/vicefix_lab.hpp](../../src/plugins/mod_manager_bridge/vicefix_lab.hpp)
- **Dev-Only World Agent:** [tools/lab/_vicefix_lab_agent.luau](../../tools/lab/_vicefix_lab_agent.luau)
- **CLI / Orchestrator:** [tools/lab/vicefix_lab.py](../../tools/lab/vicefix_lab.py)
- **MCP Tools:** `vicefix_lab_session`, `vicefix_lab_rpc`, `vicefix_live_screenshot`

### Isolating the story and other ports

Select a source runner with `VICEFIX_RUNNER_ROOT`. Keep a recovery copy and the pre-run save hashes. The workbench must be outside the source runner and have enough space for a copy of its binaries, plugins, scripts, settings and game data. Keep saves, logs and captures outside Git.

- The launcher copies the runner into `lab_runner` and gives the child a separate profile in `lab_home`. Mods can write next to their own files, while the game uses its own story directory. Only the copies receive the VISE changes, lab marker and agent.
- Rebuild and deploy the bridge with the launcher. Check the child PID and `port_isolation` in the ping reply. Lab sessions hide all other ports at startup and disable cross-port save writes. The lab cannot certify actual multi-port sync.
- Use the same source runner and workbench for start and stop. Stop only ends the identified lab child. Verify the pre-run hashes and that the temporary runner and marker are gone. The private shader cache persists between runs. Run `python tools/lab/test_lab_isolation.py` before live work.
- For a cold shader cache, the initial title screen can take longer than the default pulse window. Set `VICEFIX_LAB_BOOT_SECONDS` between 50 and 150 on an isolated runner and leave enough extra time with `--wait` for story loading.

**How Zero-Focus Silent Execution Works:**
1. **Unfocused Launch & Window Guard:** Spawns `larp.exe` with `SW_SHOWNOACTIVATE`, `LARP_UNFOCUSED_FPS=60`, `LARP_DATA_DIR`, and parks the HWND behind all user windows (`HWND_BOTTOM | SWP_NOACTIVATE`) without minimizing (keeping DX12 swapchain rendering live).
2. **Per-Process Silent Audio:** Uses WASAPI `ISimpleAudioVolume::SetMute(TRUE)` strictly on the GTA VI process PID (user's desktop audio remains untouched).
3. **Unfocused Title-Screen Entry:** Uses `larp-hle`'s built-in virtual gamepad slot-0 input script (`LARP_INPUT_SCRIPT` + `LARP_INPUT_SCRIPT_ISOLATE_HOST_PAD=1`) to pass the Scarlett Account Picker automatically inside the emulation layer — zero OS keyboard/mouse events.
4. **Sub-5ms Local Named Pipe RPC (`\\.\pipe\ViceFixLab`, `PIPE_REJECT_REMOTE_CLIENTS`):**
   - Off-thread immediate commands (even while paused!): `ping`, `capture` (unfocused `PrintWindow(PW_RENDERFULLCONTENT)` -> WIC PNG), `window`, `pause.state`, `pause.close`, `discovery`, `ui`, `world`.
   - Script-thread commands: `pause.open`, `phone` (`open`, `close`, `page_down`, `open_app`, `list`), `control` (`PAD::SET_CONTROL_VALUE_NEXT_FRAME`), `focus` (`hold`, `release`, `list`, `trigger`).
   - Luau world agent commands (`vicefix:lab_action` -> `vicefix:lab_reply`): `inspect`, `probe_path`, `teleport`, `set_env`, `camera`, `set_stats`, `story_progress`, `spawn_vehicle`, `clear_tasks`, `emit`, `cleanup`.

### Casino settlement check

The lab agent records the native close events for the nine tables and machines exercised in the casino suite. The Python runner reads the casino JSON from the disposable copy before and after play. It combines wallet, checking and chips so buying chips does not look like a win. It compares the difference with the sum of the results and verifies wager volume, hand counts, poker and pool wins, and the ending progressive pool. Only table IDs and discrepancies go into the ledger report.

A missing receipt, duplicate table, unexpected order or unreadable save fails this check. Run without unrelated income or purchases. A pass covers this sequence within one session.

The table check scores the blackjack stand, red bets on both wheels and the baccarat Player bet from the final scene. For craps it follows the whole Pass Line through a natural, craps, point or seven-out. A held line must produce exactly one stake in the session total. The lab holds the same virtual shoulder button used for a poker peek and captures both dice. Check the pips against the throws in the report. The slot check reads the stopped angles, converts the centre row into symbols and calculates the payline independently of the native receipt. These checks read scene data and still require visual review of the actual captures.

The casino suite stages the player by the manager's safe briefly and then returns to the public floor. Leaving a disposable session unattended in the office can attract security and interfere with subsequent suites.

The bar checks run after table settlement. The lab walks away during the first pour, checks the wallet and checking account, then submits duplicate orders at the main and VIP counters. A completed order should take $35 or $5,000 once, after the pour. Each counter must become available again.

The heist suite checks a door, the fuse box and an interrupted safe attempt before testing the safe, cage and ATM. It requires six in-range cash props with live entities and enabled Focus actions. It compares each wallet change with the heist record in the disposable runner, checks that checking remains unchanged, and attempts duplicate pickups. A complete run adds three heists. A screenshot or a dispatch receipt alone cannot pass these checks.

The dealer suite reads the nine seller locations from the staged catalog. Each seller must resolve to a live entity with an enabled action within 4.5 metres. Static sightlines from the player and from the inspection camera must both be clear. Review the screenshots as well. A narrow pole can miss a ray and still intersect a desk.

The lab uses scripted staging and dispatches Focus actions by ID. Physical input, manual aiming and a continuous escape under pursuit still need playtesting. The test copy omits the optional MFG Unlocker panel so the capture shows the whole game. The source runner keeps the panel.

Run `python tools/lab/test_casino_reload.py` separately with no other runner active and enough funds in the copied profile for the quick purchase. It starts two disposable sessions, seeds a synthetic legacy record into the first one and repeats the exchange with the saved casino record in a fresh process. Only that mod record carries over. The underlying game story is copied afresh each time. This test does not validate native story autosaves.

### Installer parity

With the game closed, run `python tools/beta/test_setup.py <console-fixture.exe> --gui <VicePlusSetup.exe> --payload <runtime.zip>`. The first executable is the console test harness. Both executables must contain the same archive. The check validates the Windows subsystem of each binary, runs the console installer against a disposable runner, compares the installed scripts, plugins and streams to the archive and checks repair and uninstall. This does not exercise the desktop window or the game launcher.

### Quick Commands
```powershell
# 1. Instant headless UI & subsystem regression check (~1.5s, zero GTA VI)
python .\tools\lab\vicefix_lab.py headless

# 2. Full unattended silent background GTA VI verification suite (~80s, zero focus steal)
python .\tools\lab\vicefix_lab.py run-all --suite list4

# Stage casino rooms and test live games. Review every capture after the run.
python .\tools\lab\vicefix_lab.py run-all --suite casino --wait 160

# Start with fresh cooldowns for robberies. Verify sellers separately.
python .\tools\lab\vicefix_lab.py run-all --suite heist --wait 160
python .\tools\lab\vicefix_lab.py run-all --suite dealers --wait 160

# Check the standalone host in a new disposable copy.
python .\tools\lab\vicefix_lab.py run-all --suite standalone_phone --wait 160
```
