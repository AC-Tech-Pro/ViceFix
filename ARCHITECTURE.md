# ViceFix — System Architecture & SixM Multiplayer Blueprint

**Version:** 1.0 (GTA VI `1.0.2.1` / VISE `1.2.0` ABI `1.1`)  
**Repository:** `https://github.com/AC-Tech-Pro/ViceFix`  
**Organization:** AC Tech

---

## 1. High-Level Architecture

ViceFix is engineered as a **three-layer modular engine** so native performance-critical hooks, Luau gameplay systems, and rich 3D phone WebView interfaces stay decoupled, hot-reloadable, and ready to migrate cleanly onto a future **SixM** multiplayer server:

```text
┌───────────────────────────────────────────────────────────────────────────┐
│  LAYER 3: PRESENTATION & INTERACTION SURFACES                             │
│  • Native Scaleform Pause > Mods (VISE ABI 1.1 settings_page_*)           │
│  • Native GTA VI ListMenu (GameUI.menu) & Single Focus Prompts (LT/RMB)   │
│  • Direct2D Edge-Aligned F11 Hub & Showroom Side Panels                   │
│  • WebView2 3D Phone Apps: Sunshine (+Mega-Lots), Leonida Realty, Motors  │
│  • Scripted 3D Cameras & Post-Purchase Cinematics (leonida_cinematics)    │
└───────────────────────────────┬───────────────────────────────────────────┘
                                │ vise.events / rgvi_phone RPC (chunked JSON)
┌───────────────────────────────▼───────────────────────────────────────────┐
│  LAYER 2: GAMEPLAY & WORLD SYSTEMS (Luau --!strict)                       │
│  • Catalog & Economy Authority  : lib/leonida_catalog.luau                │
│  • Ownership & Storage Engine   : lib/leonida_storage.luau                │
│  • Dealerships & Live 3D Browse : leonida_dealers.luau                    │
│  • Walk-In Hotels & Minibar     : leonida_hotels.luau                     │
│  • 18-Home Safehouse Amenities  : leonida_safehouses.luau                 │
│  • Universal Bed Sleep          : leonida_sleep.luau                      │
│  • Companions & Exotics         : leonida_pets.luau                       │
│  • NPC Dialogue, Voices & Booths: lib/leonida_{dialogue,npc_talk,focus}   │
│  • Phone & Sunshine Bridges     : leonida_phone_apps, leonida_vg_sunshine │
│  • Freedom & Hub Sync           : freedom_control, mod_manager_hub        │
└───────────────────────────────┬───────────────────────────────────────────┘
                                │ VISE C ABI 1.1 + Verified 1.0.2.1 Natives
┌───────────────────────────────▼───────────────────────────────────────────┐
│  LAYER 1: NATIVE BINARY PLUGINS (C++20 + Rust)                            │
│  • mod_manager_bridge.asi (C++20): Scaleform Settings, D2D Compositor,    │
│      RPF XBSX Icon Extractor, Focus Coordinator, Native Speech Queue,     │
│      Homestead Ledger Sync, Idle Camera Fix                               │
│  • classic_mode_vise.asi (Rust): Criminal Profile Professional Lock,      │
│      Shoot Anybody, Draw Weapons Anywhere, Mission Exception              │
│  • boat-dealer-helper.asi (C++20): Instant clean entity banish/delete     │
└───────────────────────────────────────────────────────────────────────────┘
```

---

## 2. Component Breakdown

### 2.1 Native Plugins (`src/plugins/`)
1. **`mod_manager_bridge` (C++20)**
   - **Files:** `mod_manager_bridge.cpp`, `gta6_native_compositor.hpp`, `gta6_ui_json.hpp`.
   - **Responsibilities:**
     - Builds and polls GTA VI's real native Scaleform `Pause > Mods` page (`INSTALLED MODS`, `GAMEPLAY`, `WORLD & LIFE`) with instant INI + `vise.events` sync.
     - Extracts 11 genuine GTA VI Xbox Series X button sprites (`Main_Button_*`) at runtime directly from the game's open `scaleform_platform_xbsx.rpf` (`input_icons.gfx`) via `vise/game_files.hpp` and `vise/swf_raster.hpp`, uploading them to our Direct2D compositor.
     - Renders edge-aligned ultrawide (`u = sh / 1080`) `F11` Hub & Showroom UI textures through GTA VI's `TxdStore`.
     - Synchronizes `camGameplayDirector + 0xA74` with `fwTimer::sm_timeInMilliseconds` to permanently prevent the 30-second AFK Idle Camera without disturbing normal gameplay camera control.
     - Coordinates native ped speech playback (`AUDIO::PLAY_PED_AMBIENT_SPEECH_NATIVE`) with viseme lip-sync and reports completion back to Luau for subtitle + fallback studio WAV coordination.
     - Reads Homestead's ownership ledger (`homestead-ledger.tsv`) and broadcasts `leonida:homestead_owned` so all 18 bought homes automatically unlock safehouse garage bays, beds, and kitchens.
2. **`classic_mode_vise` (Rust `cdylib`)**
   - **Files:** `Cargo.toml`, `src/{lib,config,hook,log,classic_mode}.rs`.
   - **Responsibilities:**
     - Locks Jason & Lucia's Criminal Profile to `Professional` (`4.0`, no drops) while leaving Relationship untouched.
     - Unlocks drawing/firing any weapon indoors, in safehouses, clubs, shops, and safe zones (`free_combat = 1`).
     - Permits shooting essential/friendly NPCs (`kill_essential = 1`, `kill_allies = 1`) while automatically honoring active story missions (`mission_exception = 1`) so missions never soft-lock.
3. **`boat_dealer_helper` (C++20)**
   - **Files:** `helper.cpp`, `CMakeLists.txt`.
   - **Responsibilities:** Provides reliable immediate entity cleanup (`boat_dealer:delete`) so showroom previews and HD photo captures never leak vehicles or stack entities.

### 2.2 Shared Core Libraries (`src/scripts/lib/`)
- **`leonida_catalog.luau`** — Pure declarative catalog of 58 civilian vehicles (24 cars/motos, 21 boats/yachts, 13 civilian aircraft), 24 properties/storage facilities, and 9 tiered showrooms. Zero side effects; directly portable to a SixM shared resource!
- **`leonida_storage.luau`** — Persistent owned-fleet & multi-facility storage slot manager (garages, carports, marinas, superyacht berths, hangars, helipads) with BuckMe/Cash billing helpers.
- **`leonida_dialogue.luau`** — Pure declarative multi-beat lore/story graph per NPC with dynamic context selectors (time of day, weather, owned vehicles/homes, pets, hotel stays).
- **`leonida_npc_talk.luau`** — Living NPC scenario director, existing-staff adoption (`find_existing_venue_npc`), tracked async booth/pavilion prop builder (`VISE::_CREATE_OBJECT_TRACKED`), and native-first speech/subtitle playback.
- **`leonida_npc_focus.luau`** — Single native focus prompt coordinator (`LT`/`RMB`) with priority conflict prevention (suppresses duplicates when focusing domestic dogs alongside NPCs).
- **`leonida_cinematics.luau`** — Unobstructed scripted camera & animation handoffs (`TASK_ENTER_VEHICLE`, native Jason/Lucia animal petting, eye-level indoor hotel desk-to-elevator reveal, property crane sweep).
- **`leonida_icons.luau`** — Custom GTA VI map & minimap sprite registration.
- **`leonida_ui.luau`** — Edge-aligned ultrawide UI layout and input-hint layer bridging Luau to `mod_manager_bridge`.

### 2.3 Gameplay Feature Modules (`src/scripts/`)
- **`leonida_dealers.luau`** — 9 physical dealerships & realty offices with live 3D vehicle swapping, debounced VRAM-safe live 3D remote property streaming camera, test drives, and delivery.
- **`leonida_hotels.luau`** — 7 real walk-in hotel & motel MLOs (Y Hotel Ocean Beach + 6 motels) with real door lock/unlock (`VISE::_DOOR_FIND_NEAREST` + `OBJECT::_REQUEST_SET_DOOR_FLAGS`), Y Hotel lobby elevator unlocking (`MISC::_FIND_ELEVATOR_AT_COORDS` + `_ENABLE_ALL_FLOORS_OF_ELEVATOR`), real in-game-hour paid stay countdown, physical minibar props, buyable in-room food `ListMenu`, and bed access.
- **`leonida_safehouses.luau`** — Guarantees all 18 Homestead homes have a persistent garage/parking bay (including a dedicated curb bay for `10th Ave Apartment`), working bed, and free stocked kitchen/fridge `ListMenu` with real eat/drink animations.
- **`leonida_sleep.luau`** — Universal 74-bed-model world scanner with native `ListMenu` duration picker, lying-down scenario transition, native sprite time-lapse fade, clock advance, and full HP/stamina recovery.
- **`leonida_pets.luau`** — Vice City Pets pavilion & Exotic Wildlife Reserve with live 3D companion browsing, adoption petting cinematic, hunger/care/combat AI, yard habitat enclosures, and zero-overlap dog focus UI.
- **`leonida_phone_apps.luau` & `leonida_vg_sunshine_bridge.luau`** — Chunked-JSON RPC backends for `Leonida Motors`, `Leonida Realty`, and unified `Sunshine > Mega-Lots & Marinas` (eliminating duplicate garage phone apps).
- **`freedom_control.luau` & `mod_manager_hub.luau`** — Live settings sync and `F11` hub controller.

---

## 3. SixM Multiplayer Custom Server Portability Architecture

ViceFix is built today for single-player GTA VI (`VISE`), with an explicit forward architecture for **AC Tech's future SixM custom multiplayer server**:

### 3.1 Single-Player (VISE) vs. Multiplayer (SixM) Boundary
Every gameplay module is intentionally structured around three clean roles:

| Layer | Today (Single-Player VISE) | Future (SixM Custom Server) | Portability Rule |
| --- | --- | --- | --- |
| **Shared Static Data** (`catalog`, `dialogue`, `hotel/safehouse defs`, `icons`, `HD photos`) | Loaded locally by Luau scripts | `shared/` resource streamed to both Server & Client | **Zero native calls** inside data tables; pure immutable specs. |
| **Authoritative Economy & World State** (cash/bank, owned vehicles/slots, owned homes, active hotel leases, room door lock state, pet ownership, config policies) | Persisted locally via `vise.storage` (`scripts/.data/*.json`) | **Server-Authoritative** (PostgreSQL/SQLite/AC Tech backend via SixM server resource; replicated via state bags / RPCs) | All purchases, rentals, spawns, and door unlocks flow through discrete transactional functions (`complete_booking`, `purchase_vehicle`, `save_bay_vehicle`) so replacing local `charge_any()` + `vise.storage` with a server RPC callback requires zero UI rewrites. |
| **Client Presentation & World Simulation** (3D cameras, cinematics, `ListMenu`, Focus prompts, 3D phone WebView/NUI, NPC speech/animations) | Luau + `mod_manager_bridge` + `rgvi-phone` | **SixM Client + NUI** (`leonida-motors`, `leonida-realty`, `sunshine` HTML/JS apps are ALREADY standard Chromium HTML5/CSS/JS — they drop straight into SixM NUI with only the `phone.call` transport adapter swapped!) | Keep all UI & camera math client-side and stateless; never let client UI mutate money or ownership directly. |

### 3.2 Mandatory Architectural Rules for Future Contributions (SixM-Ready)
1. **No client-trusted economy mutations:** Always isolate money checks, pricing math, and ownership persistence into clean domain handlers (easy to lift server-side in SixM).
2. **Deterministic entity & door IDs:** Reference doors, hotels, properties, vehicles, and storage facilities by stable string IDs (`y_hotel`, `4c4e5260`, `emerus`, `fac_starter_carport`) rather than transient memory handles so SixM server state bags can replicate locks, parked bays, and leases across all connected players.
3. **NUI-ready HTML5 Phone Apps:** Keep `src/phone/apps/*` zero-bundler vanilla HTML5/CSS/JS communicating through a single small transport shim (`call(method, ...args)` / `on(event, fn)`), making migration from `rgvi-phone` to SixM NUI (`fetch('https://<res>/...')`) a ~20-line adapter swap.
4. **Shared Hotel & Safehouse Instancing Readiness:** Hotel rooms and safehouses are keyed by `(property_id, owner_id)` conceptually so SixM can support either open shared world doors (for unique villas/suites) or routing-bucket instancing for multi-tenant apartments/hotels.

See [docs/sixm-multiplayer-architecture.md](docs/sixm-multiplayer-architecture.md) for the full SixM server resource layout and state-sync protocol plan.
