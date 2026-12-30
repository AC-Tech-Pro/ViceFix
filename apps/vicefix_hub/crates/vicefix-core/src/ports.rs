use std::collections::HashSet;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use walkdir::WalkDir;

use crate::game::sha256_file;

pub const TITLE_ID_DIR: &str = "7952987A";

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(tag = "status", rename_all = "snake_case")]
pub enum AttachmentHealth {
    NotAttached,
    Healthy {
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

fn known_port_label(folder: &str) -> String {
    match folder.to_lowercase().as_str() {
        "larp-more-better" => "LMB (LARP More Better)".into(),
        "vodka" => "Vodka Continued".into(),
        "victory" => "VIctory".into(),
        "larp" => "LARP".into(),
        "larp-epoch3-frontier" => "LARP Epoch3 Frontier".into(),
        _ => folder.to_string(),
    }
}

fn detect_runner_exe(root: &Path, bin_dir: &Path) -> Option<PathBuf> {
    let preferred = [
        "larp-more-better.exe",
        "larp-znver5.exe",
        "larp.exe",
        "vodka.exe",
        "victory.exe",
        "launcher.exe",
    ];
    for dir in [root, bin_dir] {
        for name in preferred {
            let p = dir.join(name);
            if p.is_file() {
                return Some(p);
            }
        }
    }
    None
}

fn read_vise_version(bin_dir: &Path) -> (bool, Option<String>) {
    let has_core = bin_dir.join("xinput1_4.dll").is_file()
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

    let mut missing = Vec::new();
    let mut drifted = Vec::new();
    for ent in &receipt.created {
        let full = bin_dir.join(ent.rel_path.replace('/', "\\"));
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
        AttachmentHealth::Healthy {
            version: receipt.vicefix_version,
            attached_files: receipt.created.len(),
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
pub fn inspect_port(dir: &Path) -> Option<DiscoveredPort> {
    if !dir.is_dir() {
        return None;
    }
    let (root_dir, bin_dir) = if dir
        .file_name()
        .map(|n| n.to_string_lossy().eq_ignore_ascii_case("bin"))
        .unwrap_or(false)
    {
        (dir.parent()?.to_path_buf(), dir.to_path_buf())
    } else if dir.join("bin").is_dir() {
        (dir.to_path_buf(), dir.join("bin"))
    } else {
        // Standalone flat runner folder (e.g. Vodka portable directory)
        (dir.to_path_buf(), dir.to_path_buf())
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

    // Must look like a plausible port folder (has bin/ or runner exe or data/ or lmb.toml or VISE)
    if runner_exe.is_none() && !has_vise && !data_dir.is_dir() && lmb_toml.is_none() && !root_dir.join("bin").is_dir() {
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
    let mut candidates: Vec<PathBuf> = Vec::new();
    if let Some(la) = local_appdata {
        for name in [
            "larp-more-better",
            "vodka",
            "victory",
            "larp",
            "larp-epoch3-frontier",
        ] {
            let p = la.join(name);
            if p.is_dir() {
                candidates.push(p);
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
