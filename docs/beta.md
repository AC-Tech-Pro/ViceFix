# VicePlus 4.0.0 Beta 6 for Windows x64 (GUI Installer & Launcher)

This is an unsigned, 100% offline Story Mode preview for GTA VI `1.0.2.1`. It ships as a single-file desktop **GUI installer & launcher (`VicePlusSetup.exe`)** with the VicePlus (`V+`) engine and official **VISE 1.3.0** compiled directly inside — zero console prompts, zero separate downloads, and zero developer tools required.

Works automatically with **LMB**, **LMB Moonshot Native**, **Vodka Continued**, **Tequila**, **VIctory / ReVIctory**, **CNF 2.0**, **Darner**, **Clancy**, and **WingVIn** (including automatic Desktop & Start Menu shortcut discovery). Automatically migrates settings and backups from earlier *ViceFix* beta installs. The 3D phone uses the Microsoft Edge WebView2 Runtime (pre-installed on Windows 10/11).

## Install (Opens the GUI Immediately)

1. Start unmodified GTA VI once, finish first-run screens to Story Mode, then close the game and your launcher.
2. Paste the single line below into **PowerShell** (or download [VicePlusSetup.exe](https://github.com/AC-Tech-Pro/VicePlus/releases/download/beta-4.0.0-6/VicePlusSetup.exe) directly from the [GitHub prerelease](https://github.com/AC-Tech-Pro/VicePlus/releases/tag/beta-4.0.0-6) and double-click it). The command downloads the installer, verifies its SHA-256, and **immediately opens the VicePlus GUI** — nothing else runs in the terminal.

```powershell
$f="$env:LOCALAPPDATA\VicePlusSetup.exe"; curl.exe -fL "https://github.com/AC-Tech-Pro/VicePlus/releases/download/beta-4.0.0-6/VicePlusSetup.exe" -o $f; if ($LASTEXITCODE -eq 0 -and (Get-FileHash -LiteralPath $f).Hash -eq '0BA5F40CBF94ECFE97F7E0DF7DC00BF461ADDB8587B9B0183E51B7661CEA9321') { Start-Process -FilePath $f } else { throw 'VicePlus download or checksum failed' }
```

The installer SHA-256 is `0ba5f40cbf94ecfe97f7e0df7dc00bf461addb8587b9b0183e51b7661cea9321`.

3. Inside the **VicePlus** window:
   - Click **Install VicePlus** for 1-click setup (saves are backed up automatically and your original game files stay untouched), or click **Custom setup** to pick features, graphics, controls, and language.
   - If your GTA VI install wasn't found automatically, click **Select GTA VI Folder** and choose the folder where you normally launch GTA VI from.
4. Once setup finishes, click **Play GTA VI** right inside VicePlus — it boots straight into GTA VI directly without opening another launcher. In-game, open **Pause → Mods**, **Pause → Settings** (unified 5-tab Display/Graphics/Controls/Audio/Game), **Pause → Achievements**, visit the **Ocean Beach Casino** pier, open the **Sunshine** 3D phone app, or press **F6** for First-Person.

## Check Status (Live Built-In Check)

To confirm GTA VI loaded VicePlus properly (or see why mods were blocked):

1. Open **VicePlus** → **Home** → click **Check status**.
2. It verifies live whether all VicePlus files are intact, whether LMB `Clean Session` / `xinput1_4.dll.off` is blocking mods, and whether your last launch loaded `VISE 1.3.0` + `ModManagerBridge`.
3. Click **Copy Report** to copy a short privacy-safe diagnostic report if you ever need help.

## Turn Off / Turn On VicePlus (Original Game Mode)

Want to play unmodified GTA VI without uninstalling?

1. Close GTA VI.
2. Open **VicePlus** (`%LOCALAPPDATA%\VicePlus\VicePlusHub.exe` or `%LOCALAPPDATA%\VicePlusSetup.exe`).
3. Flip the **On / Off** switch on the **Home** screen to **Off** — GTA VI now boots completely unmodified while keeping your settings and saves intact.
4. Flip it back to **On** anytime to re-enable VicePlus.

## Repair or Clean Uninstall

- **Repair files:** Click **Repair files** on the Home screen after any game/port update to restore missing files without overwriting your in-game graphics settings.
- **100% Save-Safe Uninstall:** Open **VicePlus** → **Uninstall** (or Windows **Settings → Apps → Installed Apps → VicePlus**). Uninstall removes every VicePlus file, restores your original configs byte-for-byte, and **never touches your GTA VI story saves**.

## What Changed in Beta 6

- **Renamed to VicePlus (`V+`):** Fresh `V+` Sunset Orange → Vice Rose geometric app icons, updated Hub UI, Windows Apps & Features registration (`Uninstall\VicePlus`), `%LOCALAPPDATA%\VicePlus` data root with seamless automatic migration from legacy `%LOCALAPPDATA%\ViceFix`, and full 12-language in-game `VicePlus` branding.
- **3D Phone WebView2 Launch Fix:** Fixed `0x8007139F` WebView2 controller crash when launching GTA VI while VicePlus Hub stays open (`WEBVIEW2_USER_DATA_FOLDER` environment isolation). `Sunshine`, `Motors`, `Marine`, and `Aviation` now render live at 60 FPS on Jason/Lucia's 3D handheld phone with zero errors in `vise.log`.
- **Deterministic `Pause → Settings` & Hermetic Engine-Level GameInput Isolation:** Reverse-engineered GTA VI `1.0.2.1` `settings_pages.add_tab` (`+0x023A5790`) and `GameInput` pad/keyboard pollers (`+0x02211B40`, `+0x02211BE0`, `+0x043A1C30`). Clicking **Pause → Settings** now deterministically opens VicePlus's unified 5-tab Rockstar Settings (`DISPLAY | GRAPHICS | CONTROLS | AUDIO | GAME`) with zero input bleed-through to Rockstar's underlying `CONTROL SCHEME` screen, zero `CHANGE CONTROL SCHEME?` popups, and crisp 1-press `ESC` / `B` return to the root Pause Menu across both Settings and Achievements.
- **Clean `Pause → Mods` Labels:** Added complete titles and internal-plumbing guards for all 6 newer expansion scripts and native co-op/phone bridges — zero generic `Luau Script (.luau)` or `VISE Plugin (.asi)` rows.
- **Verified End-to-End in Pure Story Mode (`0 [ERROR]` lines):** Verified via fresh-machine real-mouse-click E2E (`9/9` pass), Tier 1 Headless Lab (`36/36` pass), Rust workspace tests (`18/18` pass), and full live Story Mode walkthrough across 3D Phone (`Sunshine`, `Aviation`), `Pause → Mods`, `Pause → Settings` (all 5 tabs), `Pause → Achievements` (`VICEPLUS` tab), `Pause → Quit Game`, and `Pause → Game`.
