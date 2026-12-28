# ViceFix

**An open-source GTA VI gameplay, immersion, and native UI ultra-mod engine by AC Tech.**

ViceFix expands Grand Theft Auto VI (`1.0.2.1` via VISE `1.2.0`) with deeply integrated world systems—physical dealerships with live 3D browsing, walk-in hotels with paid stays and room service, full safehouse amenities on all 18 buyable homes, living companions, native in-game menus, and clean 3D phone apps—built to feel **indistinguishable from Rockstar's native game experience**.

> **Free & Open Source:** ViceFix is developed by **AC Tech** (Brazil) as a free community mod. Optional community donations may be opened in the future to help support ongoing maintenance and our planned **SixM** custom multiplayer server ecosystem—core gameplay features will never be locked behind paywalls.

---

## Highlights

- **True Native GTA VI UI & Genuine Icons**
  - `Pause > Mods` powered by GTA VI's real Scaleform Settings screen (`INSTALLED MODS`, `GAMEPLAY`, `WORLD & LIFE`) with right-column explanations and live apply.
  - Edge-aligned ultrawide `F11` Mod Manager Hub and Pay 'n' Spray-style 3D showroom side panels.
  - Real Xbox Series X button icons extracted live from `scaleform_platform_xbsx.rpf` (`input_icons.gfx`), plus pixel-matched KBM keycaps and DualSense support.
  - Single native Focus UI (`LT` / `RMB`) on every NPC and companion—zero duplicate popups or overlapping prompts.
- **Physical Walk-In Hotels & Motels (Zero Teleports)**
  - 7 verified real MLO hotels & motels (including **Y Hotel Ocean Beach** adopting Rockstar's actual front-desk receptionist behind the emerald Art Deco counter).
  - Native `ListMenu` check-in unlocks physical doors and lobby elevators (Floor 7 Suite 701) for the purchased in-game day duration, with buyable in-room Minibar food/drinks (real animations) and working suite beds.
- **Full Safehouse Amenities Across All 18 Homes**
  - Guarantees every bought Homestead residence (including `10th Ave Apartment`'s dedicated curb parking bay) has a persistent **Garage / Parking Spot** (`[G]` in-car / `[E]` on-foot), working **Bed** with native sleep time-lapse, and stocked **Kitchen & Fridge** food `ListMenu`.
- **Live 3D Dealerships, Real Estate & Post-Purchase Cinematics**
  - 9 physical showrooms & realty pavilions with grounded in-world booths, multi-beat storytelling NPCs, native GTA VI ambient speech + gestures, live 3D vehicle/pet/remote-property browsing, and unobstructed post-purchase cinematics leaving you physically in the driver's seat or at your property.
- **Unified Alabaster 3D Phone Apps + 82 Native HD Photos**
  - Unified `ViceGarage` & `ViceGarageBoats` directly inside `Sunshine > Mega-Lots & Marinas` (zero duplicate garage apps).
  - Rebuilt **Leonida Motors** (58 native `960×540` HD vehicle photos) and **Leonida Realty** (24 native `960×540` HD property photos) matching Sunshine's clean design language.
- **Freedom, Criminal Profile Lock & Smooth Camera**
  - Permanently locks Criminal Profile to `Professional` (configurable), unlocks drawing/firing weapons anywhere and shooting any NPC with automatic active-mission protection (`mission_exception = 1`), and permanently fixes the 30-second AFK Idle Camera without disturbing normal camera control.

---

## Controls

| Action | Keyboard & Mouse (`larp.exe`) | Xbox / DualSense |
| --- | --- | --- |
| Open Mod Manager | `Pause > Mods` or `F11` | `Pause > Mods` |
| Focus NPC / Companion | Hold `RMB` | Hold `LT` / `L2` |
| Primary Action / Select | `Space` / `LMB` | `A` / `×` |
| Talk / Story Dialogue | `F` | `X` / `□` |
| World Interact (Bed / Kitchen / Minibar / On-Foot Bay) | `E` | `Y` / `△` |
| In-Vehicle Safehouse Garage Bay | `G` | `D-Pad Right` |
| Back / Cancel | `Ctrl` / `Esc` | `B` / `○` |
| Switch Menu Tabs | `Q` / `Tab` | `LB` / `RB` (`L1` / `R1`) |

---

## Prerequisites & Upstream Stack

ViceFix runs on **GTA VI `1.0.2.1`** via **VISE `1.2.0` (ABI `1.1`)** alongside:
- [VISE](https://github.com/letilav0/vise) `1.2.0` (MIT)
- [Real Garages VI](https://github.com/korpsicle/real-garages-vi) `0.22.0` (`rgvi-phone` + `Sunshine` host)
- [Homestead](https://github.com/korpsicle/homestead) `0.5.2` (18 buyable residential MLOs)
- [ViceGarage](https://github.com/korpsicle/vicegarage) `0.5.1` & ViceGarageBoats `0.3.0` (unified inside Sunshine)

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
- **Public Contact:** `contact@ac-tech.dev`
- **License:** MIT License for ViceFix original code (see [LICENSE](LICENSE)); `src/plugins/classic_mode_vise/` retains its upstream GPL-3.0-or-later license (see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).
