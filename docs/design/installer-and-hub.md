# ViceFix Unified Installer, Hub & Maintenance Engine (`ViceFixHub`)

**Status:** Approved & In Implementation  
**Owner:** AC Tech (`AC-Tech-Pro/ViceFix`, `vicefix@ac-tech.dev`)  
**Target Platform:** Windows 10 / 11 x64 (`GTA VI 1.0.2.1` COFF `0x6AF783D4`, VISE ABI `1.11+`)  
**Distribution Model:** Free, open-source, zero-telemetry, zero-adware, reproducible GitHub Releases.

---

## 1. Core Architectural Principle: Zero Game-Folder Mutation

GTA VI `1.0.2.1` (`game_scarlett_master.exe` + `.rpf` packs) is a **read-only Xbox Scarlett game image** executed through Windows compatibility port runners (**LARP More Better**, **Vodka Continued**, **VIctory**, **LARP Epoch3 Frontier**, etc.).

- **Rule 1 — Never mutate the GTA VI `Game\` folder:** `ViceFixHub` reads `Game\` *only* to verify `game_scarlett_master.exe` (`1.0.2.1`, COFF `0x6AF783D4`) and detect optional verified DLSS 5 FP16 models (`dlss5-compat\nvngx_dlssnr.dll`).
- **Rule 2 — Single Canonical Store (`%LOCALAPPDATA%\ViceFix\`):**
  ```text
  %LOCALAPPDATA%\ViceFix\
  ├── engine\                 # Versioned ViceFix payload (plugins, scripts, phone apps, assets, casino stream, manifest.json)
  ├── deps\                   # SHA-256-pinned official VISE runtime cache (the ONLY required external dependency!)
  ├── user\                   # Isolated user data (profile.json, enabled modules, unified video/controls presets, coop_worlds/)
  ├── backups\
  │   ├── pre-install-saves\  # Timestamped read-only save archives taken BEFORE first attach
  │   └── ports\<port_id>\    # Byte-exact original pre-ViceFix configs (vise.ini, lmb.toml, settings.ini)
  └── rollback\               # Previous ViceFix engine version for 1-click downgrade
  ```
- **Rule 3 — Multi-Port Transactional Attachment:**
  - Attaches ViceFix + VISE into every selected port's `bin\` directory using **NTFS hardlinks** (zero disk duplication, instant sync, no Administrator UAC prompt on same volume; automatic copy fallback across volumes).
  - Writes a per-port receipt (`<port_bin>\.vicefix-attached.json`) listing every `created` file and every `modified` file + its backup snapshot path.
  - **Heal / Repair:** Detects when a port's own updater wipes `bin\plugins\` or resets `settings.ini` and restores ViceFix in `< 1s` with zero user-data loss.
  - **Guaranteed Save-Safe Uninstall:** Removes every `created` entry, restores every `modified` file byte-for-byte from `backups\ports\`, **never alters GTA VI story saves (`saves\`)**, and keeps `user\` by default (opt-out checkbox) so returning players immediately recover their settings, horses, properties, and Co-Op worlds.

---

## 2. Two-Layer Software Stack (`apps/vicefix_hub/`)

1. **`vicefix-core` + `vicefix-ctl.exe` (Rust crate, zero GUI dependency):**
   - Game `1.0.2.1` COFF verifier (`0x6AF783D4`) + optional DLSS 5 FP16 SHA-256 verifier.
   - Multi-port discovery (`larp-more-better`, `vodka`, `victory`, `larp`, `larp-epoch3-frontier`, plus custom runner directories).
   - Native Windows DXGI GPU/VRAM probe & display monitor enumerator (mirroring `vicefix_vram_optimizer.hpp` recommendations).
   - Dependency manager: verifies & auto-downloads SHA-256-pinned official **VISE** `Runner-Bundle` from `letilav0/VISE` when missing/outdated.
   - Running-process lock guard: refuses mutations with a clear user message while `larp*.exe`, `vodka.exe`, `victory.exe`, or `vicefix_phone_host.exe` is active.
   - `UI-18` First-Install Settings Mirroring: defaults to `KeepExisting` (mirroring active port `settings.ini` read-only into `graphics_baseline.ini`), only patching verified LMB/Vodka keys (`[picture] display_mode/upscaler/upscaler_mode/hud_placement`, `[untested] directional_shadow_quality/local_shadow_quality/reflection_quality/global_illumination_quality`) when explicitly chosen by the user, and NEVER overwriting in-game edits during Repair/Updates.
   - Canonical Hub self-copy (`%LOCALAPPDATA%\ViceFix\ViceFixHub.exe`) registered in `HKCU\...\Uninstall\ViceFix` with matching `QuietUninstallString` (`--uninstall --quiet`).
   - Transactional `install`, `attach`, `repair`, `sync-saves`, `update`, `rollback`, `uninstall`, and `status` commands with full automated Rust integration tests.
2. **`ViceFixHub.exe` (Tauri 2 Desktop App, ~7 MB single binary):**
   - Thin WebView2 UI built directly on top of `vicefix-core` commands—zero duplicate business logic.
   - **First-Run Mode (Guided Setup):**
     - **Express / Recommended Install (1 Click):** Full ViceFix preset + auto-fetched VISE (`letilav0/VISE`) + `UI-18` read-only settings mirroring (zero overwrites) + verified DLSS 5 FP16 + attach all detected ports + automatic pre-install save backup.
     - **Custom Setup (5 Stepped "Next / Back" Screens):**
       1. *Game & Ports* (confirm `Game\`, select ports, cross-port Save Sync)
       2. *Gameplay & Immersion Modules* (granular pillar toggles with live dependency badges)
       3. *Display & Graphics Preset* (Auto-Recommended GPU-calibrated, Performance, Quality, Ultra RT, Keep Existing, verified DLSS 5 opt-in)
       4. *Controls & Language* (Auto/KBM/Xbox/DualSense glyphs, desktop mouse calibration, intro skip, 12 languages)
       5. *Review & Install* (exact diff summary + pre-install save backup confirmation)
   - **Ongoing Hub Mode:** Port health badges, 1-click Repair after port updates, 1-click Delta Update, Save Backups & Sync, Module/Config editor, Clean Uninstaller (registered in Windows `HKCU\...\Uninstall\ViceFix`), and future **SixM** multiplayer launch tab.

---

## 3. Standalone 3D Phone Independence (`vicefix_phone.asi`)

- Replaces the third-party `rgvi-phone.asi` + Real Garages VI / ViceGarage hard dependency with ViceFix's own native C++20 WebView2 offscreen phone host (**`vicefix_phone.asi`**) and standalone Sunshine HTML app (`src/phone/apps/sunshine/`).
- Uses a single multiplexed VISE event channel (`vicefix_phone:cmd` + standard `rgvi_phone.call` / `reply` / `to_page` compatibility bridge) so:
  - Fresh installs require **zero third-party mods**—only **VISE** (auto-fetched by `ViceFixHub`).
  - Existing users who install Real Garages VI or ViceGarage continue to get automatic coexistence (`vicefix_phone.asi` detects `rgvi-phone.asi` and yields gracefully).

---

## 4. Free CI/CD, Reproducible Releases & Code Signing Roadmap

- **Workflow (`.github/workflows/release.yml`):** Runs on GitHub-hosted `windows-latest` on tags (`v*`) or manual dispatch.
  - Compiles all native C++/Rust `.asi` plugins (`mod_manager_bridge`, `boat-dealer-helper`, `vicefix_coop`, `vicefix_phone`, `classic_mode_vise`, `NativeFirstPerson`, `NativeQuit`), `vicefix-ctl.exe`, and `ViceFixHub.exe`.
  - Runs `tools/validate.ps1` + `cargo test` (including full mock-port install → repair → save-preservation → uninstall tests).
  - Generates `release-manifest.json` (per-file SHA-256 + `zip_sha256` enforced on all downloads/updates) + `SHA256SUMS.txt` + GitHub Artifact Attestations.
  - After SignPath HSM signs `ViceFixHub.exe`, `vicefix-ctl.exe`, and `.asi` plugins inside the release ZIP, runs `vicefix-ctl.exe refresh-signed-manifest --dir signed_out` so `release-manifest.json` and `SHA256SUMS.txt` stay 100% consistent with the signed artifacts.
- **Public Launch Signing Checklist (Deferred Until Repo Goes Public):**
  1. Switch `AC-Tech-Pro/ViceFix` visibility from **Private → Public** under OSI license (`MIT`).
  2. Apply for **SignPath Foundation (Free OSS Tier)** and install the SignPath GitHub App.
  3. Add `SIGNPATH_API_TOKEN` & `SIGNPATH_ORG_ID` repository secrets—the workflow automatically activates SignPath HSM Windows Authenticode signing for `ViceFixHub.exe` and all `.asi` plugins (zero SmartScreen warnings, \$0/year, unlimited public GitHub Actions minutes).
