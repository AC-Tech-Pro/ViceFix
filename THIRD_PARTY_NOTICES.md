# Third-Party Notices & Attributions

ViceFix builds upon and integrates cleanly with the GTA VI open modding community. All third-party headers, derived plugins, and integration patches preserve their original copyright and license terms below.

---

## 1. VISE SDK (`third_party/vise-sdk/`)
- **Project:** VISE (Vice Integrated Script Engine) `1.2.0`
- **Copyright:** Copyright (c) 2026 letilav0
- **License:** MIT License (full text in [third_party/vise-sdk/LICENSE](third_party/vise-sdk/LICENSE))
- **Scope Included:** Minimal C ABI headers (`vise.h`, `vise.hpp`, `vise/game_ui.hpp`, `vise/game_files.hpp`, `vise/swf_raster.hpp`) and two utility implementation units (`game_files.cpp`, `swf_raster.cpp`) required for standalone C++20 compilation of `mod_manager_bridge` and `boat_dealer_helper`.

## 2. Classic Mode for VISE (`src/plugins/classic_mode_vise/`)
- **Upstream:** Derived from `fxceless/bbc-mods` Classic Mode, extended by AC Tech for ViceFix with active-mission protection (`mission_exception`) and Criminal Profile Professional Lock (`lock_profile_professional`).
- **License:** GPL-3.0-or-later (full text in [src/plugins/classic_mode_vise/LICENSE](src/plugins/classic_mode_vise/LICENSE))

## 3. NativeFirstPerson (`src/plugins/native_first_person/`)
- **Upstream:** `0xAuro/NativeFirstPerson` (`v0.7.0`, original camera research by `@reqlay`), extended by AC Tech for ViceFix with customizable keyboard/mouse quick-toggle shortcuts (`toggle_key`), controller quick-toggle chords (`controller_shortcut`), per-context toggles (`enable_on_foot`, `enable_in_vehicle`), and automatic third-person in cover (`auto_third_person_cover`), all hot-reloading live via `Pause > Mods > First Person & Configs`.
- **License:** GPL-3.0-or-later (full text in [src/plugins/native_first_person/LICENSE](src/plugins/native_first_person/LICENSE))

## 4. NativeQuit (`src/plugins/native_quit/`)
- **Upstream:** `0xAuro/NativeQuit` (`v0.5.1`)
- **Scope:** Adds GTA VI's native `Pause > Quit Game` entry with full-screen GTA VI confirmation backdrop and Save & Quit support.
- **License:** GPL-3.0-or-later (full text in [src/plugins/native_quit/LICENSE](src/plugins/native_quit/LICENSE) and [src/plugins/native_quit/THIRD-PARTY.txt](src/plugins/native_quit/THIRD-PARTY.txt))

## 5. Real Garages VI — Sunshine Phone Patch (`src/phone/apps/sunshine-patch/index.html`)
- **Upstream:** Real Garages VI (`korpsicle/real-garages-vi` `0.23.0`)
- **Scope:** Rebased onto `v0.23.0` (preserving Rafi at Wild Hog Point) with ViceFix's `#s-vg` / `Mega-Lots & Marinas` bridge unifying `ViceGarage` and `ViceGarageBoats` inside Sunshine's single phone app without adding a duplicate garage icon to the home screen.

## 6. Ultrawide Loading Screen & Alert Modal Research (`src/plugins/mod_manager_bridge/vicefix_ultrawide_fix.hpp`)
- **Reference:** Informed by open-source community GTA VI `1.0.2.1` Scaleform viewport research (`VI-Ultrawide`), re-implemented cleanly in C++20 with live toggle and clean shutdown restoration.

## 7. Boat Dealer Helper (`src/plugins/boat_dealer_helper/`)
- **Scope:** Lightweight C++20 VISE plugin exposing instant entity banish/delete support (`boat_dealer:delete`) used by ViceFix showroom previews and studio asset tooling.

## 8. Companion Upstream Mods (Not Vendored — Installed Separately or via Mod Browser)
- **Homestead (`0.5.2`)** by korpsicle — Provides the 18 residential MLO listings, 61 surveyed car bays, 7 boat moorings & ownership ledger (`homestead-ledger.tsv`) enhanced by `leonida_safehouses.luau`.
- **ViceGarage (`0.5.1`), ViceGarageBoats (`0.3.0`), ViceGaragePics (`0.3.4`)** — Integrated into `Sunshine` via `leonida_vg_sunshine_bridge.luau`.
- **Approved Mod Browser Catalog (`src/configs/approved_sources.json`)** — References SHA-256 verified official GitHub Releases by their respective open-source authors (`korpsicle`, `Broekmans`, `jayem1427`, `weskerhelper`, `JhonCondor`, `ZBGC`, `Bepsiii`, `Kyrumin`, `lethaltoast`).
- **Grand Theft Auto VI** is a trademark of Take-Two Interactive Software, Inc. / Rockstar Games. ViceFix contains **zero** proprietary Rockstar executables, encrypted game archives, or copyrighted game assets.
