# ViceFix — Product & Interface Design Specification

**Status:** Active Baseline (v3.0 — Official Expansion Architecture)  
**Updated:** 2026-12-28  
**App ID:** `vicefix`  
**Owner:** AC Tech (`vicefix@ac-tech.dev`)  
**Machine Spec:** [docs/design/design-spec.json](docs/design/design-spec.json)

---

## 1. Design Philosophy: Official Game Expansion (Zero Classic Mod Menus)

ViceFix is **not a traditional mod menu or trainer** — it is designed as an **official-caliber GTA VI game expansion and further development**. Every single feature blends naturally into Leonida with zero seams:

- **World-First Physical Interactions:** Everything happens in the physical world through native GTA VI animations, real props, contextual NPCs, physically traveling to locations, and tight proximity `LT`/`RMB` Focus prompts (`<= 2.2m` for fridges/minibars/beds/bags, `<= 3.8m` for vehicles/RVs/horses/bays) using the exact same layout and input grammar as the base game.
- **Living NPCs, Routines & Audio Priority:** NPCs are realistic inhabitants with real jobs, schedules, appropriate locations, contextual conversations, lip-synced speech, and full animations — never static mannequins. Always prioritize authentic existing in-game Rockstar voice lines, sound effects, animations, and assets first; use Suno AI / ElevenLabs generated audio strictly as a last-resort fallback.
- **100% Native 1:1 In-Game UI:** Whenever a menu or bar is required, it uses GTA VI's exact native Scaleform/DX12 surfaces, native Stats/Settings/ListMenu/Focus schemas, genuine game fonts, 1:1 native icons, and Rockstar proportions — with zero invented overlays or trainer windows.
- **Surpass Every Reference Bar:** Research community mods and servers to learn proven mechanics, but never treat external mod quality as the ceiling — every ViceFix system aims for higher physics depth, fuller animations, cleaner native integration, and seamless SixM multiplayer architecture.
- **Autonomous Zero-Focus Verification Standard:** All UI and live engine verification runs through ViceFix's 2-Tier Autonomous Testing Lab ([docs/design/autonomous-testing-lab.md](docs/design/autonomous-testing-lab.md)) — instant headless UI rendering (`vicefix_headless_lab.exe`) plus silent, zero-focus-steal background GTA VI pipe automation (`\\.\pipe\ViceFixLab`).
- **Unified Pause Menu Architecture (Exact 9-Item Order):**
  1. `Map`
  2. `Game` *(includes unified Multi-Port Save Manager — zero duplicate Save menus)*
  3. `Store`
  4. `Photo Studio`
  5. `Mods` *(dedicated custom Rockstar-style icon)*
  6. `Settings` *(contains `Display` & `Graphics` categories, DLSS 5 Neural Rendering, Benchmark, and Cross-Port Import/Copy)*
  7. `Achievements` *(dedicated custom Trophy icon, exact native **Stats** layout, all 55 Xbox + PS5 achievements/trophies + Platinum + `ViceFix` tab + refined native unlock popup)*
  8. `Help`
  9. `Quit Game` *(native full-screen confirmation alert with Save & Quit)*
- **Full 12-Language Localization (Auto-Matched to Game Language):** Automatically reads GTA VI's active UI language via `LOCALIZATION::GET_CURRENT_LANGUAGE` and renders every menu, setting, achievement, prompt, and notification natively in all 12 supported languages (`English`, `Português`, `Español`, `Français`, `Deutsch`, `Italiano`, `Polski`, `Русский`, `한국어`, `日本語`, `中文`, `Türkçe`).
- **Clear Everyday Player Language:** Zero internal developer jargon (`MLO`, `INI`, `VK`, `QPC`, `SHA-256`, `ABI`, `SARC`, raw cvar keys) in player-facing menus, labels, or descriptions. Every option explains clearly what it does for the player.
- **Evidence Over Claims:** Every UI screen, aspect ratio (16:9 & 21:9 ultrawide), icon, animation, and benchmark infographic is verified live on-screen in GTA VI `1.0.2.1`.

---

## 2. Surface-by-Surface Visual Contract

### 2.1 `Pause > Settings` (`Display` & `Graphics` Integrated)
- **Implementation:** Integrated cleanly into GTA VI's native `Pause > Settings` (`Display` & `Graphics` tabs/categories via VISE ABI 1.11 Scaleform `settings_page_*` + `settings_section_add` bridge) with zero separate top-level `Graphics` clutter.
- **Categories:** Display & Resolution, HDR & Brightness, Upscaling & Frame Generation, DLSS 5 Neural Rendering (native FP16/Standard — zero ReShade), Lighting & Ray Tracing, Shadows & Reflections, Textures & World Detail, Graphics Benchmark (standardized 4-scene test, last 10 runs history, Desktop PNG infographic export), and Cross-Port Settings Import/Copy.

### 2.2 `Pause > Game` (Unified Save Manager)
- Substitutes/unifies story saving and multi-port sync cleanly inside `Game` (automatic multi-port sync on every story save, one-click Save to All Ports, automatic safety backups, and cross-port slot import — zero duplicate top-level Save menus).

### 2.3 `Pause > Achievements` (Exact Native `Stats` Screen Layout)
- Modeled 1:1 on GTA VI's measured `Stats` screen (`Look.map` dark top tab strip with `LB`/`RB` pills and pink-underlined tabs `ALL | STORY | EXPLORATION | COMBAT & CRIME | VICEFIX`, left trophy & completion showcase card, right hairline-divided Stats rows with Platinum/Gold/Silver/Bronze icons, Gamerscore, and progress bars).
- Covers all **55 official Xbox & PlayStation 5 achievements/trophies** (`Vice Got a Price!` Platinum + 2 Gold + 6 Silver + 46 Bronze = `1,000 G`) plus ViceFix milestones under the clean `ViceFix` tab (zero `[VICEFIX LOCKED]` tags).
- Accompanied by a refined Rockstar-native slide-in **Achievement Unlocked** popup banner overriding port overlays.

### 2.4 `Pause > Mods`
- Dedicated Rockstar-native Scaleform hub (`INSTALLED MODS`, `MOD BROWSER`, `CONFIGS & 1P`, `GAMEPLAY`) with one-click verified installation/uninstallation and live in-game configuration of all installed mods.

### 2.5 3D Showroom Side Panels, In-World Prompts & Unified 4-App Sunshine Phone Suite
- **Ultrawide Geometry Contract (`u = screenHeight / 1080.0`):** Left panel flush to `32 * u`, right editorial column anchored to `screenWidth - 70 * u`, bottom-right input hints flush to `screenWidth - 38 * u`.
- **In-World Focus Prompts & `ListMenu`:** Strict proximity-only world interactions (`GameUI.prompt` / `LT` / `RMB` Focus / `GameUI.menu`), global UI overlap mutex, native animations & HUD bar refills with zero post-action bottom banner spam.
- **Unified 4-App Alabaster Phone Suite (Cloned 1:1 on Sunshine's Warm-Alabaster Grammar, powered by ViceFix's self-owned `vicefix_phone.asi` + `vicefix_phone_host.exe`):** `Sunshine` (unified Homes, Mansions, Garages, Stored Vehicles, Hotels & Enclosures), `Motors` (Cars, Trucks, Bikes & 4 Buyable/Sleepable RVs), `Marine` (Boats & Cabin Superyachts), and `Aviation` (Planes & Helicopters) — with stock `Settings` always placed last on the phone home grid, backed by 86 native HD zero-HUD photographs. Yields cleanly if a user explicitly installs `rgvi-phone.asi`.

### 2.6 External Branding (Installer, GitHub & Docs Only)
- Official GTA VI-inspired ViceFix vector & raster branding assets are stored in `A:\Assets\Images\ViceFix\` (transparent SVGs, multi-res `.ico`, square icon PNG, wide banner PNG) for repository, documentation, and future installer usage — never replacing native GTA VI in-game art.

---

## 3. Input Glyph & Multi-Port Contract

| Action | Xbox Series X/S (Extracted from `input_icons.gfx`) | DualSense | Keyboard & Mouse (`larp.exe`) |
| --- | --- | --- | --- |
| Primary / Accept / Select | Genuine `Main_Button_A` | Cross (`×`) | White rounded keycap `[Space]` / `LMB` |
| Back / Cancel | Genuine `Main_Button_B` | Circle (`○`) | White rounded keycap `[Ctrl]` / `Esc` |
| Secondary / Talk / Restore Default | Genuine `Main_Button_X` | Square (`□`) | White rounded keycap `[F]` |
| World Interact / Restore All | Genuine `Main_Button_Y` | Triangle (`△`) | White rounded keycap `[E]` |
| Focus NPC / Pet | Genuine `Main_Button_LT` | `L2` | `RMB` (hold) |
| Previous / Next Tab | Genuine `Main_Button_LB` / `RB` | `L1` / `R1` | `[Q]` / `[Tab]` |
| In-Vehicle Garage Bay | `D-Pad Right` | `D-Pad Right` | `[G]` |
| Mod Manager Quick Hub | `Pause > Mods` | `Pause > Mods` | `[F11]` or `Pause > Mods` |

---

## 4. Theme, Localization & Accessibility Posture (AC Tech Alignment)

- **Theme Modes (Scoped Native Game Exception):** In-game HUD/Pause/Showroom surfaces match GTA VI's dark Scaleform theme (`#20202C`) while 3D Phone apps follow GTA VI / Sunshine's light alabaster theme (`#E8E6E2`). Future standalone companion/web tools (e.g., SixM server control panel or ViceFix installer) MUST support full Light & Dark mode following system preference.
- **Localization (Full 12-Language Native Parity):** ViceFix auto-detects GTA VI's active UI language (`LOCALIZATION::GET_CURRENT_LANGUAGE`) and localizes all UI surfaces across all 12 languages shipped by GTA VI (`en`, `pt`, `es`, `fr`, `de`, `it`, `pl`, `ru`, `ko`, `ja`, `zh`, `tr`) with full UTF-8/Cyrillic/CJK glyph support.
- **Player-First Copy Standard:** Every menu title, tab, option label, and right-column description MUST be written in clear, natural language understandable by everyday players (zero internal jargon or raw config keys).
- **Accessibility:** Maintain WCAG AA+ text contrast on every card/overlay, never rely on color alone for owned/locked/active states (always pair color with explicit text labels/badges/icons), keep full keyboard + controller navigation with unmistakable focus rings, and support disabling orbital showroom camera motion (`camera_orbit = false`) for reduced motion.
