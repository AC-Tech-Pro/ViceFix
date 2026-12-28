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

## 3. Real Garages VI — Sunshine Phone Patch (`src/phone/apps/sunshine-patch/index.html`)
- **Upstream:** Real Garages VI (`korpsicle/real-garages-vi` `0.22.0`)
- **Scope:** Patched UI route (`#s-vg` / `Mega-Lots & Marinas`) unifying `ViceGarage` and `ViceGarageBoats` inside Sunshine's single phone app without adding a duplicate garage icon to the home screen.

## 4. Boat Dealer Helper (`src/plugins/boat_dealer_helper/`)
- **Scope:** Lightweight C++20 VISE plugin exposing instant entity banish/delete support (`boat_dealer:delete`) used by ViceFix showroom previews and studio asset tooling.

## 5. Companion Upstream Mods (Not Vendored — Installed Separately in Runner)
- **Homestead (`0.5.2`)** by korpsicle — Provides the 18 residential MLO listings & ownership ledger (`homestead-ledger.tsv`) enhanced by `leonida_safehouses.luau`.
- **ViceGarage (`0.5.1`), ViceGarageBoats (`0.3.0`), ViceGaragePics (`0.3.4`)** — Integrated into `Sunshine` via `leonida_vg_sunshine_bridge.luau`.
- **Grand Theft Auto VI** is a trademark of Take-Two Interactive Software, Inc. / Rockstar Games. ViceFix contains **zero** proprietary Rockstar executables, encrypted game archives, or copyrighted game assets.
