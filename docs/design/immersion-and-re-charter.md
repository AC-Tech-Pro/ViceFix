# ViceFix — Immersion, Native-First & Reverse-Engineering Design Charter

**Status:** Owner-Mandated Permanent Architecture Law  
**Applies To:** All current and future ViceFix systems, refactors, and SixM server designs  
**Recorded:** 2026-12-29

---

## 1. Core Immersion Principles (Zero Exceptions)

1. **Zero Invented Interfaces:**
   - Do **not** add custom HUD overlays, modal cards, status strips, CCTV/alarm popups, action progress toasts, or narration banners.
   - The player's character has **eyes (camera)**, **a body (physical movement & animations)**, and **native `LT` / `RMB` Focus** to inspect and interact with objects, cards, machines, safes, doors, and NPCs directly in the 3D world.
   - Native UI is modified **only** when the user explicitly requests UI work (e.g., Pause Menu tabs, Settings, Achievements, Save Manager, or 3D Phone Apps), and must then seamlessly extend GTA VI's actual Scaleform / Chromium surfaces 1:1.

2. **Reverse-Engineer & Leverage Real In-Game Assets and Systems First:**
   - Before synthesizing custom placeholders or scripted approximations, reverse-engineer GTA VI `1.0.2.1`:
     - Inspect `game_scarlett_master.exe` via `vicefix-engine` MCP (`capstone`, `lief`, `rizin`) to verify exact native handler internals, struct layouts, combat/robbery flags, and engine hooks.
     - Inspect `script.rpf`, `anim.rpf`, `audio.rpf`, `levels.rpf`, `common.rpf`, `data.rpf`, and `textures.rpf` via `gtavi-rpf` MCP (`vicerpf`) to reuse real Rockstar props, MLO interiors, lighting rigs, animations, scenarios, speech lines, sound banks, robbery site configurations, and physics simulations.
   - Hook or patch engine functions cleanly in C++/Rust when script natives alone are insufficient, achieving complete native engine control.

3. **Full Physical World Continuity (Zero Teleports):**
   - Every interior, suite, back-of-house room, vault, bar, and venue must be physically walked into via real opened doors, corridors, or working elevators.
   - Every activity (sitting, eating, drinking, sleeping, dealing cards, shooting pool, cracking safes, looting cash, holdups) must execute real in-world animations and natural camera framing.

4. **Living, Context-Aware NPCs & Smart Multi-Step Action Chains:**
   - NPCs must match their environment and execute intelligent, stateful multi-step behaviors (patrols, table service, pit boss supervision, shifts, reactions to player identity/ownership/time/weather/weapons/crimes).
   - Conversations must use real GTA VI ambient speech + lip-sync + speech gestures with distinct Lucia and Jason dialogue contexts.
   - High-security venues (such as the Casino) enforce authentic GTA VI bank rules: drawing/aiming a weapon, trespassing restricted rooms, or stealing immediately triggers fearless, violent armed guard engagement, natural civilian panic/hands-up reactions, native site alarm, and real VCPD wanted response — with zero synthetic UI narration.

---

## 2. Complexity Floor & Vice City Casino v2 Overhaul Backlog

The initial `b255b54` Vice City Casino implementation proved end-to-end RAGE9 doorway cutouts, custom `.zdr`/`.dgtex` streaming, diegetic 3D game pieces, universal `LT` Focus, and violent bank-grade guards — **however, it is explicitly logged as an early baseline prototype well below our final ViceFix quality bar.** No future feature may have less depth or complexity, and the Casino v2 overhaul is scheduled to elevate every layer to true Rockstar parity:

1. **Zero Remaining Overlay Elements:** Remove even the minimal 2-line bottom-left game ticker in favor of pure camera/eye reading of physical 3D cards, chip stacks/plaques, roulette pockets, reel drums, dice pips, and diegetic table signs/plaques + native bottom-right GTA VI button prompts only.
2. **True Rockstar-Grade Interior Craftsmanship (via `gtavi-rpf` + Blender MCP):**
   - Inspect and composite real extracted GTA VI luxury hotel, nightclub, bank, vault, bar, chandelier, wall paneling, carpeting, signage, and lighting assets inside `nm_38_casino` rather than relying on simple procedural box geometry.
   - Upgrade lighting with true volumetric/fixture-anchored Rockstar light rigs, emissive slot/neon signage, and shadow-casting interior lightmaps.
3. **Engine-Native Minigame & Robbery Internals (via `vicefix-engine` RE):**
   - Reverse-engineer `MISC::_START_POOL_TABLE_SIMULATION`, `MISC::_SET_POOL_TABLE_OBJECT`, `MISC::_SET_POOL_TABLE_BALL_OBJECT`, and `MISC::_SET_POOL_TABLE_CUE_ACTIVE` to drive GTA VI's built-in pool physics engine directly.
   - Reverse-engineer `SCRIPT::_LINK_ENTITIES_TO_ROBBERY_SITE`, `SCRIPT::_SET_ENTITY_ROBBERY_INFO`, `SCRIPT::_SET_ROBBERY_PED_RESPONSE`, and `SCRIPT::_SET_ROBBERY_CONFIG_OVERRIDES` (plus real bank scripts in `script.rpf`) so the Casino registers as a genuine first-class GTA VI robbery site with native teller, safe, vault, alarm, and armored convoy scripting.
4. **Complex Multi-Step NPC Action Chains & Full Animations:**
   - Dealers physically reach, deal cards, sweep pots, spin the roulette wheel/drop the ball, and announce outcomes with real GTA VI voice clips and gestures.
   - Roving cocktail servers walk from the bar to active tables delivering drinks; pit bosses patrol between pits checking on high-limit tables; security squads patrol shift routes and investigate disturbances; ambient patrons walk between slots, bar, tables, and foyer instead of standing frozen at single spawn points.
