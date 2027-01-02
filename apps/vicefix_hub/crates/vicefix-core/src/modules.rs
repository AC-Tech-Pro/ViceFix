use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ModuleSpec {
    pub id: String,
    pub name: String,
    pub category: String,
    pub description: String,
    pub required: bool,
    pub default_enabled: bool,
    /// Relative paths inside `%LOCALAPPDATA%\ViceFix\engine\` (using forward slashes).
    /// Entries ending with `/` include the entire directory subtree.
    pub paths: Vec<String>,
}

/// Canonical catalog of all ViceFix gameplay, immersion, UI, and multiplayer pillars.
pub fn catalog() -> Vec<ModuleSpec> {
    vec![
        ModuleSpec {
            id: "core_engine".into(),
            name: "VicePlus Core Engine & Native UI".into(),
            category: "Required Foundation".into(),
            description: "Unified native Pause Menu (Display & Graphics, 55 Achievements + VicePlus tab, Multi-Port Save Manager, Mods Browser), 12 languages, 21:9 ultrawide fix, LT Focus Coordinator, Graphics Benchmark & shared libraries.".into(),
            required: true,
            default_enabled: true,
            paths: vec![
                "plugins/mod_manager_bridge.asi".into(),
                "plugins/boat-dealer-helper.asi".into(),
                "plugins/mod_manager_bridge.ini".into(),
                "plugins/approved_sources.json".into(),
                "plugins/i18n/".into(),
                "licenses/".into(),
                "scripts/mod_manager_hub.luau".into(),
                "scripts/leonida_achievements.luau".into(),
                "scripts/leonida_benchmark.luau".into(),
                "scripts/leonida_enhancements.luau".into(),
                "scripts/lib/".into(),
                "scripts/leonida_icons/".into(),
                "scripts/leonida_voices/".into(),
            ],
        },
        ModuleSpec {
            id: "living_world".into(),
            name: "Living World, Safehouses, Hotels, RVs & Pets".into(),
            category: "World & Immersion".into(),
            description: "Walk-in purchasable homes & multi-bay garages, real walk-in hotels (Y Hotel Suite 701 & 6 motels), sleepable RVs, domestic/exotic pets with yard habitats & feeding simulation, vehicle dealerships, and living NPC daily routines.".into(),
            required: false,
            default_enabled: true,
            paths: vec![
                "scripts/leonida_world_life.luau".into(),
                "scripts/leonida_safehouses.luau".into(),
                "scripts/leonida_hotels.luau".into(),
                "scripts/leonida_sleep.luau".into(),
                "scripts/leonida_rv.luau".into(),
                "scripts/leonida_pets.luau".into(),
                "scripts/leonida_dealers.luau".into(),
            ],
        },
        ModuleSpec {
            id: "vice_city_casino".into(),
            name: "Vice City Casino & Vault Heist".into(),
            category: "Activities & Heists".into(),
            description: "Walk-in luxury Casino with physical diegetic Poker (RDR2-style), Blackjack, Roulette, Slots, Pool wagering, bar service, VIP high-rollers, and native bank-grade vault heist with security AI.".into(),
            required: false,
            default_enabled: true,
            paths: vec![
                "scripts/leonida_casino.luau".into(),
                "scripts/leonida_casino_heist.luau".into(),
                "mods/stream/vicefix_casino/".into(),
                "mods/stream/addon/vf_cas_".into(),
                "mods/textures/vicefix_casino/".into(),
            ],
        },
        ModuleSpec {
            id: "horses_derby".into(),
            name: "Horses, Stables & Vice City Grandstand Derby".into(),
            category: "World & Immersion".into(),
            description: "RDR2-inspired bonding, grooming, saddle customization, whistling, dynamic hoof physics, and parimutuel wagering + competitive races at Vice City Grandstand.".into(),
            required: false,
            default_enabled: true,
            paths: vec!["scripts/leonida_horses.luau".into()],
        },
        ModuleSpec {
            id: "surfing_skateboarding".into(),
            name: "Surfing & Skateboarding".into(),
            category: "Activities & Heists".into(),
            description: "Buyable surfboards and skateboards with real ocean swell riding, wave carving, street skating, ollies, grinds, and skatepark sessions.".into(),
            required: false,
            default_enabled: true,
            paths: vec![
                "scripts/leonida_boards.luau".into(),
                "mods/stream/addon/vf_board_".into(),
                "mods/stream/addon/vf_boards_types.ztyp".into(),
                "mods/textures/vicefix_boards/".into(),
            ],
        },
        ModuleSpec {
            id: "drugs_addiction".into(),
            name: "Drugs, Vyvanse, Addiction & Recovery".into(),
            category: "World & Immersion".into(),
            description: "Interactive street & pharmacy substances including Vyvanse focus boosts, tolerance/dependency progression, withdrawal states, and Vice City rehab recovery.".into(),
            required: false,
            default_enabled: true,
            paths: vec!["scripts/leonida_drugs.luau".into()],
        },
        ModuleSpec {
            id: "interactive_jobs".into(),
            name: "10 Interactive Leonida Jobs".into(),
            category: "World & Immersion".into(),
            description: "Ten living in-world careers (Taxi, RydeMe, Food Delivery, Cashier, Doctor, EMS Paramedic, Cop, Ocean Rescue, Air Charter & Armored Convoy) with physical shift gameplay.".into(),
            required: false,
            default_enabled: true,
            paths: vec!["scripts/leonida_jobs.luau".into()],
        },
        ModuleSpec {
            id: "phone_apps".into(),
            name: "Standalone 3D Phone Apps (Sunshine, Motors, Marine, Aviation)".into(),
            category: "3D Phone Ecosystem".into(),
            description: "Zero-dependency native WebView2 3D Phone Host (`vicefix_phone.asi`) powering Sunshine, Motors, Marine & Aviation apps in native warm-alabaster grammar (automatically coexists if Real Garages VI is installed).".into(),
            required: false,
            default_enabled: true,
            paths: vec![
                "plugins/vicefix_phone.asi".into(),
                "plugins/vicefix_phone_host.exe".into(),
                "scripts/leonida_phone_apps.luau".into(),
                "scripts/leonida_vg_sunshine_bridge.luau".into(),
                "scripts/real_garages_phone/".into(),
            ],
        },
        ModuleSpec {
            id: "coop_multiplayer".into(),
            name: "6-Player Shared-World Co-Op & 3D Proximity Voice".into(),
            category: "Multiplayer".into(),
            description: "Direct UDP peer-to-peer co-op for up to 6 players with invite codes, synchronized weather/time/peds, BuckMe transfers, phone texts/calls, and stereo 3D proximity voice chat.".into(),
            required: false,
            default_enabled: true,
            paths: vec![
                "plugins/vicefix_coop.asi".into(),
                "scripts/leonida_coop.luau".into(),
            ],
        },
        ModuleSpec {
            id: "classic_fp_quit".into(),
            name: "Classic Freedom, First-Person & Native Quit".into(),
            category: "Gameplay Controls".into(),
            description: "Criminal Profile Professional lock, draw weapons anywhere with Mission Exception, customizable First-Person FOV/shortcuts (`NativeFirstPerson.asi`), and clean Native Quit (`NativeQuit.asi`).".into(),
            required: false,
            default_enabled: true,
            paths: vec![
                "plugins/classic_mode_vise.asi".into(),
                "plugins/classic_mode_vise.ini".into(),
                "plugins/NativeFirstPerson.asi".into(),
                "plugins/NativeFirstPerson.ini".into(),
                "plugins/NativeQuit.asi".into(),
                "plugins/NativeQuit.ini".into(),
                "scripts/freedom_control.luau".into(),
            ],
        },
    ]
}

pub fn default_enabled_ids() -> Vec<String> {
    catalog()
        .into_iter()
        .filter(|m| m.default_enabled || m.required)
        .map(|m| m.id)
        .collect()
}

/// Checks whether a relative path inside `engine/` belongs to any enabled module.
pub fn is_path_enabled(rel_path: &str, enabled_ids: &[String]) -> bool {
    let norm = rel_path.replace('\\', "/");
    // Internal coexistence templates are deployed selectively by installer.rs, never copied verbatim
    if norm.starts_with("_coexistence/") {
        return false;
    }
    let mods = catalog();
    let mut matched_any_module = false;

    for m in &mods {
        let is_on = m.required || enabled_ids.iter().any(|id| id == &m.id);
        for pat in &m.paths {
            let matches = if pat.ends_with('/') || pat.ends_with('_') {
                norm.starts_with(pat)
            } else {
                norm.eq_ignore_ascii_case(pat)
            };
            if matches {
                matched_any_module = true;
                if is_on {
                    return true;
                }
            }
        }
    }
    // Any core metadata/unknown asset not assigned to an optional module defaults to included
    !matched_any_module
}
