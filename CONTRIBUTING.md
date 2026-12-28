# Contributing to ViceFix

Thank you for helping push GTA VI modding to native Rockstar quality.

## Before You Start
1. Read [AGENTS.md](AGENTS.md), [DESIGN.md](DESIGN.md), and [ARCHITECTURE.md](ARCHITECTURE.md).
2. Enable the repository pre-commit hygiene hook:
   ```powershell
   git config core.hooksPath .githooks
   ```

## Non-Negotiable Quality Standards
- **Native UI first:** Use GTA VI Scaleform (`Pause > Mods`), built-in `ListMenu` (`GameUI.menu`), single native Focus UI (`LT`/`RMB`), and Sunshine's warm-alabaster phone grammar. Do not introduce dark vibe-coded popups or duplicate prompts.
- **Real physical interactions:** Support full in-game animations, ambient voices + gestures, walk-in interiors (zero teleports for rooms), and live 3D previews.
- **Multi-input & Ultrawide:** Verify Mouse + KBM, Xbox, and DualSense controls as well as 16:9 and 21:9 ultrawide scaling.
- **SixM-ready separation:** Keep declarative data (`catalog`, `dialogue`), state/economy mutations, and client UI/camera presentation cleanly decoupled.
- **Zero regressions:** Run `pwsh -ExecutionPolicy Bypass -File .\tools\validate.ps1` and verify visual changes live in-game with screenshots before opening a PR.

## Pull Request Checklist
- [ ] `tools/validate.ps1` passes with 0 errors and 0 warnings.
- [ ] Native C++/Rust changes compile cleanly via `tools/build-plugins.ps1` (0 warnings).
- [ ] Live in-game visual verification performed (screenshots inspected, save backup restored).
- [ ] No secrets, personal paths, compiled `.asi`/`.dll`/`.exe` binaries, or proprietary game files included.
