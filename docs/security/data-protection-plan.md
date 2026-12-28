# ViceFix — Data Protection Plan

**Status:** Draft (Single-Player Local-Only Baseline)  
**Last Updated:** 2026-12-28  
**App ID:** `vicefix`  
**Owner Approval:** Pending formal production/SixM launch review

---

## 1. Scope & Current Runtime Posture (Local-Only Single-Player)

In its current v1.0 release, **ViceFix operates 100% offline on the player's local Windows PC** inside the local VISE GTA VI runner.

- **Personal data collected or transmitted:** **None.**
- **Cloud databases / Firebase / external APIs used at runtime:** **None.**
- **Telemetry / analytics / crash-reporting uploads:** **None.**
- **Third-party runtime network calls:** **None.**

## 2. Data Flow & Local Persistence Inventory

| Surface & Purpose | Data Categories | Placement & Actor | Protection & Retention / Deletion | Evidence |
| --- | --- | --- | --- | --- |
| Mod configuration (`plugins/classic_mode_vise.ini`, `plugins/mod_manager_bridge.ini`) | Non-personal gameplay feature toggles (booleans, hotkeys, camera flag) | Local user PC (`runner/plugins/`) | Plaintext user-editable INI; deleted immediately if user uninstalls runner/plugins | `src/configs/*.ini` |
| Mod gameplay progression (`scripts/.data/leonida_*.json`) | Non-personal in-game items (owned vehicle IDs, hotel hours remaining, safehouse bay models, companion stats) | Local user PC (`runner/scripts/.data/`) | Local JSON; zero PII; user can reset or delete files at any time | `src/scripts/*.luau` |
| Optional offline voice authoring (`tools/`) | Developer-only local voice synthesis workflow (never bundled in runtime) | Local developer workstation only | API credentials MUST NEVER be committed or hardcoded; blocked by `.githooks/pre-commit` and `tools/validate.ps1` | `.githooks/pre-commit`, `tools/validate.ps1` |

## 3. Database Placement Decision

| Workflow | Local Storage Viable? | Cloud Provider Required? | Justification |
| --- | --- | --- | --- |
| Single-player ViceFix progression & config | Yes | No | Local `vise.storage` JSON + INI completely satisfies offline single-player gameplay with zero privacy exposure. |
| Future SixM Custom Multiplayer Server | No (for shared player state) | Yes (future, not yet active) | Shared multiplayer economy, property deeds, hotel leases, and anti-cheat require a server-authoritative database. Must undergo full AC Tech KMS/encryption, LGPD, and App Check/Auth review BEFORE any live deployment. |

## 4. Source Repository Hygiene Controls
- `.gitignore` excludes all `.env*`, `*.key`, `*.pem`, `*.age`, compiled binaries, logs, and GTA VI user save files (`SARC*`, `Player~*`).
- `.githooks/pre-commit` and `.github/workflows/validate.yml` (`tools/validate.ps1`) mechanically scan all staged and tracked text files for tokens, private keys, and hardcoded local workstation paths.
- Future SixM server development will adopt AC Tech's canonical KMS envelope encryption, `ac-tech-data` database rules (if Firebase is used), and backend-only authority boundaries prior to handling any user personal data or donation records.
