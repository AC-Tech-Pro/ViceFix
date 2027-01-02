#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::path::PathBuf;
use std::process::Command;

use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter, Manager};
use vicefix_core::config::{load_profile, save_profile, UserProfile};
use vicefix_core::deps::ensure_vise_cached;
use vicefix_core::game::{verify_game_dir, GameVerification};
use vicefix_core::installer::{
    attach_port, backup_port_saves, ensure_no_game_processes_running, install_canonical_hub_exe,
    register_windows_uninstall, repair_port, set_port_enabled, stage_engine_from_source,
    stage_engine_from_zip_bytes, sync_saves, uninstall_all, AttachSummary, HubPaths,
    SaveSyncSummary, UninstallSummary, VICEFIX_VERSION,
};
use vicefix_core::ports::{
    build_launch_command, diagnose_port, discover_ports_with_search_roots,
    discover_vodka_family_dirs, inspect_port, AttachmentHealth, PortDiagnostic,
};
use vicefix_core::updater::{
    apply_release_zip_update, check_for_update, fetch_release_manifest, rollback_engine,
    UpdateCheckResult,
};
use vicefix_core::{scan_system_with_roots, SystemScan};

const EMBEDDED_PAYLOAD: &[u8] = include!(concat!(env!("OUT_DIR"), "/payload.rs"));

fn display_version() -> &'static str {
    option_env!("VICEFIX_DISPLAY_VERSION").unwrap_or(VICEFIX_VERSION)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct StartupPayload {
    mode: String, // "setup" | "dashboard" | "uninstall"
    scan: SystemScan,
    local_source_detected: Option<String>,
    has_embedded_payload: bool,
    display_version: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct InstallProgress {
    step: usize,
    total: usize,
    label: String,
    detail: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct InstallRequest {
    profile: UserProfile,
    port_ids: Vec<String>,
    sync_saves_from: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct InstallResult {
    version: String,
    staged_files: usize,
    attached: Vec<AttachSummary>,
    save_sync: Option<SaveSyncSummary>,
}

fn local_appdata() -> Option<PathBuf> {
    std::env::var("LOCALAPPDATA").ok().map(PathBuf::from)
}

fn roaming_appdata() -> Option<PathBuf> {
    std::env::var("APPDATA").ok().map(PathBuf::from)
}

/// Common portable runner locations scanned 1 level deep (strictly read-only; only dirs with real runner exes qualify).
fn extra_portable_roots() -> Vec<PathBuf> {
    let mut roots = Vec::new();
    if let Some(app) = roaming_appdata() {
        if app.is_dir() {
            roots.push(app);
        }
    }
    for drive in ["C", "D", "E", "F", "G"] {
        let g = PathBuf::from(format!("{drive}:\\Games"));
        if g.is_dir() {
            roots.push(g);
        }
    }
    if let Ok(up) = std::env::var("USERPROFILE") {
        let home = PathBuf::from(up);
        for sub in ["Games", "Desktop", "Downloads", "Documents"] {
            let d = home.join(sub);
            if d.is_dir() {
                roots.push(d);
            }
        }
    }
    roots
}

fn discover_all_ports(hub: &HubPaths) -> Vec<vicefix_core::ports::DiscoveredPort> {
    let la = local_appdata();
    let prof = load_profile(&hub.user_dir);
    let mut custom = prof.custom_port_dirs.clone();
    custom.extend(discover_vodka_family_dirs(roaming_appdata().as_deref()));
    discover_ports_with_search_roots(la.as_deref(), &custom, &extra_portable_roots())
}

fn run_scan(hub: &HubPaths) -> SystemScan {
    let la = local_appdata();
    let extras = extra_portable_roots();
    let mut scan = scan_system_with_roots(hub, la.as_deref(), &extras);
    // Merge VODKA / Tequila runners discovered from %APPDATA%\app.skuza.vodka\launcher-config.json
    let vodka_dirs = discover_vodka_family_dirs(roaming_appdata().as_deref());
    if !vodka_dirs.is_empty() {
        let mut seen: std::collections::HashSet<String> = scan
            .ports
            .iter()
            .map(|p| p.bin_dir.to_string_lossy().to_lowercase())
            .collect();
        for vd in vodka_dirs {
            if let Some(port) = inspect_port(&vd) {
                let key = port.bin_dir.to_string_lossy().to_lowercase();
                if seen.insert(key) {
                    scan.ports.push(port);
                }
            }
        }
    }
    scan
}

fn hub_paths() -> Result<HubPaths, String> {
    HubPaths::default_windows().map_err(|e| e.to_string())
}

/// Locates a local ViceFix payload source (either a sibling `engine/` bundle beside `ViceFixHub.exe`,
/// or a parent ViceFix repository checkout during local development/testing).
fn find_local_source() -> Option<PathBuf> {
    if let Ok(exe) = std::env::current_exe() {
        if let Some(dir) = exe.parent() {
            // 1. Sibling `payload/` or `engine/` bundle next to ViceFixHub.exe
            for sub in ["payload", "engine"] {
                let c = dir.join(sub);
                if c.join("plugins").is_dir() && c.join("scripts").is_dir() {
                    return Some(c);
                }
            }
            // 2. Walk up ancestors for a ViceFix repo checkout (`src/scripts` + `tools/validate.ps1`)
            let mut cur = Some(dir);
            while let Some(p) = cur {
                if p.join("src").join("scripts").is_dir() && p.join("tools").join("validate.ps1").is_file() {
                    return Some(p.to_path_buf());
                }
                cur = p.parent();
            }
        }
    }
    if let Ok(cwd) = std::env::current_dir() {
        let mut cur = Some(cwd.as_path());
        while let Some(p) = cur {
            if p.join("src").join("scripts").is_dir() && p.join("tools").join("validate.ps1").is_file() {
                return Some(p.to_path_buf());
            }
            cur = p.parent();
        }
    }
    None
}

fn emit_progress(app: &AppHandle, step: usize, total: usize, label: &str, detail: &str) {
    let _ = app.emit(
        "install-progress",
        InstallProgress {
            step,
            total,
            label: label.to_string(),
            detail: detail.to_string(),
        },
    );
}

fn resolve_verified_zip_sha(
    zip_sha256: Option<String>,
    manifest_url: Option<&str>,
) -> Result<String, String> {
    if let Some(sha) = zip_sha256 {
        if sha.len() == 64 && sha.chars().all(|c| c.is_ascii_hexdigit()) {
            return Ok(sha);
        }
    }
    if let Some(murl) = manifest_url {
        let manifest = fetch_release_manifest(murl).map_err(|e| {
            format!("Could not fetch release-manifest.json to verify release SHA-256: {e}")
        })?;
        if manifest.zip_sha256.len() == 64
            && manifest.zip_sha256.chars().all(|c| c.is_ascii_hexdigit())
        {
            return Ok(manifest.zip_sha256);
        }
    }
    Err("Refusing to download release archive without a valid SHA-256 from release-manifest.json.".into())
}

#[tauri::command]
fn cmd_startup_mode() -> Result<StartupPayload, String> {
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let args: Vec<String> = std::env::args().collect();

    let mode = if args.iter().any(|a| a.eq_ignore_ascii_case("--uninstall")) {
        "uninstall".to_string()
    } else if scan.engine_staged
        && scan
            .ports
            .iter()
            .any(|p| !matches!(p.health, AttachmentHealth::NotAttached))
    {
        "dashboard".to_string()
    } else {
        "setup".to_string()
    };

    let local_source_detected = find_local_source().map(|p| p.to_string_lossy().to_string());
    Ok(StartupPayload {
        mode,
        scan,
        local_source_detected,
        has_embedded_payload: !EMBEDDED_PAYLOAD.is_empty(),
        display_version: display_version().to_string(),
    })
}

#[tauri::command]
fn cmd_scan() -> Result<SystemScan, String> {
    let hub = hub_paths()?;
    Ok(run_scan(&hub))
}

#[tauri::command]
fn cmd_verify_game(path: String) -> Result<GameVerification, String> {
    let hub = hub_paths()?;
    let ver = verify_game_dir(&PathBuf::from(&path));
    if ver.valid {
        let mut prof = load_profile(&hub.user_dir);
        prof.game_dir = Some(ver.game_dir.clone());
        let _ = save_profile(&hub.user_dir, &prof);
        // If any port is already attached and lacks bin\game-dir.txt, write it cleanly so vise-textures.asi finds ttdb!
        let scan = run_scan(&hub);
        let plain = ver.game_dir.to_string_lossy();
        let plain = plain.strip_prefix(r"\\?\").unwrap_or(&plain);
        for port in &scan.ports {
            if !matches!(port.health, AttachmentHealth::NotAttached) {
                let gd_file = port.bin_dir.join("game-dir.txt");
                if !gd_file.is_file() {
                    let _ = std::fs::write(&gd_file, plain.as_bytes());
                }
            }
        }
    }
    Ok(ver)
}

#[tauri::command]
fn cmd_add_custom_port(path: String) -> Result<SystemScan, String> {
    let hub = hub_paths()?;
    let p = PathBuf::from(&path);
    let Some(port) = inspect_port(&p) else {
        if p.join("game_scarlett_master.exe").is_file() || p.join("levels.rpf").is_file() {
            return Err("You selected the read-only GTA VI Game\\ folder (no runner executable found there). Please select your PC runner folder instead (where larp-launcher.exe, larp.exe, vodka.exe, cnf.exe, or victory.exe lives).".into());
        }
        return Err("No compatible GTA VI PC port executable (larp-launcher.exe, larp.exe, vodka.exe, tequila.exe, cnf.exe, victory.exe, darner.exe) was found in that folder.".into());
    };
    let mut prof = load_profile(&hub.user_dir);
    if !prof
        .custom_port_dirs
        .iter()
        .any(|d| d.to_string_lossy().eq_ignore_ascii_case(&port.root_dir.to_string_lossy()))
    {
        prof.custom_port_dirs.push(port.root_dir);
        save_profile(&hub.user_dir, &prof).map_err(|e| e.to_string())?;
    }
    Ok(run_scan(&hub))
}

#[tauri::command]
fn cmd_install(app: AppHandle, req: InstallRequest) -> Result<InstallResult, String> {
    ensure_no_game_processes_running().map_err(|e| e.to_string())?;
    let hub = hub_paths()?;
    let total = 5usize;

    emit_progress(
        &app,
        1,
        total,
        "Preparing Offline ViceFix Engine",
        "Unpacking verified ViceFix engine & pinned VISE 1.2.0 runtime into %LOCALAPPDATA%\\ViceFix...",
    );
    let scan_before = run_scan(&hub);
    let mut profile = req.profile;
    profile.selected_port_ids = req.port_ids.clone();
    if profile.game_dir.is_none() {
        if let Some(ref g) = scan_before.game {
            if g.valid {
                profile.game_dir = Some(g.game_dir.clone());
            }
        }
    }
    save_profile(&hub.user_dir, &profile).map_err(|e| e.to_string())?;

    let ver = display_version();
    let manifest = if !EMBEDDED_PAYLOAD.is_empty() {
        stage_engine_from_zip_bytes(&hub, EMBEDDED_PAYLOAD, ver).map_err(|e| e.to_string())?
    } else if let Some(src) = find_local_source() {
        stage_engine_from_source(&hub, &src, ver).map_err(|e| e.to_string())?
    } else if let Some(existing) = vicefix_core::installer::read_engine_manifest(&hub) {
        existing
    } else {
        // Standalone download from GitHub Releases — enforces SHA-256 from release-manifest.json!
        match check_for_update(&hub, "0.0.0") {
            UpdateCheckResult::UpdateAvailable {
                latest_version,
                zip_url,
                zip_sha256,
                manifest_url,
                ..
            } if !zip_url.is_empty() => {
                let verified_sha =
                    resolve_verified_zip_sha(zip_sha256, manifest_url.as_deref())?;
                apply_release_zip_update(
                    &hub,
                    &zip_url,
                    Some(&verified_sha),
                    &latest_version,
                    &[],
                    &profile,
                    &scan_before.hardware,
                    None,
                )
                .map_err(|e| e.to_string())?
            }
            _ => {
                return Err("No bundled or local ViceFix payload was found. Download the official ViceFixSetup.exe release.".into());
            }
        }
    };

    emit_progress(
        &app,
        2,
        total,
        "Checking VISE Runtime Dependency",
        "Verifying official VISE >= 1.2.0 runtime (using bundled offline cache or local port)...",
    );
    let _ = ensure_vise_cached(&hub.deps_vise_dir, &scan_before.ports, None, None)
        .map_err(|e| e.to_string())?;

    let dlss5_src = scan_before
        .game
        .as_ref()
        .and_then(|g| g.dlss5_path.clone());

    let targets: Vec<_> = scan_before
        .ports
        .iter()
        .filter(|p| {
            req.port_ids.is_empty()
                || req
                    .port_ids
                    .iter()
                    .any(|id| id.eq_ignore_ascii_case(&p.id))
        })
        .cloned()
        .collect();

    if targets.is_empty() {
        return Err("No target GTA VI PC ports were selected or detected.".into());
    }

    emit_progress(
        &app,
        3,
        total,
        "Backing Up Saves & Attaching Ports",
        &format!(
            "Hardlinking ViceFix into {} port(s) (zero Game\\ folder mutation)...",
            targets.len()
        ),
    );
    let mut attached = Vec::new();
    for port in &targets {
        let sum = attach_port(
            &hub,
            port,
            &profile,
            &scan_before.hardware,
            dlss5_src.as_deref(),
            &scan_before.ports,
        )
        .map_err(|e| e.to_string())?;
        attached.push(sum);
    }

    let mut save_sync_res = None;
    if let Some(ref src_id) = req.sync_saves_from {
        if targets.len() > 1 {
            emit_progress(
                &app,
                4,
                total,
                "Syncing Saves Across Ports",
                &format!("Safely backing up and mirroring saves from {src_id}..."),
            );
            if let Some(src_port) = targets.iter().find(|p| p.id.eq_ignore_ascii_case(src_id)) {
                let dsts: Vec<_> = targets
                    .iter()
                    .filter(|p| p.id != src_port.id)
                    .cloned()
                    .collect();
                if !dsts.is_empty() {
                    if let Ok(sr) = sync_saves(&hub, src_port, &dsts) {
                        save_sync_res = Some(sr);
                    }
                }
            }
        }
    }

    emit_progress(
        &app,
        5,
        total,
        "Installing Canonical Hub & Windows Entry",
        "Copying ViceFixHub.exe to %LOCALAPPDATA%\\ViceFix\\ and registering HKCU Uninstall...",
    );
    if let Ok(exe) = std::env::current_exe() {
        let canonical = install_canonical_hub_exe(&hub, &exe).unwrap_or(exe);
        let _ = register_windows_uninstall(&canonical, &manifest.version);
    }

    Ok(InstallResult {
        version: manifest.version,
        staged_files: manifest.files.len(),
        attached,
        save_sync: save_sync_res,
    })
}

/// Smoothly updates modules, graphics preset, controls & language across already-attached ports
/// directly from the Dashboard without jumping back to the first-run setup progress view.
#[tauri::command]
fn cmd_sync_config(profile: UserProfile) -> Result<Vec<AttachSummary>, String> {
    ensure_no_game_processes_running().map_err(|e| e.to_string())?;
    let hub = hub_paths()?;
    save_profile(&hub.user_dir, &profile).map_err(|e| e.to_string())?;

    let scan = run_scan(&hub);
    let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
    let mut synced = Vec::new();
    for port in &scan.ports {
        let was_disabled = matches!(port.health, AttachmentHealth::Disabled { .. });
        let is_attached = !matches!(port.health, AttachmentHealth::NotAttached);
        let is_selected = profile
            .selected_port_ids
            .iter()
            .any(|id| id.eq_ignore_ascii_case(&port.id));
        if is_attached || is_selected {
            let sum = attach_port(&hub, port, &profile, &scan.hardware, dlss5, &scan.ports)
                .map_err(|e| e.to_string())?;
            if was_disabled {
                let _ = set_port_enabled(&hub, port, false);
            }
            synced.push(sum);
        }
    }
    if synced.is_empty() {
        return Err("No attached ports found to sync. Attach a port from Overview first.".into());
    }
    Ok(synced)
}

#[tauri::command]
fn cmd_diagnose_port(port_id: String) -> Result<PortDiagnostic, String> {
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let port = scan
        .ports
        .iter()
        .find(|p| p.id.eq_ignore_ascii_case(&port_id))
        .ok_or_else(|| format!("Port '{port_id}' not found."))?;
    Ok(diagnose_port(port))
}

#[tauri::command]
fn cmd_toggle_port(port_id: String, enabled: bool) -> Result<SystemScan, String> {
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let port = scan
        .ports
        .iter()
        .find(|p| p.id.eq_ignore_ascii_case(&port_id))
        .ok_or_else(|| format!("Port '{port_id}' not found."))?;
    set_port_enabled(&hub, port, enabled).map_err(|e| e.to_string())?;
    Ok(run_scan(&hub))
}

#[tauri::command]
fn cmd_repair_port(port_id: String) -> Result<AttachSummary, String> {
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let port = scan
        .ports
        .iter()
        .find(|p| p.id.eq_ignore_ascii_case(&port_id))
        .ok_or_else(|| format!("Port '{port_id}' not found."))?;
    let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
    repair_port(&hub, port, &scan.profile, &scan.hardware, dlss5, &scan.ports)
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn cmd_backup_port_saves(port_id: String) -> Result<Option<String>, String> {
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let port = scan
        .ports
        .iter()
        .find(|p| p.id.eq_ignore_ascii_case(&port_id))
        .ok_or_else(|| format!("Port '{port_id}' not found."))?;
    let res = backup_port_saves(&hub, port).map_err(|e| e.to_string())?;
    Ok(res.map(|p| p.to_string_lossy().to_string()))
}

#[tauri::command]
fn cmd_sync_saves(source_port_id: String, target_port_ids: Vec<String>) -> Result<SaveSyncSummary, String> {
    let hub = hub_paths()?;
    let ports = discover_all_ports(&hub);
    let src = ports
        .iter()
        .find(|p| p.id.eq_ignore_ascii_case(&source_port_id))
        .ok_or_else(|| format!("Source port '{source_port_id}' not found."))?;
    let targets: Vec<_> = ports
        .iter()
        .filter(|p| {
            p.id != src.id
                && target_port_ids
                    .iter()
                    .any(|tid| tid.eq_ignore_ascii_case(&p.id))
        })
        .cloned()
        .collect();
    if targets.is_empty() {
        return Err("Select at least one target port to sync saves into.".into());
    }
    sync_saves(&hub, src, &targets).map_err(|e| e.to_string())
}

#[tauri::command]
fn cmd_check_update() -> Result<UpdateCheckResult, String> {
    let hub = hub_paths()?;
    let cur = vicefix_core::installer::read_engine_manifest(&hub)
        .map(|m| m.version)
        .unwrap_or_else(|| display_version().to_string());
    Ok(check_for_update(&hub, &cur))
}

#[tauri::command]
fn cmd_apply_update(
    zip_url: String,
    zip_sha256: Option<String>,
    manifest_url: Option<String>,
    version: String,
) -> Result<String, String> {
    ensure_no_game_processes_running().map_err(|e| e.to_string())?;
    let verified_sha = resolve_verified_zip_sha(zip_sha256, manifest_url.as_deref())?;
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
    let m = apply_release_zip_update(
        &hub,
        &zip_url,
        Some(&verified_sha),
        &version,
        &scan.ports,
        &scan.profile,
        &scan.hardware,
        dlss5,
    )
    .map_err(|e| e.to_string())?;
    Ok(m.version)
}

#[tauri::command]
fn cmd_rollback() -> Result<String, String> {
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
    let m = rollback_engine(&hub, &scan.ports, &scan.profile, &scan.hardware, dlss5)
        .map_err(|e| e.to_string())?;
    Ok(m.version)
}

#[tauri::command]
fn cmd_uninstall(keep_user_data: bool) -> Result<UninstallSummary, String> {
    let hub = hub_paths()?;
    let ports = discover_all_ports(&hub);
    uninstall_all(&hub, &ports, keep_user_data, true).map_err(|e| e.to_string())
}

#[tauri::command]
fn cmd_launch_port(port_id: String) -> Result<(), String> {
    let hub = hub_paths()?;
    let scan = run_scan(&hub);
    let port = scan
        .ports
        .iter()
        .find(|p| p.id.eq_ignore_ascii_case(&port_id))
        .ok_or_else(|| format!("Port '{port_id}' not found."))?;
    let game_exe = scan.game.as_ref().map(|g| g.exe_path.as_path());
    let launch = build_launch_command(port, game_exe).map_err(|e| e.to_string())?;
    Command::new(&launch.exe)
        .args(&launch.args)
        .current_dir(&launch.cwd)
        .spawn()
        .map_err(|e| format!("Failed to launch {}: {e}", launch.exe.display()))?;
    Ok(())
}

#[tauri::command]
fn cmd_open_folder(path: String) -> Result<(), String> {
    let p = PathBuf::from(&path);
    let _ = std::fs::create_dir_all(&p);
    Command::new("explorer.exe")
        .arg(&p)
        .spawn()
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(target_os = "windows")]
fn apply_dark_titlebar(window: &tauri::WebviewWindow) {
    #[link(name = "dwmapi")]
    extern "system" {
        fn DwmSetWindowAttribute(
            hwnd: isize,
            dw_attribute: u32,
            pv_attribute: *const core::ffi::c_void,
            cb_attribute: u32,
        ) -> i32;
    }
    if let Ok(hwnd) = window.hwnd() {
        let h = hwnd.0 as isize;
        let dark: u32 = 1;
        let caption_bgr: u32 = 0x0011_0D0C; // #0c0d11
        let text_bgr: u32 = 0x00EE_F3F5; // #f5f3ee
        unsafe {
            let _ = DwmSetWindowAttribute(h, 20, (&dark as *const u32).cast(), 4);
            let _ = DwmSetWindowAttribute(h, 35, (&caption_bgr as *const u32).cast(), 4);
            let _ = DwmSetWindowAttribute(h, 36, (&text_bgr as *const u32).cast(), 4);
        }
    }
}

fn main() {
    // Support quiet Windows uninstall (`QuietUninstallString`: `"<exe>" --uninstall --quiet`)
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|a| a.eq_ignore_ascii_case("--uninstall"))
        && args.iter().any(|a| a.eq_ignore_ascii_case("--quiet"))
    {
        let keep_user = !args.iter().any(|a| a.eq_ignore_ascii_case("--purge-user"));
        if let Ok(hub) = hub_paths() {
            let ports = discover_all_ports(&hub);
            let _ = uninstall_all(&hub, &ports, keep_user, true);
        }
        return;
    }

    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .setup(|app| {
            #[cfg(target_os = "windows")]
            if let Some(win) = app.get_webview_window("main") {
                apply_dark_titlebar(&win);
            }
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            cmd_startup_mode,
            cmd_scan,
            cmd_verify_game,
            cmd_add_custom_port,
            cmd_install,
            cmd_sync_config,
            cmd_diagnose_port,
            cmd_toggle_port,
            cmd_repair_port,
            cmd_backup_port_saves,
            cmd_sync_saves,
            cmd_check_update,
            cmd_apply_update,
            cmd_rollback,
            cmd_uninstall,
            cmd_launch_port,
            cmd_open_folder,
        ])
        .run(tauri::generate_context!())
        .expect("error while running ViceFix Hub");
}
