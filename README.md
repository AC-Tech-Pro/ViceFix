# ViceFix

**An open-source GTA VI gameplay, immersion, and native UI ultra-mod engine by AC Tech.**

ViceFix expands Grand Theft Auto VI (`1.0.2.1` via VISE `1.2.0`) with deeply integrated world systems—physical dealerships with live 3D browsing, walk-in hotels with paid stays and room service, full safehouse amenities on all 18 buyable homes, living companions, native in-game menus, and clean 3D phone apps—built to feel **indistinguishable from Rockstar's native game experience**.

> **Free & Open Source:** ViceFix is developed by **AC Tech** (Brazil) as a free community mod. Optional community donations may be opened in the future to help support ongoing maintenance and our planned **SixM** custom multiplayer server ecosystem—core gameplay features will never be locked behind paywalls.

---

## Highlights

- **True Native GTA VI Pause Screens, Ultrawide Fix & 1:1 Icons**
  - `Pause > Graphics` — 6-tab native Scaleform Settings screen (`DISPLAY`, `HDR`, `UPSCALING`, `LIGHTING & RT`, `TEXTURES`, `WORLD & BENCH`) covering all 133 port `F10` video settings with descriptions, Quality Presets, **Cross-Port Video Settings Copier** (LMB, Vodka, LARP, Epoch3), and a **Locked 4-Scene Graphics Benchmark** with DX12 QPC profiling and a native Rockstar Results Sheet.
  - `Pause > Achievements` — 4-tab native Scaleform tracker for all **54 official GTA VI achievements (`1,000 G`)** + 8 ViceFix milestones, cross-port merge, and native GTA VI unlock banners overriding port-specific overlays.
  - `Pause > Mods & Saves` — 5-tab native Scaleform hub (`INSTALLED MODS`, `MOD BROWSER` with allowlisted SHA-256 auto-installer & safe uninstaller, `CONFIGS & 1P` universal dynamic `.ini` configurator, `SAVE MANAGER` for multi-port save sync/backups/imports, and `GAMEPLAY`).
  - `Pause > Quit Game` — native GTA VI full-screen `EXIT GAME?` confirmation (`Save and Quit` / `Quit Without Saving` / `Cancel`, integrated from `NativeQuit`).
  - **Ultrawide Loading Screen & Alert Modal Fix** — fixes 21:9/32:9 loading art over-zoom and modal clipping cleanly at the Scaleform layer.
  - Real Xbox Series X button icons extracted live from `scaleform_platform_xbsx.rpf` (`input_icons.gfx`), exact 1:1 proportions, pixel-matched KBM keycaps, DualSense support, and a global UI mutex preventing any overlapping menus.
- **Total First Person (`NativeFirstPerson` Extended)**
  - Instant conflict-free KBM (`F6`) and controller (`LB + View`) 1P toggles, independent on-foot / driving / aiming / cover FOVs (`70°–150°`), per-context toggles, and automatic third-person in cover—all live-configurable inside `Pause > Mods & Saves > Configs & 1P`.
- **Exact 5-App Alabaster 3D Phone Suite + 86 Native HD Photos**
  - Rebuilt all 5 apps on **Real Garages VI `v0.23.0` Sunshine**'s exact warm-alabaster design grammar: **Sunshine** (unified Garages + ViceGarage Mega-Lots & Marinas), **Realty** (24 HD photos), **Motors** (land vehicles + 4 buyable/sleepable RVs, 28 HD photos), **Marine** (boats & cabin superyachts, 21 HD photos), and **Aviation** (jets, prop/seaplanes & helicopters, 13 HD photos).
- **Physical Walk-In Hotels, Tallaloko Resort VIP & Full Multi-Bay Safehouses**
  - 7 verified real MLO hotels & motels (including **Y Hotel Ocean Beach** adopting Rockstar's actual front-desk receptionist behind the Art Deco counter, zero clones, zero teleports) plus **Tallaloko Lakeside Resort** lifetime VIP membership.
  - All 18 buyable Homestead homes wired with **multi-bay garages & private boat moorings** on larger estates (all 61 car bays + 7 boat moorings), physical fridge/minibar prop anchoring, native eat/drink/sleep animations, and authentic HUD bar refills with zero post-action bottom banner spam.
- **Buyable & Sleepable RVs + Cabin Yachts**
  - Buy and live out of all 4 RVs (`Moocher`, `Journey`, `Trotter`, `Voyager`) and 9 cabin superyachts: park anywhere to access the native `GameUI.menu` cabin (`[H]` / `D-Pad Right`) for real sleep, kitchenette meals, and outfit freshening.
- **Living World, Companions, Lucia/Jason Two-Way Voices & Stock-Aligned Map Icons**
  - 9 physical showrooms & realty pavilions with grounded in-world booths, protagonist-aware **Lucia & Jason spoken replies**, native GTA VI ambient speech + gestures, live 3D browsing, unobstructed post-purchase cinematics, stock-aligned map icons with zero extra map filter categories, and living pets with ride-along, sit/stay, coats/names, adoptable strays, and realistic starvation flee/death consequences.
- **Freedom, Criminal Profile Lock & Smooth Camera**
  - Permanently locks Criminal Profile to `Professional` (configurable), unlocks drawing/firing weapons anywhere and shooting any NPC with active-mission protection (`mission_exception = 1`), and fixes the 30-second AFK Idle Camera without disturbing normal camera control.

---

## Controls

| Action | Keyboard & Mouse (`larp.exe`) | Xbox / DualSense |
| --- | --- | --- |
| Graphics / Achievements / Mods & Saves / Quit | `Pause Menu` (`Esc`) | `Pause Menu` (`Start`) |
| Quick Mod Manager Hub | `F11` | `Pause > Mods & Saves` |
| Total First Person Toggle | `F6` (configurable) | `LB + View` / Camera Menu `Y` |
| Focus NPC / Companion | Hold `RMB` | Hold `LT` / `L2` |
| Primary Action / Select | `Space` / `LMB` | `A` / `×` |
| Talk / Story Dialogue | `F` | `X` / `□` |
| World Interact (Bed / Fridge / Minibar / RV / On-Foot Bay) | `E` | `Y` / `△` |
| In-Vehicle Safehouse Garage Bay / RV Cabin | `G` (Bay) / `H` (RV Cabin) | `D-Pad Right` |
| Back / Cancel | `Ctrl` / `Esc` | `B` / `○` |
| Switch Menu Tabs | `Q` / `Tab` | `LB` / `RB` (`L1` / `R1`) |

---

## Prerequisites & Upstream Stack

ViceFix runs on **GTA VI `1.0.2.1`** via **VISE `1.2.0` (ABI `1.11`)** alongside:
- [VISE](https://github.com/letilav0/vise) `1.2.0` (MIT)
- [Real Garages VI](https://github.com/korpsicle/real-garages-vi) `0.23.0` (`rgvi-phone` + `Sunshine` host)
- [Homestead](https://github.com/korpsicle/homestead) `0.5.2` (18 buyable residential MLOs)
- [ViceGarage](https://github.com/korpsicle/vicegarage) `0.5.1` & ViceGarageBoats `0.3.0` (unified inside Sunshine)
- [NativeFirstPerson](https://github.com/0xAuro/NativeFirstPerson) `0.7.0+vicefix` & [NativeQuit](https://github.com/0xAuro/NativeQuit) `0.5.0` (GPL-3.0, vendored & built from source)

---

## Building, Validating & Deploying

1. **Clone the repository and enable local pre-commit hygiene guards:**
   ```powershell
   git clone https://github.com/AC-Tech-Pro/ViceFix.git A:\Games\ViceFix
   cd A:\Games\ViceFix
   git config core.hooksPath .githooks
   ```
2. **Build native plugins (requires Visual Studio C++20 x64 Build Tools + Rust Cargo):**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\build-plugins.ps1
   ```
3. **Run all local validation & hygiene checks:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\validate.ps1
   ```
4. **Deploy to your local VISE runner directory:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\deploy-to-runner.ps1 -RunnerDir "$env:LOCALAPPDATA\larp-more-better\bin"
   ```

---

## Documentation

- [AGENTS.md](AGENTS.md) — ViceFix Quality Constitution, workflow rules, and AC Tech boundaries
- [DESIGN.md](DESIGN.md) — Native UI proportions, color grammar, input icons, and localization/accessibility spec
- [ARCHITECTURE.md](ARCHITECTURE.md) — Three-layer engine architecture & SixM multiplayer separation
- [docs/sixm-multiplayer-architecture.md](docs/sixm-multiplayer-architecture.md) — Future SixM server-authoritative roadmap
- [docs/reverse-engineering-notes.md](docs/reverse-engineering-notes.md) — Verified GTA VI `1.0.2.1` natives, RVAs, doors, elevators & MLO coordinates
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) — Upstream attributions and licenses
- [SECURITY.md](SECURITY.md) — Vulnerability disclosure & privacy boundaries

---

## Contact & License

- **Organization:** AC Tech (`https://github.com/AC-Tech-Pro`)
- **Public Contact:** `vicefix@ac-tech.dev`
- **License:** MIT License for ViceFix original code (see [LICENSE](LICENSE)); `src/plugins/classic_mode_vise/` retains its upstream GPL-3.0-or-later license (see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).
