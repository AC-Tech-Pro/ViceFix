# VicePlus (V+, formerly ViceFix) — Agent & Engineering Instructions

**Project:** VicePlus / `V+` (GTA VI Gameplay, Immersion & World Engine; formerly *ViceFix*)  
**Organization:** AC Tech (Brazil-based software company — VicePlus contact: `vicefix@ac-tech.dev`)  
**Canonical Local Root:** `A:\Games\ViceFix`  
**Canonical GitHub Repository:** `https://github.com/AC-Tech-Pro/VicePlus`  
**Distribution Model:** Free open-source mod (optional community donations planned later; zero paywalls, zero dark patterns, zero telemetry).  
**Future Target:** **SixM** custom multiplayer server ecosystem (design every new module for clean client/server separation!).

> **Note on AC Tech Governance:** VicePlus is an owner-directed AC Tech gaming project (`AC-Tech-Pro/VicePlus`). Follow AC Tech's core security, privacy, zero-secret, clean-architecture, and evidence-over-claims standards from `A:\AC-Tech`. Do not copy company administrative documents, private keys, or credentials into this repository. Formal registry enrollment in `A:\AC-Tech\registry\apps.json` (or explicit owner exception under the Arcadia gaming branch decision) is tracked separately by owner authority (`AC-Tech-Pro-Oficial`).

---

## 1. Non-Negotiable ViceFix Immersion & Engineering Constitution

Every single feature, enhancement, refactor, and bug fix in ViceFix MUST obey this permanent design constitution — **zero compromises, zero shortcuts, zero invented UI**:

1. **ZERO Invented Interfaces — The Character Has Eyes, a Body & Native `LT` Focus:**
   - **We NEVER invent custom interfaces, overlays, HUD status boxes, tickers, CCTV/alarm warning popups, or toast narrators.** The interfaces already built into GTA VI are sufficient.
   - Players experience the world through their **character's eyes (camera)**, **body (animations & movement)**, and **native `LT` / `RMB` Focus** on physical people and objects in-world (just like vanilla GTA VI food, vehicles, doors, shops, and robberies). For example, to see cards on a table, chips in a pot, a roulette wheel, or cash in a safe, the player simply looks at them in-world with their camera.
   - **Exception — Explicit Native UI Modification Requests Only:** Only when the user explicitly requests UI (e.g., Pause Menu tabs or 3D Phone Apps), strictly modify or extend GTA VI's real native Scaleform / Chromium interfaces 1:1 with zero overlapping menus and full 12-language support (`LOCALIZATION::GET_CURRENT_LANGUAGE`: `en, pt, es, fr, de, it, pl, ru, ko, ja, zh, tr`):
     - **Unified Pause Menu (Exact Order):** `Map`, `Game` *(with unified Save Manager)*, `Store`, `Photo Studio`, `Mods` *(own icon)*, `Settings` *(with integrated Display & Graphics)*, `Achievements` *(own icon, exact Stats layout, all 55 Xbox+PS5 achievements + VicePlus tab)*, `Help`, `Quit Game`.
     - **3D Phone Apps (Exact 4-App Split):** `Sunshine` *(unified Homes, Mansions, Garages, Stored Vehicles, Hotels & Enclosures)*, `Motors`, `Marine`, `Aviation` *(with stock `Settings` always last)*, all cloned 1:1 on Sunshine's warm-alabaster grammar (`#E8E6E2` canvas, `#F8F7F4` cards, `#1E1B3A` navy header + sunset stripe, single `#F47B20` focus ring, circular icons, zero duplicate tiles).
2. **Massive Preference for Real Existing In-Game Rockstar Assets, Systems & Engine Reverse Engineering:**
   - **ALWAYS reverse-engineer GTA VI `1.0.2.1` FIRST** before creating anything new. Investigate `game_scarlett_master.exe`, `script.rpf`, `anim.rpf`, `audio.rpf`, `levels.rpf`, `data.rpf`, `common.rpf`, `textures.rpf`, and `profiles/natives.1.0.2.1.json` using our local **`gtavi-rpf`** and **`vicefix-engine`** MCP servers, `vicerpf`, `rizin`, `capstone`, and Blender.
   - Prefer **existing in-game Rockstar assets, props, MLO interiors, lighting, audio banks, speech lines, animations, scenarios, physics simulations (e.g., `MISC::_START_POOL_TABLE_SIMULATION`), and native gameplay systems** (e.g., Rockstar's real bank robbery sites, safes, lootables, security guard AI, and bank weapon rules) over synthetic replacements.
   - Manipulate, hook, and extend the game engine directly in C++/Rust when needed for total, authentic control.
3. **100% Walk-In Physical World Continuity (Zero Teleports):**
   - Never fake physical movement with silent teleports when walking through doors, elevators, hallways, or interiors is possible.
   - Hotels unlock **real physical MLO doors** and elevators (e.g., Y Hotel Floor 7 Suite 701); buildings and interiors (e.g., `nm_38_casino`) open real physical doorways so the player walks inside seamlessly.
   - Eating, drinking, sleeping, vehicle entry (`TASK_ENTER_VEHICLE`), pet interaction (`gameplay@gestures@animal_interaction@{jason,lucia}@standing@patting@1h`), table games, bar service, and robberies MUST play real in-world animations and unobstructed camera handoffs leaving the player physically on-site.
4. **Living Context-Aware NPCs & Smart Multi-Step Action Chains:**
   - Adopt existing Rockstar ambient/scenario staff whenever a venue already has a staffed counter (e.g., Y Hotel Ocean Beach front desk, with `>= 2.4s` interior stream wait so no clone spawns).
   - Every NPC MUST behave logically for **who they are, where they are, and who they are talking to**:
     - Prioritize **native GTA VI ambient speech + viseme lip-sync + speech gestures** (`PED::_PED_APPLY_SPEECH_GESTURES`) with distinct lines for **Lucia vs. Jason**; use **Suno AI / ElevenLabs** studio fallback WAVs strictly as a **last resort** only when no authentic in-game native voice line or SFX exists.
     - NPCs NEVER merely stand idle as mannequins — they hold **real jobs, daily routines, appropriate locations, and complex multi-step action chains** (patrolling, serving, tending tables/stables/registers, reacting to time of day, weather, player ownership, weapons drawn, trespassing, and crimes).
     - Security & bank-grade guards NEVER cower during crimes or robberies — showing a weapon or stealing inside high-security venues immediately triggers authentic violent lethal guard engagement, panicked civilians/staff, native site alarm, and real VCPD wanted escalation without synthetic warning popups.
5. **High Complexity & Craftsmanship Bar (Surpass Every Reference):**
   - Never ship low-complexity approximations as "finished". Research existing community mods to learn good ideas, **never take their quality level as our ceiling — always aim significantly higher** with deeper physics, fuller animations, living routines, and 1:1 Rockstar polish. See [docs/design/immersion-and-re-charter.md](docs/design/immersion-and-re-charter.md) for the formal charter and tracked overhaul mandates.
6. **Multi-Port, Multi-Input & Rock-Steady Engine Hygiene:**
   - Every interaction MUST work seamlessly across **Mouse + Keyboard, Xbox Series X/S, and DualSense controllers**, scaling cleanly on **16:9** and **21:9 ultrawide** displays, with zero hardcoded workstation paths in repo code.
   - **NEVER** call `CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT` periodically (it cycles cinematic angles!). Only exit idle cam if `IS_CINEMATIC_IDLE_CAM_RENDERING` is literally `true` (rate-limited), or once before opening a `GameUI.menu` if `IS_CINEMATIC_CAM_RENDERING` is `true`.
   - **NEVER** call `STREAMING::SET_HD_AREA` during cross-map remote previews or leave interiors pinned indefinitely. Always clean up spawned entities with banish + `_DELETE_ENTITY_DEFERRED` + `SET_MODEL_AS_NO_LONGER_NEEDED`.
   - **NEVER** spawn MLO-only room meshes (`int_*_vault_*`) via `CREATE_OBJECT_TRACKED` or create zero-area degenerate collision triangles / off-origin `phBoundBox` bounds (causes `0x80000003` at `+0xcb5a5b`).
8. **MANDATORY DEFAULT Testing & Interaction Workflow — Autonomous Headless & Silent Background Lab:**
   - **ALL agentic testing, rendering, input automation, world staging, and live visual verification MUST default to our 2-Tier Autonomous Testing Lab** ([docs/design/autonomous-testing-lab.md](docs/design/autonomous-testing-lab.md)) — **NEVER** resort to slow, focus-stealing manual OS keyboard/mouse `SendInput` loops or asking the user to keep GTA VI focused!
   - **Tier 1 (Zero-GTA-VI Headless UI & Subsystem Lab — `~1.5s`):** Use `vicefix_lab_headless` / `python .\tools\lab\vicefix_lab.py headless` for all UI/layout/hardware/settings/achievements/mods verification before launching the game.
   - **Tier 2 (Silent, Zero-Focus Background Engine Lab — `\\.\pipe\ViceFixLab`):** Use `vicefix_lab_session` / `vicefix_lab_rpc` / `python .\tools\lab\vicefix_lab.py run-all` for all 3D world, NPC, animation, camera, physics, vehicle, horse, surf/skate, job, and co-op verification (`SW_SHOWNOACTIVATE` + `HWND_BOTTOM`, per-process WASAPI mute, `LARP_INPUT_SCRIPT` virtual gamepad boot, `PAD::SET_CONTROL_VALUE_NEXT_FRAME` control injection, virtual Focus Coordinator, and unfocused `PrintWindow(PW_RENDERFULLCONTENT)` PNG capture).

---

## 2. Installed Reverse-Engineering, Asset & Live-Engine Workbench

Use these tools **FIRST** whenever investigating GTA VI `1.0.2.1`, designing a new feature, fixing a bug, or inspecting existing Rockstar assets & systems:

- **`gtavi-rpf` MCP Server** (`vicerpf.exe mcp` over GTA VI `1.0.2.1` package):
  - List, find, full-text search, cross-reference (`refs`), hash/reverse-hash (`whatis`), read, extract, and convert **every RPF9 archive** in GTA VI (`script.rpf`, `anim.rpf`, `audio.rpf`, `levels.rpf`, `common.rpf`, `data.rpf`, `textures.rpf`, `story000`, `shared_minigame000`):
  - Decodes PSIN/RBF0 metadata & robbery/scenario configs to XML, text tables to JSON, textures (`.ttpf`) to PNG/DDS, AWC audio/speech to WAV/Opus, and 3D `.zdr` models to **glTF** for Blender!
- **`vicefix-engine` MCP Server** ([tools/vicefix_mcp/server.py](tools/vicefix_mcp/server.py)):
  - `gtavi_search_natives` / `gtavi_search_assets` / `gtavi_hash_lookup` — millisecond SQLite FTS5 index over all GTA VI `1.0.2.1` natives (with verified VISE Luau signatures) + 600K+ Rockstar asset/anim/scenario/audio/prop/MLO names with precomputed `JOAAT32` & `Murmur3-64` hashes.
  - `gtavi_disasm` / `gtavi_ghidra_decompile` / `gtavi_aob_scan` / `gtavi_search_exe_strings` / `gtavi_inspect_crash` / `gtavi_rizin_cmd` — real **`capstone` + `lief` + `rizin` + headless `Ghidra 12.2`** x86-64 disassembly, full C pseudo-code decompilation, AOB scanning, string discovery, and automatic crash stack symbolization on `game_scarlett_master.exe`.
  - `gtavi_inspect_zdr` — inspects RAGE9 `.zdr` / `.ztyp` / `.zbn` / `.dgtex` headers, bounds, and texture slots.
  - `vicefix_live_exec` / `vicefix_live_inspect` / `vicefix_live_screenshot` — dev-only live GTA VI Luau REPL, world/interior/robbery-site inspector, and zero-focus background PNG capture (enabled strictly via `%LOCALAPPDATA%\ViceFix-Workbench\`, never shipped to players).
  - `vicefix_lab_headless` / `vicefix_lab_rpc` / `vicefix_lab_session` — **2-Tier Autonomous Headless & Silent Background Lab** ([docs/design/autonomous-testing-lab.md](docs/design/autonomous-testing-lab.md)): Tier 1 (`vicefix_headless_lab.exe`, ~1.5s, zero GTA VI launch) renders all ViceFix native UI surfaces at 16:9 & 21:9 with 22 automated checks; Tier 2 (`tools/lab/vicefix_lab.py run-all`) boots GTA VI silently in background (`HWND_BOTTOM`, WASAPI per-process mute, `LARP_INPUT_SCRIPT` virtual pad, `\\.\pipe\ViceFixLab` RPC, unfocused `PrintWindow` PNG capture — zero OS keystrokes or focus steal!).
  - `vicefix_build_validate` — single-call build of all 5 C++/Rust plugins, 193 Rust tests, 5/5 validation gates, and runner deployment.
- **`blender` MCP Server** + Blender `5.x` + Python `trimesh` / `pygltflib` — full 3D inspection, UV editing, and compositing of glTF/OBJ assets extracted from GTA VI RPF9 archives.
- **Persistent Local Workbench (`%LOCALAPPDATA%\ViceFix-Workbench\`):** Houses `vicerpf.exe`, `catalog.db`, `names.txt`, `vise-upstream` RAGE9 compilers, `donors/`, `extracted/`, and `captures/` cleanly outside git. Recreate or refresh anytime via `pwsh -ExecutionPolicy Bypass -File .\tools\workbench\setup-workbench.ps1`.

---

## 3. Repository Layout & Single Source of Truth

`A:\Games\ViceFix` is the canonical source of truth. Never make permanent edits only inside `%LOCALAPPDATA%\larp-more-better\bin\` without syncing them back to `A:\Games\ViceFix`.

- `src/plugins/mod_manager_bridge/` — C++20 VISE plugin (`Pause > Mods` Scaleform page, `scaleform_platform_xbsx.rpf` Xbox icon extractor, universal NPC & 3D Object `LT` Focus coordinator, native speech queue, Homestead ledger sync, Idle Camera fix, diegetic Casino engine).
- `src/plugins/classic_mode_vise/` — Rust VISE plugin (Criminal Profile locked to Professional, Shoot Anybody, Draw Weapons Anywhere, Mission Exception).
- `src/plugins/native_first_person/` & `src/plugins/native_quit/` — Rust VISE plugins (first-person camera & native quit).
- `src/plugins/boat_dealer_helper/` — C++20 VISE plugin (clean instant entity delete bridge).
- `src/scripts/` & `src/scripts/lib/` — All 26 strict-typed (`--!strict`) Luau runtime scripts & shared libraries.
- `src/phone/apps/` — Clean alabaster 3D Chromium phone apps (`sunshine-patch`, `leonida-realty`, `leonida-motors`, `leonida-marine`, `leonida-aviation`).
- `src/configs/` — Default INI templates & approved sources manifest.
- `src/assets/` — Custom vector-style GTA VI map icons (`icons/`) and studio fallback voice packs (`voices/`).
- `third_party/vise-sdk/` — Minimal MIT-licensed VISE 1.2.0 C ABI headers/sources enabling standalone C++ compilation.
- `tools/` — Reproducible builds (`build-plugins.ps1`), deploy (`deploy-to-runner.ps1`), validation (`validate.ps1`), icon generators, RAGE9 asset compiler (`casino_assets/`), persistent workbench setup (`workbench/`), and custom **`vicefix-engine` MCP server** (`vicefix_mcp/`).
- `docs/` — AC Tech governance records (`design/`, `privacy/`, `security/`, `business-rules/`), Immersion & RE Charter, SixM multiplayer architecture, and verified GTA VI `1.0.2.1` reverse-engineering notes.

---

## 4. Standard Development & Verification Loop

1. **Research & Reverse-Engineer First:** Query `gtavi-rpf` & `vicefix-engine` MCP tools to inspect real GTA VI assets, scripts, natives, animations, audio banks, and binary implementations before writing code.
2. **Build native plugins (when editing C++ or Rust):**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\build-plugins.ps1
   ```
3. **Validate all gates before deploying or committing:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\validate.ps1
   ```
   Verifies embedded phone JS (`node --check`), JSON manifests & governance schemas, HD photo resolution (`>= 960×540`), strict Luau native/syntax validation (`validate-luau-scripts.py --strict`), and zero-secret / zero-personal-path hygiene scan.
4. **Deploy to local GTA VI VISE runner for live testing:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\deploy-to-runner.ps1
   ```
5. **Autonomous Zero-Focus Visual Verification (Mandatory Default):**
   - Run **Tier 1 Headless Lab** (`python .\tools\lab\vicefix_lab.py headless`) for instant `~1.5s` 16:9 + 21:9 UI/layout/subsystem verification.
   - Run **Tier 2 Silent Background Engine Lab** (`python .\tools\lab\vicefix_lab.py run-all --suite <suite>`) to verify every visual, NPC, interior, animation, camera, physics, and interaction change live in GTA VI `1.0.2.1` with actual unfocused DX12 screenshots — zero OS keystrokes, zero focus steal, zero audio disruption.
   - Always back up and restore the user's story save before/after destructive gameplay test runs, verify `vise.ini` is restored, and keep dev lab markers (`lab_mode.json`, `_vicefix_lab_agent.luau`) strictly out of player installs.
6. **Security & Privacy Boundaries:**
   - **NEVER** commit API keys, `.env` files, personal paths, user story saves (`SARC*`, `Player~*`), compiled `.asi`/`.dll`/`.exe` binaries, generated `.zdr`/`.ztyp`/`.dgtex` streams, SQLite workbench indexes, or proprietary Rockstar game archives/executables.
   - Keep `.githooks` active (`git config core.hooksPath .githooks`) on every checkout.
