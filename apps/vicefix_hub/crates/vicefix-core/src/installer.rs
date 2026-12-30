use std::collections::{BTreeMap, HashMap, HashSet};
use std::ffi::OsStr;
use std::fs::{self, File};
use std::io::{Read, Write};
use std::os::windows::ffi::OsStrExt;
use std::path::{Path, PathBuf};

use chrono::Utc;
use serde::{Deserialize, Serialize};
use walkdir::WalkDir;
use windows::core::PCWSTR;
use windows::Win32::System::Registry::{
    RegCloseKey, RegCreateKeyExW, RegDeleteTreeW, RegSetValueExW, HKEY, HKEY_CURRENT_USER,
    KEY_WRITE, REG_DWORD, REG_OPTION_NON_VOLATILE, REG_SZ,
};
use zip::write::SimpleFileOptions;

use crate::config::{apply_plugin_configs, compute_settings_ini_overrides, patch_ini_preserving_comments, save_profile, UserProfile};
use crate::deps::ensure_vise_cached;
use crate::error::{io_err, Result, ViceFixError};
use crate::game::{sha256_file, DLSS5_FP16_SHA256};
use crate::hardware::HardwareProfile;
use crate::modules::is_path_enabled;
use crate::ports::{inspect_port, DiscoveredPort, ModifiedEntry, PortReceipt, ReceiptEntry};

pub const VICEFIX_VERSION: &str = env!("CARGO_PKG_VERSION");
const UNINSTALL_REG_SUBKEY: &str = "Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\ViceFix";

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
        Ok(Self::from_root(la.join("ViceFix")))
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
///   - Or a pre-structured release directory (`plugins/`, `scripts/`, `mods/`).
pub fn stage_engine_from_source(hub: &HubPaths, source_dir: &Path, version: &str) -> Result<EngineManifest> {
    hub.ensure_dirs()?;

    // Clean old engine contents cleanly before restaging
    if hub.engine_dir.exists() {
        fs::remove_dir_all(&hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;
    }
    fs::create_dir_all(&hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;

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
                    let dst = hub.engine_dir.join("plugins").join(ent.file_name());
                    copy_file_mkparent(&p, &dst)?;
                }
            }
        }

        // 2. Default INI & JSON configs
        let cfg_dir = source_dir.join("src").join("configs");
        if cfg_dir.is_dir() {
            for ent in fs::read_dir(&cfg_dir).map_err(|e| io_err(&cfg_dir, e))? {
                let Ok(ent) = ent else { continue };
                let p = ent.path();
                let ext = p.extension().and_then(|s| s.to_str()).unwrap_or("").to_lowercase();
                if p.is_file() && (ext == "ini" || ext == "json") {
                    let dst = hub.engine_dir.join("plugins").join(ent.file_name());
                    copy_file_mkparent(&p, &dst)?;
                }
            }
        }

        // 3. Luau scripts & shared libs
        copy_tree_filtered(
            &source_dir.join("src").join("scripts"),
            &hub.engine_dir.join("scripts"),
            &|p| p.extension().and_then(|s| s.to_str()) == Some("luau"),
        )?;

        // 4. Custom icons & studio voices
        let icons_src = source_dir.join("src").join("assets").join("icons");
        if icons_src.is_dir() {
            copy_tree_filtered(&icons_src, &hub.engine_dir.join("scripts").join("leonida_icons"), &|_| true)?;
        }
        let voices_src = source_dir.join("src").join("assets").join("voices");
        if voices_src.is_dir() {
            copy_tree_filtered(&voices_src, &hub.engine_dir.join("scripts").join("leonida_voices"), &|_| true)?;
        }

        // 5. Exact 4 standalone 3D Phone Apps (`sunshine`, `leonida-motors`, `leonida-marine`, `leonida-aviation`)
        for app in ["sunshine", "leonida-motors", "leonida-marine", "leonida-aviation"] {
            let src_app = source_dir.join("src").join("phone").join("apps").join(app);
            if src_app.is_dir() {
                let dst_app = hub
                    .engine_dir
                    .join("scripts")
                    .join("real_garages_phone")
                    .join("apps")
                    .join(app);
                copy_tree_filtered(&src_app, &dst_app, &|_| true)?;
            }
        }

        // 6. Optional compiled Vice City Casino 3D stream assets
        let cas_src = source_dir.join("build").join("casino_stream");
        if cas_src.join("stream").is_dir() {
            copy_tree_filtered(&cas_src, &hub.engine_dir.join("mods"), &|_| true)?;
        }
    } else {
        // Pre-structured engine bundle directory (`plugins/`, `scripts/`, `mods/`)
        copy_tree_filtered(source_dir, &hub.engine_dir, &|p| {
            p.file_name().and_then(|s| s.to_str()) != Some("manifest.json")
        })?;
    }

    build_and_write_engine_manifest(&hub.engine_dir, version)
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

/// Creates a timestamped ZIP archive of `<port>\data\7952987A\saves\` before modifying any port.
/// Returns `Ok(None)` if the port has no saves yet.
pub fn backup_port_saves(hub: &HubPaths, port: &DiscoveredPort) -> Result<Option<PathBuf>> {
    if !port.saves_dir.is_dir() {
        return Ok(None);
    }
    let save_files: Vec<PathBuf> = WalkDir::new(&port.saves_dir)
        .into_iter()
        .filter_map(|e| e.ok())
        .filter(|e| e.file_type().is_file())
        .map(|e| e.into_path())
        .collect();
    if save_files.is_empty() {
        return Ok(None);
    }

    fs::create_dir_all(&hub.saves_backups_dir).map_err(|e| io_err(&hub.saves_backups_dir, e))?;
    let stamp = Utc::now().format("%Y%m%d_%H%M%S");
    let zip_path = hub
        .saves_backups_dir
        .join(format!("{}_saves_{}.zip", sanitize_id(&port.id), stamp));
    let out_file = File::create(&zip_path).map_err(|e| io_err(&zip_path, e))?;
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
    zw.finish()?;
    Ok(Some(zip_path))
}

/// Transactionally attaches ViceFix (+ VISE if missing) into a port's `bin\` directory.
/// Preserves existing receipts' original `modified` backups on re-attach/repair so uninstall
/// ALWAYS restores the exact pre-ViceFix vanilla state!
pub fn attach_port(
    hub: &HubPaths,
    port: &DiscoveredPort,
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_verified_src: Option<&Path>,
    all_ports_for_vise_harvest: &[DiscoveredPort],
) -> Result<AttachSummary> {
    hub.ensure_dirs()?;

    let manifest = read_engine_manifest(hub).ok_or_else(|| {
        ViceFixError::Other("ViceFix engine is not staged in %LOCALAPPDATA%\\ViceFix\\engine yet.".into())
    })?;

    // 1. Pre-install save backup (only created if this port hasn't been attached before)
    let receipt_path = port.bin_dir.join(".vicefix-attached.json");
    let prior_receipt: Option<PortReceipt> = fs::read_to_string(&receipt_path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok());

    let save_backup_zip = if prior_receipt.is_none() {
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
    let prior_created_set: HashSet<String> = prior_receipt
        .as_ref()
        .map(|pr| pr.created.iter().map(|c| c.rel_path.to_lowercase()).collect())
        .unwrap_or_default();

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

    // 2. Ensure VISE dependency is present in port; if missing, install from hub's deps/vise/ cache!
    if !port.has_vise {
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
            let linked = link_or_copy(entry.path(), &dst)?;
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
    } else if let Some(ref pr) = prior_receipt {
        // Retain prior VISE dep entries if VISE was installed by ViceFix on an earlier attach
        for ent in &pr.created {
            if ent.is_vise_dep && created_keys.insert(ent.rel_path.to_lowercase()) {
                created_entries.push(ent.clone());
            }
        }
    }

    // 3. Remove any previously-created ViceFix files that belong to now-disabled modules!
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

    // 4. Hardlink (or copy) all enabled ViceFix engine files into `<port>\bin\`
    let has_rgvi = port.has_rgvi_phone;
    for (rel, mf) in &manifest.files {
        if !is_path_enabled(rel, &profile.enabled_modules) {
            continue;
        }
        // Coexistence guard: if Real Garages VI owns `sunshine/` with `marv.png`, don't overwrite its `icon.png`/`app.json`
        if has_rgvi
            && rel.starts_with("scripts/real_garages_phone/apps/sunshine/")
            && port
                .bin_dir
                .join("scripts\\real_garages_phone\\apps\\sunshine\\marv.png")
                .is_file()
            && (rel.ends_with("icon.png") || rel.ends_with("app.json"))
        {
            continue;
        }

        let src = hub.engine_dir.join(rel.replace('/', "\\"));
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
            copy_file_mkparent(&src, &dst)?;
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
            created_entries.push(ReceiptEntry {
                rel_path: rel.clone(),
                sha256: mf.sha256.clone(),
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

    // 7. Apply GraphicsPreset to `<port>\data\7952987A\settings.ini` (backing up original byte-for-byte first!)
    let gfx_overrides = compute_settings_ini_overrides(&profile.graphics_preset, hw);
    if !gfx_overrides.is_empty() {
        record_existing_file_backup(&port.settings_ini)?;
        patch_ini_preserving_comments(&port.settings_ini, &gfx_overrides)?;
    }

    // 8. Write transactional receipt `<port>\bin\.vicefix-attached.json`
    let mut modified_vec: Vec<ModifiedEntry> = modified_map.into_values().collect();
    modified_vec.sort_by(|a, b| a.rel_to_port_root.cmp(&b.rel_to_port_root));
    created_entries.sort_by(|a, b| a.rel_path.cmp(&b.rel_path));

    let receipt = PortReceipt {
        schema: 1,
        vicefix_version: manifest.version,
        attached_at_utc: Utc::now().to_rfc3339(),
        enabled_modules: profile.enabled_modules.clone(),
        created: created_entries,
        modified: modified_vec,
    };
    fs::write(&receipt_path, serde_json::to_string_pretty(&receipt)?)
        .map_err(|e| io_err(&receipt_path, e))?;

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

/// Repairs an attached port after a port update wipes or drifts files.
pub fn repair_port(
    hub: &HubPaths,
    port: &DiscoveredPort,
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_verified_src: Option<&Path>,
    all_ports: &[DiscoveredPort],
) -> Result<AttachSummary> {
    attach_port(hub, port, profile, hw, dlss5_verified_src, all_ports)
}

/// Safely mirrors GTA VI story saves from `source_port` into selected `target_ports`,
/// taking a timestamped safety backup of every target port's saves BEFORE overwriting anything!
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

        for entry in WalkDir::new(&source_port.saves_dir).into_iter().filter_map(|e| e.ok()) {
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
    let receipt_path = port.bin_dir.join(".vicefix-attached.json");
    let Ok(txt) = fs::read_to_string(&receipt_path) else {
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
        "scripts/real_garages_phone/apps/leonida-motors/pics",
        "scripts/real_garages_phone/apps/leonida-motors",
        "scripts/real_garages_phone/apps/leonida-marine/pics",
        "scripts/real_garages_phone/apps/leonida-marine",
        "scripts/real_garages_phone/apps/leonida-aviation/pics",
        "scripts/real_garages_phone/apps/leonida-aviation",
        "mods/stream/vicefix_casino",
        "mods/textures/vicefix_casino",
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

    Ok((removed, restored))
}

/// Performs a complete, 100% save-safe uninstall across all attached ports and cleans the central store.
pub fn uninstall_all(
    hub: &HubPaths,
    ports: &[DiscoveredPort],
    keep_user_data: bool,
    unregister_windows_entry: bool,
) -> Result<UninstallSummary> {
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
    if !keep_user_data && hub.user_dir.is_dir() {
        let _ = fs::remove_dir_all(&hub.user_dir);
    }
    if unregister_windows_entry {
        let _ = unregister_windows_uninstall();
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
        let install_loc = hub_exe_path
            .parent()
            .map(|p| p.to_string_lossy().to_string())
            .unwrap_or_default();

        set_reg_sz(hkey, "DisplayName", "ViceFix — GTA VI Enhancement Engine");
        set_reg_sz(hkey, "DisplayVersion", version);
        set_reg_sz(hkey, "Publisher", "AC Tech");
        set_reg_sz(hkey, "URLInfoAbout", "https://github.com/AC-Tech-Pro/ViceFix");
        set_reg_sz(hkey, "DisplayIcon", &exe_str);
        set_reg_sz(hkey, "InstallLocation", &install_loc);
        set_reg_sz(hkey, "UninstallString", &uninstall_cmd);
        set_reg_sz(hkey, "QuietUninstallString", &format!("\"{exe_str}\" --uninstall --keep-user"));
        set_reg_dword(hkey, "NoModify", 0);
        set_reg_dword(hkey, "NoRepair", 0);

        let _ = RegCloseKey(hkey);
    }
    Ok(())
}

pub fn unregister_windows_uninstall() -> Result<()> {
    let subkey = to_wide(UNINSTALL_REG_SUBKEY);
    unsafe {
        let _ = RegDeleteTreeW(HKEY_CURRENT_USER, PCWSTR(subkey.as_ptr()));
    }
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
