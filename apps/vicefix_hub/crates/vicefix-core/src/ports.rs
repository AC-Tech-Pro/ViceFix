use std::collections::HashSet;
use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use walkdir::WalkDir;

use crate::error::{Result, ViceFixError};
use crate::game::sha256_file;

pub const TITLE_ID_DIR: &str = "7952987A";

/// Helper / non-port executables that must NEVER be detected as a GTA VI port launcher.
pub const PHANTOM_HELPER_EXES: &[&str] = &[
    "rgvi-phone-host.exe",
    "vicefix_phone_host.exe",
    "vicefixhub.exe",
    "vicefix-ctl.exe",
    "crashpad_handler.exe",
];

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "status", rename_all = "snake_case")]
pub enum AttachmentHealth {
    NotAttached,
    Healthy {
        version: String,
        attached_files: usize,
    },
    Disabled {
        version: String,
        attached_files: usize,
    },
    NeedsRepair {
        version: String,
        missing_files: Vec<String>,
        drifted_files: Vec<String>,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PortReceipt {
    pub schema: u32,
    pub vicefix_version: String,
    pub attached_at_utc: String,
    pub enabled_modules: Vec<String>,
    /// True when the user toggled ViceFix OFF (pure vanilla mode via `xinput1_4.dll.vicefix-disabled`).
    #[serde(default)]
    pub disabled: bool,
    /// Files newly created inside `<port>\bin\` by ViceFix (safe to delete on uninstall).
    pub created: Vec<ReceiptEntry>,
    /// Pre-existing files modified by ViceFix (restored byte-for-byte from `backup_rel` on uninstall).
    pub modified: Vec<ModifiedEntry>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReceiptEntry {
    /// Path relative to `<port>\bin\` (forward slashes).
    pub rel_path: String,
    pub sha256: String,
    pub is_vise_dep: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ModifiedEntry {
    /// Path relative to `<port_root>\` (forward slashes), e.g. `lmb.toml` or `data/7952987A/settings.ini`.
    pub rel_to_port_root: String,
    /// Relative path inside `<hub>\backups\ports\<port_id>\` holding the original pre-ViceFix file.
    pub backup_rel: String,
    pub original_sha256: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct DiscoveredPort {
    pub id: String,
    pub display_name: String,
    pub root_dir: PathBuf,
    pub bin_dir: PathBuf,
    pub data_dir: PathBuf,
    pub saves_dir: PathBuf,
    pub settings_ini: PathBuf,
    pub lmb_toml: Option<PathBuf>,
    pub runner_exe: Option<PathBuf>,
    pub has_vise: bool,
    pub vise_version: Option<String>,
    pub has_rgvi_phone: bool,
    pub save_file_count: usize,
    pub latest_save_utc: Option<String>,
    pub health: AttachmentHealth,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct LaunchCommand {
    pub exe: PathBuf,
    pub args: Vec<String>,
    pub cwd: PathBuf,
}

fn known_port_label(folder: &str) -> String {
    match folder.to_lowercase().as_str() {
        "larp-more-better" => "LMB (LARP More Better)".into(),
        "vodka" | "vodka-continued" => "Vodka Continued".into(),
        "victory" => "VIctory".into(),
        "victory-bogdy-n" => "VIctory (Bogdy-N)".into(),
        "larp" => "LARP".into(),
        "larp-epoch3-frontier" => "LARP Epoch3 Frontier".into(),
        _ => folder.to_string(),
    }
}

pub const DISABLED_XINPUT_FILENAME: &str = "xinput1_4.dll.vicefix-disabled";

/// Actual game runner binaries that load `xinput1_4.dll` from their own directory.
const GAME_HOST_EXES: &[&str] = &[
    "larp.exe",
    "larp-znver5.exe",
    "larp-alderlake.exe",
    "larp-more-better.exe",
    "vodka-continued.exe",
    "vodka.exe",
    "victory.exe",
    "recomp.exe",
    "gtavi.exe",
];

pub fn is_phantom_helper_exe(name: &str) -> bool {
    let lo = name.to_lowercase();
    PHANTOM_HELPER_EXES.iter().any(|&p| p == lo)
        || lo.starts_with("vicefix")
        || lo.starts_with("unins")
        || lo.contains("baker")
        || lo.contains("convert")
        || lo.contains("gut")
        || lo.contains("crashpad")
        || lo.contains("phone-host")
        || lo.contains("phone_host")
}

fn is_dynamic_runner_exe_name(name: &str) -> bool {
    let lo = name.to_lowercase();
    if !lo.ends_with(".exe") || is_phantom_helper_exe(&lo) || lo == "game_scarlett_master.exe" {
        return false;
    }
    lo.starts_with("larp")
        || lo.starts_with("vodka")
        || lo.starts_with("victory")
        || lo.starts_with("recomp")
        || lo.starts_with("gtavi")
        || lo.starts_with("gta6")
        || lo == "lmb.exe"
        || lo.starts_with("lmb-")
        || lo.starts_with("lmb_")
}

fn dir_has_game_host_exe(dir: &Path) -> bool {
    if GAME_HOST_EXES.iter().any(|e| dir.join(e).is_file()) {
        return true;
    }
    if let Ok(rd) = fs::read_dir(dir) {
        for ent in rd.filter_map(|e| e.ok()) {
            if !ent.file_type().map(|t| t.is_file()).unwrap_or(false) {
                continue;
            }
            let n = ent.file_name().to_string_lossy().to_lowercase();
            if is_dynamic_runner_exe_name(&n) && !n.contains("launcher") {
                return true;
            }
        }
    }
    false
}

fn detect_runner_exe(root: &Path, bin_dir: &Path) -> Option<PathBuf> {
    // Prefer real GUI launchers (`larp-launcher.exe`, `vodka.exe`, `victory.exe`) before CLI `larp.exe`!
    let preferred = [
        "larp-launcher.exe",
        "larp-more-better.exe",
        "vodka-continued.exe",
        "vodka_continued.exe",
        "vodka.exe",
        "victory.exe",
        "launcher.exe",
        "larp-znver5.exe",
        "larp-alderlake.exe",
        "larp.exe",
        "recomp.exe",
        "gtavi.exe",
    ];
    for name in preferred {
        if is_phantom_helper_exe(name) {
            continue;
        }
        for dir in [root, bin_dir] {
            let p = dir.join(name);
            if p.is_file() {
                return Some(p);
            }
        }
    }
    // Dynamic fallback for CPU-tuned / fork runner executable names (e.g. `larp-zen4.exe`, `vodka-v2.exe`)
    for dir in [root, bin_dir] {
        if let Ok(rd) = fs::read_dir(dir) {
            for ent in rd.filter_map(|e| e.ok()) {
                if !ent.file_type().map(|t| t.is_file()).unwrap_or(false) {
                    continue;
                }
                let n = ent.file_name().to_string_lossy().to_string();
                if is_dynamic_runner_exe_name(&n) {
                    return Some(ent.path());
                }
            }
        }
    }
    None
}

pub fn read_game_dir_from_port(port: &DiscoveredPort) -> Option<PathBuf> {
    for dir in [&port.root_dir, &port.bin_dir] {
        for cfg in ["lmb.toml", "vodka.toml", "config.toml", "settings.toml"] {
            let toml_p = dir.join(cfg);
            if let Ok(txt) = fs::read_to_string(&toml_p) {
                for line in txt.lines() {
                    let t = line.trim();
                    if let Some((lhs, rhs)) = t.split_once('=') {
                        let key = lhs.trim();
                        if matches!(key, "game_dir" | "game_exe" | "game_path") {
                            let raw = rhs
                                .trim()
                                .trim_matches('"')
                                .trim_matches('\'')
                                .replace("\\\\", "\\");
                            if !raw.is_empty() {
                                let mut pb = PathBuf::from(raw);
                                if pb.is_file() {
                                    pb.pop();
                                }
                                return Some(pb);
                            }
                        }
                    }
                }
            }
        }
        let gd_txt = dir.join("game-dir.txt");
        if let Ok(txt) = fs::read_to_string(&gd_txt) {
            if let Some(first) = txt.lines().next() {
                let trimmed = first.trim().trim_matches('"');
                if !trimmed.is_empty() {
                    return Some(PathBuf::from(trimmed));
                }
            }
        }
    }
    None
}

/// Builds the exact executable, CLI arguments, and working directory to launch a discovered port.
/// - Prefers GUI launchers (`larp-launcher.exe`, `vodka.exe`, `victory.exe`) with zero CLI args.
/// - When launching CLI `larp.exe` / `larp-znver5.exe` directly, passes
///   `run --execute --config <lmb.toml> <game_scarlett_master.exe>` so it boots GTA VI instead of exiting with usage help!
pub fn build_launch_command(
    port: &DiscoveredPort,
    verified_game_exe: Option<&Path>,
) -> Result<LaunchCommand> {
    let exe = port
        .runner_exe
        .as_ref()
        .ok_or_else(|| {
            ViceFixError::Port(format!(
                "No launcher executable found in {}",
                port.root_dir.display()
            ))
        })?
        .clone();
    let fname = exe
        .file_name()
        .map(|s| s.to_string_lossy().to_lowercase())
        .unwrap_or_default();
    let cwd = exe
        .parent()
        .map(Path::to_path_buf)
        .unwrap_or_else(|| port.root_dir.clone());

    if fname.starts_with("larp") && !fname.contains("launcher") && !fname.contains("more-better") {
        let mut args = vec!["run".to_string(), "--execute".to_string()];
        if let Some(ref toml_p) = port.lmb_toml {
            args.push("--config".to_string());
            args.push(toml_p.to_string_lossy().to_string());
        }
        let game_exe_path = verified_game_exe.map(Path::to_path_buf).or_else(|| {
            read_game_dir_from_port(port).map(|gd| {
                let direct = gd.join("game_scarlett_master.exe");
                if direct.is_file() {
                    direct
                } else {
                    gd.join("Game").join("game_scarlett_master.exe")
                }
            })
        });
        let gexe = game_exe_path.ok_or_else(|| {
            ViceFixError::Port(
                "Direct larp.exe launch requires a configured GTA VI Game\\ folder (select Game\\ in ViceFix Hub)."
                    .into(),
            )
        })?;
        args.push(gexe.to_string_lossy().to_string());
        Ok(LaunchCommand { exe, args, cwd })
    } else {
        Ok(LaunchCommand {
            exe,
            args: Vec::new(),
            cwd,
        })
    }
}

fn read_vise_version(bin_dir: &Path) -> (bool, Option<String>) {
    let has_loader = bin_dir.join("xinput1_4.dll").is_file()
        || bin_dir.join(DISABLED_XINPUT_FILENAME).is_file();
    let has_core = has_loader
        && bin_dir.join("vise_core.dll").is_file()
        && bin_dir.join("plugins").join("vise-luau.asi").is_file();

    let bundle_path = bin_dir.join("vise-bundle.json");
    let ver = std::fs::read_to_string(&bundle_path)
        .ok()
        .and_then(|s| serde_json::from_str::<serde_json::Value>(&s).ok())
        .and_then(|v| v.get("version")?.as_str().map(String::from));

    (has_core, ver)
}

fn scan_saves(saves_dir: &Path) -> (usize, Option<String>) {
    if !saves_dir.is_dir() {
        return (0, None);
    }
    let mut count = 0usize;
    let mut latest: Option<std::time::SystemTime> = None;
    for entry in WalkDir::new(saves_dir).into_iter().filter_map(|e| e.ok()) {
        let name = entry.file_name().to_string_lossy();
        let lo = name.to_lowercase();
        let is_container_dir = entry.file_type().is_dir()
            && (lo.starts_with("sarc") || lo.starts_with("player~") || lo == "player");
        let is_save_file = entry.file_type().is_file()
            && (lo.starts_with("sarc") || lo.starts_with("player~") || lo.ends_with(".sav"));
        if is_container_dir || is_save_file {
            count += 1;
        }
        if entry.file_type().is_file() {
            if let Ok(meta) = entry.metadata() {
                if let Ok(mt) = meta.modified() {
                    if latest.map(|cur| mt > cur).unwrap_or(true) {
                        latest = Some(mt);
                    }
                }
            }
        }
    }
    let latest_iso = latest.map(|st| {
        let dt: chrono::DateTime<chrono::Utc> = st.into();
        dt.format("%Y-%m-%d %H:%M UTC").to_string()
    });
    (count, latest_iso)
}

pub fn inspect_port_health(bin_dir: &Path) -> AttachmentHealth {
    let receipt_path = bin_dir.join(".vicefix-attached.json");
    let Ok(txt) = std::fs::read_to_string(&receipt_path) else {
        return AttachmentHealth::NotAttached;
    };
    let Ok(receipt) = serde_json::from_str::<PortReceipt>(&txt) else {
        return AttachmentHealth::NeedsRepair {
            version: "unknown".into(),
            missing_files: vec![".vicefix-attached.json (corrupt)".into()],
            drifted_files: vec![],
        };
    };

    let disabled_proxy = bin_dir.join(DISABLED_XINPUT_FILENAME);
    let active_proxy = bin_dir.join("xinput1_4.dll");
    let is_disabled = (receipt.disabled || disabled_proxy.is_file()) && !active_proxy.is_file();

    let mut missing = Vec::new();
    let mut drifted = Vec::new();
    for ent in &receipt.created {
        let is_xinput = ent.rel_path.eq_ignore_ascii_case("xinput1_4.dll");
        let full = if is_xinput && is_disabled && disabled_proxy.is_file() {
            disabled_proxy.clone()
        } else {
            bin_dir.join(ent.rel_path.replace('/', "\\"))
        };
        if !full.is_file() {
            missing.push(ent.rel_path.clone());
        } else if !ent.sha256.is_empty() {
            // Skip user-editable INI files from drift checks
            if ent.rel_path.to_lowercase().ends_with(".ini") {
                continue;
            }
            if let Ok(actual) = sha256_file(&full) {
                if !actual.eq_ignore_ascii_case(&ent.sha256) {
                    drifted.push(ent.rel_path.clone());
                }
            }
        }
    }

    if missing.is_empty() && drifted.is_empty() {
        if is_disabled {
            AttachmentHealth::Disabled {
                version: receipt.vicefix_version,
                attached_files: receipt.created.len(),
            }
        } else {
            AttachmentHealth::Healthy {
                version: receipt.vicefix_version,
                attached_files: receipt.created.len(),
            }
        }
    } else {
        AttachmentHealth::NeedsRepair {
            version: receipt.vicefix_version,
            missing_files: missing,
            drifted_files: drifted,
        }
    }
}

/// Inspects a single port directory (accepting either `<port_root>` or `<port_root>\bin`).
/// Requires an actual runner executable, VISE installation, or ViceFix receipt — rejecting
/// data/saves-only cache folders (which have no exe to load `xinput1_4.dll`), empty `bin/` folders,
/// and the read-only GTA VI `Game\` folder itself!
pub fn inspect_port(dir: &Path) -> Option<DiscoveredPort> {
    if !dir.is_dir() {
        return None;
    }
    // Never mistake the read-only GTA VI Game\ folder itself for a PC runner!
    if dir.join("game_scarlett_master.exe").is_file() || dir.join("levels.rpf").is_file() {
        return None;
    }

    let (root_dir, bin_dir) = if dir
        .file_name()
        .map(|n| n.to_string_lossy().eq_ignore_ascii_case("bin"))
        .unwrap_or(false)
    {
        (dir.parent()?.to_path_buf(), dir.to_path_buf())
    } else {
        let sub_bin = dir.join("bin");
        let sub_bin_has_host = sub_bin.is_dir()
            && (dir_has_game_host_exe(&sub_bin)
                || sub_bin.join("xinput1_4.dll").is_file()
                || sub_bin.join(DISABLED_XINPUT_FILENAME).is_file()
                || sub_bin.join(".vicefix-attached.json").is_file()
                || dir.join("lmb.toml").is_file());
        if sub_bin_has_host {
            (dir.to_path_buf(), sub_bin)
        } else if dir_has_game_host_exe(dir) {
            // Portable flat runner (e.g. Vodka Continued / VIctory / flat LARP where exe sits in root)
            (dir.to_path_buf(), dir.to_path_buf())
        } else if sub_bin.is_dir() {
            (dir.to_path_buf(), sub_bin)
        } else {
            (dir.to_path_buf(), dir.to_path_buf())
        }
    };

    let id = root_dir
        .file_name()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "custom-port".into());

    let data_dir = root_dir.join("data").join(TITLE_ID_DIR);
    let saves_dir = data_dir.join("saves");
    let settings_ini = data_dir.join("settings.ini");
    let lmb_toml_cand = root_dir.join("lmb.toml");
    let lmb_toml = lmb_toml_cand.is_file().then_some(lmb_toml_cand);
    let runner_exe = detect_runner_exe(&root_dir, &bin_dir);
    let (has_vise, vise_version) = read_vise_version(&bin_dir);
    let has_rgvi_phone = bin_dir.join("plugins").join("rgvi-phone.asi").is_file()
        || bin_dir
            .join("plugins")
            .join("rgvi-phone")
            .join("rgvi-phone.asi")
            .is_file();
    let has_receipt = bin_dir.join(".vicefix-attached.json").is_file()
        || bin_dir.join(".vicefix-beta.json").is_file();

    // Require an actual runnable executable, VISE core, or existing ViceFix receipt!
    // Data/saves-only cache folders (e.g. `%LOCALAPPDATA%\larp` without any exe) must NOT appear as attachable ports.
    let has_real_marker = runner_exe.is_some() || has_vise || has_receipt;
    if !has_real_marker {
        return None;
    }

    let (save_file_count, latest_save_utc) = scan_saves(&saves_dir);
    let health = inspect_port_health(&bin_dir);

    Some(DiscoveredPort {
        display_name: known_port_label(&id),
        id,
        root_dir,
        bin_dir,
        data_dir,
        saves_dir,
        settings_ini,
        lmb_toml,
        runner_exe,
        has_vise,
        vise_version,
        has_rgvi_phone,
        save_file_count,
        latest_save_utc,
        health,
    })
}

/// Discovers all installed GTA VI PC ports under `%LOCALAPPDATA%` plus any custom paths.
pub fn discover_ports(local_appdata: Option<&Path>, custom_dirs: &[PathBuf]) -> Vec<DiscoveredPort> {
    discover_ports_with_search_roots(local_appdata, custom_dirs, &[])
}

/// Discovers installed GTA VI PC ports under `%LOCALAPPDATA%`, custom user folders, and optional
/// extra parent directories (e.g., `C:\Games`, `D:\Games`, Desktop, Downloads — scanned 1 level deep).
pub fn discover_ports_with_search_roots(
    local_appdata: Option<&Path>,
    custom_dirs: &[PathBuf],
    extra_parent_roots: &[PathBuf],
) -> Vec<DiscoveredPort> {
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Some(la) = local_appdata {
        for name in [
            "larp-more-better",
            "vodka-continued",
            "vodka",
            "victory",
            "victory-bogdy-n",
            "larp",
            "larp-epoch3-frontier",
        ] {
            let p = la.join(name);
            if p.is_dir() {
                candidates.push(p);
            }
        }
        // Also scan any sibling folders in %LOCALAPPDATA% whose names look like a GTA VI PC port
        if let Ok(entries) = fs::read_dir(la) {
            for ent in entries.filter_map(|e| e.ok()) {
                let p = ent.path();
                if !p.is_dir() {
                    continue;
                }
                let lo = ent.file_name().to_string_lossy().to_lowercase();
                if lo.contains("vicefix")
                    || lo.contains("install-stage")
                    || lo == "larplauncher"
                    || lo.starts_with("dev.ac-tech")
                {
                    continue;
                }
                if lo.contains("larp")
                    || lo.contains("vodka")
                    || lo.contains("victory")
                    || lo.contains("gtavi")
                    || lo.contains("gta6")
                    || lo.contains("recomp")
                {
                    candidates.push(p);
                }
            }
        }
    }

    // Scan optional common portable parent roots (depth 1) — only directories with a real runner exe qualify
    for root in extra_parent_roots {
        if !root.is_dir() {
            continue;
        }
        if let Ok(entries) = fs::read_dir(root) {
            for ent in entries.filter_map(|e| e.ok()) {
                let p = ent.path();
                if !p.is_dir() {
                    continue;
                }
                let lo = ent.file_name().to_string_lossy().to_lowercase();
                if lo.contains("vicefix") {
                    continue;
                }
                if dir_has_game_host_exe(&p)
                    || dir_has_game_host_exe(&p.join("bin"))
                    || p.join("larp-launcher.exe").is_file()
                {
                    candidates.push(p);
                }
            }
        }
    }

    for c in custom_dirs {
        candidates.push(c.clone());
    }

    let mut seen = HashSet::new();
    let mut out = Vec::new();
    for cand in candidates {
        if let Some(port) = inspect_port(&cand) {
            let key = port.bin_dir.to_string_lossy().to_lowercase();
            if seen.insert(key) {
                out.push(port);
            }
        }
    }
    out
}
