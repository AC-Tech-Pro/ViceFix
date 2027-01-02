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
use crate::ports::{discover_ports_with_search_roots, DiscoveredPort};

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
    scan_system_with_roots(hub, local_appdata, &[])
}

/// Runs a complete read-only system scan including optional extra portable runner search roots.
pub fn scan_system_with_roots(
    hub: &HubPaths,
    local_appdata: Option<&std::path::Path>,
    extra_port_roots: &[PathBuf],
) -> SystemScan {
    let profile = load_profile(&hub.user_dir);
    let ports = discover_ports_with_search_roots(local_appdata, &profile.custom_port_dirs, extra_port_roots);
    let game = profile
        .game_dir
        .as_ref()
        .map(|p| verify_game_dir(p))
        .filter(|g| g.valid)
        .or_else(|| {
            // Check discovered ports' own lmb.toml / game-dir.txt first
            ports.iter().find_map(|p| {
                let gd = crate::ports::read_game_dir_from_port(p)?;
                let ver = verify_game_dir(&gd);
                ver.valid.then_some(ver)
            })
        })
        .or_else(|| auto_discover_game_dir(local_appdata));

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
    use crate::config::{
        compute_settings_ini_overrides, patch_ini_preserving_comments, GraphicsPreset,
    };
    use crate::deps::{
        extract_vise_zip_verified, parse_sha256sums_for_file, select_vise_release_assets,
        VISE_RELEASES_API,
    };
    use crate::error::ViceFixError;
    use crate::game::{sha256_file, GTAVI_1021_COFF_TIMESTAMP};
    use crate::installer::{
        attach_port, check_process_names_locked, install_canonical_hub_exe, repair_port,
        set_port_enabled, stage_engine_from_source, stage_engine_from_zip_bytes, sync_saves,
        uninstall_all,
    };
    use crate::modules::is_path_enabled;
    use crate::ports::{build_launch_command, inspect_port, AttachmentHealth};
    use crate::updater::{
        apply_release_zip_from_path, pack_release, refresh_signed_manifest, rollback_engine,
        ReleaseManifest,
    };
    use std::fs::{self, File};
    use std::io::Write;
    use tempfile::TempDir;
    use zip::write::SimpleFileOptions;

    /// Builds a minimal valid Windows PE binary with the exact specified COFF timestamp.
    fn write_mock_pe(path: &std::path::Path, coff_timestamp: u32) {
        let mut buf = vec![0u8; 256];
        buf[0] = b'M';
        buf[1] = b'Z';
        buf[60..64].copy_from_slice(&0x80u32.to_le_bytes());
        buf[0x80..0x84].copy_from_slice(b"PE\0\0");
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
        write_file(&dir.join("src/configs/NativeQuit.ini"), b"confirm = 1\r\n");
        write_file(&dir.join("src/scripts/mod_manager_hub.luau"), b"--!strict\nreturn 1\n");
        write_file(&dir.join("src/scripts/leonida_horses.luau"), b"--!strict\nreturn 2\n");
        write_file(&dir.join("src/scripts/leonida_phone_apps.luau"), b"--!strict\nreturn 3\n");
        write_file(&dir.join("src/scripts/lib/leonida_ui.luau"), b"--!strict\nreturn {}\n");
        write_file(&dir.join("src/phone/apps/sunshine/index.html"), b"<html>STANDALONE_SUNSHINE</html>");
        write_file(&dir.join("src/phone/apps/sunshine/app.json"), b"{\"label\":\"Sunshine\"}");
        write_file(&dir.join("src/phone/apps/sunshine/icon.png"), b"STANDALONE_ICON_PNG");
        write_file(&dir.join("src/phone/apps/sunshine-patch/index.html"), b"<html>RGVI_COEXIST_SUNSHINE_PATCH</html>");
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
            write_file(&root.join("bin/vise-bundle.json"), b"{\"version\":\"1.2.2\"}");
            write_file(&root.join("bin/plugins/vise-luau.asi"), b"VISE_LUAU");
            write_file(&root.join("bin/plugins/vise-menu.asi"), b"VISE_MENU");
        }
    }

    fn mock_nvidia_hw() -> HardwareProfile {
        HardwareProfile {
            gpu_name: "NVIDIA GeForce RTX 4080".into(),
            dedicated_vram_mb: 16384,
            os_budget_mb: 15400,
            is_nvidia: true,
            is_amd: false,
            is_intel: false,
            is_rtx_50: false,
            is_rtx_40: true,
            cpu_threads: 16,
            sys_ram_gb: 32.0,
            perf_score: 2.05,
            recommended_preset: "ultra_rt".into(),
            recommended_summary: "Ultra RT".into(),
            monitors: vec![],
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

        let lmb_root = tmp.path().join("ports").join("larp-more-better");
        let orig_lmb_save = b"ORIG_STORY_SAVE_JASON_LUCIA_100PCT";
        let orig_lmb_ini = b"; My custom LMB settings\r\n[picture]\r\nupscaler = fsr\r\nmy_custom_key = keep_me\r\n";
        make_mock_port(&lmb_root, true, orig_lmb_save, orig_lmb_ini);

        let vodka_root = tmp.path().join("ports").join("vodka");
        let orig_vodka_save = b"OLD_VODKA_SAVE";
        let orig_vodka_ini = b"[picture]\r\nupscaler = default\r\n";
        make_mock_port(&vodka_root, false, orig_vodka_save, orig_vodka_ini);

        let manifest = stage_engine_from_source(&hub, &source, "4.0.0").unwrap();
        assert!(manifest.files.contains_key("plugins/mod_manager_bridge.asi"));
        assert!(manifest.files.contains_key("plugins/vicefix_phone.asi"));
        assert!(manifest.files.contains_key("scripts/real_garages_phone/apps/sunshine/index.html"));
        assert!(manifest.files.contains_key("_coexistence/sunshine-patch.html"));

        let lmb_port = inspect_port(&lmb_root).unwrap();
        let vodka_port = inspect_port(&vodka_root).unwrap();
        assert!(lmb_port.has_vise);
        assert!(!vodka_port.has_vise);

        let all_ports = vec![lmb_port.clone(), vodka_port.clone()];
        let mut profile = UserProfile::default();
        profile.graphics_preset = GraphicsPreset::Quality;
        profile.enabled_modules.retain(|m| m != "horses_derby");

        let hw = mock_nvidia_hw();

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

        let lmb_after = inspect_port(&lmb_root).unwrap();
        let vodka_after = inspect_port(&vodka_root).unwrap();
        assert!(matches!(lmb_after.health, AttachmentHealth::Healthy { .. }));
        assert!(matches!(vodka_after.health, AttachmentHealth::Healthy { .. }));

        // Verify REAL verified LMB/Vodka INI keys written & custom key preserved
        let patched_ini = fs::read_to_string(lmb_root.join("data/7952987A/settings.ini")).unwrap();
        assert!(patched_ini.contains("my_custom_key = keep_me"));
        assert!(patched_ini.contains("display_mode = borderless"));
        assert!(patched_ini.contains("upscaler_mode = balanced"));
        assert!(patched_ini.contains("[untested]"));
        assert!(patched_ini.contains("directional_shadow_quality = high"));
        assert!(patched_ini.contains("local_shadow_quality = high"));
        assert!(patched_ini.contains("reflection_quality = high"));
        assert!(patched_ini.contains("global_illumination_quality = medium"));

        // Simulate port updater wiping vicefix_phone.asi -> NeedsRepair -> 1-click Repair
        fs::remove_file(lmb_root.join("bin/plugins/vicefix_phone.asi")).unwrap();
        let lmb_broken = inspect_port(&lmb_root).unwrap();
        assert!(matches!(lmb_broken.health, AttachmentHealth::NeedsRepair { .. }));

        repair_port(&hub, &lmb_broken, &profile, &hw, None, &all_ports).unwrap();
        let lmb_healed = inspect_port(&lmb_root).unwrap();
        assert!(matches!(lmb_healed.health, AttachmentHealth::Healthy { .. }));
        assert!(lmb_root.join("bin/plugins/vicefix_phone.asi").is_file());

        // Cross-port Save Sync (LMB -> Vodka) with safety backup
        let sync_res = sync_saves(&hub, &lmb_healed, &[vodka_after.clone()]).unwrap();
        assert_eq!(sync_res.files_copied, 1);
        assert_eq!(sync_res.backups_created.len(), 1);
        assert_eq!(
            fs::read(vodka_root.join("data/7952987A/saves/0009000000000001/SARC0015")).unwrap(),
            orig_lmb_save
        );

        // Save-Safe Uninstall
        let un_res = uninstall_all(&hub, &[lmb_healed, vodka_after], true, false).unwrap();
        assert_eq!(un_res.ports_cleaned.len(), 2);
        assert!(un_res.user_data_preserved);

        assert!(!lmb_root.join("bin/plugins/mod_manager_bridge.asi").exists());
        assert!(!lmb_root.join("bin/plugins/vicefix_phone.asi").exists());
        assert!(!lmb_root.join("bin/.vicefix-attached.json").exists());
        assert!(!vodka_root.join("bin/plugins/mod_manager_bridge.asi").exists());
        assert!(!vodka_root.join("bin/xinput1_4.dll").exists());
        assert!(lmb_root.join("bin/xinput1_4.dll").is_file());

        assert_eq!(fs::read(lmb_root.join("data/7952987A/settings.ini")).unwrap(), orig_lmb_ini);
        assert_eq!(fs::read(vodka_root.join("data/7952987A/settings.ini")).unwrap(), orig_vodka_ini);
        assert_eq!(
            fs::read(lmb_root.join("data/7952987A/saves/0009000000000001/SARC0015")).unwrap(),
            orig_lmb_save
        );
        assert!(hub.user_dir.join("profile.json").is_file());
    }

    #[test]
    fn ui18_first_install_mirrors_settings_without_overwriting() {
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("ViceFixHub"));
        let source = tmp.path().join("repo");
        make_mock_source(&source);

        let port_root = tmp.path().join("ports").join("larp-more-better");
        let orig_ini = b"; User tuned graphics\r\n[picture]\r\nresolution = 3440x1440\r\nupscaler = dlss-rr\r\nupscaler_mode = native\r\n";
        make_mock_port(&port_root, true, b"SAVE1", orig_ini);

        stage_engine_from_source(&hub, &source, "4.0.0").unwrap();
        let port = inspect_port(&port_root).unwrap();
        let profile = UserProfile::default();
        assert_eq!(profile.graphics_preset, GraphicsPreset::KeepExisting);

        attach_port(&hub, &port, &profile, &mock_nvidia_hw(), None, &[port.clone()]).unwrap();

        // Port settings.ini must remain 100% BYTE-IDENTICAL on first install!
        assert_eq!(fs::read(port_root.join("data/7952987A/settings.ini")).unwrap(), orig_ini);
        // Baseline must mirror the port's active settings.ini read-only!
        assert_eq!(fs::read(hub.root.join("graphics_baseline.ini")).unwrap(), orig_ini);
    }

    #[test]
    fn config_real_lmb_settings_ini_keys_and_comment_preservation() {
        let hw = mock_nvidia_hw();
        assert!(compute_settings_ini_overrides(&GraphicsPreset::KeepExisting, &hw).is_empty());

        let ultra = compute_settings_ini_overrides(&GraphicsPreset::UltraRt, &hw);
        assert_eq!(ultra.get(&("picture", "display_mode")).map(String::as_str), Some("borderless"));
        assert_eq!(ultra.get(&("picture", "upscaler")).map(String::as_str), Some("dlss"));
        assert_eq!(ultra.get(&("picture", "upscaler_mode")).map(String::as_str), Some("quality"));
        assert_eq!(ultra.get(&("picture", "hud_placement")).map(String::as_str), Some("screen edges"));
        assert_eq!(ultra.get(&("untested", "directional_shadow_quality")).map(String::as_str), Some("ultra"));
        assert_eq!(ultra.get(&("untested", "local_shadow_quality")).map(String::as_str), Some("ultra"));
        assert_eq!(ultra.get(&("untested", "reflection_quality")).map(String::as_str), Some("ultra"));
        assert_eq!(ultra.get(&("untested", "global_illumination_quality")).map(String::as_str), Some("high"));

        // Must NEVER contain legacy fake/non-existent keys!
        for fake in ["borderless", "upscaler_quality", "shadow_quality", "rt_gi", "rt_reflections"] {
            assert!(!ultra.keys().any(|(_, k)| *k == fake), "Fake key '{fake}' must not be emitted");
        }

        let tmp = TempDir::new().unwrap();
        let ini_p = tmp.path().join("settings.ini");
        fs::write(&ini_p, "; Header comment\r\n[picture]\r\n; Keep me\r\nresolution = 2560x1440\r\nupscaler_mode = performance\r\n").unwrap();
        patch_ini_preserving_comments(&ini_p, &ultra).unwrap();
        let out = fs::read_to_string(&ini_p).unwrap();
        assert!(out.contains("; Header comment"));
        assert!(out.contains("; Keep me"));
        assert!(out.contains("resolution = 2560x1440"));
        assert!(out.contains("upscaler_mode = quality"));
        assert!(out.contains("[untested]"));
        assert!(out.contains("directional_shadow_quality = ultra"));
    }

    #[test]
    fn repair_port_preserves_in_game_settings_ini_edits() {
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("ViceFixHub"));
        let source = tmp.path().join("repo");
        make_mock_source(&source);

        let port_root = tmp.path().join("ports").join("larp-more-better");
        make_mock_port(&port_root, true, b"SAVE", b"[picture]\r\nupscaler = fsr\r\n");
        stage_engine_from_source(&hub, &source, "4.0.0").unwrap();
        let port = inspect_port(&port_root).unwrap();

        // Install explicitly with Performance preset
        let mut profile = UserProfile::default();
        profile.graphics_preset = GraphicsPreset::Performance;
        attach_port(&hub, &port, &profile, &mock_nvidia_hw(), None, &[port.clone()]).unwrap();

        // User edits settings.ini LIVE inside GTA VI Pause > Settings > Graphics!
        let in_game_edited = b"[picture]\r\nupscaler = dlss-rr\r\nupscaler_mode = native\r\n[untested]\r\ndirectional_shadow_quality = ultra\r\n";
        fs::write(port_root.join("data/7952987A/settings.ini"), in_game_edited).unwrap();

        // Simulate port update wiping a ViceFix file, then run Repair
        fs::remove_file(port_root.join("bin/plugins/mod_manager_bridge.asi")).unwrap();
        let broken = inspect_port(&port_root).unwrap();
        repair_port(&hub, &broken, &profile, &mock_nvidia_hw(), None, &[broken.clone()]).unwrap();

        // Plugin healed, AND user's in-game graphics edits are 100% preserved!
        assert!(port_root.join("bin/plugins/mod_manager_bridge.asi").is_file());
        assert_eq!(fs::read(port_root.join("data/7952987A/settings.ini")).unwrap(), in_game_edited);
    }

    #[test]
    fn rgvi_coexistence_installs_sunshine_patch_and_restores_on_uninstall() {
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("ViceFixHub"));
        let source = tmp.path().join("repo");
        make_mock_source(&source);

        let port_root = tmp.path().join("ports").join("larp-more-better");
        make_mock_port(&port_root, true, b"SAVE", b"[picture]\r\n");

        // Pre-install Real Garages VI (`rgvi-phone.asi` + `sunshine/{marv.png, icon.png, app.json, index.html}`)
        // plus a legacy duplicate `vicegarageboats_hoes` folder to verify automatic cleanup!
        write_file(&port_root.join("bin/plugins/rgvi-phone.asi"), b"RGVI_PHONE_DLL");
        write_file(&port_root.join("bin/scripts/real_garages_phone/apps/sunshine/marv.png"), b"MARV_PNG");
        write_file(&port_root.join("bin/scripts/real_garages_phone/apps/sunshine/icon.png"), b"RGVI_CIRCULAR_ICON");
        write_file(&port_root.join("bin/scripts/real_garages_phone/apps/sunshine/app.json"), b"{\"label\":\"RGVI Sunshine\"}");
        write_file(&port_root.join("bin/scripts/real_garages_phone/apps/sunshine/index.html"), b"<html>ORIG_RGVI_SUNSHINE</html>");
        write_file(&port_root.join("bin/scripts/real_garages_phone/apps/vicegarageboats_hoes/index.html"), b"STALE");

        stage_engine_from_source(&hub, &source, "4.0.0").unwrap();
        let port = inspect_port(&port_root).unwrap();
        assert!(port.has_rgvi_phone);

        let profile = UserProfile::default();
        attach_port(&hub, &port, &profile, &mock_nvidia_hw(), None, &[port.clone()]).unwrap();

        // Must preserve RGVI icon.png & app.json, install sunshine-patch (NOT standalone), clean stale vicegarageboats_hoes, and not copy _coexistence/
        assert_eq!(fs::read(port_root.join("bin/scripts/real_garages_phone/apps/sunshine/icon.png")).unwrap(), b"RGVI_CIRCULAR_ICON");
        assert_eq!(fs::read(port_root.join("bin/scripts/real_garages_phone/apps/sunshine/app.json")).unwrap(), b"{\"label\":\"RGVI Sunshine\"}");
        assert_eq!(fs::read(port_root.join("bin/scripts/real_garages_phone/apps/sunshine/index.html")).unwrap(), b"<html>RGVI_COEXIST_SUNSHINE_PATCH</html>");
        assert!(!port_root.join("bin/scripts/real_garages_phone/apps/vicegarageboats_hoes").exists());
        assert!(!port_root.join("bin/_coexistence").exists());

        // Uninstall must restore RGVI's original sunshine/index.html byte-for-byte!
        let attached_port = inspect_port(&port_root).unwrap();
        uninstall_all(&hub, &[attached_port], false, false).unwrap();
        assert_eq!(fs::read(port_root.join("bin/scripts/real_garages_phone/apps/sunshine/index.html")).unwrap(), b"<html>ORIG_RGVI_SUNSHINE</html>");
        assert!(!hub.root.join("deps").exists(), "Full purge uninstall must clean deps/");
    }

    #[test]
    fn vise_asset_selection_and_sha256sums_exact_filename_match() {
        assert_eq!(
            VISE_RELEASES_API,
            "https://api.github.com/repos/letilav0/VISE/releases/latest"
        );

        let assets = vec![
            serde_json::json!({"name": "VISE-Developer-SDK-1.2.2-windows-x64.zip", "browser_download_url": "https://example/sdk.zip"}),
            serde_json::json!({"name": "VISE-Kelvaroq-1.2.2-windows-x64.zip", "browser_download_url": "https://example/kel.zip"}),
            serde_json::json!({"name": "VISE-Manager-1.2.2-windows-x64.zip", "browser_download_url": "https://example/mgr.zip"}),
            serde_json::json!({"name": "VISE-Runner-Bundle-1.2.2-windows-x64.zip", "browser_download_url": "https://example/runner.zip"}),
            serde_json::json!({"name": "SHA256SUMS.txt", "browser_download_url": "https://example/SHA256SUMS.txt"}),
        ];
        let sel = select_vise_release_assets(&assets).unwrap();
        assert_eq!(sel.zip_filename, "VISE-Runner-Bundle-1.2.2-windows-x64.zip");
        assert_eq!(sel.zip_url, "https://example/runner.zip");
        assert_eq!(sel.checksums_url.as_deref(), Some("https://example/SHA256SUMS.txt"));

        let sums = "\
1111111111111111111111111111111111111111111111111111111111111111  VISE-Developer-SDK-1.2.2-windows-x64.zip\n\
2222222222222222222222222222222222222222222222222222222222222222  VISE-Kelvaroq-1.2.2-windows-x64.zip\n\
abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789 *VISE-Runner-Bundle-1.2.2-windows-x64.zip\n";
        let matched = parse_sha256sums_for_file(sums, &sel.zip_filename).unwrap();
        assert_eq!(matched, "abcdef0123456789abcdef0123456789abcdef0123456789abcdef0123456789");
    }

    #[test]
    fn vise_zip_extraction_and_sha256_mismatch_rejection() {
        let tmp = TempDir::new().unwrap();
        let zip_p = tmp.path().join("VISE-Runner-Bundle-1.2.2-windows-x64.zip");
        {
            let f = File::create(&zip_p).unwrap();
            let mut zw = zip::ZipWriter::new(f);
            let opts = SimpleFileOptions::default();
            zw.start_file("VISE-Runner-Bundle-1.2.2/vise_core.dll", opts).unwrap();
            zw.write_all(b"VISE_CORE_122").unwrap();
            zw.start_file("VISE-Runner-Bundle-1.2.2/xinput1_4.dll", opts).unwrap();
            zw.write_all(b"XINPUT_122").unwrap();
            zw.start_file("VISE-Runner-Bundle-1.2.2/plugins/vise-luau.asi", opts).unwrap();
            zw.write_all(b"LUAU_122").unwrap();
            zw.finish().unwrap();
        }
        let real_sha = sha256_file(&zip_p).unwrap();
        let dest = tmp.path().join("vise_out");

        // Wrong SHA-256 must fail cleanly with ChecksumMismatch and extract NOTHING!
        let err = extract_vise_zip_verified(&zip_p, &dest, Some(&"0".repeat(64))).unwrap_err();
        assert!(matches!(err, ViceFixError::ChecksumMismatch { .. }));
        assert!(!dest.join("vise_core.dll").exists());

        // Matching SHA-256 strips top-level folder prefix and extracts cleanly!
        extract_vise_zip_verified(&zip_p, &dest, Some(&real_sha)).unwrap();
        assert_eq!(fs::read(dest.join("vise_core.dll")).unwrap(), b"VISE_CORE_122");
        assert_eq!(fs::read(dest.join("plugins/vise-luau.asi")).unwrap(), b"LUAU_122");
    }

    #[test]
    fn pack_release_atomic_update_and_rollback_preserves_on_error() {
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("Hub"));
        let repo_v1 = tmp.path().join("repo_v1");
        let repo_v2 = tmp.path().join("repo_v2");
        make_mock_source(&repo_v1);
        make_mock_source(&repo_v2);
        write_file(&repo_v2.join("build/plugins/mod_manager_bridge.asi"), b"BRIDGE_ASI_V4_1");

        let out_v1 = tmp.path().join("rel_v1");
        let out_v2 = tmp.path().join("rel_v2");
        let p1 = pack_release(&repo_v1, &out_v1, "4.0.0").unwrap();
        let p2 = pack_release(&repo_v2, &out_v2, "4.1.0").unwrap();

        let port_root = tmp.path().join("ports/lmb");
        make_mock_port(&port_root, true, b"SAVE", b"[picture]\r\n");
        let port = inspect_port(&port_root).unwrap();
        let profile = UserProfile::default();
        let hw = mock_nvidia_hw();

        // Install v4.0.0 and attach port
        apply_release_zip_from_path(&hub, &p1.zip_path, Some(&p1.zip_sha256), "4.0.0", &[], &profile, &hw, None).unwrap();
        attach_port(&hub, &port, &profile, &hw, None, &[port.clone()]).unwrap();
        assert_eq!(fs::read(hub.engine_dir.join("plugins/mod_manager_bridge.asi")).unwrap(), b"BRIDGE_ASI_V4");

        // Corrupt zip must fail WITHOUT touching live v4.0.0 engine/!
        let corrupt_zip = tmp.path().join("corrupt.zip");
        fs::write(&corrupt_zip, b"NOT_A_VALID_ZIP_FILE").unwrap();
        assert!(apply_release_zip_from_path(&hub, &corrupt_zip, None, "4.2.0", &[port.clone()], &profile, &hw, None).is_err());
        assert_eq!(read_engine_manifest(&hub).unwrap().version, "4.0.0");
        assert_eq!(fs::read(hub.engine_dir.join("plugins/mod_manager_bridge.asi")).unwrap(), b"BRIDGE_ASI_V4");

        // SHA-256 mismatch on v4.1.0 must fail cleanly
        let mis = apply_release_zip_from_path(&hub, &p2.zip_path, Some(&"f".repeat(64)), "4.1.0", &[port.clone()], &profile, &hw, None).unwrap_err();
        assert!(matches!(mis, ViceFixError::ChecksumMismatch { .. }));

        // Valid v4.1.0 update swaps atomically & creates rollback snapshot
        apply_release_zip_from_path(&hub, &p2.zip_path, Some(&p2.zip_sha256), "4.1.0", &[port.clone()], &profile, &hw, None).unwrap();
        assert_eq!(read_engine_manifest(&hub).unwrap().version, "4.1.0");
        assert_eq!(fs::read(port_root.join("bin/plugins/mod_manager_bridge.asi")).unwrap(), b"BRIDGE_ASI_V4_1");

        // 1-click Rollback restores v4.0.0 and re-syncs port!
        let rb = rollback_engine(&hub, &[port], &profile, &hw, None).unwrap();
        assert_eq!(rb.version, "4.0.0");
        assert_eq!(fs::read(port_root.join("bin/plugins/mod_manager_bridge.asi")).unwrap(), b"BRIDGE_ASI_V4");
    }

    #[test]
    fn ports_inspect_filters_phantom_exes_and_empty_bin_and_prefers_larp_launcher() {
        let tmp = TempDir::new().unwrap();

        // Empty bin/ folder is NOT a valid port
        let empty_bin_dir = tmp.path().join("random_dir");
        fs::create_dir_all(empty_bin_dir.join("bin")).unwrap();
        assert!(inspect_port(&empty_bin_dir).is_none());

        // Folder with ONLY phantom helper exes is NOT a valid port
        let phantom_dir = tmp.path().join("phantom_port");
        write_file(&phantom_dir.join("bin/rgvi-phone-host.exe"), b"PHANTOM");
        write_file(&phantom_dir.join("bin/vicefix_phone_host.exe"), b"PHANTOM");
        assert!(inspect_port(&phantom_dir).is_none());

        // Real LMB port with both `larp-launcher.exe` at root and `bin/larp.exe` MUST prefer direct `bin/larp.exe`
        // so clicking Play GTA VI launches the game directly instead of opening another launcher!
        let lmb = tmp.path().join("larp-more-better");
        write_file(&lmb.join("larp-launcher.exe"), b"LAUNCHER");
        write_file(&lmb.join("bin/larp.exe"), b"CLI_LARP");
        let port = inspect_port(&lmb).unwrap();
        assert_eq!(
            port.runner_exe.unwrap().file_name().unwrap().to_string_lossy(),
            "larp.exe"
        );
    }

    #[test]
    fn launch_command_builds_larp_cli_args_when_no_launcher_exe() {
        let tmp = TempDir::new().unwrap();
        let lmb = tmp.path().join("larp-more-better");
        write_file(&lmb.join("bin/larp.exe"), b"CLI_LARP");
        write_file(&lmb.join("lmb.toml"), b"game_dir = \"C:\\\\Games\\\\GTAVI\\\\Game\"\r\n");
        let game_exe = tmp.path().join("Game/game_scarlett_master.exe");
        write_file(&game_exe, b"MZ");

        let port = inspect_port(&lmb).unwrap();
        let cmd = build_launch_command(&port, Some(&game_exe)).unwrap();
        assert_eq!(cmd.exe, lmb.join("bin/larp.exe"));
        assert_eq!(cmd.args[0], "run");
        assert_eq!(cmd.args[1], "--execute");
        assert_eq!(cmd.args[2], "--config");
        assert_eq!(cmd.args[3], lmb.join("lmb.toml").to_string_lossy());
        assert_eq!(cmd.args[4], game_exe.to_string_lossy());

        // Even when larp-launcher.exe is also present, direct `bin/larp.exe` stays preferred (zero launcher-in-launcher!)
        write_file(&lmb.join("larp-launcher.exe"), b"GUI");
        let port_direct = inspect_port(&lmb).unwrap();
        let cmd_direct = build_launch_command(&port_direct, Some(&game_exe)).unwrap();
        assert_eq!(cmd_direct.exe, lmb.join("bin/larp.exe"));
        assert_eq!(cmd_direct.args[0], "run");
    }

    #[test]
    fn cnf2_launches_with_game_path_backs_up_gamesave_and_converts_saves_bidirectionally() {
        let tmp = TempDir::new().unwrap();
        let cnf = tmp.path().join("cnf");
        write_file(&cnf.join("bin/cnf.exe"), b"CNF");
        let game_exe = tmp.path().join("My Games").join("Game").join("game_scarlett_master.exe");
        write_file(&game_exe, b"MZ");
        write_file(&cnf.join("game.txt"), format!("{}\r\n", game_exe.display()).as_bytes());

        // Helper to build a valid XGameSave manifest (CNF has explicit u32 blob count; Standard does not).
        let mk_manifest = |name: &str, blobs: &[&str], is_cnf: bool| -> Vec<u8> {
            let mut out = Vec::new();
            for s in [name, name] {
                out.extend_from_slice(&(s.len() as u32).to_le_bytes());
                out.extend_from_slice(s.as_bytes());
            }
            if is_cnf {
                out.extend_from_slice(&(blobs.len() as u32).to_le_bytes());
            }
            for b in blobs {
                out.extend_from_slice(&(b.len() as u32).to_le_bytes());
                out.extend_from_slice(b.as_bytes());
            }
            out
        };

        let save_rel = "000900002C4E0001/scid-0/f3ad35e1a05a7da0/v1/0";
        write_file(&cnf.join("GameSave").join(save_rel), b"CNF_STORY_DATA");
        write_file(
            &cnf.join("GameSave/000900002C4E0001/scid-0/f3ad35e1a05a7da0/v1/manifest"),
            &mk_manifest("SARC0015", &["Save Game Data"], true),
        );

        // The game path is the only argument, from the verified game or from CNF's own game.txt.
        let port = inspect_port(&cnf).unwrap();
        assert_eq!(port.save_file_count, 1);
        let game_arg = vec![game_exe.to_string_lossy().to_string()];
        let cmd = build_launch_command(&port, Some(&game_exe)).unwrap();
        assert_eq!(cmd.exe, cnf.join("bin/cnf.exe"));
        assert_eq!(cmd.args, game_arg);
        assert_eq!(build_launch_command(&port, None).unwrap().args, game_arg);

        // The pre-install backup holds CNF's real saves.
        let hub = HubPaths::from_root(tmp.path().join("Hub"));
        let zip_path = crate::installer::backup_port_saves(&hub, &port).unwrap().unwrap();
        let mut zip = zip::ZipArchive::new(File::open(zip_path).unwrap()).unwrap();
        let mut saved = Vec::new();
        std::io::Read::read_to_end(&mut zip.by_name(save_rel).unwrap(), &mut saved).unwrap();
        assert_eq!(saved, b"CNF_STORY_DATA");

        // 1) CNF -> LMB conversion: writes Standard container dir + Standard manifest + blobs cleanly!
        let lmb_dir = tmp.path().join("larp-more-better");
        write_file(&lmb_dir.join("bin/larp.exe"), b"LARP");
        let lmb_empty = inspect_port(&lmb_dir).unwrap();
        let r1 = sync_saves(&hub, &port, &[lmb_empty]).unwrap();
        assert_eq!(r1.synced_targets, vec!["larp-more-better"]);
        let lmb_vdir = lmb_dir.join("data/7952987A/saves/0009000000000001/00000000-0000-0000-0000-00007952987a/SARC0015~f3ad35e1a05a7da0/v1");
        assert_eq!(fs::read(lmb_vdir.join("0")).unwrap(), b"CNF_STORY_DATA");
        assert_eq!(
            fs::read(lmb_vdir.join("manifest")).unwrap(),
            mk_manifest("SARC0015", &["Save Game Data"], false)
        );

        // 2) LMB -> CNF conversion: converts multi-blob save (incl. Leonida Storage + Save Game Data) losslessly!
        let lmb_multi = lmb_dir.join("data/7952987A/saves/0009000000000001/00000000-0000-0000-0000-00007952987a/SARC0015~f3ad35e1a05a7da0/v5720");
        write_file(&lmb_multi.join("manifest"), &mk_manifest("SARC0015", &["Leonida Storage", "Save Game Data"], false));
        write_file(&lmb_multi.join("0"), b"LEONIDA_VPLUS_STATE");
        write_file(&lmb_multi.join("1"), b"LMB_STORY_SAVE");
        let lmb_pop = inspect_port(&lmb_dir).unwrap();
        let r2 = sync_saves(&hub, &lmb_pop, &[port.clone()]).unwrap();
        assert_eq!(r2.synced_targets, vec!["cnf"]);
        assert_eq!(r2.backups_created.len(), 1);
        let cnf_vdir = cnf.join("GameSave/000900002C4E0001/scid-0/f3ad35e1a05a7da0/v5720");
        assert!(!cnf.join("GameSave/000900002C4E0001/scid-0/f3ad35e1a05a7da0/v1").exists());
        assert_eq!(fs::read(cnf_vdir.join("0")).unwrap(), b"LEONIDA_VPLUS_STATE");
        assert_eq!(fs::read(cnf_vdir.join("1")).unwrap(), b"LMB_STORY_SAVE");
        assert_eq!(
            fs::read(cnf_vdir.join("manifest")).unwrap(),
            mk_manifest("SARC0015", &["Leonida Storage", "Save Game Data"], true)
        );

        // No game.txt and no selected game: a clear error instead of a process that exits at once.
        fs::remove_file(cnf.join("game.txt")).unwrap();
        let err = build_launch_command(&port, None).unwrap_err().to_string();
        assert!(err.contains("cnf.exe"), "{err}");
    }

    #[test]
    fn process_lock_error_formatting_and_detection_helper() {
        assert!(check_process_names_locked(&["explorer.exe".into(), "notepad.exe".into()]).is_ok());

        let err = check_process_names_locked(&[
            "explorer.exe".into(),
            "larp.exe".into(),
            "vicefix_phone_host.exe".into(),
        ])
        .unwrap_err();
        let msg = err.to_string();
        assert!(matches!(err, ViceFixError::GameRunning(_)));
        assert!(msg.contains("larp.exe"));
        assert!(msg.contains("vicefix_phone_host.exe"));
        assert!(msg.contains("close the game"));
    }

    #[test]
    fn shortcuts_create_cleanup_legacy_and_remove_in_temp_dirs() {
        use crate::installer::{
            create_viceplus_shortcuts_in_dirs, remove_viceplus_shortcuts_in_dirs,
        };
        let tmp = TempDir::new().unwrap();
        let desktop = tmp.path().join("Desktop");
        let programs = tmp.path().join("Programs");
        let hub_dir = tmp.path().join("VicePlus");
        fs::create_dir_all(&desktop).unwrap();
        fs::create_dir_all(&programs).unwrap();
        fs::create_dir_all(&hub_dir).unwrap();
        let hub_exe = hub_dir.join("VicePlusHub.exe");
        fs::write(&hub_exe, b"MZfake").unwrap();

        // Plant legacy ViceFix.lnk to confirm upgrade cleans it up automatically
        let legacy_desktop = desktop.join("ViceFix.lnk");
        fs::write(&legacy_desktop, b"old").unwrap();

        let dirs = vec![desktop.clone(), programs.clone()];
        let created = create_viceplus_shortcuts_in_dirs(&hub_exe, &dirs).unwrap();
        assert_eq!(created.len(), 2);
        assert!(desktop.join("VicePlus.lnk").is_file());
        assert!(programs.join("VicePlus.lnk").is_file());
        assert!(!legacy_desktop.exists(), "legacy ViceFix.lnk must be removed");

        // Verify valid Windows Shell Link binary header (`0x0000004C`) and embedded target path
        for lnk in &created {
            let raw = fs::read(lnk).unwrap();
            assert!(raw.len() > 76 && &raw[0..4] == &[0x4C, 0x00, 0x00, 0x00]);
            let lower_ascii = String::from_utf8_lossy(&raw).to_lowercase();
            let utf16_target: Vec<u8> = "VicePlusHub.exe"
                .encode_utf16()
                .flat_map(|u| u.to_le_bytes())
                .collect();
            assert!(
                lower_ascii.contains("viceplushub.exe")
                    || raw.windows(utf16_target.len()).any(|w| w == utf16_target),
                "shortcut missing VicePlusHub.exe target"
            );
        }

        // Clean removal removes both Desktop and Start Menu shortcuts
        remove_viceplus_shortcuts_in_dirs(&dirs);
        assert!(!desktop.join("VicePlus.lnk").exists());
        assert!(!programs.join("VicePlus.lnk").exists());
    }

    #[test]
    fn bundled_beta_is_ordered_by_prerelease_and_installed_receipts() {
        use crate::installer::bundled_update_available;
        use crate::updater::is_newer_version;
        assert!(is_newer_version("4.0.0-beta.10", "v4.0.0-beta.9"));
        assert!(!is_newer_version("4.0.0-beta.8", "4.0.0"));
        assert!(!is_newer_version("4.0.0-beta.8", "unknown"));
        let tmp = TempDir::new().unwrap();
        let root = tmp.path().join("larp-more-better");
        make_mock_port(&root, false, b"save", b"settings");
        let mut ports = vec![inspect_port(&root).unwrap()];
        let next = "4.0.0-beta.8";
        assert!(!bundled_update_available(next, None, &ports));
        ports[0].health = AttachmentHealth::Healthy {
            version: "4.0.0-beta.7".into(),
            attached_files: 1,
        };
        assert!(bundled_update_available(next, Some(next), &ports));
        assert!(!bundled_update_available(next, Some("4.0.0-beta.9"), &ports));
        assert!(!bundled_update_available("4.0.0-beta.6", None, &ports));
    }

    /// Run with the previous release's extracted ZIP and both new release artifacts.
    #[test]
    #[ignore = "uses the two actual offline installer archives"]
    fn upgrade_published_beta_in_place() {
        use crate::installer::{bundled_update_available, upgrade_installed_ports};
        let previous = fs::read(std::env::var_os("VICEPLUS_PREVIOUS_ZIP").unwrap()).unwrap();
        let payload = fs::read(std::env::var_os("VICEFIX_SETUP_ZIP").unwrap()).unwrap();
        let gui = PathBuf::from(std::env::var_os("VICEPLUS_GUI").unwrap());
        let version = std::env::var("VICEFIX_DISPLAY_VERSION").unwrap();
        let prior_version = std::env::var("VICEPLUS_PREVIOUS_VERSION").unwrap();
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("VicePlus"));
        let local = tmp.path().join("AppData");
        let first = local.join("larp-more-better");
        let second = local.join("victory");
        let other = local.join("larp");
        for root in [&first, &second, &other] {
            make_mock_port(root, false, b"save", b"settings");
        }
        let roots = [&first, &second, &other];
        let inspect = || roots.map(|r| inspect_port(r).unwrap()).to_vec();
        let mut scan = scan_system(&hub, Some(&local));
        // Never operate on an automatically discovered port during this test.
        scan.ports = inspect();
        scan.game = None;
        scan.profile = UserProfile::default();
        scan.profile.enabled_modules = catalog().into_iter().map(|m| m.id).collect();
        scan.hardware = mock_nvidia_hw();
        stage_engine_from_zip_bytes(&hub, &previous, &prior_version).unwrap();
        for port in &scan.ports[..2] {
            attach_port(&hub, port, &scan.profile, &scan.hardware, None, &scan.ports).unwrap();
        }
        set_port_enabled(&hub, &scan.ports[1], false).unwrap();
        let script = first.join("bin/scripts/leonida_casino.luau");
        let prior_script = fs::read(&script).unwrap();
        let settings = first.join("data/7952987A/settings.ini");
        let save = first.join("data/7952987A/saves/0009000000000001/SARC0015");
        let custom = first.join("bin/plugins/mod_manager_bridge.ini");
        let old_config = fs::read_to_string(&custom).unwrap();
        fs::write(&custom, format!("{old_config}\n; my custom setting\n")).unwrap();
        fs::write(&settings, b"my graphics").unwrap();
        fs::write(&save, b"my progress").unwrap();
        scan.profile.enabled_modules = vec!["core_engine".into()];
        scan.profile.auto_sync_saves = true;
        scan.ports = inspect();
        scan.engine_version = Some(prior_version);
        let installed = upgrade_installed_ports(&hub, &version, &payload, &scan, &gui).unwrap();
        assert_eq!(sha256_file(&installed).unwrap(), sha256_file(&gui).unwrap());
        scan.ports = inspect();
        assert!(matches!(scan.ports[0].health, AttachmentHealth::Healthy { .. }));
        assert!(matches!(scan.ports[1].health, AttachmentHealth::Disabled { .. }));
        assert!(matches!(scan.ports[2].health, AttachmentHealth::NotAttached));
        assert!(!bundled_update_available(&version, Some(&version), &scan.ports));
        assert!(!other.join("bin/xinput1_4.dll").exists());
        assert_ne!(prior_script, fs::read(&script).unwrap());
        let mut zip = zip::ZipArchive::new(std::io::Cursor::new(&payload)).unwrap();
        for name in ["scripts/leonida_casino.luau", "scripts/leonida_casino_heist.luau",
                     "scripts/lib/leonida_catalog.luau", "plugins/mod_manager_bridge.asi"] {
            let mut expected = Vec::new();
            std::io::copy(&mut zip.by_name(name).unwrap(), &mut expected).unwrap();
            for root in [&first, &second] {
                assert_eq!(fs::read(root.join("bin").join(name)).unwrap(), expected, "{name}");
            }
        }
        assert!(fs::read_to_string(custom).unwrap().contains("; my custom setting"));
        assert_eq!(fs::read(settings).unwrap(), b"my graphics");
        assert_eq!(fs::read(save).unwrap(), b"my progress");
        assert_eq!(fs::read(second.join("data/7952987A/saves/0009000000000001/SARC0015")).unwrap(), b"save");
    }

    #[test]
    fn modules_native_quit_ini_and_coexistence_filtering() {
        let with_classic = vec!["core_engine".into(), "classic_fp_quit".into()];
        let without_classic = vec!["core_engine".into()];

        assert!(is_path_enabled("plugins/NativeQuit.ini", &with_classic));
        assert!(!is_path_enabled("plugins/NativeQuit.ini", &without_classic));
        assert!(!is_path_enabled("_coexistence/sunshine-patch.html", &with_classic));

        // Canonical hub self-copy test
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("VicePlus"));
        let dl_exe = tmp.path().join("Downloads/VicePlusHub.exe");
        write_file(&dl_exe, b"HUB_BINARY_BYTES");
        let canonical = install_canonical_hub_exe(&hub, &dl_exe).unwrap();
        assert_eq!(canonical, hub.root.join("VicePlusHub.exe"));
        assert_eq!(fs::read(&canonical).unwrap(), b"HUB_BINARY_BYTES");
    }

    #[test]
    fn refresh_signed_manifest_updates_hashes_after_resign() {
        let tmp = TempDir::new().unwrap();
        let repo = tmp.path().join("repo");
        make_mock_source(&repo);
        let out = tmp.path().join("release_out");
        write_file(&out.join("VicePlusHub.exe"), b"UNSIGNED_HUB_EXE");

        let packed = pack_release(&repo, &out, "4.0.0").unwrap();
        let orig_manifest: ReleaseManifest =
            serde_json::from_str(&fs::read_to_string(&packed.manifest_path).unwrap()).unwrap();
        let orig_bridge_sha = orig_manifest.files["plugins/mod_manager_bridge.asi"].sha256.clone();

        // Simulate SignPath signing VicePlusHub.exe and re-signing mod_manager_bridge.asi inside the ZIP!
        fs::write(out.join("VicePlusHub.exe"), b"SIGNED_HUB_EXE_AUTHENTICODE").unwrap();
        {
            let f = File::create(&packed.zip_path).unwrap();
            let mut zw = zip::ZipWriter::new(f);
            let opts = SimpleFileOptions::default();
            zw.start_file("plugins/mod_manager_bridge.asi", opts).unwrap();
            zw.write_all(b"SIGNED_BRIDGE_ASI_AUTHENTICODE").unwrap();
            zw.start_file("scripts/mod_manager_hub.luau", opts).unwrap();
            zw.write_all(b"--!strict\nreturn 1\n").unwrap();
            zw.finish().unwrap();
        }

        let refreshed = refresh_signed_manifest(&out).unwrap();
        assert_ne!(refreshed.zip_sha256, packed.zip_sha256);

        let new_manifest: ReleaseManifest =
            serde_json::from_str(&fs::read_to_string(&refreshed.manifest_path).unwrap()).unwrap();
        assert_eq!(new_manifest.zip_sha256, refreshed.zip_sha256);
        assert_ne!(new_manifest.files["plugins/mod_manager_bridge.asi"].sha256, orig_bridge_sha);

        let sums = fs::read_to_string(&refreshed.checksums_path).unwrap();
        assert!(sums.contains(&refreshed.zip_sha256));
        assert!(sums.contains(&sha256_file(&out.join("VicePlusHub.exe")).unwrap()));
        assert!(sums.contains(&sha256_file(&refreshed.manifest_path).unwrap()));
    }

    #[test]
    fn embedded_zip_offline_install_game_dir_max_scripts_toggle_and_uninstall_while_disabled() {
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("Hub"));

        // Build a realistic combined offline zip (VISE 1.2.0 + ViceFix + casino stream)
        let mut zip_buf = std::io::Cursor::new(Vec::<u8>::new());
        {
            let mut zw = zip::ZipWriter::new(&mut zip_buf);
            let opts = SimpleFileOptions::default();
            for (name, data) in [
                ("xinput1_4.dll", b"VISE_120_XINPUT".as_slice()),
                ("vise_core.dll", b"VISE_120_CORE"),
                ("ViceHook.dll", b"VISE_120_HOOK"),
                ("vise-bundle.json", b"{\"version\":\"1.2.0\"}"),
                ("vise.ini", b"[vise]\r\nlog_level = info\r\n\r\n[luau]\r\nmax_scripts = 64\r\n"),
                ("plugins/vise-luau.asi", b"VISE_LUAU"),
                ("plugins/vise-textures.asi", b"VISE_TEX"),
                ("plugins/vise-vfs.asi", b"VISE_VFS"),
                ("profiles/natives.1.0.2.1.json", b"{}"),
                ("scripts/lib/ui_kit.luau", b"return {}"),
                ("plugins/mod_manager_bridge.asi", b"VF_BRIDGE"),
                ("plugins/mod_manager_bridge.ini", b"[saves]\r\nauto_sync_saves = 0\r\n"),
                ("scripts/mod_manager_hub.luau", b"--!strict\nreturn 1\n"),
                ("scripts/leonida_casino.luau", b"--!strict\nreturn 2\n"),
                ("scripts/lib/leonida_ui.luau", b"--!strict\nreturn {}\n"),
                ("mods/stream/addon/vf_cas_floor.zdr", b"RSC8_CASINO"),
                ("mods/textures/vicefix_casino/vf_cas_marble.dgtex", b"DGTEX"),
            ] {
                zw.start_file(name, opts).unwrap();
                zw.write_all(data).unwrap();
            }
            zw.finish().unwrap();
        }
        let zip_bytes = zip_buf.into_inner();

        let manifest = stage_engine_from_zip_bytes(&hub, &zip_bytes, "4.0.0-beta.2").unwrap();
        assert!(manifest.files.contains_key("plugins/mod_manager_bridge.asi"));
        assert!(!manifest.files.contains_key("xinput1_4.dll"), "VISE runtime must split into deps/vise");
        assert!(hub.deps_vise_dir.join("xinput1_4.dll").is_file());
        assert!(hub.deps_vise_dir.join("plugins/vise-textures.asi").is_file());

        // Create a valid mock Game\ folder + clean flat runner (Vodka Continued) + data-only decoy folder!
        let game_dir = tmp.path().join("GTA VI/Game");
        write_mock_pe(&game_dir.join("game_scarlett_master.exe"), GTAVI_1021_COFF_TIMESTAMP);

        let local_app = tmp.path().join("LocalAppData");
        // Decoy data-only folder with saves but NO exe -> MUST be ignored by discover_ports!
        write_file(&local_app.join("larp/data/7952987A/saves/SARC0001"), b"DECOY_SAVE");
        // Real Vodka Continued portable runner with exe directly in root (no bin/ subdir!)
        let vodka_root = local_app.join("vodka-continued");
        write_file(&vodka_root.join("vodka-continued.exe"), b"VODKA_EXE");
        write_file(&vodka_root.join("data/7952987A/saves/SARC0002"), b"REAL_STORY_SAVE");
        // Real LMB with Alder Lake exe + pre-existing VISE with stock vise.ini lacking max_scripts = 64
        let lmb_root = local_app.join("larp-more-better");
        write_file(&lmb_root.join("bin/larp-alderlake.exe"), b"LMB_ALDERLAKE");
        write_file(&lmb_root.join("bin/xinput1_4.dll"), b"USER_PREEXISTING_VISE");
        write_file(&lmb_root.join("bin/vise_core.dll"), b"USER_PREEXISTING_CORE");
        write_file(&lmb_root.join("bin/plugins/vise-luau.asi"), b"USER_PREEXISTING_LUAU");
        let orig_vise_ini = b"[vise]\r\nlog_level = info\r\n";
        write_file(&lmb_root.join("bin/vise.ini"), orig_vise_ini);

        let found = crate::ports::discover_ports(Some(&local_app), &[]);
        assert_eq!(found.len(), 2, "Data-only larp folder must be rejected; both real runners found");

        let mut profile = UserProfile::default();
        assert!(!profile.auto_update, "Beta default must keep auto_update off");
        profile.game_dir = Some(game_dir.clone());
        let hw = mock_nvidia_hw();

        let vodka = found.iter().find(|p| p.id == "vodka-continued").unwrap();
        assert_eq!(vodka.bin_dir, vodka.root_dir, "Flat runner bin_dir must match root_dir");
        let lmb = found.iter().find(|p| p.id == "larp-more-better").unwrap();

        attach_port(&hub, vodka, &profile, &hw, None, &found).unwrap();
        attach_port(&hub, lmb, &profile, &hw, None, &found).unwrap();

        // Both ports must have game-dir.txt written and LMB's vise.ini patched to max_scripts = 64!
        assert_eq!(
            fs::read_to_string(vodka_root.join("game-dir.txt")).unwrap(),
            game_dir.to_string_lossy()
        );
        assert_eq!(
            fs::read_to_string(lmb_root.join("bin/game-dir.txt")).unwrap(),
            game_dir.to_string_lossy()
        );
        assert!(fs::read_to_string(lmb_root.join("bin/vise.ini")).unwrap().contains("max_scripts = 64"));
        assert!(lmb_root.join("bin/plugins/vise-textures.asi").is_file(), "Missing VISE plugin topped up");

        // Toggle ViceFix OFF on both ports -> Disabled health, xinput1_4.dll parked cleanly!
        let vodka_att = inspect_port(&vodka_root).unwrap();
        let lmb_att = inspect_port(&lmb_root).unwrap();
        let h_v_off = set_port_enabled(&hub, &vodka_att, false).unwrap();
        let h_l_off = set_port_enabled(&hub, &lmb_att, false).unwrap();
        assert!(matches!(h_v_off, AttachmentHealth::Disabled { .. }));
        assert!(matches!(h_l_off, AttachmentHealth::Disabled { .. }));
        assert!(!vodka_root.join("xinput1_4.dll").exists());
        assert!(vodka_root.join("xinput1_4.dll.vicefix-disabled").is_file());

        // Toggle Vodka back ON -> Healthy again!
        let vodka_dis = inspect_port(&vodka_root).unwrap();
        assert!(matches!(vodka_dis.health, AttachmentHealth::Disabled { .. }));
        let h_v_on = set_port_enabled(&hub, &vodka_dis, true).unwrap();
        assert!(matches!(h_v_on, AttachmentHealth::Healthy { .. }));
        assert!(vodka_root.join("xinput1_4.dll").is_file());
        assert!(!vodka_root.join("xinput1_4.dll.vicefix-disabled").exists());

        // Toggle Vodka OFF again, then UNINSTALL BOTH WHILE DISABLED -> zero orphan .vicefix-disabled,
        // Vodka loses ViceFix-created VISE, LMB restores its ORIGINAL pre-existing VISE & vise.ini byte-for-byte!
        set_port_enabled(&hub, &inspect_port(&vodka_root).unwrap(), false).unwrap();
        let un = uninstall_all(
            &hub,
            &[inspect_port(&vodka_root).unwrap(), inspect_port(&lmb_root).unwrap()],
            false,
            false,
        )
        .unwrap();
        assert_eq!(un.ports_cleaned.len(), 2);
        assert!(!vodka_root.join("xinput1_4.dll").exists());
        assert!(!vodka_root.join("xinput1_4.dll.vicefix-disabled").exists());
        assert!(!vodka_root.join("game-dir.txt").exists());
        assert_eq!(fs::read(vodka_root.join("data/7952987A/saves/SARC0002")).unwrap(), b"REAL_STORY_SAVE");
        assert_eq!(fs::read(lmb_root.join("bin/xinput1_4.dll")).unwrap(), b"USER_PREEXISTING_VISE");
        assert!(!lmb_root.join("bin/xinput1_4.dll.vicefix-disabled").exists());
        assert_eq!(fs::read(lmb_root.join("bin/vise.ini")).unwrap(), orig_vise_ini);
        assert!(!lmb_root.join("bin/plugins/mod_manager_bridge.asi").exists());
    }

    #[test]
    fn moonshot_native_root_precedence_stale_bin_cleanup_vodka_config_and_diagnostic() {
        let tmp = TempDir::new().unwrap();
        let hub = HubPaths::from_root(tmp.path().join("Hub"));

        // Build offline zip with VISE 1.3.0 + vise_table_merge.dll + ViceFix
        let mut zip_buf = std::io::Cursor::new(Vec::<u8>::new());
        {
            let mut zw = zip::ZipWriter::new(&mut zip_buf);
            let opts = SimpleFileOptions::default();
            for (name, data) in [
                ("xinput1_4.dll", b"VISE_130_XINPUT".as_slice()),
                ("vise_core.dll", b"VISE_130_CORE"),
                ("ViceHook.dll", b"VISE_130_HOOK"),
                ("vise-bundle.json", b"{\"version\":\"1.3.0\"}"),
                ("vise.ini", b"[vise]\r\nlog_level = info\r\n\r\n[luau]\r\nmax_scripts = 64\r\n"),
                ("plugins/vise-luau.asi", b"VISE_LUAU"),
                ("plugins/vise-textures.asi", b"VISE_TEX"),
                ("plugins/vise_table_merge.dll", b"VISE_MERGE"),
                ("scripts/lib/ui_kit_atlas.png", b"PNG"),
                ("plugins/mod_manager_bridge.asi", b"VF_BRIDGE"),
                ("plugins/mod_manager_bridge.ini", b"[saves]\r\nauto_sync_saves = 0\r\n"),
                ("scripts/mod_manager_hub.luau", b"--!strict\nreturn 1\n"),
                ("scripts/leonida_casino.luau", b"--!strict\nreturn 2\n"),
            ] {
                zw.start_file(name, opts).unwrap();
                zw.write_all(data).unwrap();
            }
            zw.finish().unwrap();
        }
        stage_engine_from_zip_bytes(&hub, &zip_buf.into_inner(), "4.0.0-beta.3").unwrap();

        // Simulate LMB v0.9.1 Moonshot Native:
        //   - <root>\larp.exe + larp_runtime.dll + larp_hal.dll + lmb.toml + larp-launcher.exe
        //   - ALSO legacy <root>\bin\larp.exe + stale Beta 1/2 files in <root>\bin\!
        //   - ALSO LMB paused xinput1_4.dll.off in <root>\!
        let moon = tmp.path().join("LMB-Moonshot");
        write_file(&moon.join("larp.exe"), b"MOONSHOT_NATIVE_LARP");
        write_file(&moon.join("larp_runtime.dll"), b"RUNTIME");
        write_file(&moon.join("larp_hal.dll"), b"HAL");
        write_file(&moon.join("lmb.toml"), b"[meta]\r\nsetup_done = true\r\n");
        write_file(&moon.join("xinput1_4.dll.off"), b"OLD_PAUSED_XINPUT");
        write_file(&moon.join("bin/larp.exe"), b"LEGACY_V08_HOSTED");
        write_file(&moon.join("bin/xinput1_4.dll"), b"STALE_BETA1_XINPUT");
        write_file(
            &moon.join("bin/.vicefix-beta.json"),
            b"{\"version\":\"4.0.0-beta.1\",\"bundle\":\"abc\",\"game_dir\":\"\",\"created\":[\"xinput1_4.dll\"]}",
        );

        // inspect_port on BOTH <root> AND <root>\bin must resolve to <root> (Moonshot Native)!
        let port = inspect_port(&moon).unwrap();
        assert_eq!(port.bin_dir, moon, "Moonshot root larp.exe MUST take precedence over legacy bin\\");
        assert!(port.display_name.contains("Moonshot Native"));
        let port_from_bin = inspect_port(&moon.join("bin")).unwrap();
        assert_eq!(port_from_bin.bin_dir, moon, "Picking <moonshot>\\bin must redirect to root");

        // Launch command for root Moonshot larp.exe (without larp-launcher.exe) must pass ZERO CLI args!
        let launch_cmd = build_launch_command(&port, None).unwrap();
        assert_eq!(launch_cmd.exe, moon.join("larp.exe"));
        assert!(launch_cmd.args.is_empty(), "Moonshot NativeDirect launches with zero CLI args");

        // Attach must install into <root>\, clear xinput1_4.dll.off, AND clean stale bin\ Beta 1 install!
        let profile = UserProfile::default();
        let hw = mock_nvidia_hw();
        attach_port(&hub, &port, &profile, &hw, None, &[port.clone()]).unwrap();
        assert!(moon.join("xinput1_4.dll").is_file());
        assert!(moon.join("plugins/vise_table_merge.dll").is_file());
        assert!(moon.join("plugins/mod_manager_bridge.asi").is_file());
        assert!(!moon.join("xinput1_4.dll.off").exists(), "LMB xinput1_4.dll.off must be cleared");
        assert!(!moon.join("bin/.vicefix-beta.json").exists(), "Stale wrong-folder Beta 1 receipt cleaned");
        assert!(!moon.join("bin/xinput1_4.dll").exists(), "Stale wrong-folder Beta 1 proxy cleaned");

        // Diagnostic checks: installed_not_launched_yet -> confirmed_loaded once vise.log exists!
        let attached = inspect_port(&moon).unwrap();
        let d_before = crate::ports::diagnose_port(&attached);
        assert_eq!(d_before.verdict, "installed_not_launched_yet");
        write_file(
            &moon.join("vise.log"),
            b"[INFO] vise_core bootstrap started; version=1.3.0; root=X\r\n[INFO] [ModManagerBridge] v4.0.0 ready\r\n[INFO] plugin directory load complete: loaded=12, failed=0, plain=0\r\n",
        );
        let d_after = crate::ports::diagnose_port(&attached);
        assert_eq!(d_after.verdict, "confirmed_loaded");
        assert_eq!(d_after.vise_log_version.as_deref(), Some("1.3.0"));
        assert!(d_after.bridge_ready_in_log);

        // VODKA launcher-config.json auto-discovery test!
        let roaming = tmp.path().join("Roaming");
        let vodka_real = tmp.path().join("D_Games_Vodka");
        write_file(&vodka_real.join("vodka.exe"), b"VODKA_EXE");
        write_file(
            &roaming.join("app.skuza.vodka/launcher-config.json"),
            format!(
                "{{\"paths\":{{\"larpExe\":{}}}}}",
                serde_json::to_string(&vodka_real.join("vodka.exe")).unwrap()
            )
            .as_bytes(),
        );
        let found_vodka = crate::ports::discover_vodka_family_dirs(Some(&roaming));
        assert_eq!(found_vodka, vec![vodka_real]);
    }
}
