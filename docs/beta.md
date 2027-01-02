# ViceFix 4.0.0 Beta 1 for Windows x64

This is an unsigned, offline Story Mode preview. Start with a working GTA VI 1.0.2.1 installation and a clean Windows runner. LARP More Better is the tested runner. Other detected runners are experimental. The phone uses the Microsoft Edge WebView2 Runtime.

## First install

1. Start the unmodified game once. Complete the first-run screens, reach Story Mode, then close the game and launcher. Keep a separate save for testing.
2. Download [ViceFixSetup.exe](https://github.com/AC-Tech-Pro/ViceFix/releases/download/beta-4.0.0-1/ViceFixSetup.exe) from the [GitHub prerelease](https://github.com/AC-Tech-Pro/ViceFix/releases/tag/beta-4.0.0-1). Double-click it, or paste the single line below into a normal **PowerShell** window. The command checks the file's SHA-256 before starting it. Windows may show an unknown publisher warning. Keep Windows security protections on.
3. Choose the runner number or paste its folder. If prompted, choose the game's `Game` folder. Check the selected path and type **Y**. Setup includes VISE 1.2.0 and the ViceFix files. There is no separate mod download, administrator requirement or developer toolchain.
4. After setup reports success, start the same runner as usual. Look for **Pause → Mods**, then locate the casino marker on **Ocean Beach**. Walk in from the sand, visit the cashier and try a table. Check your balance after leaving and returning. Try the Sunshine phone app, too.

```powershell
$f="$env:LOCALAPPDATA\ViceFixSetup-beta1.exe"; curl.exe -fL "https://github.com/AC-Tech-Pro/ViceFix/releases/download/beta-4.0.0-1/ViceFixSetup.exe" -o $f; if ($LASTEXITCODE -eq 0 -and (Get-FileHash -LiteralPath $f).Hash -eq '3B0DF12049B6957A5A2ECF51F50B1D21991C40F802611B3A04FAD7CAF11FA256') { & $f } else { throw 'ViceFix download or checksum failed' }
```

The installer SHA-256 is `3B0DF12049B6957A5A2ECF51F50B1D21991C40F802611B3A04FAD7CAF11FA256`.

## What to expect

- This preview puts the standalone casino on an Ocean Beach pier. It includes the ViceFix floor, staff, games, lighting and both walk-in entrances. The original city doorway and the Starlet Motel building edits from the development setup are excluded. Game files, launchers, saves, Microsoft fonts and optional companion mods are excluded.
- Setup targets one runner. It checks the game build and texture pool, backs up existing story saves under `%LOCALAPPDATA%\ViceFix\backups\pre-install-saves`, and writes a local game path for VISE textures if needed. It does not edit game archives. ViceFix automatic updates, cross-port achievement merging and automatic story save syncing start off.
- Play offline. Multiplayer, full heists and long sessions are still being tested. Avoid using this beta with a Hub installation, another loader or a separate Real Garages phone. If a file conflicts, setup stops before writing the payload. Keep existing files and use a clean runner.
- If the phone is blank, check the WebView2 Runtime. If the casino is invisible, verify the game path and run setup again. After a runner update use the same installer to check for missing files.

## Verify, repair or remove

Close the game. Reopen the same **ViceFixSetup.exe**, select the same runner and choose **V** to verify, **R** to restore missing files or **U** to uninstall. The terminal command stores it at `%LOCALAPPDATA%\ViceFixSetup-beta1.exe`. Keep this exact installer. Removal keeps saves, backups, files you edited and data generated during play. It does not restore an older save automatically.

To report a bug, include the beta version, runner and version, controller or keyboard, location, actions, expected behavior and what happened. A cropped screenshot helps. Remove names, personal paths and account details. Do not upload saves, game files or whole logs.
