#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::path::PathBuf;
use std::process::Command;

use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter};
use vicefix_core::config::{load_profile, save_profile, UserProfile};
use vicefix_core::deps::ensure_vise_cached;
use vicefix_core::game::{verify_game_dir, GameVerification};
use vicefix_core::installer::{
    attach_port, backup_port_saves, ensure_no_game_processes_running, install_canonical_hub_exe,
    register_windows_uninstall, repair_port, stage_engine_from_source, sync_saves, uninstall_all,
    AttachSummary, HubPaths, SaveSyncSummary, UninstallSummary, VICEFIX_VERSION,
};
use vicefix_core::ports::{build_launch_command, discover_ports, inspect_port, AttachmentHealth};
use vicefix_core::updater::{
    apply_release_zip_update, check_for_update, fetch_release_manifest, rollback_engine,
    UpdateCheckResult,
};
use vicefix_core::{scan_system, SystemScan};

#[derive(Debug, Clone, Serialize, Deserialize)]
struct StartupPayload {
    mode: String, // "setup" | "dashboard" | "uninstall"
    scan: SystemScan,
    local_source_detected: Option<String>,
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
    let la = local_appdata();
    let scan = scan_system(&hub, la.as_deref());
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
    })
}

#[tauri::command]
fn cmd_scan() -> Result<SystemScan, String> {
    let hub = hub_paths()?;
    let la = local_appdata();
    Ok(scan_system(&hub, la.as_deref()))
}

#[tauri::command]
fn cmd_verify_game(path: String) -> Result<GameVerification, String> {
    let hub = hub_paths()?;
    let ver = verify_game_dir(&PathBuf::from(&path));
    if ver.valid {
        let mut prof = load_profile(&hub.user_dir);
        prof.game_dir = Some(ver.game_dir.clone());
        let _ = save_profile(&hub.user_dir, &prof);
    }
    Ok(ver)
}

#[tauri::command]
fn cmd_add_custom_port(path: String) -> Result<SystemScan, String> {
    let hub = hub_paths()?;
    let p = PathBuf::from(&path);
    let Some(port) = inspect_port(&p) else {
        return Err("Selected folder does not appear to be a valid GTA VI PC port directory.".into());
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
    let la = local_appdata();
    Ok(scan_system(&hub, la.as_deref()))
}

#[tauri::command]
fn cmd_install(app: AppHandle, req: InstallRequest) -> Result<InstallResult, String> {
    ensure_no_game_processes_running().map_err(|e| e.to_string())?;
    let hub = hub_paths()?;
    let la = local_appdata();
    let total = 5usize;

    emit_progress(
        &app,
        1,
        total,
        "Preparing ViceFix Engine",
        "Staging files into %LOCALAPPDATA%\\ViceFix\\engine...",
    );
    let mut profile = req.profile;
    profile.selected_port_ids = req.port_ids.clone();
    save_profile(&hub.user_dir, &profile).map_err(|e| e.to_string())?;

    let scan_before = scan_system(&hub, la.as_deref());
    let manifest = if let Some(src) = find_local_source() {
        stage_engine_from_source(&hub, &src, VICEFIX_VERSION).map_err(|e| e.to_string())?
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
                return Err("No local ViceFix build folder found and GitHub Releases are not yet public. Build plugins locally or place engine/ beside ViceFixHub.exe.".into());
            }
        }
    };

    emit_progress(
        &app,
        2,
        total,
        "Checking VISE Runtime Dependency",
        "Verifying official VISE >= 1.2.0 runtime (reusing local cache or auto-fetching from letilav0/VISE)...",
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
    let la = local_appdata();
    save_profile(&hub.user_dir, &profile).map_err(|e| e.to_string())?;

    let scan = scan_system(&hub, la.as_deref());
    let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
    let mut synced = Vec::new();
    for port in &scan.ports {
        let is_attached = !matches!(port.health, AttachmentHealth::NotAttached);
        let is_selected = profile
            .selected_port_ids
            .iter()
            .any(|id| id.eq_ignore_ascii_case(&port.id));
        if is_attached || is_selected {
            let sum = attach_port(&hub, port, &profile, &scan.hardware, dlss5, &scan.ports)
                .map_err(|e| e.to_string())?;
            synced.push(sum);
        }
    }
    if synced.is_empty() {
        return Err("No attached ports found to sync. Attach a port from Overview first.".into());
    }
    Ok(synced)
}

#[tauri::command]
fn cmd_repair_port(port_id: String) -> Result<AttachSummary, String> {
    let hub = hub_paths()?;
    let la = local_appdata();
    let scan = scan_system(&hub, la.as_deref());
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
    let la = local_appdata();
    let scan = scan_system(&hub, la.as_deref());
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
    let la = local_appdata();
    let prof = load_profile(&hub.user_dir);
    let ports = discover_ports(la.as_deref(), &prof.custom_port_dirs);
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
        .unwrap_or_else(|| VICEFIX_VERSION.to_string());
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
    let la = local_appdata();
    let scan = scan_system(&hub, la.as_deref());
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
    let la = local_appdata();
    let scan = scan_system(&hub, la.as_deref());
    let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
    let m = rollback_engine(&hub, &scan.ports, &scan.profile, &scan.hardware, dlss5)
        .map_err(|e| e.to_string())?;
    Ok(m.version)
}

#[tauri::command]
fn cmd_uninstall(keep_user_data: bool) -> Result<UninstallSummary, String> {
    let hub = hub_paths()?;
    let la = local_appdata();
    let prof = load_profile(&hub.user_dir);
    let ports = discover_ports(la.as_deref(), &prof.custom_port_dirs);
    uninstall_all(&hub, &ports, keep_user_data, true).map_err(|e| e.to_string())
}

#[tauri::command]
fn cmd_launch_port(port_id: String) -> Result<(), String> {
    let hub = hub_paths()?;
    let la = local_appdata();
    let scan = scan_system(&hub, la.as_deref());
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

fn main() {
    // Support quiet Windows uninstall (`QuietUninstallString`: `"<exe>" --uninstall --quiet`)
    let args: Vec<String> = std::env::args().collect();
    if args.iter().any(|a| a.eq_ignore_ascii_case("--uninstall"))
        && args.iter().any(|a| a.eq_ignore_ascii_case("--quiet"))
    {
        let keep_user = !args.iter().any(|a| a.eq_ignore_ascii_case("--purge-user"));
        if let Ok(hub) = hub_paths() {
            let la = local_appdata();
            let prof = load_profile(&hub.user_dir);
            let ports = discover_ports(la.as_deref(), &prof.custom_port_dirs);
            let _ = uninstall_all(&hub, &ports, keep_user, true);
        }
        return;
    }

    tauri::Builder::default()
        .plugin(tauri_plugin_dialog::init())
        .invoke_handler(tauri::generate_handler![
            cmd_startup_mode,
            cmd_scan,
            cmd_verify_game,
            cmd_add_custom_port,
            cmd_install,
            cmd_sync_config,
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
