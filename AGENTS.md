# ViceFix — Agent & Engineering Instructions

**Project:** ViceFix (GTA VI Gameplay & World Enhancement Ultra-Mod / Engine)  
**Organization:** AC Tech (Brazil-based software company — public contact: `contact@ac-tech.dev`)  
**Canonical Local Root:** `A:\Games\ViceFix`  
**Canonical GitHub Repository:** `https://github.com/AC-Tech-Pro/ViceFix`  
**Distribution Model:** Free open-source mod (optional community donations planned later; zero paywalls, zero dark patterns, zero telemetry).  
**Future Target:** **SixM** custom multiplayer server ecosystem (design every new module for clean client/server separation!).

> **Note on AC Tech Governance:** ViceFix is an owner-directed AC Tech gaming project (`AC-Tech-Pro/ViceFix`). Follow AC Tech's core security, privacy, zero-secret, clean-architecture, and evidence-over-claims standards from `A:\AC-Tech`. Do not copy company administrative documents, private keys, or credentials into this repository. Formal registry enrollment in `A:\AC-Tech\registry\apps.json` (or explicit owner exception under the Arcadia gaming branch decision) is tracked separately by owner authority (`AC-Tech-Pro-Oficial`).

---

## 1. Non-Negotiable ViceFix Quality Constitution

Every feature, enhancement, refactor, and bug fix in ViceFix MUST uphold this baseline quality bar—**zero compromises, zero shortcuts, zero "vibe-coded" approximations**:

1. **Official Game Expansion — Indistinguishable-from-Rockstar Native In-Game UI (Zero Classic Mod Menus):**
   - ViceFix is an **official-style GTA VI expansion**, NEVER a classic mod menu. Everything works through in-world physical interactions, animations, and 1:1 native GTA VI menus/icons/fonts/schemas.
   - **Full 12-Language Native Support & Plain Player Copy:** Auto-detect GTA VI's UI language (`LOCALIZATION::GET_CURRENT_LANGUAGE`) across all 12 supported languages (`en, pt, es, fr, de, it, pl, ru, ko, ja, zh, tr`), and write every label/description in clear everyday player language (zero internal jargon).
   - **Unified Pause Menu (Exact Order):** `Map`, `Game` *(with unified Save Manager)*, `Store`, `Photo Studio`, `Mods` *(own icon)*, `Settings` *(with integrated Display & Graphics)*, `Achievements` *(own icon, exact Stats layout, all 55 Xbox+PS5 achievements + ViceFix tab)*, `Help`, `Quit Game`.
   - In-world contextual prompts & lists MUST only appear in tight physical proximity to the exact object (`<= 2.2m` appliances/beds, `<= 3.8m` vehicles/bays) and use GTA VI's exact native `GameUI.prompt` / `GameUI.menu` (`ListMenu`, never double-polled with `ListMenu.update()`) / native `LT` / `RMB` Focus stack with **zero** overlapping interfaces.
   - 3D Phone Apps -> exact 5-app split (`Sunshine`, `Realty`, `Motors`, `Marine`, `Aviation`), all cloned 1:1 on Sunshine's warm-alabaster design grammar (`#E8E6E2` canvas, `#F8F7F4` cards, `#1E1B3A` navy header + sunset stripe, single `#F47B20` focus ring, zero duplicate tiles).
2. **Full In-Game Animations & Seamless Physical World Interactions:**
   - Never fake physical experiences with silent teleports or bare text toasts when an animation or walk-in world interaction exists.
   - Hotels unlock **real physical MLO doors** (and lobby elevators such as Y Hotel Floor 7 Suite 701) for the purchased duration—**zero teleports** to enter rooms.
   - Eating, drinking, sleeping, vehicle entry (`TASK_ENTER_VEHICLE`), pet adoption petting (`gameplay@gestures@animal_interaction@{jason,lucia}@standing@patting@1h`), and NPC conversations MUST play real GTA VI animations/scenarios and unobstructed camera handoffs leaving the player physically on-site.
   - When browsing vehicles, pets, or properties via an NPC, render the **live 3D asset** (showroom pad vehicle, live pet, or live 3D remote streaming camera at the actual property building).
3. **Contextual World NPCs & Built Environments:**
   - Adopt existing Rockstar ambient/scenario staff when a venue already has a staffed counter (e.g., Y Hotel Ocean Beach front reception desk, with `>= 2.4s` interior stream wait so no clone spawns).
   - For outdoor venues without native booths, construct grounded physical environments (gazebos, glass counters, executive desks, chairs, monitors, desk phones) via tracked async `VISE::_CREATE_OBJECT_TRACKED`, visually verified for zero clipping and zero floating props.
4. **Full Character Voice & Rich Storytelling Dialogue:**
   - Prioritize **native GTA VI ambient speech + viseme lip-sync + speech gestures** (`PED::_PED_APPLY_SPEECH_GESTURES`) first; use high-craft studio fallback WAVs only when native speech cannot play.
   - NPCs tell diverse, rotating multi-beat lore/stories reacting to time of day, weather, owned assets, pets, and active stays (`lib/leonida_dialogue.luau`).
5. **Asset Enhancement Where Needed:**
   - All in-mod property and vehicle photography MUST be **native `>= 960×540` HD** captured in clean daylight with zero HUD/FPS overlays and zero stacked vehicles.
   - Controller and keyboard/mouse button glyphs MUST match GTA VI's real icons (extracted live from `scaleform_platform_xbsx.rpf` `input_icons.gfx` + pixel-matched white KBM keycaps + DualSense support).
6. **Multi-Port & Multi-Input Support:**
   - Every menu and interaction MUST work seamlessly across **Mouse + Keyboard, Xbox Series X/S controllers, and DualSense controllers**, and scale cleanly on both **16:9** and **21:9 ultrawide** displays without clipping or pillarbox distortion.
   - Never ship platform-locked hardcoded workstation paths in code or tools.
7. **Rock-Steady Gameplay Camera & Clean VRAM Hygiene:**
   - **NEVER** call `CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT` periodically (it cycles cinematic camera angles!). Only exit idle cam if `IS_CINEMATIC_IDLE_CAM_RENDERING` is literally `true` (rate-limited), or once right before opening a `GameUI.menu` if `IS_CINEMATIC_CAM_RENDERING` is `true`.
   - **NEVER** call `STREAMING::SET_HD_AREA` during cross-map remote previews or leave interiors pinned indefinitely. Always clean up spawned preview entities with full banish + deferred delete + `SET_MODEL_AS_NO_LONGER_NEEDED`.
8. **Design Every New Feature for Future SixM Multiplayer Portability:**
   - Keep **data definitions / catalogs** (`lib/leonida_catalog.luau`, `lib/leonida_dialogue.luau`), **business state / economy / ownership** (`lib/leonida_storage.luau`, hotels, safehouses, pets), and **client presentation / natives** (`lib/leonida_ui.luau`, `lib/leonida_cinematics.luau`, `lib/leonida_npc_focus.luau`) cleanly decoupled!
   - See `ARCHITECTURE.md` and `docs/sixm-multiplayer-architecture.md` for the exact client/server boundary contract required so ViceFix systems migrate smoothly into an authoritative SixM custom server.

---

## 2. Repository Layout & Single Source of Truth

`A:\Games\ViceFix` is the canonical source of truth. Never make permanent edits only inside `%LOCALAPPDATA%\larp-more-better\bin\` without syncing them back to `A:\Games\ViceFix`.

- `src/plugins/mod_manager_bridge/` — C++20 VISE plugin (`Pause > Mods` Scaleform page, `F11` Direct2D compositor, `scaleform_platform_xbsx.rpf` Xbox icon extractor, Focus coordinator, native speech queue, Homestead ledger sync, Idle Camera fix).
- `src/plugins/classic_mode_vise/` — Rust VISE plugin (Criminal Profile locked to Professional, Shoot Anybody, Draw Weapons Anywhere, Mission Exception).
- `src/plugins/boat_dealer_helper/` — C++20 VISE plugin (clean instant entity delete bridge).
- `src/scripts/` & `src/scripts/lib/` — All 17 strict-typed (`--!strict`) Luau runtime scripts & shared libraries.
- `src/phone/apps/` — Clean alabaster 3D Chromium phone apps (`leonida-motors` + 58 HD photos, `leonida-realty` + 24 HD photos, and `sunshine-patch` unifying ViceGarage & ViceGarageBoats inside Sunshine).
- `src/configs/` — Default INI templates (`classic_mode_vise.ini`, `mod_manager_bridge.ini`).
- `src/assets/` — Custom vector-style GTA VI map icons (`icons/`) and studio fallback voice packs (`voices/`).
- `third_party/vise-sdk/` — Minimal MIT-licensed VISE 1.2.0 C ABI headers/sources enabling standalone C++ compilation.
- `tools/` — Reproducible build (`build-plugins.ps1`), deploy (`deploy-to-runner.ps1`), validation (`validate.ps1`), and icon generators.
- `docs/` — AC Tech governance records (`design/`, `privacy/`, `security/`, `business-rules/`), SixM multiplayer architecture, and verified GTA VI `1.0.2.1` reverse-engineering notes.

---

## 3. Standard Development & Verification Loop

1. **Build native plugins (when editing C++ or Rust):**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\build-plugins.ps1
   ```
2. **Validate all gates before deploying or committing:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\validate.ps1
   ```
   This verifies:
   - Embedded JavaScript syntax (`node --check`) on all 3D phone apps
   - JSON manifest & governance document syntax
   - HD photo resolution gate (`>= 960×540` across all 82 photos)
   - Strict Luau native/syntax validation (`validate-luau-scripts.py --strict` when runner is present)
   - Zero-secret & zero-personal-path hygiene scan
3. **Deploy to local GTA VI VISE runner for live testing:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\deploy-to-runner.ps1
   ```
4. **Live In-Game Visual Verification:**
   - Every visual UI, NPC, interior, animation, camera, and phone app change MUST be verified live in GTA VI `1.0.2.1` with actual screenshots.
   - Always back up and restore the user's story save before/after destructive gameplay test runs, and clear temporary test purchases from `.data/` while preserving user settings.
5. **Security & Privacy Boundaries:**
   - **NEVER** commit API keys, `.env` files, personal paths, user story saves (`SARC*`, `Player~*`), compiled `.asi`/`.dll`/`.exe` binaries, or proprietary Rockstar game archives/executables.
   - Keep `.githooks` active (`git config core.hooksPath .githooks`) on every checkout.
