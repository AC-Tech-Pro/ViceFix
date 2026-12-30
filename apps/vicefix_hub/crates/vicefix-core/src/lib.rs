pub mod config;
pub mod deps;
pub mod error;
pub mod game;
pub mod hardware;
pub mod installer;
pub mod modules;
pub mod ports;
pub mod updater;

use std::path::PathBuf;

use serde::{Deserialize, Serialize};

use crate::config::{load_profile, UserProfile};
use crate::deps::{check_vise_cache, ViseStatus};
use crate::game::{auto_discover_game_dir, verify_game_dir, GameVerification};
use crate::hardware::{probe_hardware, HardwareProfile};
use crate::installer::{read_engine_manifest, HubPaths, VICEFIX_VERSION};
use crate::modules::{catalog, ModuleSpec};
use crate::ports::{discover_ports, DiscoveredPort};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SystemScan {
    pub vicefix_version: String,
    pub hub_root: PathBuf,
    pub engine_staged: bool,
    pub engine_version: Option<String>,
    pub has_rollback: bool,
    pub game: Option<GameVerification>,
    pub ports: Vec<DiscoveredPort>,
    pub hardware: HardwareProfile,
    pub vise: ViseStatus,
    pub profile: UserProfile,
    pub modules: Vec<ModuleSpec>,
}

/// Runs a complete read-only system scan (hardware, GTA VI 1.0.2.1, installed ports, VISE cache, saved profile).
pub fn scan_system(hub: &HubPaths, local_appdata: Option<&std::path::Path>) -> SystemScan {
    let profile = load_profile(&hub.user_dir);
    let game = profile
        .game_dir
        .as_ref()
        .map(|p| verify_game_dir(p))
        .filter(|g| g.valid)
        .or_else(|| auto_discover_game_dir(local_appdata));

    let ports = discover_ports(local_appdata, &profile.custom_port_dirs);
    let hardware = probe_hardware();
    let vise = check_vise_cache(&hub.deps_vise_dir, &ports);
    let manifest = read_engine_manifest(hub);

    SystemScan {
        vicefix_version: VICEFIX_VERSION.into(),
        hub_root: hub.root.clone(),
        engine_staged: manifest.is_some(),
        engine_version: manifest.map(|m| m.version),
        has_rollback: hub.rollback_dir.join("manifest.json").is_file(),
        game,
        ports,
        hardware,
        vise,
        profile,
        modules: catalog(),
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::config::GraphicsPreset;
    use crate::game::{GTAVI_1021_COFF_TIMESTAMP};
    use crate::installer::{attach_port, repair_port, stage_engine_from_source, sync_saves, uninstall_all};
    use crate::ports::{inspect_port, AttachmentHealth};
    use std::fs;
    use tempfile::TempDir;

    /// Builds a minimal valid Windows PE binary with the exact specified COFF timestamp.
    fn write_mock_pe(path: &std::path::Path, coff_timestamp: u32) {
        let mut buf = vec![0u8; 256];
        buf[0] = b'M';
        buf[1] = b'Z';
        // e_lfanew = 0x80
        buf[60..64].copy_from_slice(&0x80u32.to_le_bytes());
        // PE\0\0 at 0x80
        buf[0x80..0x84].copy_from_slice(b"PE\0\0");
        // TimeDateStamp at 0x88
        buf[0x88..0x8C].copy_from_slice(&coff_timestamp.to_le_bytes());
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, buf).unwrap();
    }

    fn write_file(path: &std::path::Path, content: &[u8]) {
        fs::create_dir_all(path.parent().unwrap()).unwrap();
        fs::write(path, content).unwrap();
    }

    fn make_mock_source(dir: &std::path::Path) {
        write_file(&dir.join("build/plugins/mod_manager_bridge.asi"), b"BRIDGE_ASI_V4");
        write_file(&dir.join("build/plugins/boat-dealer-helper.asi"), b"BOAT_ASI_V4");
        write_file(&dir.join("build/plugins/vicefix_phone.asi"), b"PHONE_ASI_V4");
        write_file(&dir.join("build/plugins/vicefix_phone_host.exe"), b"PHONE_HOST_V4");
        write_file(&dir.join("build/plugins/vicefix_coop.asi"), b"COOP_ASI_V4");
        write_file(&dir.join("src/configs/mod_manager_bridge.ini"), b"[camera]\r\ndisable_idle_cam = 1\r\n");
        write_file(&dir.join("src/scripts/mod_manager_hub.luau"), b"--!strict\nreturn 1\n");
        write_file(&dir.join("src/scripts/leonida_horses.luau"), b"--!strict\nreturn 2\n");
        write_file(&dir.join("src/scripts/leonida_phone_apps.luau"), b"--!strict\nreturn 3\n");
        write_file(&dir.join("src/scripts/lib/leonida_ui.luau"), b"--!strict\nreturn {}\n");
        write_file(&dir.join("src/phone/apps/sunshine/index.html"), b"<html>sunshine</html>");
        write_file(&dir.join("src/phone/apps/sunshine/app.json"), b"{\"label\":\"Sunshine\"}");
        write_file(&dir.join("src/phone/apps/sunshine/icon.png"), b"PNGDATA");
    }

    fn make_mock_port(root: &std::path::Path, with_vise: bool, save_bytes: &[u8], settings_bytes: &[u8]) {
        fs::create_dir_all(root.join("bin/plugins")).unwrap();
        write_file(&root.join("bin/larp.exe"), b"MOCK_RUNNER");
        write_file(&root.join("data/7952987A/saves/0009000000000001/SARC0015"), save_bytes);
        write_file(&root.join("data/7952987A/settings.ini"), settings_bytes);
        if with_vise {
            write_file(&root.join("bin/xinput1_4.dll"), b"VISE_PROXY");
            write_file(&root.join("bin/vise_core.dll"), b"VISE_CORE");
            write_file(&root.join("bin/ViceHook.dll"), b"VICEHOOK");
            write_file(&root.join("bin/vise-bundle.json"), b"{\"version\":\"1.2.0\"}");
            write_file(&root.join("bin/plugins/vise-luau.asi"), b"VISE_LUAU");
            write_file(&root.join("bin/plugins/vise-menu.asi"), b"VISE_MENU");
        }
    }

    #[test]
    fn verify_gtavi_coff_and_zero_mutation() {
        let tmp = TempDir::new().unwrap();
        let game_dir = tmp.path().join("GTA VI").join("Game");
        write_mock_pe(&game_dir.join("game_scarlett_master.exe"), GTAVI_1021_COFF_TIMESTAMP);

        let v = verify_game_dir(tmp.path().join("GTA VI").as_path());
        assert!(v.valid);
        assert_eq!(v.coff_timestamp, GTAVI_1021_COFF_TIMESTAMP);

        // Wrong build rejected cleanly
        let bad_dir = tmp.path().join("BadGame");
        write_mock_pe(&bad_dir.join("game_scarlett_master.exe"), 0x11223344);
        let v_bad = verify_game_dir(&bad_dir);
        assert!(!v_bad.valid);
    }

    #[test]
    fn full_lifecycle_install_repair_savesync_and_byte_exact_uninstall() {
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("ViceFixHub"));
        let source = tmp.path().join("repo");
        make_mock_source(&source);

        // Port 1 (LMB) already has VISE + original saves + custom settings.ini
        let lmb_root = tmp.path().join("ports").join("larp-more-better");
        let orig_lmb_save = b"ORIG_STORY_SAVE_JASON_LUCIA_100PCT";
        let orig_lmb_ini = b"; My custom LMB settings\r\n[picture]\r\nupscaler = fsr\r\nmy_custom_key = keep_me\r\n";
        make_mock_port(&lmb_root, true, orig_lmb_save, orig_lmb_ini);

        // Port 2 (Vodka) has NO VISE yet (tests automatic VISE harvesting from Port 1 -> Port 2!)
        let vodka_root = tmp.path().join("ports").join("vodka");
        let orig_vodka_save = b"OLD_VODKA_SAVE";
        let orig_vodka_ini = b"[picture]\r\nupscaler = default\r\n";
        make_mock_port(&vodka_root, false, orig_vodka_save, orig_vodka_ini);

        // 1. Stage central engine
        let manifest = stage_engine_from_source(&hub, &source, "4.0.0").unwrap();
        assert!(manifest.files.contains_key("plugins/mod_manager_bridge.asi"));
        assert!(manifest.files.contains_key("plugins/vicefix_phone.asi"));
        assert!(manifest.files.contains_key("scripts/real_garages_phone/apps/sunshine/index.html"));

        let lmb_port = inspect_port(&lmb_root).unwrap();
        let vodka_port = inspect_port(&vodka_root).unwrap();
        assert!(lmb_port.has_vise);
        assert!(!vodka_port.has_vise);

        let all_ports = vec![lmb_port.clone(), vodka_port.clone()];
        let mut profile = UserProfile::default();
        profile.graphics_preset = GraphicsPreset::Quality;
        // Disable horses_derby module to verify granular module filtering!
        profile.enabled_modules.retain(|m| m != "horses_derby");

        let hw = probe_hardware();

        // 2. Attach to BOTH ports!
        let sum_lmb = attach_port(&hub, &lmb_port, &profile, &hw, None, &all_ports).unwrap();
        assert!(sum_lmb.save_backup_zip.is_some());
        assert!(lmb_root.join("bin/plugins/mod_manager_bridge.asi").is_file());
        assert!(lmb_root.join("bin/plugins/vicefix_phone.asi").is_file());
        assert!(!lmb_root.join("bin/scripts/leonida_horses.luau").exists(), "Disabled module must not be attached");

        let sum_vodka = attach_port(&hub, &vodka_port, &profile, &hw, None, &all_ports).unwrap();
        assert!(sum_vodka.created_count > 5);
        assert!(vodka_root.join("bin/xinput1_4.dll").is_file(), "VISE should auto-harvest into Vodka");
        assert!(vodka_root.join("bin/vise_core.dll").is_file());
        assert!(vodka_root.join("bin/plugins/vicefix_phone_host.exe").is_file());

        // Check both ports report Healthy
        let lmb_after = inspect_port(&lmb_root).unwrap();
        let vodka_after = inspect_port(&vodka_root).unwrap();
        assert!(matches!(lmb_after.health, AttachmentHealth::Healthy { .. }));
        assert!(matches!(vodka_after.health, AttachmentHealth::Healthy { .. }));

        // Verify custom key preserved in settings.ini while graphics preset was applied
        let patched_ini = fs::read_to_string(lmb_root.join("data/7952987A/settings.ini")).unwrap();
        assert!(patched_ini.contains("my_custom_key = keep_me"));
        assert!(patched_ini.contains("shadow_quality = high"));

        // 3. Simulate a port updater wiping `vicefix_phone.asi` -> verify NeedsRepair -> run 1-click Repair!
        fs::remove_file(lmb_root.join("bin/plugins/vicefix_phone.asi")).unwrap();
        let lmb_broken = inspect_port(&lmb_root).unwrap();
        assert!(matches!(lmb_broken.health, AttachmentHealth::NeedsRepair { .. }));

        repair_port(&hub, &lmb_broken, &profile, &hw, None, &all_ports).unwrap();
        let lmb_healed = inspect_port(&lmb_root).unwrap();
        assert!(matches!(lmb_healed.health, AttachmentHealth::Healthy { .. }));
        assert!(lmb_root.join("bin/plugins/vicefix_phone.asi").is_file());

        // 4. Test Cross-Port Save Sync (LMB -> Vodka) with safety backup
        let sync_res = sync_saves(&hub, &lmb_healed, &[vodka_after.clone()]).unwrap();
        assert_eq!(sync_res.files_copied, 1);
        assert_eq!(sync_res.backups_created.len(), 1);
        assert_eq!(
            fs::read(vodka_root.join("data/7952987A/saves/0009000000000001/SARC0015")).unwrap(),
            orig_lmb_save
        );

        // 5. Perform Save-Safe Uninstall (keep_user_data = true, skip Windows registry in unit test)
        let un_res = uninstall_all(&hub, &[lmb_healed, vodka_after], true, false).unwrap();
        assert_eq!(un_res.ports_cleaned.len(), 2);
        assert!(un_res.user_data_preserved);

        // Assert ZERO leftover ViceFix files in either port!
        assert!(!lmb_root.join("bin/plugins/mod_manager_bridge.asi").exists());
        assert!(!lmb_root.join("bin/plugins/vicefix_phone.asi").exists());
        assert!(!lmb_root.join("bin/.vicefix-attached.json").exists());
        assert!(!vodka_root.join("bin/plugins/mod_manager_bridge.asi").exists());
        assert!(!vodka_root.join("bin/xinput1_4.dll").exists(), "VISE added by ViceFix to Vodka must be cleanly removed");

        // Assert LMB's pre-existing VISE was NOT touched!
        assert!(lmb_root.join("bin/xinput1_4.dll").is_file(), "Pre-existing VISE in LMB must stay intact");

        // Assert settings.ini restored BYTE-FOR-BYTE to pre-ViceFix vanilla content!
        assert_eq!(fs::read(lmb_root.join("data/7952987A/settings.ini")).unwrap(), orig_lmb_ini);
        assert_eq!(fs::read(vodka_root.join("data/7952987A/settings.ini")).unwrap(), orig_vodka_ini);

        // Assert story saves are 100% UNTOUCHED!
        assert_eq!(
            fs::read(lmb_root.join("data/7952987A/saves/0009000000000001/SARC0015")).unwrap(),
            orig_lmb_save
        );

        // Assert user profile preserved for future re-install!
        assert!(hub.user_dir.join("profile.json").is_file());
    }
}
