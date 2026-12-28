# ViceFix — Product & Interface Design Specification

**Status:** Active Baseline (v1.0)  
**Updated:** 2026-12-28  
**App ID:** `vicefix`  
**Owner:** AC Tech (`contact@ac-tech.dev`)  
**Machine Spec:** [docs/design/design-spec.json](docs/design/design-spec.json)

---

## 1. Design Philosophy: Zero-Seam Rockstar-Native Craft

ViceFix does **not** impose an external dark-dashboard "mod menu" aesthetic onto Grand Theft Auto VI. Every player-facing surface belongs organically to Leonida and obeys GTA VI's native Scaleform, HUD, and 3D phone visual language—so an uninitiated player cannot distinguish ViceFix features from built-in Rockstar systems.

At the same time, ViceFix aligns with AC Tech's engineering clarity standards:
- **Zero bloat:** Remove debug/plumbing toggles from player menus; pair every setting with a concise right-column explanation of what it changes and when it applies.
- **No silent errors:** Decline messages (insufficient funds, unavailable berth, active mission protection) use GTA VI's native hint banners with exact actionable amounts.
- **Evidence over claims:** Every UI screen, aspect ratio, and icon set is verified live on-screen in GTA VI `1.0.2.1` (both 16:9 and 21:9 ultrawide).

---

## 2. Surface-by-Surface Visual Contract

### 2.1 `Pause > Mods` (Primary Settings Surface)
- **Implementation:** Real GTA VI in-engine Scaleform Settings screen via VISE ABI 1.1+ (`settings_page_*`).
- **Structure (Debloated 3-Tab Layout):**
  1. `INSTALLED MODS` — High-level overview of active gameplay modules (hides low-level runtime plumbing DLLs).
  2. `GAMEPLAY` — Freedom & Criminal Profile controls (Professional Profile lock, Shoot Anybody, Mission Exception, Draw Weapons Anywhere, Steal Any Car) + Camera & Input (`Disable Idle Camera Permanently`, trainer hotkey).
  3. `WORLD & LIFE` — Economy multiplier, NPC Voice mode (`Native First` / `Studio Custom` / `Muted`), map blips, showroom 3D orbit, companion hunger/combat, sleep recovery.
- **Right Column:** Contextual setting title, clear human-readable description, and live-apply confirmation.
- **Footer Hints:** Native Scaleform prompts (`RESTORE ALL`, `RESTORE DEFAULT`, `BACK`).

### 2.2 `F11` Mod Manager Hub & 3D Showroom Side Panels
- **Ultrawide Geometry Contract (Verified against GTA VI `2560×1081` Settings):**
  - Scale unit: `u = screenHeight / 1080.0` (never pillarbox-center into a 16:9 box on 21:9!).
  - Left panel/list: flush to `x = 32 * u` (`928 * u` width for Mod Manager Hub; `540 * u` width for Pay 'n' Spray-style `#20202C` 3D showroom side panels).
  - Right editorial column / vehicle spec card: anchored flush to `screenWidth - 70 * u` (`660 * u` width).
  - Bottom-right input hints: anchored flush to `screenWidth - 38 * u`, `y = screenHeight - 36 * u`.
  - Showroom balance pill: positioned cleanly below top-right performance overlays (`y = 108 * u`).
- **Color Grammar (GTA VI Native Dark & Magenta Accent):**
  - Panel backdrop: `#20202C` (92–96% opacity) with `#2C2B3D` elevated cards and subtle `1px` hairline dividers.
  - Primary highlight / active row: `#F9F9F9` light bar with `#14141C` dark text (exact GTA VI Settings selection inversion).
  - Accent / toggle pink: `#FD8AB4` (Vice magenta-pink) & `#38D69A` (mint owned/active indicator).
  - Text contrast: `>= 7:1` WCAG AAA for primary labels (`#F6F6FA` on `#20202C`), `>= 4.8:1` WCAG AA+ for secondary descriptions (`#C5C5D6`).

### 2.3 In-World Focus Prompts & `ListMenu`
- **NPC Focus (`LT` / `RMB`):** Single unified Rockstar bottom-right focus stack (`TALK TO <NAME>`, `<PRIMARY ACTION>`). Never render a second prompt stack or duplicate vanilla actions (such as `"Pet"` on dogs).
- **World Lists (Hotel Check-In, Room Minibar, Safehouse Kitchen, Safehouse Garage Bay, Bed Sleep):** Strictly GTA VI's built-in vertical `ListMenu` (`GameUI.menu`) with native `[Space]`/`[A]` selection, bullet dots, and bottom-right `BACK [Ctrl]`/`[B]`.
- **In-Vehicle Safehouse Bay Prompt:** Bottom-right native-matched white keycap `[G]` / `[D-Pad Right]` + `SAFEHOUSE GARAGE SPOT` label (matching Real Garages VI's bay convention without colliding with `[E]`/`[Y]` Exit Vehicle).

### 2.4 3D Phone Apps (`Sunshine`, `Leonida Realty`, `Leonida Motors`)
- **Shared Design Grammar (Modeled 1:1 on Real Garages VI `Sunshine`):**
  - **Canvas:** Warm alabaster `#E8E6E2`; cards `#F8F7F4` with subtle `#DDD9D1` borders.
  - **Top Bar:** Deep Vice navy `#1E1B3A` with warm sunset accent stripe (`#F47B20` -> `#E64E7E`) and pill balance display.
  - **Focus State:** Single crisp `2.5px` `#F47B20` orange focus outline on the active interactive card/button—clear on both D-Pad/Arrow navigation and mouse hover.
  - **Zero Duplication:** `ViceGarage` (118+ space Mega-Lots & Cars) and `ViceGarageBoats` (Marinas & Boat Docks) live cleanly inside `Sunshine > Mega-Lots & Marinas` (`#s-vg`), leaving strictly one Garage app on the phone home screen.
  - **Photography:** Every listing card and detail hero renders a native **`960×540` HD** daytime in-engine photograph (82 total: 58 vehicles + 24 properties) with zero UI/FPS overlays.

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
- **Localization (`en` & `pt-BR` Roadmap):** Current v1.0 in-game strings are authored in English (`en`) matching the GTA VI `1.0.2.1` client locale. All future string tables (`leonida_dialogue.luau`, `leonida_catalog.luau`, phone apps, and SixM UI) MUST externalize user-visible strings behind a locale table supporting **`en` and `pt-BR`** without hardcoding copy inside rendering logic.
- **Accessibility:** Maintain WCAG AA+ text contrast on every card/overlay, never rely on color alone for owned/locked/active states (always pair color with explicit text labels/badges/icons), keep full keyboard + controller navigation with unmistakable focus rings, and support disabling orbital showroom camera motion (`camera_orbit = false`) for reduced motion.
