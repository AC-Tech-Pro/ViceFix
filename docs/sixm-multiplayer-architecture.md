# ViceFix — SixM Multiplayer Custom Server Architecture & Portability Roadmap

**Status:** Architectural Blueprint (Pre-SixM Foundation)  
**Updated:** 2026-12-28  
**Owner:** AC Tech (`vicefix@ac-tech.dev`)

---

## 1. Strategic Vision

ViceFix starts as a free, studio-grade single-player GTA VI enhancement suite on VISE, while **every major gameplay module is architected to port directly into AC Tech's future SixM custom multiplayer server**.

By enforcing strict separation between **shared static catalogs**, **authoritative economy/ownership state**, and **client presentation/animations**, we avoid rewriting ViceFix from scratch when SixM multiplayer tooling matures.

---

## 2. Target SixM Resource Decomposition

```text
vicefix-sixm/
├── vicefix_shared/            # Pure data (zero natives, zero DB)
│   ├── catalog.lua            # Ported 1:1 from src/scripts/lib/leonida_catalog.luau
│   ├── dialogue.lua           # Ported 1:1 from src/scripts/lib/leonida_dialogue.luau
│   ├── hotels_config.lua      # 7 verified MLO definitions (doors, elevators, suites, minibar)
│   └── safehouses_config.lua  # 18 Homestead homes + curb bays + kitchens + beds
│
├── vicefix_core_server/       # Strictly Server-Authoritative (Zero client trust!)
│   ├── economy.lua            # Server-verified cash/bank transactions & audit ledger
│   ├── fleet_storage.lua      # Persistent vehicles, slots, garages, marinas, hangars (DB-backed)
│   ├── realty_hotels.lua      # Property deeds, active hotel leases, real-time lease expiry cron
│   ├── door_elevator_sync.lua # Replicates door lock flags & elevator access via state bags/routing buckets
│   ├── pets_server.lua        # Companion ownership, stats, yard enclosures & anti-grief rules
│   └── admin_policy.lua       # Server rules (criminal profile policy, safe zones, combat exceptions)
│
├── vicefix_client/            # Stateless Client Simulation & Native UX
│   ├── npc_director.lua       # Contextual staff adoption, built booths, ambient voice + gestures
│   ├── focus_and_menus.lua    # Single native LT/RMB Focus UI + built-in ListMenu wrappers
│   ├── showroom_3d.lua        # Local-only 3D preview vehicles/pets & remote streaming camera
│   ├── cinematics.lua         # Unobstructed client-side purchase/adoption/check-in camera handoffs
│   └── safehouse_client.lua   # Local bed sleep/rest, kitchen animations, bay interaction prompts
│
└── vicefix_phone_nui/         # Zero-rewrite NUI Port of our Chromium Phone Apps!
    ├── leonida-motors/        # Direct copy of src/phone/apps/leonida-motors/ (58 HD 960x540 pics!)
    ├── leonida-realty/        # Direct copy of src/phone/apps/leonida-realty/ (24 HD 960x540 pics!)
    └── transport_nui.js       # Replaces rgvi-phone RPC shim with SixM NUI fetch callbacks
```

---

## 3. Multiplayer Design Decisions Enforced Today

### 3.1 Economy & Anti-Exploit Authority
- **Never trust client price or ownership claims.** Every purchase, hotel rental, room minibar order, and garage bay save passes only **immutable item IDs** (`y_hotel`, `emerus`, `4c4e5260`) and requested duration/slot to the transaction handler, which computes canonical pricing from `catalog` and checks balances atomically.
- In SixM, all `charge_any()` and `vise.storage` calls swap behind a thin `StateAdapter` interface backed by server RPCs + transactional SQL/AC Tech backend storage.

### 3.2 Multi-Tenant Hotels & Safehouses (Routing Buckets vs. Unique Deeds)
- **Unique Luxury Estates (Star Island Mansion, Capri Mansion, etc.):** Server-owned single deeds or shared faction/keyholder access lists replicated via entity/door state bags.
- **Multi-Tenant Hotels & Apartments (Y Hotel Suite 701, 10th Ave Apartment, Roadside Motels):** Ready for SixM **routing-bucket instancing** keyed by `(hotel_id, lease_id)` OR open-world shared suites with keycard ACLs, because every room's door hash, elevator coords, minibar spot, and bed coords are already defined declaratively per room!

### 3.3 Client-Local 3D Previews (Zero Network Spam)
- Live 3D showroom preview vehicles, live 3D pet previews, and live 3D remote property streaming cameras MUST remain **strictly local non-networked entities** (`bIsNetwork = false`) while browsing, spawning a server-networked entity ONLY after the server confirms payment and assigns a persistent plate/registration ID.

### 3.4 NUI Phone Transport Abstraction
- `leonida-motors` and `leonida-realty` already communicate exclusively through a tiny `call(method, ...args)` promise helper and `phone.on(event, cb)` listener with zero VISE-specific DOM coupling. Porting them to SixM NUI requires replacing only ~20 lines of transport code while keeping 100% of the HTML, warm-alabaster CSS, navigation logic, and 82 native `960×540` HD photographs untouched.

### 3.5 SixM Privacy & Security Gate (AC Tech Standards)
Before launching a public SixM server with user accounts, donations, or backend databases:
- Complete AC Tech's formal LGPD register (`docs/privacy/lgpd-project-register.json`) and Data Protection Plan (`docs/security/data-protection-plan.md`) for player identifiers, authentication, moderation logs, and payment/donation processor boundaries.
- Enforce strict separation between public free gameplay and optional non-pay-to-win community donations.
