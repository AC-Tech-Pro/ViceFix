#![cfg_attr(not(debug_assertions), windows_subsystem = "windows")]

use std::path::PathBuf;
use std::process::Command;
#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

use serde::{Deserialize, Serialize};
use tauri::{AppHandle, Emitter, Manager};
use vicefix_core::config::{load_profile, save_profile, UserProfile};
use vicefix_core::deps::ensure_vise_cached;
use vicefix_core::game::{verify_game_dir, GameVerification};
use vicefix_core::installer::{
    attach_port, backup_port_saves, create_viceplus_shortcuts, ensure_no_game_processes_running,
    install_canonical_hub_exe, register_windows_uninstall, repair_port, set_port_enabled,
    stage_engine_from_source, stage_engine_from_zip_bytes, sync_saves, uninstall_all,
    AttachSummary, HubPaths, SaveSyncSummary, UninstallSummary, VICEFIX_VERSION,
};
use vicefix_core::ports::{
    build_launch_command, diagnose_port, discover_ports_with_search_roots, is_cnf_runner_exe,
    discover_vodka_family_dirs, inspect_port, AttachmentHealth, PortDiagnostic,
};
use vicefix_core::updater::{
    apply_release_zip_update, check_for_update, fetch_release_manifest, rollback_engine,
    UpdateCheckResult,
};
use vicefix_core::{scan_system_with_roots, SystemScan};

static EMBEDDED_PAYLOAD: &[u8] = include!(concat!(env!("OUT_DIR"), "/payload.rs"));

fn display_version() -> &'static str {
    option_env!("VICEFIX_DISPLAY_VERSION").unwrap_or(VICEFIX_VERSION)
}

#[derive(Debug, Clone, Serialize, Deserialize)]
struct StartupPayload {
    mode: String, // "setup" | "dashboard" | "uninstall"
    scan: SystemScan,
    local_source_detected: Option<String>,
    has_embedded_payload: bool,
    bundled_update: bool,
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
    for drive in ["C", "D", "E", "F", "G", "H", "A"] {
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

/// Scans Desktop & Start Menu `.lnk` shortcuts for GTA VI runner folders (zero-effort discovery
/// even if a beginner extracted LMB / Vodka / VIctory into a custom drive or nested directory).
fn discover_shortcut_target_dirs() -> Vec<PathBuf> {
    let mut lnk_dirs = Vec::new();
    if let Ok(up) = std::env::var("USERPROFILE") {
        lnk_dirs.push(PathBuf::from(&up).join("Desktop"));
    }
    if let Some(app) = roaming_appdata() {
        lnk_dirs.push(
            app.join("Microsoft")
                .join("Windows")
                .join("Start Menu")
                .join("Programs"),
        );
    }
    let mut found = Vec::new();
    for dir in lnk_dirs {
        let Ok(rd) = std::fs::read_dir(&dir) else { continue };
        for ent in rd.filter_map(|e| e.ok()) {
            let p = ent.path();
            let lo = ent.file_name().to_string_lossy().to_lowercase();
            if !lo.ends_with(".lnk") {
                continue;
            }
            if !["gta", "larp", "lmb", "vodka", "tequila", "victory", "cnf", "darner", "vice"]
                .iter()
                .any(|k| lo.contains(k))
            {
                continue;
            }
            if let Ok(bytes) = std::fs::read(&p) {
                // Extract ASCII & UTF-16LE Windows drive paths (`X:\...\*.exe`) cleanly from .lnk binary
                let mut candidates = Vec::new();
                // ASCII scan
                let mut i = 0;
                while i + 6 < bytes.len() {
                    if bytes[i].is_ascii_alphabetic() && bytes[i + 1] == b':' && bytes[i + 2] == b'\\' {
                        let start = i;
                        let mut end = i + 3;
                        while end < bytes.len() && bytes[end] >= 0x20 && bytes[end] < 0x7F {
                            end += 1;
                        }
                        if let Ok(s) = std::str::from_utf8(&bytes[start..end]) {
                            if s.to_lowercase().ends_with(".exe") {
                                candidates.push(PathBuf::from(s));
                            }
                        }
                        i = end;
                    } else {
                        i += 1;
                    }
                }
                // UTF-16LE scan
                if bytes.len() >= 12 {
                    let u16s: Vec<u16> = bytes
                        .chunks_exact(2)
                        .map(|c| u16::from_le_bytes([c[0], c[1]]))
                        .collect();
                    let mut j = 0;
                    while j + 6 < u16s.len() {
                        if u16s[j] < 128
                            && (u16s[j] as u8).is_ascii_alphabetic()
                            && u16s[j + 1] == b':' as u16
                            && u16s[j + 2] == b'\\' as u16
                        {
                            let start = j;
                            let mut end = j + 3;
                            while end < u16s.len() && u16s[end] >= 0x20 && u16s[end] != 0 {
                                end += 1;
                            }
                            let s = String::from_utf16_lossy(&u16s[start..end]);
                            if s.to_lowercase().ends_with(".exe") {
                                candidates.push(PathBuf::from(s));
                            }
                            j = end;
                        } else {
                            j += 1;
                        }
                    }
                }
                for exe in candidates {
                    if let Some(parent) = exe.parent() {
                        if parent.is_dir() {
                            found.push(parent.to_path_buf());
                            if parent
                                .file_name()
                                .map(|n| n.to_string_lossy().eq_ignore_ascii_case("bin"))
                                .unwrap_or(false)
                            {
                                if let Some(grand) = parent.parent() {
                                    found.push(grand.to_path_buf());
                                }
                            }
                        }
                    }
                }
            }
        }
    }
    found
}

fn discover_all_ports(hub: &HubPaths) -> Vec<vicefix_core::ports::DiscoveredPort> {
    let la = local_appdata();
    let prof = load_profile(&hub.user_dir);
    let mut custom = prof.custom_port_dirs.clone();
    custom.extend(discover_vodka_family_dirs(roaming_appdata().as_deref()));
    custom.extend(discover_shortcut_target_dirs());
    discover_ports_with_search_roots(la.as_deref(), &custom, &extra_portable_roots())
}

fn run_scan(hub: &HubPaths) -> SystemScan {
    let la = local_appdata();
    let extras = extra_portable_roots();
    let mut scan = scan_system_with_roots(hub, la.as_deref(), &extras);
    // Merge VODKA / Tequila config folders and Desktop/Start Menu shortcut targets
    let mut extra_dirs = discover_vodka_family_dirs(roaming_appdata().as_deref());
    extra_dirs.extend(discover_shortcut_target_dirs());
    if !extra_dirs.is_empty() {
        let mut seen: std::collections::HashSet<String> = scan
            .ports
            .iter()
            .map(|p| p.bin_dir.to_string_lossy().to_lowercase())
            .collect();
        for vd in extra_dirs {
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

    let bundled_update = !EMBEDDED_PAYLOAD.is_empty()
        && vicefix_core::installer::bundled_update_available(
            display_version(), scan.engine_version.as_deref(), &scan.ports,
        );
    let mode = if args.iter().any(|a| a.eq_ignore_ascii_case("--uninstall")) {
        "uninstall".to_string()
    } else if bundled_update || scan.engine_staged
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
        bundled_update,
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
            return Err("That is the original GTA VI Game folder. Select the folder where you normally launch GTA VI from (for example larp-more-better, vodka, or victory).".into());
        }
        return Err("No GTA VI launch file (larp.exe, vodka.exe, victory.exe, or larp-launcher.exe) was found in that folder.".into());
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
async fn cmd_install_bundled_update() -> Result<SystemScan, String> {
    tauri::async_runtime::spawn_blocking(|| {
        let hub = hub_paths()?;
        let scan = run_scan(&hub);
        let exe = std::env::current_exe().map_err(|e| e.to_string())?;
        let canonical = vicefix_core::installer::upgrade_installed_ports(
            &hub, display_version(), EMBEDDED_PAYLOAD, &scan, &exe,
        ).map_err(|e| e.to_string())?;
        register_windows_uninstall(&canonical, display_version()).map_err(|e| e.to_string())?;
        let _ = create_viceplus_shortcuts(&canonical);
        Ok(run_scan(&hub))
    })
    .await
    .map_err(|e| format!("Update task failed: {e}"))?
}

#[tauri::command]
async fn cmd_install(app: AppHandle, req: InstallRequest) -> Result<InstallResult, String> {
    tauri::async_runtime::spawn_blocking(move || cmd_install_sync(app, req))
        .await
        .map_err(|e| format!("Install task failed: {e}"))?
}

fn cmd_install_sync(app: AppHandle, req: InstallRequest) -> Result<InstallResult, String> {
    ensure_no_game_processes_running().map_err(|e| e.to_string())?;
    let hub = hub_paths()?;
    let total = 5usize;

    emit_progress(
        &app,
        1,
        total,
        "Preparing VicePlus",
        "Unpacking files...",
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
                return Err("No bundled or local VicePlus payload was found. Download the official VicePlusSetup.exe release.".into());
            }
        }
    };

    emit_progress(
        &app,
        2,
        total,
        "Checking Compatibility",
        "Verifying GTA VI mod runtime...",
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
        "Installing into GTA VI",
        "Backing up your saves and installing VicePlus...",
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
        "Finishing Setup",
        "Saving your setup...",
    );
    if let Ok(exe) = std::env::current_exe() {
        let canonical = install_canonical_hub_exe(&hub, &exe).unwrap_or(exe);
        let _ = register_windows_uninstall(&canonical, &manifest.version);
        let _ = create_viceplus_shortcuts(&canonical);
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
    let summary = repair_port(&hub, port, &scan.profile, &scan.hardware, dlss5, &scan.ports)
        .map_err(|e| e.to_string())?;
    let canonical = hub.root.join("VicePlusHub.exe");
    if canonical.is_file() {
        let _ = create_viceplus_shortcuts(&canonical);
    }
    Ok(summary)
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
        .ok_or_else(|| format!("GTA VI installation '{port_id}' not found."))?;
    let game_exe = scan.game.as_ref().map(|g| g.exe_path.as_path());
    let launch = build_launch_command(port, game_exe).map_err(|e| e.to_string())?;
    let mut cmd = Command::new(&launch.exe);
    cmd.args(&launch.args).current_dir(&launch.cwd);
    // CRITICAL: Never leak ViceFixHub's locked WEBVIEW2_USER_DATA_FOLDER to GTA VI / vicefix_phone_host.exe
    // (sharing a locked WebView2 data folder causes 0x8007139F ERROR_INVALID_STATE in the in-game 3D phone!).
    cmd.env_remove("WEBVIEW2_USER_DATA_FOLDER");
    // Pass standard LMB runtime paths so DLSS / Ray Reconstruction / Frame Gen / FSR / Streamline load cleanly
    cmd.env("LARP_DATA_DIR", &port.root_dir.join("data"));
    cmd.env("LARP_SDL_PATH", &port.bin_dir);
    for (var, sub) in [
        ("LARP_DLSS_PATH", "dlss"),
        ("LARP_FSR_PATH", "fsr"),
        ("LARP_STREAMLINE_DIR", "streamline"),
    ] {
        let p = port.bin_dir.join(sub);
        if p.is_dir() {
            cmd.env(var, p);
        }
    }
    if let Some(gdir) = game_exe.and_then(|p| p.parent()) {
        cmd.env("LARP_GAME_DIR", gdir);
    }
    if is_cnf_runner_exe(&launch.exe) {
        // Same log folder as CNF's own `launch.cmd`.
        cmd.env("CNF_LOG_DIR", port.root_dir.join("logs"));
    }
    #[cfg(target_os = "windows")]
    {
        // CREATE_NO_WINDOW prevents a stray black console window when launching `bin\larp.exe` directly into GTA VI!
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        cmd.creation_flags(CREATE_NO_WINDOW);
    }
    cmd.spawn()
        .map_err(|e| format!("Could not start GTA VI ({}): {e}", launch.exe.display()))?;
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

    // Keep WebView2 user data cleanly inside %LOCALAPPDATA%\VicePlus\webview so double-clicking
    // VicePlusSetup.exe from Downloads or Desktop never leaves a stray `.WebView2` folder beside it.
    if std::env::var_os("WEBVIEW2_USER_DATA_FOLDER").is_none() {
        if let Ok(hub) = hub_paths() {
            let wv = hub.root.join("webview");
            let _ = std::fs::create_dir_all(&wv);
            unsafe {
                std::env::set_var("WEBVIEW2_USER_DATA_FOLDER", &wv);
            }
        }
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
            cmd_install_bundled_update,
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
        .expect("error while running VicePlus Hub");
}
