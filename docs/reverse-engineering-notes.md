# GTA VI `1.0.2.1` Verified Reverse-Engineering & Engine Notes

All findings below were verified directly against `game_scarlett_master.exe` (`1.0.2.1`) and confirmed live in-game under VISE `1.2.0` (ABI `1.1`).

---

## 1. Camera & Idle Camera Internals (`1.0.2.1`)
- **`camGameplayDirector` getter:** `base + 0x05073C10` -> returns `camGameplayDirector* gp`.
- **`fwTimer::sm_timeInMilliseconds`:** `*(uint32_t*)(base + 0x0A958358)`.
- **Last user input timestamp:** `*(uint32_t*)(gp + 0xA74)` — keeping this synchronized with `fwTimer::sm_timeInMilliseconds` prevents the 30-second AFK Idle Camera without disturbing gameplay cameras.
- **CRITICAL WARNING on `CAMERA::_TRIGGER_CINEMATIC_CAM_EXIT` (`0x2C3F3E766539A5C9`):**
  - Calling this periodically while normal gameplay camera is active **triggers/cycles cinematic camera angles frantically!**
  - Only invoke when `CAMERA::IS_CINEMATIC_IDLE_CAM_RENDERING` (`0x7A1B32DF74B52D9A`) is `true` (rate-limited `>= 1.5s`), OR once immediately before opening a `GameUI.menu` if `CAMERA::IS_CINEMATIC_CAM_RENDERING` (`0xCE552407408387F8`) is `true` (because GTA VI hides `ListMenu` rows while `IS_CINEMATIC_CAM_RENDERING == true`).
- **Camera creation native:** Use `CAMERA::CREATE_CAMERA_WITH_PARAMS` (`u32,v3,v3,f32,b,i32->i32`) + `CAMERA::SET_CAM_ACTIVE` + `CAMERA::RENDER_SCRIPT_CAMS` (note: `SET_CAM_COORD` takes `"i32,v3,b->"` and `SET_CAM_ROT` takes `"i32,v3,i32,b->"` with trailing `false`).

## 2. Genuine GTA VI Xbox Button Icon Extraction (`scaleform_platform_xbsx.rpf`)
- **Archive table RVA:** `0x098D4B30`; **GetCollection RVA:** `0x04EFC9F0`; **Archive vtable RVA:** `0x062FD480`; **OpenIndex RVA:** `0x015DBD90`.
- `mod_manager_bridge.cpp` reads `input_icons.gfx` straight from the game's already-open `scaleform_platform_xbsx.rpf` in memory and rasterizes 11 genuine Rockstar Xbox Series X vector button sprites (`Main_Button_A/B/X/Y/LB/RB/LT/RT/...`) via `vise/swf_raster.hpp` for the Direct2D compositor.

## 3. Native UI & `GameUI.menu` (`ListMenu`) Contracts
- **NEVER mix `GameUI.update()` with manual `ListMenu.open()` + `ListMenu.update()` in the same script:** `GameUI.update()` calls `ListMenu.update()` internally and discards `"picked"` events whenever `GameUI.menu()` wasn't used to open the list. Always open native lists via `GameUI.menu(rows, { highlight, stay_open, on_select, on_cancel })`!
- **Real Ultrawide Scaleform Proportions (`2560×1081` verified):** GTA VI scales widgets by `u = sh / 1080.0`, anchors left lists flush at `x = 32 * u` (Settings list `928 * u`, Pay 'n' Spray side panel `540 * u`), and anchors right editorial columns (`660 * u` at `sw - 70 * u`) and footer hints (`sw - 38 * u`) to the right edge.
- **In-Vehicle Prompts:** `GameUI.prompt` (`Prompt.at` / `Prompt.on`) is an on-foot world interaction prompt (`[E]` / `[Y]`). For in-vehicle garage bay prompts without colliding with `E`/`Y` (Exit Vehicle), use `[G]` (`VK_G = 0x47`) / `[D-Pad Right]` matching Real Garages VI.

## 4. Verified Interiors, Doors, Elevators & Object Spawning (`1.0.2.1`)
- **Y Hotel Ocean Beach Lobby (`int = 103681`):**
  - Real Rockstar front reception desk with glowing emerald Art Deco `"Y"` wall & built-in ambient receptionist: `(1959.50, 1588.50, 4.60)` (wait `>= 2.4s` for `adopt_existing` so built-in staff streams in before ever considering a fallback clerk!).
  - Lobby Bar (with interactive Bartender): `(1992.20, 1584.70, 4.60)`.
  - Avoid `(1966.20, 1587.57)` — solid desk/restricted collider that ejects players to the street.
  - Floor 7 Suite 701 MLO (`int = 126465`): door `(1999.33, 1585.46, 25.72)`, room `(2001.47, 1588.82, 25.72)`, elevators `(1945.09, 1586.60, 4.54)` & `(1987.31, 1588.54, 4.54)`.
- **Elevator Natives (Binary-Verified Signatures):**
  - `MISC::_FIND_ELEVATOR_AT_COORDS`: `"v3->u32"` (NO radius parameter!)
  - `MISC::_ENABLE_ALL_FLOORS_OF_ELEVATOR`: `"u32->"`
- **Tracked Async Object Spawning (VISE `1.2.0`):**
  - Use `VISE::_CREATE_OBJECT_TRACKED` (`"u64,v3,b->u32"`), poll `VISE::_CREATE_RESULT` (`"u32->i32,h"`), release `VISE::_CREATE_RELEASE` (`"u32->b"`), and ground via `OBJECT::PLACE_OBJECT_ON_GROUND_PROPERLY` (`"h,b,b->b"`).
- **Clean Vehicle Deletion:**
  - Always set invisible (`ENTITY::SET_ENTITY_VISIBLE(h, false)`), banish far out of view `(-3900, -7200, -45)`, emit `boat_dealer:delete`, call `ENTITY::_DELETE_ENTITY_DEFERRED(h)`, AND call `ENTITY::SET_VEHICLE_AS_NO_LONGER_NEEDED(buf)` so spawned preview vehicles never stack or exhaust pools.
- **Verified Clean HD Studio Backdrops:**
  - Cars & Aircraft tarmac: VCIA open center runway `(-2738.0, -222.0, 3.30, h = 0.45)` (clear of runway edge lights; bright Vice City skyline backdrop).
  - Boats & Superyachts: Vice Dock open turquoise channel `(-40.0, 510.0, 0.15, h = 2.35)`.
- **Verified Native Animations & Scenarios:**
  - Jason / Lucia petting: `gameplay@gestures@animal_interaction@{jason,lucia}@standing@patting@1h`, clip `pat_a` / `pat_a_animal` via 0x90-byte `ScriptedAnimParams` (`TASK::PLAY_ENTITY_SCRIPTED_ANIM`).
  - Eat sandwich: `0xA399EA23`; Drink bottle: `0x68AA60CB`; Drink coffee: `0x03440D83`; Sleep lie: `0xCFA764BC`.
  - Vehicle entry: `TASK::TASK_ENTER_VEHICLE` (`"h,h,i32,i32,f32,i32->"`) — pass `timeoutMs = -1` (never `0`!), `seat = -1` (driver), `speed = 1.35`, `flags = 1`.

## 5. Verified `metapeds.zmt` Protagonist Models, Deletion & Police Vehicles (`1.0.2.1`)
- **Playable Protagonist Models (extracted directly from `packs.rpf/packs/base/data/metapeds.zmt`):**
  - **Lucia Caminos (`player_story000_00`):** MM3-64 **`0x6B13B6B43F959856`**, JOAAT32 `0xE472B687`, persistent character hash `0xD058819F` (`player_lucia`).
  - **Jason Duval (`player_story000_01`):** MM3-64 **`0xFBF1DAE41545B75D`**, JOAAT32 `0xAE2449EF`, persistent character hash `0x072B3FF4` (`player_jason`).
  - **WARNING:** Legacy hashes `0xC2EF4E3028B7EF11` and `0x0D55AC9A19F4487A` do **NOT** exist in `metapeds.zmt`! Always use `lib/leonida_protagonist.luau` (`Protagonist.current()`, `Protagonist.is_lucia_ped(ped)`, `Protagonist.JASON_MODEL`, `Protagonist.LUCIA_MODEL`).
- **Binary-Verified Protagonist & Clock Signatures:**
  - `PED::IS_PED_MALE` (RVA `0x04BD10A0`): `"h->b"`
  - `PLAYER::_GET_PLAYER_CHARACTER_HASH` (RVA `0x04500A90`): `"i32->u32"`
  - `CLOCK::SET_CLOCK_TIME` (RVA `0x03CD69A0`): `"i32,i32,i32,b->"` (4 arguments!)
- **Zero-Leak Synchronous Entity Deletion (`boat-dealer-helper.asi` + `lib/leonida_cleanup.luau`):**
  - Never call `ENTITY::_DELETE_ENTITY_DEFERRED` directly (leaves handles allocated in pools). Use `Cleanup.delete_ped` (`0x01A23380`), `Cleanup.delete_object` (`0x019BB030`), `Cleanup.delete_vehicle` (`0x00CB5900` + `DELETE_VEHICLE`), or `Cleanup.delete_entity`.
- **Verified Police Vehicles (`levels.rpf/levels/americas/vehicles/vehicles_police.rpf`):**
  - `brigade` (`0x813B4B530E463889`) and `riot` (`0x0BB9FDEFC4BDE3DB`) are genuine police units; **`cruiser` (`0xC90B5928E300DA7F`) is a beach-cruiser bicycle** (`vehicles_bicycles-scooters-mobility.rpf`), and `police` (`0xB1A8EE377AEDB639`) has no `.zft` in `1.0.2.1`!
