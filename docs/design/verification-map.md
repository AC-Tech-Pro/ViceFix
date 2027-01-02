# ViceFix player verification map

The original feature review grouped 150 requirements into five areas. The IDs below preserve that grouping so failures can be tracked across changes. These are acceptance criteria. A listing in the README, a successful build, a valid model hash or a registered focus target does not establish that a feature works in play.

Use [the immersion charter](immersion-and-re-charter.md) and [the lab](autonomous-testing-lab.md). For each interaction, check the approach, prompt, action, visible result, charge or reward, interruption, exit and re-entry. Repeat on both protagonists where they differ. Record the game build, port, input, language, aspect ratio and the actual evidence. Keep captures, logs, stories and compiled streams local.

## UI and core plugins · UI-01–38

| IDs | Player checks |
| --- | --- |
| 01–06 | Nine Pause items in the agreed order with dedicated icons. Native layout, one-level Back, paused world, safe non-paused scenes and one active surface. Try opening phone or focus during another action. |
| 07–12 | Change between all twelve languages. Check copy, prompts, glyphs, type, loading art, map and modals at 16:9 and 21:9 with keyboard, Xbox and DualSense. Check 32:9 cropping too. |
| 13–19 | Native Display and Graphics tabs, upscaling modes on supported hardware, resource estimates and recommendations. Mirror existing port settings on first install. Round-trip a supported change and preserve unsupported options. |
| 20–25 | Hold to benchmark. Repeat identical scenes, save a results image and inspect ten-run history. Verify Controls, rebindings after restart, desktop sensitivity and actual audio device and volume changes. |
| 26–30 | Check content availability, unified saves in Game, cross-port backups, achievement progress and unlock presentation, and map legend consistency. |
| 31–38 | Mods search, source approval and configuration, install and removal, first person, save and quit, mission exceptions, online compatibility and update opt-out. Verify behavior after port changes. |

## Living world · LW-01–36

| IDs | Player checks |
| --- | --- |
| 01–04 | Approach different bed models, sleep, eat and rest. Verify RV sleep and solo backseat interruption with and without a carjacker. |
| 05–11 | Check prices, excluded vehicles, showroom tier, camera, photo, delivery location, accessible storage, capacity and distinct occupied bays. |
| 12–18 | Use real amenities, buy on site, move the household, test ending-gated content on separate saves, rent a room, verify desk staffing, door, elevator, lease expiry and on-site handoff. |
| 19–24 | Companion adoption, follow, care, enclosures, hunger, escape, tricks and vehicle entry. Check marina repairs, yacht sleep and resort access. |
| 25–28 | Check gym and pharmacy progression, caps and effect expiry for each protagonist. First-use discovery should play only at the right moment. |
| 29–36 | Check prompt range, speech, lip sync, routines, physical placement, camera recovery, door permissions and cleanup after a repeat visit. |

## Casino · CA-01–16

| ID | What to observe |
| --- | --- |
| 01 | The interior fits the actual casino shell. Check floors, columns and exterior seams from both sides. |
| 02 | Walk in from outside without staging the player. Block the route to a seat and verify no freeze, remote game or debit. |
| 03 | From the entrance, find the cashier, main aisle, bar and Sovereign salon by sight. Check the room in daylight and at night. |
| 04 | Read the real pieces from the chair. Only native actions should appear. Check subtitles against the spoken lines. |
| 05 | Track two passes from left of the button, private peek, betting streets, folded cards, showdown, split pots and the next hand. Watch the correct seated rival react. |
| 06 | Play blackjack including split hands, both roulette variants including 00, craps, baccarat and each reel family. Compare the physical outcomes to payouts. |
| 07 | Test both sides of the VIP threshold, different blinds, the salon pass and large stacks across sessions. |
| 08 | Wager, aim, break and complete a rack. Verify actual ball positions, fouls, opponent turns, settlement and removal of the cue. |
| 09 | Order from both bars. Follow the pour, handoff, consumption and charge. Observe a complete service route. |
| 10 | Follow a dealer, pit boss, patron, server and guard for a full routine. Check seat alignment, clipping, repeated character models and interruptions. |
| 11 | Exchange and cash out chips, then test a holdup, safe and ATM in separate disposable sessions. |
| 12 | Compare cameras and alarm behavior with the fuse intact, disabled and recovered. |
| 13 | Verify a real local robbery site ID and linked entities. The current nearby-site lookup alone cannot demonstrate bank integration. |
| 14 | Keep the vault excluded until a functioning armored delivery route services this building. |
| 15 | Verify trespass, visible weapon, combat, civilian flight, wanted escalation and cooldown. No CCTV banners. |
| 16 | Reconcile cash, chips, payouts, rival stacks and statistics across early exit, alarm, multiple hands, save and reload. |

## Horses, boards, work and inventory · L5-01–26

| IDs | Player checks |
| --- | --- |
| 01–08 | Stable transactions, care, tack, riding, progression, racing, invitations, weekly derby and spectator bets. |
| 09–14 | Board purchase, storage, hand carry, roof transport, water and ramp behavior, falls and separate skill progression. |
| 15–18 | Start each of the ten jobs on site, follow dispatch through completion and pay, then interrupt and restart. |
| 19–26 | Check inventory buys, effects, animations, resale, bags, proportional value, tolerance, character isolation and timed recovery. |

## Phone, co-op, Hub and tools · PH-01–34

| IDs | Player checks |
| --- | --- |
| 01–09 | Four apps, Sunshine styling, circular icons, Settings last, all inputs, camera lock and photos. Test standalone and compatible phone hosts separately. No duplicate tiles or competing mods. |
| 10–22 | Test actual peers, ping limits, story roster, per-world ledgers, visitor phone, transfers, calls, texts, proximity voice, mission spectating, disconnect and save isolation. Keep authoritative state separate from presentation. |
| 23–30 | Compare express and custom installs, dependency verification, port attachment, repair, rollback, removal, packaging and signing readiness. Compare user files byte for byte. The public repository is still pre-release. |
| 31–34 | Check external branding, contact documentation, two-tier test tooling and reproducible local workbench setup. |

## Current evidence boundaries

- The headless suite can validate rendering, hand rules and calculations. Screenshots need visual review even when all assertions pass.
- A staged casino room proves one viewpoint. It cannot establish walkability from the street. Table state alone cannot establish that a mesh rendered or that the camera can see it.
- The casino pool controller has its own simulation and also calls game natives. A changed controller snapshot does not prove that native physics determined the result.
- A single-client run cannot verify co-op. Test save isolation and reconnection on separate profiles before making multiplayer readiness claims.

## Local checks on the 1.0.2.1 runner

The live checks used disposable copies, a muted background session and a 2560 × 1080 capture. The lab staged positions before individual interactions. Both door tests started outdoors and crossed the trigger area under continuous virtual controller movement. Teleporting to a room does not count as testing the route to that room.

| Area | Evidence | Remaining work |
| --- | --- | --- |
| Casino | 29 of 29 live checks passed on the local Ocean Beach preview. Both entrances admitted the character. The cashier was reachable. The checks covered a private peek, betting, a pool break, blackjack, both roulette wheels, craps, baccarat and three- and five-drum slots. The nine native table results matched the saved balances and statistics after play, including the automatic chip top-up. The lab separately scored seven outcomes. An eleven-throw Pass Line made five on the last throw with one $200 stake and a net $200 win. The dice close-up showed three and two. The baccarat hand finished 7–6 for Player. Both illuminated wheel numbers and both payline captures agreed with the recorded results. Two cold starts with a synthetic legacy casino record preserved heist history and wager statistics through two cashier purchases. Leaving the bar during a pour cost nothing. Repeated orders charged $35 at the main bar and $5,000 at the VIP bar, once each. | Exercise full sessions, alarms during play, full story save and reload. Check the table cameras at other aspect ratios and confirm in-hand props for each drink. |
| Casino security | Three isolated runs each passed nine checks. The last recovered $478,722 across the safe, cage and ATM. The door and fuse changed state. Leaving mid-crack canceled the action. The six pickups paid exactly the amount saved and added three completed targets. The initial empty-wallet adjustment reproduced twice before the fix. | The safe door still appeared shut in the payout capture. Check the physical door state, aim manually at each object and play the entire route on foot. Check pursuit, character switches and full story reloads. |
| Floor and props | Reviewed captures from the floor and the seated cameras. The gaming floor stayed visible from the foyer. The cards landed on the engraved board, the levers were visible and both wheels carried readable markings. Four offline checks cover door bounds, nearby occluders, the printed wheel layouts and sphere geometry. The native tests cover all 75 pocket landings, 64 symbol transitions on five drums, 36 dice outcomes across all craps bets, each point on both lines, and 1,000 baccarat draw cases. | Inspect the darker side aisles in daylight and at night. Verify the payline sweep during a winning spin and compare the view in motion on different graphics presets. |
| World and activities | All nine sellers were present within 4.5 m with an enabled action and clear sightlines from the player and inspection camera. The dealer suite passed 10 of 10 checks. Earlier World and List 5 checks passed 5 of 5 and 10 of 10 respectively. The hotel check requires a position inside the lobby near the desk. The board shop must be in range with actions available. | These short checks leave full leases, jobs, companion progression and purchases open. The local co-op self-test does not exercise a second player. |
| Menus and phone | List 4 passed 14 of 14, including Sunshine on the Real Garages VI host. Standalone phone passed 2 of 2. Four browser tests use simulated phone calls to check both Sunshine variants, Marine, the closed screen, delayed reads and confirmation. | Check controller navigation through nested pages, native Back and provider reloads in a live session. Reconcile a real purchase across phone and world. |
| Native and scripting | All five validation gates passed. The headless harness passed 45 checks each for keyboard and mouse, Xbox and PlayStation. The Hub core passed 16 tests. The GUI and console test fixture both embedded the same 454-file archive. The offline harness compiled 40 Luau files and exercised 246 cases across dice paths, card layouts, hotel staff, pets, bar seats, the garage bridge, legacy saves, heist timers, interrupted work, wallet corrections, Focus cleanup, bar orders, cashier failures and table settlement. | Check physical controllers, localization and prolonged play. |
| Isolation | Seven offline isolation and phone cases, five settlement tests and two dealer catalog checks passed. The isolated runner reported background play, mute and port isolation. Earlier automatic sync reached nine ports. After restoration all 126 save files matched their pre-sync snapshots. All 34 monitored story and script files matched too. | Continue using disposable copies and comparing player data after each run. |

### Repeatable camera checks

- At the public poker table, watch for a sleeve or watch passing through the lens while seated. With the earlier camera a close seat could obscure both cards. The revised near plane kept the board and cards clear in the wide, peek and flop captures. Repeat while moving the right stick, especially at the Sovereign table.
- At craps, confirm the puck sits above the number, the Field marker clears the text and both dice remain distinct. Hold the poker peek control to inspect the actual mesh faces. Check a win and a seven-out against the transaction records.
- At baccarat, look for alternating Player and Banker passes, a sideways third card when drawn and light on the correct box. Exercise Banker and Tie wagers separately. The live automated bet is Player.

### Stability observations

A separate disposable test compared the reinforced large safe with its unchanged model and robbery states 0, 1 and 2. All four looked closed. The catalog's void return signature alone did not change the door. A further lab-only query using `OBJECT::_GET_DOOR_FROM_ENTITY` on the safe faulted in the native handler. Do not apply the world-door query to that prop. The probe was removed with the disposable runner and is absent from the packaged scripts.

One Ocean Beach launch logged two memory access errors in the VISE texture plugin during startup. The process continued through all 27 casino and nine heist checks. The final packaged run completed 29 casino, ten dealer and nine heist checks without a logged VISE error. The earlier cause remains open.

An earlier run ended after a second visit to the venue. Later builds completed repeated short sessions. One unattended session logged a 20-second frame stall after hours of play. Some launches also logged first-chance exceptions in ViceGarageBoats 0.3.0 or vise-textures 0.1.0. The game continued through these exceptions. In a control run with the ViceFix garage bridge omitted from the disposable copy, the first ViceGarageBoats notification appeared between the phone-open input and the populated home screen. It occurred before entering Sunshine. This does not establish the cause of a later stall.

An earlier standalone check landed on Fitness after repeated phone inputs. The standalone suite now requires a fresh Sunshine registration in the session log and two consecutive matching home grids before dispatching the app. The next run displayed Sunshine. An earlier log also showed handled memory faults beneath the native UI bridge. The widget reader now checks the committed range first and skips the fallback tree search while the live grid is active. Subsequent phone runs did not reproduce the widget faults. The separate ViceGarageBoats notification remained.
