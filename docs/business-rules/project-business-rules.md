# ViceFix — Business Rules & Product Governance

**Status:** Draft (Owner-Directed Baseline)  
**Last Updated:** 2026-12-28  
**App ID:** `vicefix`  
**Owner Authority:** Moacir Costa & Vinicyus Abdala (`AC-Tech-Pro-Oficial`)

---

## 1. Product Positioning & Licensing
- **Product Name:** **ViceFix** (official AC Tech GTA VI gameplay & world enhancement ultra-mod / engine).
- **Distribution:** Free open-source community release hosted at `https://github.com/AC-Tech-Pro/ViceFix`.
- **Donations (Future Optional):** AC Tech may optionally accept voluntary community donations in the future to fund development and hosting of future **SixM** custom multiplayer infrastructure.
  - Core mod features MUST remain free and open—no paywalls, DRM, license keys, or dark patterns.
  - When donations or SixM server perks are designed in the future, they must comply with Rockstar/Take-Two modding policies, Brazilian law (LGPD / CDC), and AC Tech ethics rules.
- **AC Tech Branch Placement Note:** Per `A:\AC-Tech\registry\apps.json`, Arcadia owns default AC Tech gaming work unless an owner records a standalone exception. On 2026-12-28, owner Moacir Costa explicitly directed ViceFix to live at `A:\Games\ViceFix` and `https://github.com/AC-Tech-Pro/ViceFix` as an AC Tech project. Formal updates to `A:\AC-Tech\registry\apps.json` remain under owner governance authority.

## 2. Gameplay & Economy Rules
- **Grounded Economy:** Vehicle, property, hotel, pet, and room-service prices are calibrated to GTA VI single-player progression (configurable via `price_multiplier` in `Pause > Mods > World & Life`).
- **Mission Integrity:** Freedom mechanics (Shoot Anybody, Draw Weapons Anywhere) automatically protect mission-critical actors during active missions (`mission_exception = 1` by default) so story progression cannot break.
- **Criminal Profile Lock:** Locks Jason & Lucia's Criminal Profile to `Professional` by default while preserving vanilla Relationship mechanics; toggleable live in `Pause > Mods > Gameplay`.
- **Save Preservation:** ViceFix never corrupts or deletes vanilla story save data; custom mod state is stored separately in `scripts/.data/*.json` and `plugins/*.ini`.

## 3. SixM Multiplayer Transition Rules
- Every new ViceFix feature must preserve clean separation between declarative data, economy/ownership transactions, and client presentation so future SixM server adoption keeps 100% server authority over currency, properties, leases, and moderation.
- Launching a public SixM server with user accounts, databases, or donations requires completing formal AC Tech privacy (`lgpd-project-register.json`), security (`data-protection-plan.md`), and owner readiness gates prior to launch.
