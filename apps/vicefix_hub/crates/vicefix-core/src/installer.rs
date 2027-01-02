use std::collections::{BTreeMap, HashMap, HashSet};
use std::ffi::OsStr;
use std::fs::{self, File};
use std::io::{Read, Write};
use std::os::windows::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use chrono::Utc;
use serde::{Deserialize, Serialize};
use walkdir::WalkDir;
use windows::core::{Interface, GUID, PCWSTR};
use windows::Win32::Foundation::{CloseHandle, RPC_E_CHANGED_MODE};
use windows::Win32::System::Com::{
    CoCreateInstance, CoInitializeEx, CoTaskMemFree, CoUninitialize, IPersistFile,
    CLSCTX_INPROC_SERVER, COINIT_APARTMENTTHREADED,
};
use windows::Win32::System::Diagnostics::ToolHelp::{
    CreateToolhelp32Snapshot, Process32FirstW, Process32NextW, PROCESSENTRY32W, TH32CS_SNAPPROCESS,
};
use windows::Win32::System::Registry::{
    RegCloseKey, RegCreateKeyExW, RegDeleteTreeW, RegSetValueExW, HKEY, HKEY_CURRENT_USER,
    KEY_WRITE, REG_DWORD, REG_OPTION_NON_VOLATILE, REG_SZ,
};
use windows::Win32::UI::Shell::{
    FOLDERID_Desktop, FOLDERID_Programs, IShellLinkW, SHGetKnownFolderPath, ShellLink,
    KNOWN_FOLDER_FLAG,
};
use zip::write::SimpleFileOptions;

use crate::config::{
    apply_plugin_configs, compute_settings_ini_overrides, mirror_port_settings_baseline,
    patch_ini_preserving_comments, save_profile, GraphicsPreset, UserProfile,
};
use crate::deps::ensure_vise_cached;
use crate::error::{io_err, Result, ViceFixError};
use crate::game::{sha256_file, DLSS5_FP16_SHA256};
use crate::hardware::HardwareProfile;
use crate::modules::is_path_enabled;
use crate::ports::{
    inspect_port, inspect_port_health, is_cnf_runner_exe, read_game_dir_from_port,
    AttachmentHealth, DiscoveredPort, ModifiedEntry, PortReceipt, ReceiptEntry, DISABLED_XINPUT_FILENAME,
};

pub const VICEFIX_VERSION: &str = env!("CARGO_PKG_VERSION");
const UNINSTALL_REG_SUBKEY: &str = "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\VicePlus";
const LEGACY_UNINSTALL_REG_SUBKEY: &str = "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\ViceFix";
const COEXISTENCE_SUNSHINE_PATCH_REL: &str = "_coexistence/sunshine-patch.html";

/// Running game/port processes that lock `.asi`/`.exe` files inside `<port>\bin\` and `engine/`.
pub const GAME_LOCK_PROCESSES: &[&str] = &[
    "larp.exe",
    "larp-launcher.exe",
    "larp-znver5.exe",
    "larp-alderlake.exe",
    "larp-more-better.exe",
    "native-vi.exe",
    "vodka-continued.exe",
    "vodka.exe",
    "tequila.exe",
    "victory.exe",
    "revictory.exe",
    "nvictory.exe",
    "cnf.exe",
    "darner.exe",
    "darner-native.exe",
    "clancy.exe",
    "wingvin.exe",
    "hustler.exe",
    "recomp.exe",
    "gtavi.exe",
    "vicefix_phone_host.exe",
    "game_scarlett_master.exe",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HubPaths {
    pub root: PathBuf,
    pub engine_dir: PathBuf,
    pub deps_vise_dir: PathBuf,
    pub user_dir: PathBuf,
    pub backups_dir: PathBuf,
    pub saves_backups_dir: PathBuf,
    pub port_backups_dir: PathBuf,
    pub rollback_dir: PathBuf,
}

impl HubPaths {
    pub fn from_root(root: PathBuf) -> Self {
        let backups_dir = root.join("backups");
        Self {
            engine_dir: root.join("engine"),
            deps_vise_dir: root.join("deps").join("vise"),
            user_dir: root.join("user"),
            saves_backups_dir: backups_dir.join("pre-install-saves"),
            port_backups_dir: backups_dir.join("ports"),
            backups_dir,
            rollback_dir: root.join("rollback"),
            root,
        }
    }

    pub fn default_windows() -> Result<Self> {
        let la = std::env::var("LOCALAPPDATA")
            .map(PathBuf::from)
            .map_err(|_| ViceFixError::Other("LOCALAPPDATA environment variable not set".into()))?;
        let vp = la.join("VicePlus");
        let legacy = la.join("ViceFix");
        // Seamless one-time migration of user profile & save backups from legacy %LOCALAPPDATA%\ViceFix
        if !vp.join("user").is_dir() && legacy.join("user").is_dir() {
            let _ = copy_tree_filtered(&legacy.join("user"), &vp.join("user"), &|_| true);
            if legacy.join("backups").is_dir() && !vp.join("backups").is_dir() {
                let _ = copy_tree_filtered(&legacy.join("backups"), &vp.join("backups"), &|_| true);
            }
            if legacy.join("graphics_baseline.ini").is_file() && !vp.join("graphics_baseline.ini").is_file() {
                let _ = copy_file_mkparent(&legacy.join("graphics_baseline.ini"), &vp.join("graphics_baseline.ini"));
            }
        }
        Ok(Self::from_root(vp))
    }

    pub fn ensure_dirs(&self) -> Result<()> {
        for d in [
            &self.root,
            &self.engine_dir,
            &self.deps_vise_dir,
            &self.user_dir,
            &self.saves_backups_dir,
            &self.port_backups_dir,
            &self.rollback_dir,
        ] {
            fs::create_dir_all(d).map_err(|e| io_err(d, e))?;
        }
        Ok(())
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct EngineManifest {
    pub schema: u32,
    pub version: String,
    pub staged_at_utc: String,
    pub files: BTreeMap<String, ManifestFile>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ManifestFile {
    pub sha256: String,
    pub size: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct AttachSummary {
    pub port_id: String,
    pub created_count: usize,
    pub modified_count: usize,
    pub hardlinked_count: usize,
    pub copied_count: usize,
    pub save_backup_zip: Option<PathBuf>,
    pub dlss5_staged: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UninstallSummary {
    pub ports_cleaned: Vec<String>,
    pub removed_files: usize,
    pub restored_files: usize,
    pub user_data_preserved: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct SaveSyncSummary {
    pub source_port: String,
    pub synced_targets: Vec<String>,
    pub files_copied: usize,
    pub backups_created: Vec<PathBuf>,
}

/// Checks a list of running process image names against `GAME_LOCK_PROCESSES`, returning a clear
/// user-friendly `ViceFixError::GameRunning` error if any GTA VI / PC port process is active.
pub fn check_process_names_locked(running_names: &[String]) -> Result<()> {
    let mut found: Vec<String> = Vec::new();
    for name in running_names {
        let lo = name.to_lowercase();
        if GAME_LOCK_PROCESSES.iter().any(|&p| p == lo) && !found.iter().any(|f| f.eq_ignore_ascii_case(name)) {
            found.push(name.clone());
        }
    }
    if !found.is_empty() {
        found.sort();
        return Err(ViceFixError::GameRunning(found.join(", ")));
    }
    Ok(())
}

/// Enumerates currently running Windows processes and returns any active GTA VI / port lock holders.
pub fn find_running_game_processes() -> Vec<String> {
    let mut running = Vec::new();
    unsafe {
        let Ok(snap) = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0) else {
            return running;
        };
        let mut pe = PROCESSENTRY32W {
            dwSize: std::mem::size_of::<PROCESSENTRY32W>() as u32,
            ..Default::default()
        };
        if Process32FirstW(snap, &mut pe).is_ok() {
            loop {
                let end = pe
                    .szExeFile
                    .iter()
                    .position(|&c| c == 0)
                    .unwrap_or(pe.szExeFile.len());
                let name = String::from_utf16_lossy(&pe.szExeFile[..end]);
                if GAME_LOCK_PROCESSES.iter().any(|&p| p.eq_ignore_ascii_case(&name))
                    && !running.iter().any(|r: &String| r.eq_ignore_ascii_case(&name))
                {
                    running.push(name);
                }
                if Process32NextW(snap, &mut pe).is_err() {
                    break;
                }
            }
        }
        let _ = CloseHandle(snap);
    }
    running
}

/// Refuses file mutations when GTA VI or any PC port runner is active (`PH-25`).
/// If only our own orphaned `vicefix_phone_host.exe` remains after the game exited, closes it automatically
/// so users are never stuck seeing a mysterious helper-process error!
pub fn ensure_no_game_processes_running() -> Result<()> {
    let mut running = find_running_game_processes();
    let only_phone_host = !running.is_empty()
        && running
            .iter()
            .all(|n| n.eq_ignore_ascii_case("vicefix_phone_host.exe"));
    if only_phone_host {
        #[cfg(target_os = "windows")]
        {
            use std::os::windows::process::CommandExt;
            const CREATE_NO_WINDOW: u32 = 0x0800_0000;
            let _ = std::process::Command::new("taskkill")
                .args(["/F", "/IM", "vicefix_phone_host.exe"])
                .creation_flags(CREATE_NO_WINDOW)
                .output();
            std::thread::sleep(std::time::Duration::from_millis(250));
        }
        running = find_running_game_processes();
    }
    check_process_names_locked(&running)
}

/// Self-copies `VicePlusHub.exe` into `%LOCALAPPDATA%\VicePlus\VicePlusHub.exe` so Windows
/// `HKCU\...\Uninstall\VicePlus` remains valid even after deleting the installer from `Downloads\`.
pub fn install_canonical_hub_exe(hub: &HubPaths, current_exe: &Path) -> Result<PathBuf> {
    hub.ensure_dirs()?;
    let canonical = hub.root.join("VicePlusHub.exe");
    let same = current_exe
        .to_string_lossy()
        .eq_ignore_ascii_case(&canonical.to_string_lossy());
    if !same && current_exe.is_file() {
        fs::copy(current_exe, &canonical).map_err(|e| io_err(&canonical, e))?;
    }
    Ok(canonical)
}

/// Hardlinks `src -> dst` (zero disk duplication, instant sync, no UAC on same NTFS volume),
/// automatically falling back to byte-copy across different volumes or filesystems.
/// Returns `Ok(true)` if hardlinked, `Ok(false)` if copied.
pub fn link_or_copy(src: &Path, dst: &Path) -> Result<bool> {
    if let Some(parent) = dst.parent() {
        fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
    }
    if dst.exists() {
        let _ = fs::remove_file(dst);
    }
    if fs::hard_link(src, dst).is_ok() {
        return Ok(true);
    }
    fs::copy(src, dst).map_err(|e| io_err(dst, e))?;
    Ok(false)
}

/// Stages a ViceFix engine payload into `%LOCALAPPDATA%\ViceFix\engine\` from either:
///   - A local ViceFix repository checkout (`build/plugins/`, `src/scripts/`, `src/phone/apps/`, `src/assets/`, `src/configs/`, optional `build/casino_stream/`)
///   - Or a pre-structured release directory (`plugins/`, `scripts/`, `mods/`, `_coexistence/`).
pub fn stage_engine_from_source(hub: &HubPaths, source_dir: &Path, version: &str) -> Result<EngineManifest> {
    ensure_no_game_processes_running()?;
    hub.ensure_dirs()?;

    // Stage into a fresh temp folder first so an I/O error never leaves engine/ half-deleted
    let tmp_stage = hub.root.join("_engine_staging_tmp");
    if tmp_stage.exists() {
        fs::remove_dir_all(&tmp_stage).map_err(|e| io_err(&tmp_stage, e))?;
    }
    fs::create_dir_all(&tmp_stage).map_err(|e| io_err(&tmp_stage, e))?;

    let is_repo_layout = source_dir.join("src").join("scripts").is_dir();
    if is_repo_layout {
        // 1. Compiled plugins (.asi + vicefix_phone_host.exe)
        let built_plugins = source_dir.join("build").join("plugins");
        if built_plugins.is_dir() {
            for ent in fs::read_dir(&built_plugins).map_err(|e| io_err(&built_plugins, e))? {
                let Ok(ent) = ent else { continue };
                let p = ent.path();
                let ext = p.extension().and_then(|s| s.to_str()).unwrap_or("").to_lowercase();
                if p.is_file() && (ext == "asi" || ext == "exe") {
                    let dst = tmp_stage.join("plugins").join(ent.file_name());
                    copy_file_mkparent(&p, &dst)?;
                }
            }
        }

        // 2. Default INI & JSON configs + 12-language external i18n packs
        let cfg_dir = source_dir.join("src").join("configs");
        if cfg_dir.is_dir() {
            for ent in fs::read_dir(&cfg_dir).map_err(|e| io_err(&cfg_dir, e))? {
                let Ok(ent) = ent else { continue };
                let p = ent.path();
                let ext = p.extension().and_then(|s| s.to_str()).unwrap_or("").to_lowercase();
                if p.is_file() && (ext == "ini" || ext == "json") {
                    let dst = tmp_stage.join("plugins").join(ent.file_name());
                    copy_file_mkparent(&p, &dst)?;
                }
            }
            let i18n_src = cfg_dir.join("i18n");
            if i18n_src.is_dir() {
                copy_tree_filtered(&i18n_src, &tmp_stage.join("plugins").join("i18n"), &|p| {
                    p.extension().and_then(|s| s.to_str()) == Some("json")
                })?;
            }
        }

        // 3. Luau scripts & shared libs
        copy_tree_filtered(
            &source_dir.join("src").join("scripts"),
            &tmp_stage.join("scripts"),
            &|p| p.extension().and_then(|s| s.to_str()) == Some("luau"),
        )?;

        // 4. Custom icons & studio voices
        let icons_src = source_dir.join("src").join("assets").join("icons");
        if icons_src.is_dir() {
            copy_tree_filtered(&icons_src, &tmp_stage.join("scripts").join("leonida_icons"), &|_| true)?;
        }
        let voices_src = source_dir.join("src").join("assets").join("voices");
        if voices_src.is_dir() {
            copy_tree_filtered(&voices_src, &tmp_stage.join("scripts").join("leonida_voices"), &|_| true)?;
        }

        // 5. Exact 5 standalone 1:1 Sunshine-grammar 3D Phone Apps (`sunshine`, `leonida-realty`, `leonida-motors`, `leonida-marine`, `leonida-aviation`)
        for app in ["sunshine", "leonida-realty", "leonida-motors", "leonida-marine", "leonida-aviation"] {
            let src_app = source_dir.join("src").join("phone").join("apps").join(app);
            if src_app.is_dir() {
                let dst_app = tmp_stage
                    .join("scripts")
                    .join("real_garages_phone")
                    .join("apps")
                    .join(app);
                copy_tree_filtered(&src_app, &dst_app, &|_| true)?;
            }
        }

        // 5b. Stage Real Garages VI coexistence Sunshine patch (`_coexistence/sunshine-patch.html`) (`PH-08`)
        let patch_html = source_dir
            .join("src")
            .join("phone")
            .join("apps")
            .join("sunshine-patch")
            .join("index.html");
        if patch_html.is_file() {
            let dst_patch = tmp_stage.join(COEXISTENCE_SUNSHINE_PATCH_REL.replace('/', "\\"));
            copy_file_mkparent(&patch_html, &dst_patch)?;
        }

        // 6. Optional compiled Vice City Casino & Skateboard 3D stream assets (stream/ + textures/ only, never _work/)
        let cas_src = source_dir.join("build").join("casino_stream");
        if cas_src.join("stream").is_dir() {
            copy_tree_filtered(&cas_src.join("stream"), &tmp_stage.join("mods").join("stream"), &|_| true)?;
        }
        if cas_src.join("textures").is_dir() {
            copy_tree_filtered(&cas_src.join("textures"), &tmp_stage.join("mods").join("textures"), &|_| true)?;
        }
        let board_src = source_dir.join("build").join("board_stream");
        if board_src.join("stream").is_dir() {
            copy_tree_filtered(&board_src.join("stream"), &tmp_stage.join("mods").join("stream"), &|_| true)?;
        }
        if board_src.join("textures").is_dir() {
            copy_tree_filtered(&board_src.join("textures"), &tmp_stage.join("mods").join("textures"), &|_| true)?;
        }
        let office_src = source_dir.join("build").join("office_stream");
        if office_src.join("stream").is_dir() {
            copy_tree_filtered(&office_src.join("stream"), &tmp_stage.join("mods").join("stream"), &|_| true)?;
        }
        if office_src.join("textures").is_dir() {
            copy_tree_filtered(&office_src.join("textures"), &tmp_stage.join("mods").join("textures"), &|_| true)?;
        }
    } else {
        // Pre-structured engine bundle directory (`plugins/`, `scripts/`, `mods/`, `_coexistence/`)
        copy_tree_filtered(source_dir, &tmp_stage, &|p| {
            p.file_name().and_then(|s| s.to_str()) != Some("manifest.json")
        })?;
    }

    let manifest = build_and_write_engine_manifest(&tmp_stage, version)?;

    if hub.engine_dir.exists() {
        fs::remove_dir_all(&hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;
    }
    fs::rename(&tmp_stage, &hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;

    Ok(manifest)
}

/// Returns true if a relative path inside the combined offline preview archive belongs to the
/// pinned VISE 1.2.0 runtime (`deps/vise/`) rather than ViceFix's own engine (`engine/`).
fn is_embedded_vise_runtime_path(rel: &str) -> bool {
    let lo = rel.to_lowercase();
    if matches!(
        lo.as_str(),
        "xinput1_4.dll"
            | "vise_core.dll"
            | "vicehook.dll"
            | "vise-bundle.json"
            | "vise.ini"
            | "plugins/vise-luau.asi"
            | "plugins/vise-vfs.asi"
            | "plugins/vise-menu.asi"
            | "plugins/vise-textures.asi"
            | "plugins/vise-mnk.asi"
            | "plugins/vise_table_merge.dll"
    ) {
        return true;
    }
    if lo.starts_with("profiles/") || lo.starts_with("plugins/locales/") {
        return true;
    }
    if lo.starts_with("scripts/lib/") && (lo.ends_with(".luau") || lo.ends_with(".png")) {
        let file_name = lo.rsplit('/').next().unwrap_or("");
        if !file_name.starts_with("leonida_") {
            return true;
        }
    }
    if lo.starts_with("licenses/") && !lo.starts_with("licenses/vicefix/") {
        return true;
    }
    false
}

/// Stages BOTH the ViceFix engine (`engine/`) AND the pinned offline VISE 1.2.0 runtime (`deps/vise/`)
/// directly from an embedded ZIP byte slice (e.g., `build/preview.zip` compiled into `ViceFixHub.exe`).
/// 100% offline — requires zero network downloads or external repositories.
pub fn stage_engine_from_zip_bytes(
    hub: &HubPaths,
    zip_bytes: &[u8],
    version: &str,
) -> Result<EngineManifest> {
    ensure_no_game_processes_running()?;
    hub.ensure_dirs()?;
    if zip_bytes.is_empty() {
        return Err(ViceFixError::Other("Embedded VicePlus payload is empty.".into()));
    }

    let tmp_engine = hub.root.join("_engine_zip_tmp");
    let tmp_vise = hub.root.join("_vise_zip_tmp");
    for d in [&tmp_engine, &tmp_vise] {
        if d.exists() {
            fs::remove_dir_all(d).map_err(|e| io_err(d, e))?;
        }
        fs::create_dir_all(d).map_err(|e| io_err(d, e))?;
    }

    let cursor = std::io::Cursor::new(zip_bytes);
    let mut archive = zip::ZipArchive::new(cursor)?;
    let mut vise_count = 0usize;

    for i in 0..archive.len() {
        let mut entry = archive.by_index(i)?;
        if entry.is_dir() {
            continue;
        }
        let raw_name = entry.name()?.replace('\\', "/");
        if raw_name.is_empty()
            || raw_name.contains("..")
            || raw_name.contains(':')
            || raw_name == "manifest.json"
        {
            continue;
        }
        let mut data = Vec::new();
        entry
            .read_to_end(&mut data)
            .map_err(|e| io_err(Path::new(&raw_name), e))?;

        let dst_root = if is_embedded_vise_runtime_path(&raw_name) {
            vise_count += 1;
            &tmp_vise
        } else {
            &tmp_engine
        };
        let dst = dst_root.join(raw_name.replace('/', "\\"));
        if let Some(parent) = dst.parent() {
            fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
        }
        fs::write(&dst, &data).map_err(|e| io_err(&dst, e))?;
    }

    let manifest = build_and_write_engine_manifest(&tmp_engine, version)?;

    if vise_count >= 5 {
        if hub.deps_vise_dir.exists() {
            fs::remove_dir_all(&hub.deps_vise_dir).map_err(|e| io_err(&hub.deps_vise_dir, e))?;
        }
        if let Some(p) = hub.deps_vise_dir.parent() {
            fs::create_dir_all(p).map_err(|e| io_err(p, e))?;
        }
        fs::rename(&tmp_vise, &hub.deps_vise_dir).map_err(|e| io_err(&hub.deps_vise_dir, e))?;
    } else {
        let _ = fs::remove_dir_all(&tmp_vise);
    }

    if hub.engine_dir.exists() {
        fs::remove_dir_all(&hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;
    }
    fs::rename(&tmp_engine, &hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;

    Ok(manifest)
}

fn parse_semver_triple(v: &str) -> Option<(u32, u32, u32)> {
    let nums: Vec<u32> = v
        .trim()
        .trim_start_matches('v')
        .split('.')
        .take(3)
        .filter_map(|p| {
            let digits: String = p.chars().take_while(|c| c.is_ascii_digit()).collect();
            digits.parse::<u32>().ok()
        })
        .collect();
    if nums.is_empty() {
        return None;
    }
    Some((
        *nums.first().unwrap_or(&0),
        *nums.get(1).unwrap_or(&0),
        *nums.get(2).unwrap_or(&0),
    ))
}

fn vise_version_meets_minimum(ver: Option<&str>) -> bool {
    let Some(v) = ver else {
        return true;
    };
    let Some((maj, min, _)) = parse_semver_triple(v) else {
        return true;
    };
    maj > 1 || (maj == 1 && min >= 2)
}

fn read_dir_vise_semver(dir: &Path) -> Option<(u32, u32, u32)> {
    let txt = fs::read_to_string(dir.join("vise-bundle.json")).ok()?;
    let val: serde_json::Value = serde_json::from_str(&txt).ok()?;
    let ver = val.get("version")?.as_str()?;
    parse_semver_triple(ver)
}

/// Cleans any stale ViceFix Beta 1/2 files mistakenly placed inside `<root>\bin\` on an LMB v0.9 Moonshot
/// Native install (where the real runtime is `<root>\larp.exe`). Only removes files listed in the stale receipt!
fn cleanup_stale_wrong_bin_install(hub: &HubPaths, port: &DiscoveredPort) {
    if port.bin_dir != port.root_dir {
        return;
    }
    let stale_bin = port.root_dir.join("bin");
    if !stale_bin.is_dir() {
        return;
    }
    if !stale_bin.join(".vicefix-attached.json").is_file()
        && !stale_bin.join(".vicefix-beta.json").is_file()
    {
        return;
    }
    let mut stale_port = port.clone();
    stale_port.bin_dir = stale_bin;
    let _ = uninstall_port(hub, &stale_port);
}

fn normalize_plain_path(path: &Path) -> String {
    let s = path.to_string_lossy();
    s.strip_prefix(r"\\?\").unwrap_or(&s).to_string()
}

fn resolve_verified_game_dir_for_port(profile: &UserProfile, port: &DiscoveredPort) -> Option<PathBuf> {
    let candidates = [profile.game_dir.clone(), read_game_dir_from_port(port)];
    for cand in candidates.into_iter().flatten() {
        if cand.join("game_scarlett_master.exe").is_file() {
            return Some(cand);
        }
        let sub = cand.join("Game");
        if sub.join("game_scarlett_master.exe").is_file() {
            return Some(sub);
        }
    }
    None
}

fn ensure_vise_ini_max_scripts(
    vise_ini_path: &Path,
    record_backup: &mut dyn FnMut(&Path) -> Result<()>,
) -> Result<()> {
    if !vise_ini_path.is_file() {
        return Ok(());
    }
    let txt = fs::read_to_string(vise_ini_path).unwrap_or_default();
    let mut current_max: Option<u32> = None;
    let mut in_luau = false;
    for line in txt.lines() {
        let t = line.trim();
        if t.starts_with('[') && t.ends_with(']') {
            in_luau = t[1..t.len() - 1].trim().eq_ignore_ascii_case("luau");
            continue;
        }
        if in_luau {
            if let Some((k, v)) = t.split_once('=') {
                if k.trim().eq_ignore_ascii_case("max_scripts") {
                    current_max = v.trim().parse::<u32>().ok();
                }
            }
        }
    }
    if current_max.unwrap_or(0) >= 64 {
        return Ok(());
    }
    record_backup(vise_ini_path)?;
    let mut upd = BTreeMap::new();
    upd.insert(("luau", "max_scripts"), "64".into());
    patch_ini_preserving_comments(vise_ini_path, &upd)?;
    Ok(())
}

pub fn build_and_write_engine_manifest(engine_dir: &Path, version: &str) -> Result<EngineManifest> {
    let mut files = BTreeMap::new();
    for entry in WalkDir::new(engine_dir).into_iter().filter_map(|e| e.ok()) {
        if !entry.file_type().is_file() {
            continue;
        }
        let rel = entry
            .path()
            .strip_prefix(engine_dir)
            .unwrap()
            .to_string_lossy()
            .replace('\\', "/");
        if rel == "manifest.json" {
            continue;
        }
        let meta = entry.metadata().map_err(|e| io_err(entry.path(), e.into()))?;
        let sha = sha256_file(entry.path())?;
        files.insert(
            rel,
            ManifestFile {
                sha256: sha,
                size: meta.len(),
            },
        );
    }

    let manifest = EngineManifest {
        schema: 1,
        version: version.to_string(),
        staged_at_utc: Utc::now().to_rfc3339(),
        files,
    };
    let manifest_path = engine_dir.join("manifest.json");
    fs::write(&manifest_path, serde_json::to_string_pretty(&manifest)?)
        .map_err(|e| io_err(&manifest_path, e))?;
    Ok(manifest)
}

pub fn read_engine_manifest(hub: &HubPaths) -> Option<EngineManifest> {
    let p = hub.engine_dir.join("manifest.json");
    fs::read_to_string(p)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok())
}

/// Creates a timestamped ZIP archive of the port's saves (`data\7952987A\saves\`, or `GameSave\` for CNF 2.0)
/// before modifying any port.
/// Returns `Ok(None)` if the port has no saves yet.
pub fn backup_port_saves(hub: &HubPaths, port: &DiscoveredPort) -> Result<Option<PathBuf>> {
    if !port.saves_dir.is_dir() {
        return Ok(None);
    }
    let save_files: Vec<PathBuf> = WalkDir::new(&port.saves_dir)
        .into_iter()
        .map(|e| e.map_err(|err| ViceFixError::Other(format!("Could not enumerate saves: {err}"))))
        .filter(|e| !matches!(e, Ok(entry) if entry.file_type().is_dir()))
        .map(|e| {
            let entry = e?;
            if !entry.file_type().is_file() {
                return Err(ViceFixError::Other("Cannot back up linked saves safely".into()));
            }
            Ok(entry.into_path())
        })
        .collect::<Result<_>>()?;
    if save_files.is_empty() {
        return Ok(None);
    }

    fs::create_dir_all(&hub.saves_backups_dir).map_err(|e| io_err(&hub.saves_backups_dir, e))?;
    let stamp = Utc::now().format("%Y%m%d_%H%M%S_%f");
    let zip_path = hub
        .saves_backups_dir
        .join(format!("{}_saves_{}.zip", sanitize_id(&port.id), stamp));
    let out_file = File::create_new(&zip_path).map_err(|e| io_err(&zip_path, e))?;
    let mut zw = zip::ZipWriter::new(out_file);
    let opts = SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);

    for sf in &save_files {
        let rel = sf
            .strip_prefix(&port.saves_dir)
            .unwrap()
            .to_string_lossy()
            .replace('\\', "/");
        zw.start_file(rel, opts)?;
        let mut f = File::open(sf).map_err(|e| io_err(sf, e))?;
        let mut buf = Vec::new();
        f.read_to_end(&mut buf).map_err(|e| io_err(sf, e))?;
        zw.write_all(&buf).map_err(|e| io_err(&zip_path, e))?;
    }
    zw.finish()?.sync_all().map_err(|e| io_err(&zip_path, e))?;
    Ok(Some(zip_path))
}

/// Cleans retired/duplicate phone tiles & scripts inside a port (`PH-09`).
fn cleanup_legacy_duplicates(bin_dir: &Path) {
    let apps_dir = bin_dir
        .join("scripts")
        .join("real_garages_phone")
        .join("apps");
    for stale in ["vicegarageboats_hoes", "vicegarageboats_shop"] {
        let p = apps_dir.join(stale);
        if p.is_dir() {
            let _ = fs::remove_dir_all(&p);
        }
    }
    let scripts_dir = bin_dir.join("scripts");
    let disabled_dir = scripts_dir.join(".disabled");
    for dup in ["vicegarageboats_hoes.luau", "vicegarageboats_shop.luau"] {
        let p = scripts_dir.join(dup);
        if p.is_file() {
            let _ = fs::create_dir_all(&disabled_dir);
            let _ = fs::rename(&p, disabled_dir.join(dup));
        }
    }
}

/// Transactionally attaches ViceFix (+ VISE if missing) into a port's `bin\` directory.
/// When `apply_graphics_preset` is `true`, applies explicit presets (or mirrors settings read-only
/// when `GraphicsPreset::KeepExisting`). `repair_port()` passes `false` so Repair NEVER overwrites
/// graphics edits made inside GTA VI!
pub fn attach_port_with_options(
    hub: &HubPaths,
    port: &DiscoveredPort,
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_verified_src: Option<&Path>,
    all_ports_for_vise_harvest: &[DiscoveredPort],
    apply_graphics_preset: bool,
) -> Result<AttachSummary> {
    ensure_no_game_processes_running()?;
    hub.ensure_dirs()?;

    let manifest = read_engine_manifest(hub).ok_or_else(|| {
        ViceFixError::Other("VicePlus engine is not staged in %LOCALAPPDATA%\\VicePlus\\engine yet.".into())
    })?;

    // If attaching to a root Moonshot Native install (`<root>\larp.exe`), automatically clean up
    // any stale wrong-folder Beta 1/2 files previously written into `<root>\bin\`!
    cleanup_stale_wrong_bin_install(hub, port);

    // If the port was paused (disabled), temporarily restore xinput1_4.dll before attaching/syncing.
    let disabled_proxy = port.bin_dir.join(DISABLED_XINPUT_FILENAME);
    let active_proxy = port.bin_dir.join("xinput1_4.dll");
    let was_disabled = disabled_proxy.is_file() && !active_proxy.is_file();
    if was_disabled {
        fs::rename(&disabled_proxy, &active_proxy).map_err(|e| io_err(&active_proxy, e))?;
    }

    // 1. Pre-install save backup (only created if this port hasn't been attached before)
    let receipt_path = port.bin_dir.join(".vicefix-attached.json");
    let prior_receipt: Option<PortReceipt> = fs::read_to_string(&receipt_path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok());

    // Also seamlessly detect files written by Beta 1 CLI (`.vicefix-beta.json`) so upgrading is clean!
    let beta1_receipt_path = port.bin_dir.join(".vicefix-beta.json");
    let beta1_created: HashSet<String> = fs::read_to_string(&beta1_receipt_path)
        .ok()
        .and_then(|s| serde_json::from_str::<serde_json::Value>(&s).ok())
        .and_then(|v| v.get("created")?.as_array().cloned())
        .map(|arr| {
            arr.into_iter()
                .filter_map(|x| x.as_str().map(|s| s.replace('\\', "/").to_lowercase()))
                .collect()
        })
        .unwrap_or_default();

    let save_backup_zip = if prior_receipt.is_none() && beta1_created.is_empty() {
        backup_port_saves(hub, port)?
    } else {
        None
    };

    // Preserve any existing backup records for pre-existing modified files!
    let mut modified_map: HashMap<String, ModifiedEntry> = HashMap::new();
    if let Some(ref pr) = prior_receipt {
        for m in &pr.modified {
            modified_map.insert(m.rel_to_port_root.to_lowercase(), m.clone());
        }
    }
    let mut prior_created_set: HashSet<String> = prior_receipt
        .as_ref()
        .map(|pr| pr.created.iter().map(|c| c.rel_path.to_lowercase()).collect())
        .unwrap_or_default();
    prior_created_set.extend(beta1_created.iter().cloned());

    let port_bak_dir = hub.port_backups_dir.join(sanitize_id(&port.id));
    fs::create_dir_all(&port_bak_dir).map_err(|e| io_err(&port_bak_dir, e))?;

    let mut record_existing_file_backup = |abs_path: &Path| -> Result<()> {
        if !abs_path.is_file() {
            return Ok(());
        }
        let Ok(rel) = abs_path.strip_prefix(&port.root_dir) else {
            return Ok(());
        };
        let rel_str = rel.to_string_lossy().replace('\\', "/");
        let key = rel_str.to_lowercase();
        if modified_map.contains_key(&key) {
            return Ok(());
        }
        // If it was previously created by ViceFix itself, don't record it as a vanilla pre-existing file
        if let Ok(rel_bin) = abs_path.strip_prefix(&port.bin_dir) {
            if prior_created_set.contains(&rel_bin.to_string_lossy().replace('\\', "/").to_lowercase()) {
                return Ok(());
            }
        }
        let bak_dst = port_bak_dir.join(rel_str.replace('/', "\\"));
        copy_file_mkparent(abs_path, &bak_dst)?;
        let sha = sha256_file(abs_path)?;
        modified_map.insert(
            key,
            ModifiedEntry {
                rel_to_port_root: rel_str.clone(),
                backup_rel: rel_str,
                original_sha256: sha,
            },
        );
        Ok(())
    };

    let mut created_entries: Vec<ReceiptEntry> = Vec::new();
    let mut created_keys: HashSet<String> = HashSet::new();
    let mut hardlinked_count = 0usize;
    let mut copied_count = 0usize;

    // If LMB Launcher previously paused VISE via `xinput1_4.dll.off`, back it up cleanly and clear it
    // so LMB Launcher doesn't treat VISE as paused after installing ViceFix!
    let lmb_off_proxy = port.bin_dir.join("xinput1_4.dll.off");
    if lmb_off_proxy.is_file() {
        record_existing_file_backup(&lmb_off_proxy)?;
        let _ = fs::remove_file(&lmb_off_proxy);
    }

    // 2. Ensure VISE dependency is present, up-to-date (upgrades older VISE e.g. 1.2.0 -> bundled 1.3.0
    //    with byte-exact backup), and complete inside `port.bin_dir`!
    let cached_vise_ver = read_dir_vise_semver(&hub.deps_vise_dir);
    let port_vise_ver = port.vise_version.as_deref().and_then(parse_semver_triple);
    let bundled_is_newer = match (cached_vise_ver, port_vise_ver) {
        (Some(cv), Some(pv)) => cv > pv,
        _ => false,
    };
    let needs_full_vise =
        !port.has_vise || !vise_version_meets_minimum(port.vise_version.as_deref()) || bundled_is_newer;
    let has_cached_vise = hub.deps_vise_dir.join("xinput1_4.dll").is_file()
        && hub.deps_vise_dir.join("vise_core.dll").is_file();

    if needs_full_vise {
        let vise_st = ensure_vise_cached(&hub.deps_vise_dir, all_ports_for_vise_harvest, None, None)?;
        if !vise_st.cached_in_hub {
            return Err(ViceFixError::Dependency(
                "VISE runtime could not be located or downloaded.".into(),
            ));
        }
        for entry in WalkDir::new(&hub.deps_vise_dir).into_iter().filter_map(|e| e.ok()) {
            if !entry.file_type().is_file() {
                continue;
            }
            let rel = entry
                .path()
                .strip_prefix(&hub.deps_vise_dir)
                .unwrap()
                .to_string_lossy()
                .replace('\\', "/");
            if rel.starts_with("_vise") {
                continue;
            }
            let dst = port.bin_dir.join(rel.replace('/', "\\"));
            let existed_before = dst.is_file() && !prior_created_set.contains(&rel.to_lowercase());
            if existed_before {
                record_existing_file_backup(&dst)?;
            }
            let is_ini = rel.to_lowercase().ends_with(".ini");
            let linked = if is_ini {
                copy_file_mkparent(entry.path(), &dst)?;
                false
            } else {
                link_or_copy(entry.path(), &dst)?
            };
            if linked {
                hardlinked_count += 1;
            } else {
                copied_count += 1;
            }
            if !existed_before && created_keys.insert(rel.to_lowercase()) {
                let sha = sha256_file(&dst)?;
                created_entries.push(ReceiptEntry {
                    rel_path: rel,
                    sha256: sha,
                    is_vise_dep: true,
                });
            }
        }
    } else {
        // Retain prior VISE dep entries if VISE was installed by ViceFix (or Beta 1) earlier
        if let Some(ref pr) = prior_receipt {
            for ent in &pr.created {
                if ent.is_vise_dep && created_keys.insert(ent.rel_path.to_lowercase()) {
                    created_entries.push(ent.clone());
                }
            }
        }
        for rel in &beta1_created {
            if is_embedded_vise_runtime_path(rel) {
                let p = port.bin_dir.join(rel.replace('/', "\\"));
                if p.is_file() && created_keys.insert(rel.clone()) {
                    let sha = sha256_file(&p)?;
                    created_entries.push(ReceiptEntry {
                        rel_path: rel.clone(),
                        sha256: sha,
                        is_vise_dep: true,
                    });
                }
            }
        }
        // Top up any missing VISE runtime files (e.g. vise-textures.asi, vise-vfs.asi, scripts/lib/ui_kit.luau, vise.ini)
        // without overwriting the user's working existing VISE core binaries!
        if has_cached_vise {
            for entry in WalkDir::new(&hub.deps_vise_dir).into_iter().filter_map(|e| e.ok()) {
                if !entry.file_type().is_file() {
                    continue;
                }
                let rel = entry
                    .path()
                    .strip_prefix(&hub.deps_vise_dir)
                    .unwrap()
                    .to_string_lossy()
                    .replace('\\', "/");
                if rel.starts_with("_vise") {
                    continue;
                }
                let dst = port.bin_dir.join(rel.replace('/', "\\"));
                if !dst.is_file() {
                    let is_ini = rel.to_lowercase().ends_with(".ini");
                    let linked = if is_ini {
                        copy_file_mkparent(entry.path(), &dst)?;
                        false
                    } else {
                        link_or_copy(entry.path(), &dst)?
                    };
                    if linked {
                        hardlinked_count += 1;
                    } else {
                        copied_count += 1;
                    }
                    if created_keys.insert(rel.to_lowercase()) {
                        let sha = sha256_file(&dst)?;
                        created_entries.push(ReceiptEntry {
                            rel_path: rel,
                            sha256: sha,
                            is_vise_dep: true,
                        });
                    }
                }
            }
        }
    }

    // Ensure `vise.ini` allows all 26+ ViceFix Luau scripts (`[luau] max_scripts = 64`)!
    let vise_ini_path = port.bin_dir.join("vise.ini");
    ensure_vise_ini_max_scripts(&vise_ini_path, &mut record_existing_file_backup)?;

    // Ensure `<port>\bin\game-dir.txt` points to the verified GTA VI Game\ folder so `vise-textures.asi`
    // can always locate `ttdb_props_3_3.ttpf` and custom casino/skateboard textures!
    let bin_game_dir_txt = port.bin_dir.join("game-dir.txt");
    if !bin_game_dir_txt.is_file() {
        if let Some(gd) = resolve_verified_game_dir_for_port(profile, port) {
            let plain = normalize_plain_path(&gd);
            fs::write(&bin_game_dir_txt, plain.as_bytes()).map_err(|e| io_err(&bin_game_dir_txt, e))?;
            copied_count += 1;
            if created_keys.insert("game-dir.txt".to_string()) {
                let sha = sha256_file(&bin_game_dir_txt)?;
                created_entries.push(ReceiptEntry {
                    rel_path: "game-dir.txt".into(),
                    sha256: sha,
                    is_vise_dep: false,
                });
            }
        }
    } else if prior_created_set.contains("game-dir.txt") && created_keys.insert("game-dir.txt".to_string()) {
        let sha = sha256_file(&bin_game_dir_txt)?;
        created_entries.push(ReceiptEntry {
            rel_path: "game-dir.txt".into(),
            sha256: sha,
            is_vise_dep: false,
        });
    }

    // 3. Remove any previously-created ViceFix files that belong to now-disabled modules + clean legacy duplicates!
    if let Some(ref pr) = prior_receipt {
        for old in &pr.created {
            if old.is_vise_dep {
                continue;
            }
            if !is_path_enabled(&old.rel_path, &profile.enabled_modules) {
                let p = port.bin_dir.join(old.rel_path.replace('/', "\\"));
                if p.is_file() {
                    let _ = fs::remove_file(&p);
                }
            }
        }
    }
    cleanup_legacy_duplicates(&port.bin_dir);

    // 4. Hardlink (or copy) all enabled ViceFix engine files into `<port>\bin\`
    let rgvi_coexist = port.has_rgvi_phone
        && port
            .bin_dir
            .join("scripts\\real_garages_phone\\apps\\sunshine\\marv.png")
            .is_file();
    let rgvi_patch_src = hub
        .engine_dir
        .join(COEXISTENCE_SUNSHINE_PATCH_REL.replace('/', "\\"));

    for (rel, mf) in &manifest.files {
        if !is_path_enabled(rel, &profile.enabled_modules) {
            continue;
        }
        // Coexistence guard (`PH-08`): when Real Garages VI owns `sunshine/` with `marv.png`,
        // preserve RGVI's `icon.png` & `app.json`, and apply `sunshine-patch/index.html` instead of standalone!
        if rgvi_coexist && rel.starts_with("scripts/real_garages_phone/apps/sunshine/") {
            if rel.ends_with("/icon.png") || rel.ends_with("/app.json") {
                continue;
            }
        }

        let use_rgvi_patch = rgvi_coexist
            && rel.eq_ignore_ascii_case("scripts/real_garages_phone/apps/sunshine/index.html")
            && rgvi_patch_src.is_file();

        let src = if use_rgvi_patch {
            rgvi_patch_src.clone()
        } else {
            hub.engine_dir.join(rel.replace('/', "\\"))
        };
        if !src.is_file() {
            continue;
        }
        let dst = port.bin_dir.join(rel.replace('/', "\\"));
        let existed_before = dst.is_file() && !prior_created_set.contains(&rel.to_lowercase());
        if existed_before {
            record_existing_file_backup(&dst)?;
        }

        // User-mutable INI configs should be copied (not hardlinked) so per-port tweaks don't mutate central engine/
        let is_ini = rel.to_lowercase().ends_with(".ini");
        let linked = if is_ini {
            // During repair or a bundled upgrade, retain per-port edits.
            // apply_plugin_configs below still merges managed preferences.
            if apply_graphics_preset || !dst.is_file() {
                copy_file_mkparent(&src, &dst)?;
            }
            false
        } else {
            link_or_copy(&src, &dst)?
        };
        if linked {
            hardlinked_count += 1;
        } else {
            copied_count += 1;
        }

        if !existed_before && created_keys.insert(rel.to_lowercase()) {
            let entry_sha = if use_rgvi_patch {
                sha256_file(&src)?
            } else {
                mf.sha256.clone()
            };
            created_entries.push(ReceiptEntry {
                rel_path: rel.clone(),
                sha256: entry_sha,
                is_vise_dep: false,
            });
        }
    }

    // 5. Optional verified DLSS 5 FP16 staging (strictly reading from Game\, never mutating Game\)
    let mut dlss5_staged = false;
    if profile.enable_dlss5_if_verified {
        if let Some(src_dll) = dlss5_verified_src {
            if src_dll.is_file() {
                if let Ok(sha) = sha256_file(src_dll) {
                    if sha.eq_ignore_ascii_case(DLSS5_FP16_SHA256) {
                        for rel_target in ["dlssnr/fp16/nvngx_dlssnr.dll", "dlss/nvngx_dlssnr.dll"] {
                            let dst = port.bin_dir.join(rel_target.replace('/', "\\"));
                            let existed = dst.is_file() && !prior_created_set.contains(rel_target);
                            if existed {
                                record_existing_file_backup(&dst)?;
                            }
                            let linked = link_or_copy(src_dll, &dst)?;
                            if linked {
                                hardlinked_count += 1;
                            } else {
                                copied_count += 1;
                            }
                            if !existed && created_keys.insert(rel_target.to_string()) {
                                created_entries.push(ReceiptEntry {
                                    rel_path: rel_target.into(),
                                    sha256: sha.clone(),
                                    is_vise_dep: false,
                                });
                            }
                        }
                        dlss5_staged = true;
                    }
                }
            }
        }
    }

    // 6. Apply ViceFix plugin INI configs (preserving comments)
    apply_plugin_configs(&port.bin_dir.join("plugins"), profile)?;

    // 7. UI-18 Graphics Preset handling:
    //    - First install with KeepExisting mirrors settings.ini read-only into graphics_baseline.ini without touching settings.ini!
    //    - Explicit presets back up original settings.ini byte-for-byte first, then patch ONLY real LMB/Vodka keys.
    //    - Repair (`apply_graphics_preset == false`) NEVER overwrites in-game settings.ini edits!
    if apply_graphics_preset {
        if profile.graphics_preset == GraphicsPreset::KeepExisting {
            let _ = mirror_port_settings_baseline(&hub.root, &port.settings_ini);
        } else {
            let gfx_overrides = compute_settings_ini_overrides(&profile.graphics_preset, hw);
            if !gfx_overrides.is_empty() {
                record_existing_file_backup(&port.settings_ini)?;
                patch_ini_preserving_comments(&port.settings_ini, &gfx_overrides)?;
            }
        }
    }

    // 8. Verify critical ViceFix & VISE runtime files physically exist inside `<port>\bin\`!
    for required_file in ["xinput1_4.dll", "vise_core.dll", "plugins/mod_manager_bridge.asi"] {
        let check = port.bin_dir.join(required_file.replace('/', "\\"));
        if !check.is_file() {
            return Err(ViceFixError::Other(format!(
                "Post-install verification failed: expected {} inside {}",
                required_file,
                port.bin_dir.display()
            )));
        }
    }

    // 9. Write transactional receipt `<port>\bin\.vicefix-attached.json`
    let mut modified_vec: Vec<ModifiedEntry> = modified_map.into_values().collect();
    modified_vec.sort_by(|a, b| a.rel_to_port_root.cmp(&b.rel_to_port_root));
    created_entries.sort_by(|a, b| a.rel_path.cmp(&b.rel_path));

    let receipt = PortReceipt {
        schema: 1,
        vicefix_version: manifest.version,
        attached_at_utc: Utc::now().to_rfc3339(),
        enabled_modules: profile.enabled_modules.clone(),
        disabled: false,
        created: created_entries,
        modified: modified_vec,
    };
    fs::write(&receipt_path, serde_json::to_string_pretty(&receipt)?)
        .map_err(|e| io_err(&receipt_path, e))?;

    // Remove migrated Beta 1 CLI receipt if present so only one receipt owns the runner
    if beta1_receipt_path.is_file() {
        let _ = fs::remove_file(&beta1_receipt_path);
    }

    save_profile(&hub.user_dir, profile)?;

    Ok(AttachSummary {
        port_id: port.id.clone(),
        created_count: receipt.created.len(),
        modified_count: receipt.modified.len(),
        hardlinked_count,
        copied_count,
        save_backup_zip,
        dlss5_staged,
    })
}

/// Cleanly pauses or resumes ViceFix on a single attached port (takes effect on next game restart).
/// Disabling atomically renames `<port>\bin\xinput1_4.dll` -> `xinput1_4.dll.vicefix-disabled`
/// so pure vanilla GTA VI runs with zero hooks, zero overlays, and zero data loss.
pub fn set_port_enabled(
    _hub: &HubPaths,
    port: &DiscoveredPort,
    enabled: bool,
) -> Result<AttachmentHealth> {
    ensure_no_game_processes_running()?;
    let receipt_path = port.bin_dir.join(".vicefix-attached.json");
    let txt = fs::read_to_string(&receipt_path).map_err(|_| {
        ViceFixError::Port(format!(
            "VicePlus is not attached to '{}'. Attach or install VicePlus first.",
            port.display_name
        ))
    })?;
    let mut receipt: PortReceipt = serde_json::from_str(&txt)?;

    let active_proxy = port.bin_dir.join("xinput1_4.dll");
    let disabled_proxy = port.bin_dir.join(DISABLED_XINPUT_FILENAME);

    if enabled {
        if disabled_proxy.is_file() {
            if active_proxy.is_file() {
                let _ = fs::remove_file(&active_proxy);
            }
            fs::rename(&disabled_proxy, &active_proxy).map_err(|e| io_err(&active_proxy, e))?;
        } else if !active_proxy.is_file() {
            return Err(ViceFixError::Port(
                "xinput1_4.dll is missing in this port. Click Repair to restore it cleanly.".into(),
            ));
        }
        receipt.disabled = false;
    } else {
        if active_proxy.is_file() {
            if disabled_proxy.is_file() {
                let _ = fs::remove_file(&disabled_proxy);
            }
            fs::rename(&active_proxy, &disabled_proxy).map_err(|e| io_err(&disabled_proxy, e))?;
        } else if !disabled_proxy.is_file() {
            return Err(ViceFixError::Port(
                "xinput1_4.dll was not found in this port. Click Repair first.".into(),
            ));
        }
        receipt.disabled = true;
    }

    fs::write(&receipt_path, serde_json::to_string_pretty(&receipt)?)
        .map_err(|e| io_err(&receipt_path, e))?;
    Ok(inspect_port_health(&port.bin_dir))
}

/// Convenience wrapper for normal install/attach (applies profile's graphics_preset, which defaults to KeepExisting per UI-18).
pub fn attach_port(
    hub: &HubPaths,
    port: &DiscoveredPort,
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_verified_src: Option<&Path>,
    all_ports_for_vise_harvest: &[DiscoveredPort],
) -> Result<AttachSummary> {
    attach_port_with_options(
        hub,
        port,
        profile,
        hw,
        dlss5_verified_src,
        all_ports_for_vise_harvest,
        true,
    )
}

/// Compare both the staged engine and each installation. If an upgrade
/// stopped after staging, an older receipt must still offer a retry.
pub fn bundled_update_available(
    version: &str,
    staged: Option<&str>,
    ports: &[DiscoveredPort],
) -> bool {
    use crate::updater::is_newer_version;
    if staged.is_some_and(|v| is_newer_version(v, version)) {
        return false;
    }
    let mut older = false;
    for port in ports {
        let current = match &port.health {
            AttachmentHealth::NotAttached => continue,
            AttachmentHealth::Healthy { version, .. }
            | AttachmentHealth::Disabled { version, .. }
            | AttachmentHealth::NeedsRepair { version, .. } => version,
        };
        if current == version {
            continue;
        }
        if !is_newer_version(version, current) {
            return false; // newer install or unreadable receipt
        }
        older = true;
    }
    older
}

/// Reinstall from the downloaded GUI's own archive. Never enroll an
/// unrelated runner, replay a graphics preset or synchronize saves here.
pub fn upgrade_installed_ports(
    hub: &HubPaths,
    version: &str,
    payload: &[u8],
    scan: &crate::SystemScan,
    exe: &Path,
) -> Result<PathBuf> {
    ensure_no_game_processes_running()?;
    if payload.is_empty()
        || !bundled_update_available(version, scan.engine_version.as_deref(), &scan.ports)
    {
        return Err(ViceFixError::Other("No older VicePlus installation found.".into()));
    }
    // Fail before replacing the engine if the installed Hub is still open.
    let canonical = install_canonical_hub_exe(hub, exe)?;
    stage_engine_from_zip_bytes(hub, payload, version)?;
    let dlss5 = scan.game.as_ref().and_then(|g| g.dlss5_path.as_deref());
    for port in &scan.ports {
        if matches!(port.health, AttachmentHealth::NotAttached) {
            continue;
        }
        let path = port.bin_dir.join(".vicefix-attached.json");
        let receipt: PortReceipt = serde_json::from_slice(&fs::read(&path).map_err(|e| io_err(&path, e))?)?;
        let mut profile = scan.profile.clone();
        profile.enabled_modules = receipt.enabled_modules;
        let paused = receipt.disabled || port.bin_dir.join(DISABLED_XINPUT_FILENAME).is_file();
        let result = repair_port(hub, port, &profile, &scan.hardware, dlss5, &scan.ports);
        if paused {
            set_port_enabled(hub, port, false)?;
        }
        result?;
        match inspect_port_health(&port.bin_dir) {
            AttachmentHealth::Healthy { version: v, .. } if !paused && v == version => (),
            AttachmentHealth::Disabled { version: v, .. } if paused && v == version => (),
            _ => return Err(ViceFixError::Port(format!(
                "Could not verify the update for {}. Use Repair files.", port.display_name
            ))),
        }
    }
    Ok(canonical)
}

/// Repairs an attached port after a port update wipes or drifts files.
/// Passes `apply_graphics_preset = false` so Repair NEVER overwrites in-game `settings.ini` edits (`PH-27`)!
pub fn repair_port(
    hub: &HubPaths,
    port: &DiscoveredPort,
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_verified_src: Option<&Path>,
    all_ports: &[DiscoveredPort],
) -> Result<AttachSummary> {
    attach_port_with_options(hub, port, profile, hw, dlss5_verified_src, all_ports, false)
}

const CNF_DEFAULT_XUID: &str = "000900002C4E0001";
const CNF_DEFAULT_SCID: &str = "scid-00000000-0000-0000-0000-00007952987a";
const STD_DEFAULT_XUID: &str = "0009000000000001";
const STD_DEFAULT_SCID: &str = "00000000-0000-0000-0000-00007952987a";

fn fnv1a_64(bytes: &[u8]) -> u64 {
    let mut h: u64 = 0xcbf29ce484222325;
    for &b in bytes {
        h ^= b as u64;
        h = h.wrapping_mul(0x100000001b3);
    }
    h
}

#[derive(Debug, Clone, PartialEq, Eq)]
struct ParsedSaveManifest {
    name: String,
    display_name: String,
    blobs: Vec<String>,
}

fn read_u32_le(data: &[u8], off: &mut usize) -> Option<u32> {
    if *off + 4 > data.len() {
        return None;
    }
    let v = u32::from_le_bytes(data[*off..*off + 4].try_into().ok()?);
    *off += 4;
    Some(v)
}

fn read_len_str(data: &[u8], off: &mut usize) -> Option<String> {
    let len = read_u32_le(data, off)? as usize;
    if *off + len > data.len() {
        return None;
    }
    let s = std::str::from_utf8(&data[*off..*off + len]).ok()?.to_string();
    *off += len;
    Some(s)
}

fn write_len_str(out: &mut Vec<u8>, s: &str) {
    let b = s.as_bytes();
    out.extend_from_slice(&(b.len() as u32).to_le_bytes());
    out.extend_from_slice(b);
}

fn parse_save_manifest(data: &[u8], is_cnf: bool) -> Option<ParsedSaveManifest> {
    let mut off = 0usize;
    let name = read_len_str(data, &mut off)?;
    let display_name = read_len_str(data, &mut off)?;
    let mut blobs = Vec::new();
    if is_cnf {
        let count = read_u32_le(data, &mut off)? as usize;
        if count > 256 {
            return None;
        }
        for _ in 0..count {
            blobs.push(read_len_str(data, &mut off)?);
        }
        if off != data.len() {
            return None;
        }
    } else {
        while off < data.len() {
            blobs.push(read_len_str(data, &mut off)?);
        }
    }
    Some(ParsedSaveManifest {
        name,
        display_name,
        blobs,
    })
}

fn encode_save_manifest(m: &ParsedSaveManifest, is_cnf: bool) -> Vec<u8> {
    let mut out = Vec::new();
    write_len_str(&mut out, &m.name);
    write_len_str(&mut out, &m.display_name);
    if is_cnf {
        out.extend_from_slice(&(m.blobs.len() as u32).to_le_bytes());
    }
    for b in &m.blobs {
        write_len_str(&mut out, b);
    }
    out
}

/// Finds the existing `<xuid>\<scid>` directory inside a saves root, or returns the default target path.
fn resolve_scid_root(saves_dir: &Path, is_cnf: bool) -> PathBuf {
    if let Ok(users) = fs::read_dir(saves_dir) {
        for u in users.filter_map(|e| e.ok()) {
            if !u.file_type().map(|t| t.is_dir()).unwrap_or(false) {
                continue;
            }
            if let Ok(scids) = fs::read_dir(u.path()) {
                for s in scids.filter_map(|e| e.ok()) {
                    if s.file_type().map(|t| t.is_dir()).unwrap_or(false) {
                        let sn = s.file_name().to_string_lossy().to_lowercase();
                        if is_cnf == sn.starts_with("scid-") {
                            return s.path();
                        }
                    }
                }
            }
        }
    }
    if is_cnf {
        saves_dir.join(CNF_DEFAULT_XUID).join(CNF_DEFAULT_SCID)
    } else {
        saves_dir.join(STD_DEFAULT_XUID).join(STD_DEFAULT_SCID)
    }
}

/// Picks the highest `v<N>` directory containing a readable `manifest` inside a container folder.
fn latest_version_dir(container_dir: &Path) -> Option<(u64, PathBuf)> {
    let mut best: Option<(u64, PathBuf)> = None;
    for ent in fs::read_dir(container_dir).ok()?.filter_map(|e| e.ok()) {
        if !ent.file_type().map(|t| t.is_dir()).unwrap_or(false) {
            continue;
        }
        let n = ent.file_name().to_string_lossy().to_string();
        if let Some(rest) = n.strip_prefix('v').or_else(|| n.strip_prefix('V')) {
            if let Ok(ver) = rest.parse::<u64>() {
                let p = ent.path();
                if p.join("manifest").is_file()
                    && best.as_ref().map(|(bv, _)| ver > *bv).unwrap_or(true)
                {
                    best = Some((ver, p));
                }
            }
        }
    }
    best
}

/// Losslessly converts and copies all XGameSave containers (story saves, Player, and VISE script blobs)
/// between Standard (LMB/Vodka/LARP) and CNF 2.0 layouts.
fn convert_saves_cross_layout(
    src_saves_dir: &Path,
    src_is_cnf: bool,
    dst_saves_dir: &Path,
    dst_is_cnf: bool,
) -> Result<usize> {
    let src_scid = resolve_scid_root(src_saves_dir, src_is_cnf);
    if !src_scid.is_dir() {
        return Ok(0);
    }
    let dst_scid = resolve_scid_root(dst_saves_dir, dst_is_cnf);
    fs::create_dir_all(&dst_scid).map_err(|e| io_err(&dst_scid, e))?;

    let mut files_copied = 0usize;
    for c_ent in fs::read_dir(&src_scid)
        .map_err(|e| io_err(&src_scid, e))?
        .filter_map(|e| e.ok())
    {
        if !c_ent.file_type().map(|t| t.is_dir()).unwrap_or(false) {
            continue;
        }
        let Some((ver, src_vdir)) = latest_version_dir(&c_ent.path()) else {
            continue;
        };
        let Ok(raw_manifest) = fs::read(src_vdir.join("manifest")) else {
            continue;
        };
        let Some(manifest) = parse_save_manifest(&raw_manifest, src_is_cnf) else {
            continue;
        };

        let hash_hex = format!("{:016x}", fnv1a_64(manifest.name.as_bytes()));
        let dst_container_name = if dst_is_cnf {
            hash_hex.clone()
        } else {
            format!("{}~{}", manifest.name, hash_hex)
        };
        let dst_cdir = dst_scid.join(&dst_container_name);

        // Preserve target port's own SettingsProfileSettings if already present
        if manifest
            .name
            .to_lowercase()
            .starts_with("settingsprofilesettings")
            && dst_cdir.is_dir()
        {
            continue;
        }

        // Remove older version dirs inside this target container so the target port always loads this version cleanly
        if dst_cdir.is_dir() {
            let _ = fs::remove_dir_all(&dst_cdir);
        }
        let dst_vdir = dst_cdir.join(format!("v{ver}"));
        fs::create_dir_all(&dst_vdir).map_err(|e| io_err(&dst_vdir, e))?;

        let dst_manifest_bytes = encode_save_manifest(&manifest, dst_is_cnf);
        let dst_manifest_path = dst_vdir.join("manifest");
        fs::write(&dst_manifest_path, dst_manifest_bytes)
            .map_err(|e| io_err(&dst_manifest_path, e))?;
        files_copied += 1;

        for idx in 0..manifest.blobs.len() {
            let blob_name = idx.to_string();
            let src_blob = src_vdir.join(&blob_name);
            if src_blob.is_file() {
                copy_file_mkparent(&src_blob, &dst_vdir.join(&blob_name))?;
                files_copied += 1;
            }
        }
    }
    Ok(files_copied)
}

/// Safely mirrors GTA VI story saves from `source_port` into selected `target_ports`,
/// automatically converting losslessly between Standard (LMB/Vodka/LARP) and CNF 2.0 layouts,
/// and taking a timestamped safety backup of every target port's saves BEFORE overwriting anything!
pub fn sync_saves(
    hub: &HubPaths,
    source_port: &DiscoveredPort,
    target_ports: &[DiscoveredPort],
) -> Result<SaveSyncSummary> {
    if !source_port.saves_dir.is_dir() {
        return Err(ViceFixError::Port(format!(
            "Source port '{}' has no saves directory ({}).",
            source_port.id,
            source_port.saves_dir.display()
        )));
    }
    let uses_cnf_layout =
        |p: &DiscoveredPort| p.runner_exe.as_deref().is_some_and(is_cnf_runner_exe);
    let source_is_cnf = uses_cnf_layout(source_port);
    let mut synced_targets = Vec::new();
    let mut backups_created = Vec::new();
    let mut files_copied = 0usize;

    for target in target_ports {
        if target.id == source_port.id {
            continue;
        }
        if let Some(bak) = backup_port_saves(hub, target)? {
            backups_created.push(bak);
        }
        fs::create_dir_all(&target.saves_dir).map_err(|e| io_err(&target.saves_dir, e))?;

        let target_is_cnf = uses_cnf_layout(target);
        if source_is_cnf != target_is_cnf {
            files_copied += convert_saves_cross_layout(
                &source_port.saves_dir,
                source_is_cnf,
                &target.saves_dir,
                target_is_cnf,
            )?;
        } else {
            for entry in WalkDir::new(&source_port.saves_dir)
                .into_iter()
                .filter_map(|e| e.ok())
            {
                if !entry.file_type().is_file() {
                    continue;
                }
                let rel = entry.path().strip_prefix(&source_port.saves_dir).unwrap();
                let rel_lo = rel.to_string_lossy().to_lowercase();
                let dst = target.saves_dir.join(rel);
                // Preserve target port's own SettingsProfileSettings container if already present
                if rel_lo.contains("settingsprofilesettings") && dst.is_file() {
                    continue;
                }
                copy_file_mkparent(entry.path(), &dst)?;
                files_copied += 1;
            }
        }
        synced_targets.push(target.id.clone());
    }

    Ok(SaveSyncSummary {
        source_port: source_port.id.clone(),
        synced_targets,
        files_copied,
        backups_created,
    })
}

/// Detaches ViceFix cleanly from a single port:
///   - Deletes every file in `receipt.created`
///   - Restores every file in `receipt.modified` byte-for-byte from `backups/ports/<port_id>/`
///   - NEVER touches `<port>\data\7952987A\saves\`!
pub fn uninstall_port(hub: &HubPaths, port: &DiscoveredPort) -> Result<(usize, usize)> {
    ensure_no_game_processes_running()?;

    // If ViceFix is currently toggled OFF, restore `xinput1_4.dll.vicefix-disabled` -> `xinput1_4.dll`
    // FIRST so uninstall either removes it cleanly (if ViceFix created it) or leaves the user's original VISE intact!
    let disabled_proxy = port.bin_dir.join(DISABLED_XINPUT_FILENAME);
    let active_proxy = port.bin_dir.join("xinput1_4.dll");
    if disabled_proxy.is_file() {
        if active_proxy.is_file() {
            let _ = fs::remove_file(&disabled_proxy);
        } else {
            fs::rename(&disabled_proxy, &active_proxy).map_err(|e| io_err(&active_proxy, e))?;
        }
    }

    let receipt_path = port.bin_dir.join(".vicefix-attached.json");
    let Ok(txt) = fs::read_to_string(&receipt_path) else {
        // Also cleanly remove a Beta 1 CLI installation if present
        let beta1_path = port.bin_dir.join(".vicefix-beta.json");
        if let Ok(btxt) = fs::read_to_string(&beta1_path) {
            if let Ok(val) = serde_json::from_str::<serde_json::Value>(&btxt) {
                let mut rem = 0usize;
                if let Some(arr) = val.get("created").and_then(|v| v.as_array()) {
                    for item in arr.iter().filter_map(|v| v.as_str()) {
                        if item.contains("..") || item.contains(':') {
                            continue;
                        }
                        let p = port.bin_dir.join(item.replace('/', "\\"));
                        if p.is_file() {
                            let _ = fs::remove_file(&p);
                            rem += 1;
                        }
                    }
                }
                let _ = fs::remove_file(&beta1_path);
                return Ok((rem, 0));
            }
        }
        return Ok((0, 0));
    };
    let receipt: PortReceipt = serde_json::from_str(&txt)?;

    let mut removed = 0usize;
    let mut restored = 0usize;

    // 1. Delete every created file (never touching saves!)
    for ent in &receipt.created {
        let p = port.bin_dir.join(ent.rel_path.replace('/', "\\"));
        if p.is_file() {
            fs::remove_file(&p).map_err(|e| io_err(&p, e))?;
            removed += 1;
        }
    }

    // Prune empty ViceFix-only subdirectories cleanly
    for sub in [
        "scripts/leonida_icons",
        "scripts/leonida_voices",
        "scripts/real_garages_phone/apps/sunshine/pics",
        "scripts/real_garages_phone/apps/sunshine",
        "scripts/real_garages_phone/apps/leonida-realty/pics",
        "scripts/real_garages_phone/apps/leonida-realty",
        "scripts/real_garages_phone/apps/leonida-motors/pics",
        "scripts/real_garages_phone/apps/leonida-motors",
        "scripts/real_garages_phone/apps/leonida-marine/pics",
        "scripts/real_garages_phone/apps/leonida-marine",
        "scripts/real_garages_phone/apps/leonida-aviation/pics",
        "scripts/real_garages_phone/apps/leonida-aviation",
        "scripts/real_garages_phone/apps",
        "scripts/real_garages_phone",
        "mods/stream/vicefix_casino",
        "mods/stream/addon",
        "mods/stream",
        "mods/textures/vicefix_casino",
        "mods/textures/vicefix_boards",
        "mods/textures/vicefix_offices",
        "mods/textures",
        "mods",
        "plugins/i18n",
        "plugins/locales",
        "licenses/VicePlus/src/plugins/classic_mode_vise",
        "licenses/VicePlus/src/plugins/native_first_person",
        "licenses/VicePlus/src/plugins/native_quit",
        "licenses/VicePlus/src/plugins",
        "licenses/VicePlus/src",
        "licenses/VicePlus/third_party/vise-sdk",
        "licenses/VicePlus/third_party",
        "licenses/VicePlus",
        "licenses/ViceFix/src/plugins/classic_mode_vise",
        "licenses/ViceFix/src/plugins/native_first_person",
        "licenses/ViceFix/src/plugins/native_quit",
        "licenses/ViceFix/src/plugins",
        "licenses/ViceFix/src",
        "licenses/ViceFix/third_party/vise-sdk",
        "licenses/ViceFix/third_party",
        "licenses/ViceFix",
        "licenses",
    ] {
        let d = port.bin_dir.join(sub.replace('/', "\\"));
        let _ = fs::remove_dir(&d); // only removes if empty
    }

    // 2. Restore every modified pre-existing file byte-for-byte from backup
    let port_bak_dir = hub.port_backups_dir.join(sanitize_id(&port.id));
    for m in &receipt.modified {
        let bak_src = port_bak_dir.join(m.backup_rel.replace('/', "\\"));
        let dst = port.root_dir.join(m.rel_to_port_root.replace('/', "\\"));
        if bak_src.is_file() {
            copy_file_mkparent(&bak_src, &dst)?;
            restored += 1;
        }
    }

    // 3. Remove the receipt itself
    let _ = fs::remove_file(&receipt_path);
    let _ = fs::remove_file(port.bin_dir.join(".vicefix-beta.json"));

    Ok((removed, restored))
}

/// Performs a complete, 100% save-safe uninstall across all attached ports and cleans the central store.
pub fn uninstall_all(
    hub: &HubPaths,
    ports: &[DiscoveredPort],
    keep_user_data: bool,
    unregister_windows_entry: bool,
) -> Result<UninstallSummary> {
    ensure_no_game_processes_running()?;
    let mut ports_cleaned = Vec::new();
    let mut removed_files = 0usize;
    let mut restored_files = 0usize;

    for port in ports {
        // Re-inspect live to ensure receipt detection is fresh
        let live = inspect_port(&port.root_dir).unwrap_or_else(|| port.clone());
        let (rem, res) = uninstall_port(hub, &live)?;
        if rem > 0 || res > 0 {
            ports_cleaned.push(live.id.clone());
            removed_files += rem;
            restored_files += res;
        }
    }

    // Remove central engine & rollback (always leave backups/pre-install-saves intact!)
    for dir in [&hub.engine_dir, &hub.rollback_dir, &hub.port_backups_dir] {
        if dir.is_dir() {
            let _ = fs::remove_dir_all(dir);
        }
    }
    if !keep_user_data {
        if hub.user_dir.is_dir() {
            let _ = fs::remove_dir_all(&hub.user_dir);
        }
        let deps_root = hub.root.join("deps");
        if deps_root.is_dir() {
            let _ = fs::remove_dir_all(&deps_root);
        }
        let baseline = hub.root.join("graphics_baseline.ini");
        let _ = fs::remove_file(baseline);
    }
    if unregister_windows_entry {
        let _ = unregister_windows_uninstall();
        let _ = remove_viceplus_shortcuts();
    }

    Ok(UninstallSummary {
        ports_cleaned,
        removed_files,
        restored_files,
        user_data_preserved: keep_user_data,
    })
}

/// Registers ViceFix in `HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\ViceFix`
/// (zero UAC admin prompt required!) so players can uninstall cleanly via Windows Installed Apps.
pub fn register_windows_uninstall(hub_exe_path: &Path, version: &str) -> Result<()> {
    let subkey = to_wide(UNINSTALL_REG_SUBKEY);
    let mut hkey = HKEY::default();
    unsafe {
        let st = RegCreateKeyExW(
            HKEY_CURRENT_USER,
            PCWSTR(subkey.as_ptr()),
            Some(0),
            None,
            REG_OPTION_NON_VOLATILE,
            KEY_WRITE,
            None,
            &mut hkey,
            None,
        );
        if st.is_err() {
            return Err(ViceFixError::Other(format!(
                "Failed to open HKCU uninstall key: {st:?}"
            )));
        }
        let exe_str = hub_exe_path.to_string_lossy().to_string();
        let uninstall_cmd = format!("\"{exe_str}\" --uninstall");
        let quiet_uninstall_cmd = format!("\"{exe_str}\" --uninstall --quiet");
        let install_loc = hub_exe_path
            .parent()
            .map(|p| p.to_string_lossy().to_string())
            .unwrap_or_default();

        set_reg_sz(hkey, "DisplayName", "VicePlus — GTA VI Story Mode Expansion");
        set_reg_sz(hkey, "DisplayVersion", version);
        set_reg_sz(hkey, "Publisher", "AC Tech");
        set_reg_sz(hkey, "URLInfoAbout", "https://github.com/AC-Tech-Pro/VicePlus");
        set_reg_sz(hkey, "DisplayIcon", &exe_str);
        set_reg_sz(hkey, "InstallLocation", &install_loc);
        set_reg_sz(hkey, "UninstallString", &uninstall_cmd);
        set_reg_sz(hkey, "QuietUninstallString", &quiet_uninstall_cmd);
        set_reg_dword(hkey, "NoModify", 0);
        set_reg_dword(hkey, "NoRepair", 0);

        let _ = RegCloseKey(hkey);
        let legacy = to_wide(LEGACY_UNINSTALL_REG_SUBKEY);
        let _ = RegDeleteTreeW(HKEY_CURRENT_USER, PCWSTR(legacy.as_ptr()));
    }
    Ok(())
}

pub fn unregister_windows_uninstall() -> Result<()> {
    let subkey = to_wide(UNINSTALL_REG_SUBKEY);
    let legacy = to_wide(LEGACY_UNINSTALL_REG_SUBKEY);
    unsafe {
        let _ = RegDeleteTreeW(HKEY_CURRENT_USER, PCWSTR(subkey.as_ptr()));
        let _ = RegDeleteTreeW(HKEY_CURRENT_USER, PCWSTR(legacy.as_ptr()));
    }
    Ok(())
}

const SHORTCUT_FILENAME: &str = "VicePlus.lnk";
const LEGACY_SHORTCUT_FILENAME: &str = "ViceFix.lnk";
const SHORTCUT_DESCRIPTION: &str = "VicePlus — GTA VI Story Mode Expansion";

struct ComGuard {
    should_uninit: bool,
}

impl ComGuard {
    fn init() -> Result<Self> {
        let hr = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
        if hr.is_ok() {
            Ok(Self {
                should_uninit: true,
            })
        } else if hr == RPC_E_CHANGED_MODE {
            Ok(Self {
                should_uninit: false,
            })
        } else {
            Err(ViceFixError::Other(format!(
                "CoInitializeEx failed creating shortcut: {hr:?}"
            )))
        }
    }
}

impl Drop for ComGuard {
    fn drop(&mut self) {
        if self.should_uninit {
            unsafe { CoUninitialize() };
        }
    }
}

/// Resolves a Windows Known Folder (e.g. `FOLDERID_Desktop`, `FOLDERID_Programs`) so OneDrive-redirected
/// and non-English Desktop/Start Menu folders are always resolved accurately.
fn known_folder_path(folder_id: &GUID) -> Option<PathBuf> {
    unsafe {
        let pwstr = SHGetKnownFolderPath(folder_id, KNOWN_FOLDER_FLAG(0), None).ok()?;
        let s = pwstr.to_string().ok();
        CoTaskMemFree(Some(pwstr.0 as *const core::ffi::c_void));
        s.filter(|v| !v.is_empty()).map(PathBuf::from)
    }
}

/// Creates a standard Windows `.lnk` shortcut via native COM (`IShellLinkW` + `IPersistFile`).
pub fn create_windows_shortcut(
    lnk_path: &Path,
    target_exe: &Path,
    working_dir: &Path,
    description: &str,
) -> Result<()> {
    if let Some(parent) = lnk_path.parent() {
        fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
    }
    let _com = ComGuard::init()?;
    let target_w = to_wide(&target_exe.to_string_lossy());
    let work_w = to_wide(&working_dir.to_string_lossy());
    let desc_w = to_wide(description);
    let lnk_w = to_wide(&lnk_path.to_string_lossy());

    unsafe {
        let link: IShellLinkW = CoCreateInstance(&ShellLink, None, CLSCTX_INPROC_SERVER)
            .map_err(|e| ViceFixError::Other(format!("CoCreateInstance(ShellLink) failed: {e}")))?;
        link.SetPath(PCWSTR(target_w.as_ptr()))
            .map_err(|e| ViceFixError::Other(format!("IShellLinkW::SetPath failed: {e}")))?;
        link.SetWorkingDirectory(PCWSTR(work_w.as_ptr()))
            .map_err(|e| {
                ViceFixError::Other(format!("IShellLinkW::SetWorkingDirectory failed: {e}"))
            })?;
        link.SetDescription(PCWSTR(desc_w.as_ptr()))
            .map_err(|e| ViceFixError::Other(format!("IShellLinkW::SetDescription failed: {e}")))?;
        link.SetIconLocation(PCWSTR(target_w.as_ptr()), 0)
            .map_err(|e| {
                ViceFixError::Other(format!("IShellLinkW::SetIconLocation failed: {e}"))
            })?;
        let persist: IPersistFile = link
            .cast()
            .map_err(|e| ViceFixError::Other(format!("QueryInterface(IPersistFile) failed: {e}")))?;
        persist
            .Save(PCWSTR(lnk_w.as_ptr()), true)
            .map_err(|e| ViceFixError::Other(format!("IPersistFile::Save failed: {e}")))?;
    }
    Ok(())
}

/// Creates `VicePlus.lnk` inside the supplied Desktop / Start Menu directories and cleans up any legacy `ViceFix.lnk`.
pub fn create_viceplus_shortcuts_in_dirs(
    hub_exe_path: &Path,
    dirs: &[PathBuf],
) -> Result<Vec<PathBuf>> {
    let work_dir = hub_exe_path
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| PathBuf::from("."));
    let mut created = Vec::new();
    for dir in dirs {
        let lnk = dir.join(SHORTCUT_FILENAME);
        create_windows_shortcut(&lnk, hub_exe_path, &work_dir, SHORTCUT_DESCRIPTION)?;
        let legacy = dir.join(LEGACY_SHORTCUT_FILENAME);
        if legacy.exists() {
            let _ = fs::remove_file(&legacy);
        }
        created.push(lnk);
    }
    Ok(created)
}

/// Removes `VicePlus.lnk` (and legacy `ViceFix.lnk`) from the supplied directories.
pub fn remove_viceplus_shortcuts_in_dirs(dirs: &[PathBuf]) {
    for dir in dirs {
        for name in [SHORTCUT_FILENAME, LEGACY_SHORTCUT_FILENAME] {
            let p = dir.join(name);
            if p.exists() {
                let _ = fs::remove_file(&p);
            }
        }
    }
}

fn user_shortcut_dirs() -> Vec<PathBuf> {
    let mut dirs = Vec::new();
    if let Some(desktop) = known_folder_path(&FOLDERID_Desktop) {
        dirs.push(desktop);
    }
    if let Some(programs) = known_folder_path(&FOLDERID_Programs) {
        dirs.push(programs);
    }
    dirs
}

/// Creates Desktop & Start Menu `VicePlus.lnk` shortcuts pointing to the installed `VicePlusHub.exe`.
pub fn create_viceplus_shortcuts(hub_exe_path: &Path) -> Result<Vec<PathBuf>> {
    let dirs = user_shortcut_dirs();
    create_viceplus_shortcuts_in_dirs(hub_exe_path, &dirs)
}

/// Removes Desktop & Start Menu `VicePlus.lnk` (and legacy `ViceFix.lnk`) shortcuts cleanly on uninstall.
pub fn remove_viceplus_shortcuts() -> Result<()> {
    let dirs = user_shortcut_dirs();
    remove_viceplus_shortcuts_in_dirs(&dirs);
    Ok(())
}

unsafe fn set_reg_sz(hkey: HKEY, name: &str, value: &str) {
    let wname = to_wide(name);
    let wval = to_wide(value);
    let bytes = std::slice::from_raw_parts(wval.as_ptr() as *const u8, wval.len() * 2);
    let _ = RegSetValueExW(hkey, PCWSTR(wname.as_ptr()), Some(0), REG_SZ, Some(bytes));
}

unsafe fn set_reg_dword(hkey: HKEY, name: &str, value: u32) {
    let wname = to_wide(name);
    let bytes = value.to_le_bytes();
    let _ = RegSetValueExW(hkey, PCWSTR(wname.as_ptr()), Some(0), REG_DWORD, Some(&bytes));
}

fn to_wide(s: &str) -> Vec<u16> {
    OsStr::new(s).encode_wide().chain(std::iter::once(0)).collect()
}

fn sanitize_id(s: &str) -> String {
    s.chars()
        .map(|c| if c.is_ascii_alphanumeric() || c == '-' || c == '_' { c } else { '_' })
        .collect()
}

fn copy_file_mkparent(src: &Path, dst: &Path) -> Result<()> {
    if let Some(parent) = dst.parent() {
        fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
    }
    fs::copy(src, dst).map_err(|e| io_err(dst, e))?;
    Ok(())
}

fn copy_tree_filtered(src_root: &Path, dst_root: &Path, pred: &dyn Fn(&Path) -> bool) -> Result<()> {
    if !src_root.is_dir() {
        return Ok(());
    }
    for entry in WalkDir::new(src_root).into_iter().filter_map(|e| e.ok()) {
        if !entry.file_type().is_file() {
            continue;
        }
        if !pred(entry.path()) {
            continue;
        }
        let rel = entry.path().strip_prefix(src_root).unwrap();
        let dst = dst_root.join(rel);
        copy_file_mkparent(entry.path(), &dst)?;
    }
    Ok(())
}
