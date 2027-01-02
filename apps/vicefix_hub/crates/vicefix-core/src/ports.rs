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
    "vicefixsetup.exe",
    "crashpad_handler.exe",
    "dxc.exe",
    "cargo.exe",
    "rustc.exe",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PortDiagnostic {
    pub port_id: String,
    pub display_name: String,
    pub runtime_dir: PathBuf,
    pub runtime_mode: String,
    pub verdict: String, // "confirmed_loaded" | "installed_not_launched_yet" | "blocked" | "missing_files" | "not_attached"
    pub summary: String,
    pub next_step: String,
    pub xinput_present: bool,
    pub vise_core_present: bool,
    pub bridge_present: bool,
    pub casino_script_present: bool,
    pub game_dir_txt_present: bool,
    pub lmb_vise_off_present: bool,
    pub lmb_no_mods_set: bool,
    pub stale_bin_install: bool,
    pub vise_log_exists: bool,
    pub vise_log_updated_utc: Option<String>,
    pub vise_log_version: Option<String>,
    pub bridge_ready_in_log: bool,
    pub luau_watching_in_log: bool,
    pub plugins_loaded_summary: Option<String>,
    pub log_errors: Vec<String>,
    pub sanitized_report: String,
}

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
        "vodka" | "vodka-continued" | "app.skuza.vodka" => "Vodka Continued".into(),
        "tequila" | "app.tequila.launcher" => "Tequila".into(),
        "victory" => "VIctory".into(),
        "victory-bogdy-n" | "victorybogdy" => "VIctory (Bogdy-N)".into(),
        "revictory" => "ReVIctory".into(),
        "cnf" | "cnf-larp" | "cnf2" => "CNF 2.0".into(),
        "darner" => "Darner".into(),
        "wingvin" => "WingVIn".into(),
        "clancy" => "Clancy".into(),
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
    "native-vi.exe",
    "vodka-continued.exe",
    "vodka_continued.exe",
    "vodka.exe",
    "tequila.exe",
    "victory.exe",
    "revictory.exe",
    "nvictory.exe",
    "cnf.exe",
    "darner.exe",
    "clancy.exe",
    "wingvin.exe",
    "hustler.exe",
    "enginehook.exe",
    "suspect-native.exe",
    "recomp.exe",
    "gtavi.exe",
];

pub fn is_phantom_helper_exe(name: &str) -> bool {
    let lo = name.to_lowercase();
    PHANTOM_HELPER_EXES.iter().any(|&p| p == lo)
        || lo.starts_with("vicefix")
        || lo.starts_with("unins")
        || lo.contains("setup")
        || lo.contains("baker")
        || lo.contains("convert")
        || lo.contains("gut")
        || lo.contains("crashpad")
        || lo.contains("phone-host")
        || lo.contains("phone_host")
        || lo.starts_with("shadermaker")
        || lo.starts_with("packtool")
        || lo.starts_with("make-pack")
        || lo.starts_with("kelvaroq")
        || lo.starts_with("coroq")
        || lo.starts_with("tequila-native")
        || lo.starts_with("darner-native")
        || lo.starts_with("larpgpufixer")
}

fn is_launcher_only_exe(name: &str) -> bool {
    let lo = name.to_lowercase();
    lo.contains("launcher")
        || matches!(
            lo.as_str(),
            "larpsandwich.exe" | "anachronic.exe" | "ignition.exe"
        )
}

fn is_dynamic_runner_exe_name(name: &str) -> bool {
    let lo = name.to_lowercase();
    if !lo.ends_with(".exe") || is_phantom_helper_exe(&lo) || lo == "game_scarlett_master.exe" {
        return false;
    }
    lo.starts_with("larp")
        || lo.starts_with("native-vi")
        || lo.starts_with("vodka")
        || lo.starts_with("tequila")
        || lo.starts_with("victory")
        || lo.starts_with("revictory")
        || lo.starts_with("nvictory")
        || lo.starts_with("cnf")
        || lo.starts_with("darner")
        || lo == "clancy.exe"
        || lo.starts_with("wingvin")
        || lo.starts_with("hustler")
        || lo.starts_with("enginehook")
        || lo.starts_with("suspect-native")
        || lo.starts_with("recomp")
        || lo.starts_with("gtavi")
        || lo.starts_with("gta6")
        || lo == "lmb.exe"
        || lo.starts_with("lmb-")
        || lo.starts_with("lmb_")
}

/// True for CNF 2.0 (`bin\cnf.exe`). It takes the game executable as its first argument and keeps its
/// saves in its own `GameSave\` layout. The older CNF-Larp builds run `larp.exe` and are not affected.
pub fn is_cnf_runner_exe(exe: &Path) -> bool {
    exe.file_name()
        .map(|n| n.to_string_lossy().eq_ignore_ascii_case("cnf.exe"))
        .unwrap_or(false)
}

/// CNF 2.0 always keeps `game.txt` and `GameSave\` in `%LOCALAPPDATA%\cnf`, wherever its build folder is.
fn cnf_data_dir(root_dir: &Path, local_appdata: Option<&Path>) -> PathBuf {
    if root_dir.join("GameSave").is_dir() || root_dir.join("game.txt").is_file() {
        return root_dir.to_path_buf();
    }
    local_appdata
        .map(|la| la.join("cnf"))
        .filter(|d| d.is_dir())
        .unwrap_or_else(|| root_dir.to_path_buf())
}

fn dir_has_game_host_exe(dir: &Path) -> bool {
    if !dir.is_dir() {
        return false;
    }
    if GAME_HOST_EXES.iter().any(|e| dir.join(e).is_file()) {
        return true;
    }
    if let Ok(rd) = fs::read_dir(dir) {
        for ent in rd.filter_map(|e| e.ok()) {
            if !ent.file_type().map(|t| t.is_file()).unwrap_or(false) {
                continue;
            }
            let n = ent.file_name().to_string_lossy().to_lowercase();
            if is_dynamic_runner_exe_name(&n) && !is_launcher_only_exe(&n) {
                return true;
            }
        }
    }
    false
}

fn detect_runner_exe(root: &Path, bin_dir: &Path) -> Option<PathBuf> {
    // ALWAYS prefer the direct game host binary over wrapper launchers (`larp-launcher.exe`, `vodka-launcher.exe`)
    // so clicking "Play GTA VI" boots the game immediately instead of opening another launcher!
    let direct_hosts = [
        "larp.exe",
        "native-vi.exe",
        "larp-more-better.exe",
        "vodka-continued.exe",
        "vodka_continued.exe",
        "vodka.exe",
        "tequila.exe",
        "victory.exe",
        "revictory.exe",
        "nvictory.exe",
        "cnf.exe",
        "darner.exe",
        "clancy.exe",
        "wingvin.exe",
        "hustler.exe",
        "recomp.exe",
        "gtavi.exe",
        "larp-znver5.exe",
        "larp-alderlake.exe",
    ];
    for name in direct_hosts {
        if is_phantom_helper_exe(name) {
            continue;
        }
        // Check bin_dir first (actual runtime folder), then root
        for dir in [bin_dir, root] {
            let p = dir.join(name);
            if p.is_file() {
                return Some(p);
            }
        }
    }
    // Dynamic fallback for CPU-tuned / fork direct game binaries (skipping launcher-only wrappers)
    for dir in [bin_dir, root] {
        if let Ok(rd) = fs::read_dir(dir) {
            for ent in rd.filter_map(|e| e.ok()) {
                if !ent.file_type().map(|t| t.is_file()).unwrap_or(false) {
                    continue;
                }
                let n = ent.file_name().to_string_lossy().to_string();
                if is_dynamic_runner_exe_name(&n) && !is_launcher_only_exe(&n) {
                    return Some(ent.path());
                }
            }
        }
    }
    // Last-resort fallback: wrapper launcher only if no direct host executable exists
    for name in ["larp-launcher.exe", "vodka-launcher.exe", "tequila-launcher.exe", "launcher.exe"] {
        for dir in [root, bin_dir] {
            let p = dir.join(name);
            if p.is_file() {
                return Some(p);
            }
        }
    }
    None
}

pub fn read_game_dir_from_port(port: &DiscoveredPort) -> Option<PathBuf> {
    if port.runner_exe.as_deref().is_some_and(is_cnf_runner_exe) {
        // `saves_dir` is `<cnf data dir>\GameSave`; `game.txt` beside it holds the full executable path.
        let game_txt = port.saves_dir.parent()?.join("game.txt");
        let txt = fs::read_to_string(game_txt).ok()?;
        let raw = txt.trim_start_matches('\u{feff}').lines().next()?.trim().trim_matches('"');
        let mut dir = PathBuf::from(raw);
        if dir
            .extension()
            .is_some_and(|e| e.eq_ignore_ascii_case("exe"))
        {
            dir.pop();
        }
        return (!dir.as_os_str().is_empty()).then_some(dir);
    }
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

    // LMB v0.9 Moonshot Native (`<root>\larp.exe` where `bin_dir == root_dir`) launches directly with ZERO CLI args!
    // LMB v0.8 Hosted (`<root>\bin\larp.exe` where `bin_dir != root_dir`) requires `run --execute --config ... <game_exe>`.
    let is_hosted_cli_larp = port.bin_dir != port.root_dir
        && fname.starts_with("larp")
        && !fname.contains("launcher")
        && !fname.contains("more-better");

    // CNF 2.0: `cnf.exe <game_scarlett_master.exe>`, as its own `launch.cmd` does. Without it, CNF exits at once.
    let is_cnf = is_cnf_runner_exe(&exe);

    if is_hosted_cli_larp || is_cnf {
        let mut args = Vec::new();
        if is_hosted_cli_larp {
            args.extend(["run".to_string(), "--execute".to_string()]);
            if let Some(ref toml_p) = port.lmb_toml {
                args.push("--config".to_string());
                args.push(toml_p.to_string_lossy().to_string());
            }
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
                format!(
                    "Direct {fname} launch requires a configured GTA VI Game\\ folder (select Game\\ in VicePlus)."
                ),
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
    let mut manifest_count = 0usize;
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
        if entry.file_type().is_file() && lo == "manifest" {
            manifest_count += 1;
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
    if count == 0 && manifest_count > 0 {
        count = manifest_count;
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

/// Inspects a single port directory (accepting `<port_root>`, `<port_root>\bin`, or an outer launcher folder).
/// Follows LMB v0.9 Moonshot Native (`<root>\larp.exe` takes precedence over legacy `<root>\bin\`)
/// and VISE v1.3.0 universal runner rules, while strictly rejecting pure read-only GTA VI `Game\` folders
/// and data/saves-only cache directories!
pub fn inspect_port(dir: &Path) -> Option<DiscoveredPort> {
    if !dir.is_dir() {
        return None;
    }
    // Reject pure read-only GTA VI Game\ folders (has game_scarlett_master.exe / levels.rpf and NO runner exe!)
    // Allow Moonshot in-place native installs where `larp.exe` sits alongside converted assets.
    if (dir.join("game_scarlett_master.exe").is_file() || dir.join("levels.rpf").is_file())
        && !dir_has_game_host_exe(dir)
        && !dir.join("larp-launcher.exe").is_file()
    {
        return None;
    }

    let (root_dir, bin_dir) = if dir
        .file_name()
        .map(|n| n.to_string_lossy().eq_ignore_ascii_case("bin"))
        .unwrap_or(false)
    {
        let parent = dir.parent()?.to_path_buf();
        // If the user explicitly clicked `<lmb_v09>\bin` when `<lmb_v09>\larp.exe` is the actual Moonshot root runtime,
        // redirect cleanly to `<lmb_v09>` so VISE loads next to the real root `larp.exe`!
        if (parent.join("larp.exe").is_file() || parent.join("Native-VI.exe").is_file())
            && (parent.join("larp_runtime.dll").is_file()
                || parent.join("larp_hal.dll").is_file()
                || parent.join("moonshot-setup.json").is_file()
                || parent.join("larp-manifest.json").is_file()
                || !dir_has_game_host_exe(dir))
        {
            (parent.clone(), parent)
        } else {
            (parent, dir.to_path_buf())
        }
    } else if dir_has_game_host_exe(dir) {
        // CRITICAL: Root runtime ALWAYS takes precedence over legacy `bin\`!
        // Covers LMB v0.9.0 / v0.9.1 Moonshot Native (`<root>\larp.exe`), flat Vodka, Tequila, VIctory, Darner, Clancy, WingVIn!
        (dir.to_path_buf(), dir.to_path_buf())
    } else {
        // Check nested runtime subdirectories matching VISE v1.3.0 `_runner_folders`:
        let nested_candidates = [
            "bin",
            "Larp\\bin",
            "runtime\\bin",
            "native",
            "amd",
            "vesper",
            "LARPSLOP",
            "runtime",
            "engine",
            "target\\release",
        ];
        let mut chosen: Option<PathBuf> = None;
        for rel in nested_candidates {
            let sub = dir.join(rel);
            if sub.is_dir()
                && (dir_has_game_host_exe(&sub)
                    || sub.join("xinput1_4.dll").is_file()
                    || sub.join(DISABLED_XINPUT_FILENAME).is_file()
                    || sub.join(".vicefix-attached.json").is_file()
                    || sub.join(".vicefix-beta.json").is_file())
            {
                chosen = Some(sub);
                break;
            }
        }
        // Check versioned launcher trees (`versions/<ver>` or `versions/<ver>/bin`)
        if chosen.is_none() {
            let vers = dir.join("versions");
            if vers.is_dir() {
                if let Ok(rd) = fs::read_dir(&vers) {
                    let mut vdirs: Vec<PathBuf> = rd
                        .filter_map(|e| e.ok())
                        .map(|e| e.path())
                        .filter(|p| p.is_dir())
                        .collect();
                    vdirs.sort();
                    vdirs.reverse();
                    for vd in vdirs {
                        if dir_has_game_host_exe(&vd) {
                            chosen = Some(vd);
                            break;
                        }
                        if dir_has_game_host_exe(&vd.join("bin")) {
                            chosen = Some(vd.join("bin"));
                            break;
                        }
                    }
                }
            }
        }
        if let Some(sub) = chosen {
            (dir.to_path_buf(), sub)
        } else {
            (dir.to_path_buf(), dir.to_path_buf())
        }
    };

    let id = root_dir
        .file_name()
        .map(|s| s.to_string_lossy().to_string())
        .unwrap_or_else(|| "custom-port".into());

    let data_dir = root_dir.join("data").join(TITLE_ID_DIR);
    let lmb_toml_cand = root_dir.join("lmb.toml");
    let lmb_toml = lmb_toml_cand.is_file().then_some(lmb_toml_cand);
    let runner_exe = detect_runner_exe(&root_dir, &bin_dir);
    let (saves_dir, settings_ini) = if runner_exe.as_deref().is_some_and(is_cnf_runner_exe) {
        let la = std::env::var_os("LOCALAPPDATA").map(PathBuf::from);
        let cnf_dir = cnf_data_dir(&root_dir, la.as_deref());
        (cnf_dir.join("GameSave"), cnf_dir.join("settings.ini"))
    } else {
        (data_dir.join("saves"), data_dir.join("settings.ini"))
    };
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

    let mut display_name = known_port_label(&id);
    if root_dir == bin_dir
        && (root_dir.join("larp.exe").is_file() || root_dir.join("Native-VI.exe").is_file())
        && (root_dir.join("larp_runtime.dll").is_file()
            || root_dir.join("larp_hal.dll").is_file()
            || root_dir.join("moonshot-setup.json").is_file()
            || lmb_toml.is_some())
    {
        display_name = format!("{display_name} · Moonshot Native");
    }

    Some(DiscoveredPort {
        display_name,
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

/// Reads VODKA (`app.skuza.vodka`) & Tequila (`app.tequila.launcher`) `launcher-config.json` -> `paths.larpExe`
/// from `%APPDATA%` to locate their real runner executable folders automatically.
pub fn discover_vodka_family_dirs(roaming_appdata: Option<&Path>) -> Vec<PathBuf> {
    let mut out = Vec::new();
    let Some(app) = roaming_appdata else {
        return out;
    };
    for folder in ["app.skuza.vodka", "app.tequila.launcher"] {
        let cfg = app.join(folder).join("launcher-config.json");
        let Ok(txt) = fs::read_to_string(&cfg) else {
            continue;
        };
        let cleaned = txt.trim_start_matches('\u{feff}');
        let Ok(val) = serde_json::from_str::<serde_json::Value>(cleaned) else {
            continue;
        };
        if let Some(raw_exe) = val
            .get("paths")
            .and_then(|p| p.get("larpExe"))
            .and_then(|v| v.as_str())
        {
            let exe = PathBuf::from(raw_exe.trim());
            if exe.is_file() {
                if let Some(parent) = exe.parent() {
                    out.push(parent.to_path_buf());
                }
            }
        }
    }
    out
}

fn is_candidate_runner_folder_name(lo: &str) -> bool {
    if lo.contains("vicefix")
        || lo.contains("install-stage")
        || lo == "larplauncher"
        || lo.starts_with("dev.ac-tech")
    {
        return false;
    }
    lo.contains("larp")
        || lo.contains("lmb")
        || lo.contains("vodka")
        || lo.contains("tequila")
        || lo.contains("victory")
        || lo.contains("cnf")
        || lo.contains("darner")
        || lo.contains("clancy")
        || lo.contains("wingvin")
        || lo.contains("hustler")
        || lo.contains("gtavi")
        || lo.contains("gta6")
        || lo.contains("recomp")
        || lo.contains("enginehook")
}

/// Discovers all installed GTA VI PC ports under `%LOCALAPPDATA%` plus any custom paths.
pub fn discover_ports(local_appdata: Option<&Path>, custom_dirs: &[PathBuf]) -> Vec<DiscoveredPort> {
    discover_ports_with_search_roots(local_appdata, custom_dirs, &[])
}

/// Discovers installed GTA VI PC ports under `%LOCALAPPDATA%`, custom user folders, and optional
/// extra parent directories (e.g., `%APPDATA%`, `%LOCALAPPDATA%\Programs`, `C:\Games`, `D:\Games`, Desktop, Downloads).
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
            "tequila",
            "victory",
            "victory-bogdy-n",
            "revictory",
            "cnf",
            "darner",
            "wingvin",
            "larp",
            "larp-epoch3-frontier",
        ] {
            let p = la.join(name);
            if p.is_dir() {
                candidates.push(p);
            }
        }
        // Scan %LOCALAPPDATA% and %LOCALAPPDATA%\Programs for any runner folder names
        for base in [la.to_path_buf(), la.join("Programs")] {
            if let Ok(entries) = fs::read_dir(&base) {
                for ent in entries.filter_map(|e| e.ok()) {
                    let p = ent.path();
                    if !p.is_dir() {
                        continue;
                    }
                    let lo = ent.file_name().to_string_lossy().to_lowercase();
                    if is_candidate_runner_folder_name(&lo) {
                        candidates.push(p);
                    }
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
                    || (is_candidate_runner_folder_name(&lo) && p.join("bin").is_dir())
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

fn redact_user_path(s: &str) -> String {
    if let Ok(user) = std::env::var("USERNAME") {
        if !user.is_empty() {
            return s
                .replace(&format!("\\Users\\{user}\\"), "\\Users\\<user>\\")
                .replace(&format!("/Users/{user}/"), "/Users/<user>/");
        }
    }
    s.to_string()
}

/// Runs a live, read-only diagnostic on an attached port — checking physical files on disk
/// (detects AV quarantine), LMB blockers (`xinput1_4.dll.off`, `LARP_NO_MODS = "1"`),
/// stale wrong-folder `bin\` installs, and `vise.log` proof that GTA VI actually loaded ViceFix!
pub fn diagnose_port(port: &DiscoveredPort) -> PortDiagnostic {
    let bin = &port.bin_dir;
    let runtime_mode = if port.bin_dir == port.root_dir {
        if port.root_dir.join("larp.exe").is_file()
            && (port.root_dir.join("larp_runtime.dll").is_file()
                || port.root_dir.join("larp_hal.dll").is_file()
                || port.root_dir.join("moonshot-setup.json").is_file())
        {
            "LMB Moonshot Native (root\\larp.exe)".to_string()
        } else {
            "Root / Flat Runner".to_string()
        }
    } else {
        let rel = port
            .bin_dir
            .strip_prefix(&port.root_dir)
            .map(|p| p.to_string_lossy().to_string())
            .unwrap_or_else(|_| "bin".into());
        format!("Subfolder Runner ({rel}\\)")
    };

    let xinput_present = bin.join("xinput1_4.dll").is_file();
    let disabled_present = bin.join(DISABLED_XINPUT_FILENAME).is_file();
    let vise_core_present = bin.join("vise_core.dll").is_file();
    let bridge_present = bin.join("plugins").join("mod_manager_bridge.asi").is_file();
    let casino_script_present = bin.join("scripts").join("leonida_casino.luau").is_file();
    let game_dir_txt_present = bin.join("game-dir.txt").is_file();
    let lmb_vise_off_present = bin.join("xinput1_4.dll.off").is_file();

    let lmb_no_mods_set = port
        .lmb_toml
        .as_ref()
        .and_then(|p| fs::read_to_string(p).ok())
        .map(|txt| {
            txt.lines().any(|l| {
                let t = l.trim();
                let lo = t.to_lowercase();
                (lo.starts_with("larp_no_mods") && (lo.contains("= \"1\"") || lo.ends_with("= 1")))
                    || (lo.starts_with("clean_session") && lo.contains("true"))
                    || (lo.starts_with("clean_launch") && lo.contains("true"))
            })
        })
        .unwrap_or(false);

    let stale_bin_install = port.bin_dir == port.root_dir
        && (port.root_dir.join("bin").join(".vicefix-attached.json").is_file()
            || port.root_dir.join("bin").join(".vicefix-beta.json").is_file()
            || port.root_dir.join("bin").join("vise_core.dll").is_file());

    let vise_log_path = bin.join("vise.log");
    let vise_log_exists = vise_log_path.is_file();
    let vise_log_updated_utc = vise_log_path
        .metadata()
        .ok()
        .and_then(|m| m.modified().ok())
        .map(|st| {
            let dt: chrono::DateTime<chrono::Utc> = st.into();
            dt.format("%Y-%m-%d %H:%M UTC").to_string()
        });

    let mut vise_log_version = None;
    let mut bridge_ready_in_log = false;
    let mut luau_watching_in_log = false;
    let mut plugins_loaded_summary = None;
    let mut log_errors = Vec::new();

    if let Ok(txt) = fs::read_to_string(&vise_log_path) {
        for line in txt.lines() {
            if vise_log_version.is_none() && line.contains("vise_core bootstrap started; version=") {
                if let Some(rest) = line.split("version=").nth(1) {
                    vise_log_version = rest.split(';').next().map(|s| s.trim().to_string());
                }
            }
            if line.contains("[ModManagerBridge]") && line.contains("ready") {
                bridge_ready_in_log = true;
            }
            if line.contains("luau directory watch active") {
                luau_watching_in_log = true;
            }
            if line.contains("plugin directory load complete:") {
                plugins_loaded_summary = Some(line.trim().to_string());
            }
            if (line.contains("[ERROR]") || line.contains("failed to load")) && log_errors.len() < 6 {
                log_errors.push(redact_user_path(line.trim()));
            }
        }
    }

    let (verdict, summary, next_step) = if matches!(port.health, AttachmentHealth::NotAttached) {
        (
            "not_attached".to_string(),
            "VicePlus is not installed in this folder yet.".to_string(),
            "Click Install VicePlus to install it automatically.".to_string(),
        )
    } else if disabled_present && !xinput_present {
        (
            "blocked".to_string(),
            "VicePlus is currently turned off (Original Game mode).".to_string(),
            "Flip the switch back to On, then start GTA VI.".to_string(),
        )
    } else if !xinput_present || !vise_core_present || !bridge_present {
        (
            "missing_files".to_string(),
            "Some VicePlus files are missing (antivirus or a game update may have removed xinput1_4.dll).".to_string(),
            "Allow the folder in Windows Security if blocked, then click Repair files.".to_string(),
        )
    } else if lmb_vise_off_present || lmb_no_mods_set {
        (
            "blocked".to_string(),
            if lmb_no_mods_set {
                "Clean Session is turned on in LMB, which blocks all mods.".to_string()
            } else {
                "Mods are paused in LMB (xinput1_4.dll.off is present).".to_string()
            },
            "Turn off Clean Session in LMB or click Repair files, then launch GTA VI.".to_string(),
        )
    } else if vise_log_exists && bridge_ready_in_log {
        (
            "confirmed_loaded".to_string(),
            format!(
                "Confirmed! VicePlus loaded properly on your last launch ({}).",
                vise_log_updated_utc.as_deref().unwrap_or("recent")
            ),
            "In-game, press Pause -> Mods, visit the Ocean Beach Casino pier, or open your phone.".to_string(),
        )
    } else {
        (
            "installed_not_launched_yet".to_string(),
            if vise_log_exists {
                "GTA VI started loading mods, but did not finish loading VicePlus yet.".to_string()
            } else {
                "VicePlus is installed and ready — launch GTA VI once to verify.".to_string()
            },
            "Click Play GTA VI above, load into Story Mode, then click Check status again.".to_string(),
        )
    };

    let report_lines = [
        format!("VicePlus Diagnostic ({})", port.display_name),
        format!("Runtime Mode: {runtime_mode}"),
        format!("Runtime Dir: {}", redact_user_path(&port.bin_dir.to_string_lossy())),
        format!(
            "Runner Exe: {}",
            port.runner_exe
                .as_ref()
                .map(|p| redact_user_path(&p.to_string_lossy()))
                .unwrap_or_else(|| "none".into())
        ),
        format!("Verdict: {verdict} — {summary}"),
        format!(
            "Files: xinput1_4={xinput_present} vise_core={vise_core_present} bridge={bridge_present} casino={casino_script_present} game_dir_txt={game_dir_txt_present}"
        ),
        format!(
            "Blockers: xinput_off={lmb_vise_off_present} lmb_no_mods={lmb_no_mods_set} stale_bin={stale_bin_install}"
        ),
        format!(
            "vise.log: exists={vise_log_exists} ver={} bridge_ready={bridge_ready_in_log} luau_watch={luau_watching_in_log} updated={}",
            vise_log_version.as_deref().unwrap_or("-"),
            vise_log_updated_utc.as_deref().unwrap_or("-")
        ),
        format!(
            "Plugins: {}",
            plugins_loaded_summary.as_deref().unwrap_or("-")
        ),
        format!(
            "Errors: {}",
            if log_errors.is_empty() {
                "none".to_string()
            } else {
                log_errors.join(" | ")
            }
        ),
    ];

    PortDiagnostic {
        port_id: port.id.clone(),
        display_name: port.display_name.clone(),
        runtime_dir: port.bin_dir.clone(),
        runtime_mode,
        verdict,
        summary,
        next_step,
        xinput_present,
        vise_core_present,
        bridge_present,
        casino_script_present,
        game_dir_txt_present,
        lmb_vise_off_present,
        lmb_no_mods_set,
        stale_bin_install,
        vise_log_exists,
        vise_log_updated_utc,
        vise_log_version,
        bridge_ready_in_log,
        luau_watching_in_log,
        plugins_loaded_summary,
        log_errors,
        sanitized_report: report_lines.join("\n"),
    }
}
