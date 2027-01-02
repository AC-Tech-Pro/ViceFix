# ViceFix 4.0.0 Beta 2 for Windows x64 (GUI Installer & Hub)

This is an unsigned, 100% offline Story Mode preview for GTA VI `1.0.2.1`. It ships as a single-file desktop **GUI installer & manager (`ViceFixSetup.exe`)** with the ViceFix engine and pinned **VISE 1.2.0** compiled right inside — no console prompts, no separate downloads, and no developer tools required.

LARP More Better (`LMB`) is the primary tested runner; Vodka Continued, VIctory, and other Windows runners are also supported. The 3D phone uses the Microsoft Edge WebView2 Runtime (pre-installed on Windows 10/11).

## Install (Opens the GUI Immediately)

1. Start unmodified GTA VI once, finish first-run screens to Story Mode, then close the game and your launcher.
2. Paste the single line below into **PowerShell** (or download [ViceFixSetup.exe](https://github.com/AC-Tech-Pro/ViceFix/releases/download/beta-4.0.0-2/ViceFixSetup.exe) directly from the [GitHub prerelease](https://github.com/AC-Tech-Pro/ViceFix/releases/tag/beta-4.0.0-2) and double-click it). The command downloads the installer, verifies its SHA-256, and **immediately opens the ViceFix GUI installer** — nothing else runs in the terminal.

```powershell
$f="$env:LOCALAPPDATA\ViceFixSetup.exe"; curl.exe -fL "https://github.com/AC-Tech-Pro/ViceFix/releases/download/beta-4.0.0-2/ViceFixSetup.exe" -o $f; if ($LASTEXITCODE -eq 0 -and (Get-FileHash -LiteralPath $f).Hash -eq 'CD8F7024E420C896160CFDA29B1B2A0688952B80BCFA88C69B3D6D5C0355165A') { Start-Process -FilePath $f } else { throw 'ViceFix download or checksum failed' }
```

The installer SHA-256 is `CD8F7024E420C896160CFDA29B1B2A0688952B80BCFA88C69B3D6D5C0355165A`.

3. Inside the **ViceFix Hub** GUI window:
   - Check that your PC runner (`LMB`, `Vodka Continued`, `VIctory`, etc.) and GTA VI `Game\` folder are detected. If your runner lives in a custom folder, click **Browse Runner Folder...** and pick the folder containing `larp-launcher.exe`, `larp.exe`, `vodka.exe`, or `victory.exe`.
   - Click **Install ViceFix (Recommended)** for 1-click setup, or **Start 5-Step Custom Setup** to customize modules, graphics preset, controls, and language.
4. Once setup finishes, click **Launch GTA VI Now** right inside the Hub (or launch the exact same runner normally). Look for **Pause → Mods**, the **Ocean Beach Casino** pier (walk in from the beach), the **Sunshine** 3D phone app, and **F6** First-Person.

## Disable / Re-Enable ViceFix (Pure Vanilla Mode)

Want to play unmodified vanilla GTA VI without uninstalling?

1. Close GTA VI and your launcher.
2. Reopen **ViceFix Hub** (`%LOCALAPPDATA%\ViceFix\ViceFixHub.exe` or `%LOCALAPPDATA%\ViceFixSetup.exe`).
3. On your runner row in **Overview & Ports**, click **Disable ViceFix**.
4. Start the game normally — it now boots pure vanilla GTA VI while keeping all your ViceFix settings, modules, and story saves intact.
5. Anytime later, close the game and click **Enable ViceFix** to turn ViceFix right back on.

## Verify, Repair, or Clean Uninstall

- **Verify / Repair:** After a runner update, open ViceFix Hub and click **Verify / Repair** on your port row. It restores any missing or overwritten files without overwriting in-game `settings.ini` edits.
- **100% Save-Safe Clean Uninstall:** Open ViceFix Hub → **Clean Uninstall** (or Windows **Settings → Apps → Installed Apps → ViceFix**). Uninstall removes every file ViceFix created (even if ViceFix is currently paused/disabled), restores every pre-existing config (`settings.ini`, `vise.ini`, `lmb.toml`) byte-for-byte from backup, and **never touches or deletes your GTA VI story saves**.

## What Is Included in Beta 2

- **Standalone Ocean Beach Casino Pier:** Full ViceFix casino floor, staff, games (Texas Hold'em, Blackjack, Roulette, Craps, Baccarat, Slots, Pool), cashier, bar, lighting, and walk-in entrances without mutating any game archives.
- **Universal Runner Support & Upgrade Safety:** Works with clean runners, runners that already have VISE (automatically backs up and ensures `[luau] max_scripts = 64` + missing VISE plugins), Intel hybrid (`larp-alderlake.exe`) and AMD (`larp-znver5.exe`) builds, flat portable folders (`vodka-continued`, `victory`), and seamlessly upgrades Beta 1 installs.
- **Zero `Game\` Mutation & Safe Defaults:** Writes `<runner>\bin\game-dir.txt` automatically so custom Casino and Skateboard textures load cleanly, backs up story saves under `%LOCALAPPDATA%\ViceFix\backups\pre-install-saves`, mirrors existing graphics settings read-only by default, and leaves automatic updates and cross-port save syncing off until opted in.
- **Clean Distribution:** Game archives, launchers, saves, Microsoft fonts, and developer tools are excluded.
