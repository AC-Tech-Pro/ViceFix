# VicePlus (V+)

**An open-source GTA VI (`1.0.2.1`) Gameplay, Immersion & Native World Engine by AC Tech.**

VicePlus (formerly *ViceFix*) is a community mod for GTA VI 1.0.2.1 with VISE 1.3.0. Its scope includes physical venues, vehicles, casino games, riding, sports, jobs, co-op and changes to Pause and the phone. The design calls for actions in the world, with the game's own focus prompts and no extra gameplay HUD.

> **Free & Open Source:** VicePlus is developed by **AC Tech** (`vicefix@ac-tech.dev`) as a free community mod. Zero paywalls, zero dark patterns, zero telemetry—engineered with clean client/server separation for our planned **SixM** custom multiplayer server ecosystem.

---

**Windows beta** · [GUI installer, PowerShell command, diagnostics, toggle and removal](docs/beta.md) · [GitHub prerelease (`beta-4.0.0-8`)](https://github.com/AC-Tech-Pro/VicePlus/releases/tag/beta-4.0.0-8)

The standalone beta ships as a single-file desktop GUI installer (`VicePlusSetup.exe`) with the Ocean Beach pier casino, official **VISE 1.3.0**, LMB v0.9 Moonshot Native + Vodka/VIctory/CNF 2.0 support, live game-load diagnostics, 1-click Disable/Enable vanilla toggle, and save-safe uninstall built in.

**Development status** — This is a pre-release project. The list below describes the intended feature set. See the [verification map](docs/design/verification-map.md) for the behaviors that still require in-game testing.

## Highlights

- **Unified 9-Item Native GTA VI Pause Menu & Full 12-Language Localization**
  - Exact Rockstar-native order: **`Map` · `Game`** *(unified Multi-Port Save Manager)* **· `Store` · `Photo Studio` · `Mods`** *(dedicated icon, Mod Browser w/ allowlisted SHA-256 auto-install/uninstall & universal `.ini` configurator)* **· `Settings`** *(integrated native `Display` & `Graphics` categories, native FP16/Standard DLSS 5 without ReShade, Cross-Port Settings Copier, and 4-Scene DX12 Benchmark with PNG results sheet)* **· `Achievements`** *(exact native Stats layout covering all **55 official Xbox + PS5 achievements/trophies (`1,000 G`)** + **10 VicePlus milestones** = 65 total)* **· `Help` · `Quit Game`** *(native `Save and Quit` confirmation)*.
  - Auto-matches GTA VI's active language (`LOCALIZATION::GET_CURRENT_LANGUAGE`) across all **12 languages** (`en`, `pt`, `es`, `fr`, `de`, `it`, `pl`, `ru`, `ko`, `ja`, `zh`, `tr`) via `src/configs/i18n/*.json` (**309 strings × 12 languages**).
  - Genuine Xbox Series X vector glyphs extracted live from `scaleform_platform_xbsx.rpf` (`input_icons.gfx`), 1:1 proportions, ultrawide 21:9/32:9 loading & modal fixes, DualSense & KBM parity, and a global UI mutex preventing overlapping surfaces.
- **Unified 4-App Alabaster 3D Phone Suite + Self-Owned `vicefix_phone.asi`**
  - Cloned 1:1 on Sunshine's warm-alabaster grammar (`#E8E6E2` canvas, `#F8F7F4` cards, `#1E1B3A` navy header + sunset stripe, single `#F47B20` focus ring, circular standard icons, stock **`Settings`** always last) backed by **86 native HD (`>= 960×540`) photos**:
    1. **`Sunshine`** — Unified Homes, Mansions, Garages, Stored Vehicles, Hotels & Yard Enclosures
    2. **`Motors`** — Cars, Trucks, Bikes & 4 Buyable/Sleepable RVs
    3. **`Marine`** — Speedboats, Cruisers & 9 Sleepable Cabin Superyachts
    4. **`Aviation`** — Jets, Seaplanes & Helicopters
  - Powered directly by VicePlus's own offscreen WebView2 host (`vicefix_phone.asi` + `vicefix_phone_host.exe`)—zero third-party phone mod required (and yields cleanly if `rgvi-phone.asi` is installed).
- **Vice City Casino and robbery systems**
  - Texas Hold'em, blackjack, European and American roulette, craps, baccarat, three- and five-reel machines, and wagered eight-ball. Pool uses a VicePlus simulation alongside native pool calls.
  - The floor includes a cashier, cocktail bar and Sovereign salon. The robbery design covers alarms, the manager's safe, ATMs, armed security and wanted escalation. See the [casino checks](docs/design/verification-map.md) for the remaining play tests.
- **Living World, Companions, Safehouses, Hotels & Enhancements**
  - **Walk-In Hotels & Tallaloko VIP:** 7 real MLO hotels/motels (adopting Rockstar's actual front-desk receptionists with zero clones) + Tallaloko Lakeside Resort VIP.
  - **Multi-Bay Safehouses & Dynamic Main Safehouse:** All 18 buyable homes with 61 car bays, 7 private moorings, physical walk-up agent phone negotiation, physical fridges/wardrobes/beds, dynamic Main Safehouse partner relocation (RydeMe or own car with luggage), and zero-spoiler post-best-ending family progression.
  - **Universal Bed Sleep & Backseat Car Sleep:** Sleep in all 74 bed models across Leonida, or climb into the backseat of any stopped solo 4-seat car (`[B]` / `RB + D-Pad Right`) with overnight carjacker window-smash wakeup risk.
  - **Living Pets & Exotics:** 19 domestic & exotic species with live 3D showcase, yard habitats, vehicle ride-along, 4 tricks, stray adoption, and realistic starvation flee/death mechanics.
  - **5/5 Gym Anabolics & Pharmacy Adderall/Vyvanse:** Push 4/4 natural stats permanently to 5/5 (including Jason & Lucia's 5/5 physique presets and distinct Adderall surge vs. Vyvanse extended-release Focus profiles).
  - **Sleepable RVs & Cabin Yachts + Marina Boatworks:** Live aboard 4 RVs and 9 yachts; repair, respray, christen hulls, and equip scuba gear at 3 marinas.
- **List 5 Expansion Systems**
  - **RDR2+ Horses & Weekly Grand Derby:** 3 stables, saddle/tack props, grooming/feeding, whistle AI (`[U]` / `LB + D-Pad Left`), and wagerable championship races.
  - **Physics Surfing & Wheeled Skateboards:** Custom RAGE9 wheeled skateboards & surfboards, car roof-rack mounting, hand-bone carry, raycast grind/ramp physics, and wave carving.
  - **10 Physical In-World Jobs (`[J]` / `LB + D-Pad Up`):** Taxi, RydeMe rideshare, food delivery, store cashier, hospital doctor, EMS ambulance + CPR, VCPD police patrol (`brigade`/`riot`), tow truck, armored cash courier, and Ocean Beach lifeguard.
  - **Street Substances & Personal Stash (`[K]` / `LB + D-Pad Down`):** Pinch world drug bags with proportional loot scaling, animated consumption, tolerance, addiction & 1-week abstinence recovery.
  - **6-Player Shared-World Co-Op (`[F9]` / `LB + D-Pad Right`):** UDP sync via `vicefix_coop.asi`, story-stage narrative crew roster, persistent per-host-world guest ledgers (excluding Lucia), host-only missions with visitor spectate, real-time PC mic phone calls, 3D proximity voice (`[N]` PTT), free texting, and BuckMe wires.
- **Freedom, Total First Person & Smooth Idle Camera**
  - Locks Criminal Profile to `Professional` (configurable), unlocks drawing/firing weapons anywhere with active-mission protection (`mission_exception = 1`), adds conflict-free customizable Total First Person (`F6` / `LB + View`, per-context FOVs `70°–150°`), and eliminates the 30-second AFK Idle Camera cleanly.
- **Unified Desktop Installer & Multi-Port Hub (`VicePlusHub.exe` / `VicePlusSetup.exe`)**
  - 1-Click Express Install or 3-Step Custom Setup Wizard, bundled SHA-256-verified **VISE 1.3.0** (sole external dependency), zero `Game\` folder mutation, direct GTA VI launch (no launcher-in-launcher), NTFS hardlink attachment across all PC ports (LMB, Vodka, VIctory, CNF 2.0, LARP), 1-click Disable/Enable vanilla toggle, delta rollback, and a 100% save-safe clean uninstaller.

---

## Controls

| Action | Keyboard & Mouse (`larp.exe`) | Xbox / DualSense |
| --- | --- | --- |
| Pause Screens (`Game` / `Mods` / `Settings` / `Achievements` / `Quit`) | `Esc` | `Start` / `Options` |
| Total First Person Toggle | `F6` (configurable) | `LB + View` / Camera Menu `Y` |
| Universal World / NPC / Pet / Casino Focus | Hold `RMB` | Hold `LT` / `L2` |
| Inspect hole cards at poker or settled dice at craps | Hold `Shift` | Hold `LB` / `L1` |
| Primary Action / Select | `Space` / `LMB` | `A` / `×` |
| Talk / Story Dialogue | `F` | `X` / `□` |
| World Interact (Bed / Fridge / Minibar / Wardrobe / On-Foot Bay) | `E` | `Y` / `△` |
| In-Vehicle Garage Bay / RV & Marina Cabin | `G` (Bay) / `L` (RV & Marina) | `D-Pad Right` *(bare)* |
| Solo Backseat Car Sleep | `B` | `RB + D-Pad Right` |
| Jobs & RydeMe Dispatch | `J` | `LB + D-Pad Up` |
| Personal Stash | `K` | `LB + D-Pad Down` |
| Whistle Horse | `U` | `LB + D-Pad Left` |
| 6-Player Co-Op Hub / Proximity Mic PTT | `F9` / `N` | `LB + D-Pad Right` |
| Back / Cancel | `Esc` / `Ctrl` | `B` / `○` |

---

## Ocean Beach tables

- **Craps** opens with the black OFF puck. Put a line bet down before the first throw. Once a point is set, look for the white ON puck above its number. Pass wins if the point repeats before a seven. Don't Pass wins on the seven. A come-out twelve pushes Don't Pass.
- **Place 6 and 8** sit out the come-out roll. These stakes use multiples of six so the table pays exactly 7 to 6. Field pays even money on 3, 4, 9, 10 and 11, double on 2 and triple on 12.
- **Clearing bets** returns removable stakes between throws. Finish & Leave settles the current throw, returns removable chips and rolls out any locked line through the end of the round.
- **Baccarat** deals Player then Banker on each pass. Third cards land sideways. The winning box lights up after the final card turns. A tie returns both main bets and pays 8 to 1 on Tie.
- **Roulette** uses Next Bet Spot to reach every outside bet and number, including 00 on the American wheel. Look for the winning number on the felt after the ball settles.

## Building, Validating & Testing

1. **Clone the repository and enable local pre-commit hygiene guards:**
   ```powershell
   git clone https://github.com/AC-Tech-Pro/VicePlus.git A:\Games\ViceFix
   cd A:\Games\ViceFix
   git config core.hooksPath .githooks
   ```
2. **Build all 8 native C++20 & Rust plugins + `vicefix_phone_host.exe`:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\build-plugins.ps1
   ```
3. **Run all 5 validation gates & Rust `VicePlusHub` tests:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\validate.ps1
   cd apps\vicefix_hub && cargo test --workspace
   ```
4. **Deploy to a local VISE runner directory:**
   ```powershell
   pwsh -ExecutionPolicy Bypass -File .\tools\deploy-to-runner.ps1 -RunnerDir "$env:LOCALAPPDATA\larp-more-better\bin"
   ```
5. **Run the 2-Tier Autonomous Testing Lab (zero focus steal, zero OS keystrokes):**
   ```powershell
   # Tier 1: ~1.5s Headless UI, 12-Language & Security Suite (no GTA VI launch)
   python .\tools\lab\vicefix_lab.py headless
   # Tier 2: Silent Background GTA VI Live World & Casino Suite (\\.\pipe\ViceFixLab)
   python .\tools\lab\vicefix_lab.py run-all --suite all
   ```

---

## Documentation

- [Player verification map](docs/design/verification-map.md) — Acceptance criteria and evidence gaps across the 150 feature requirements

- [AGENTS.md](AGENTS.md) — VicePlus Immersion & Engineering Constitution and workflow standards
- [DESIGN.md](DESIGN.md) — Native UI proportions, color grammar, input icons & 12-language localization spec
- [ARCHITECTURE.md](ARCHITECTURE.md) — Three-layer engine architecture & SixM multiplayer separation
- [docs/design/autonomous-testing-lab.md](docs/design/autonomous-testing-lab.md) — 2-Tier Headless & Silent Background Testing Lab
- [docs/design/public-launch-checklist.md](docs/design/public-launch-checklist.md) — SignPath Foundation OSS signing & v1.0 release guide
- [docs/sixm-multiplayer-architecture.md](docs/sixm-multiplayer-architecture.md) — Future SixM server-authoritative roadmap
- [docs/reverse-engineering-notes.md](docs/reverse-engineering-notes.md) — Verified GTA VI `1.0.2.1` natives, RVAs, `metapeds.zmt`, doors, elevators & MLO coordinates
- [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) — Upstream attributions and licenses
- [SECURITY.md](SECURITY.md) — Vulnerability disclosure & privacy boundaries

---

## Contact & License

- **Organization:** AC Tech (`https://github.com/AC-Tech-Pro`)
- **Public Contact:** `vicefix@ac-tech.dev`
- **License:** MIT License for VicePlus original code (see [LICENSE](LICENSE)); vendored GPL-3.0 plugins (`classic_mode_vise`, `native_first_person`, `native_quit`) retain their upstream licenses (see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)).
