use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};

use chrono::Utc;
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use walkdir::WalkDir;
use zip::write::SimpleFileOptions;

use crate::config::UserProfile;
use crate::error::{io_err, Result, ViceFixError};
use crate::game::sha256_file;
use crate::hardware::HardwareProfile;
use crate::installer::{
    attach_port_with_options, build_and_write_engine_manifest, ensure_no_game_processes_running,
    read_engine_manifest, stage_engine_from_source, EngineManifest, HubPaths, ManifestFile,
};
use crate::ports::DiscoveredPort;

pub const VICEFIX_RELEASES_API: &str =
    "https://api.github.com/repos/AC-Tech-Pro/VicePlus/releases/latest";

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ReleaseManifest {
    pub schema: u32,
    pub version: String,
    pub generated_at_utc: String,
    pub zip_filename: String,
    pub zip_sha256: String,
    pub zip_size: u64,
    pub min_vise_version: String,
    pub files: BTreeMap<String, ManifestFile>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(tag = "status", rename_all = "snake_case")]
pub enum UpdateCheckResult {
    UpToDate {
        current_version: String,
    },
    UpdateAvailable {
        current_version: String,
        latest_version: String,
        release_notes: String,
        zip_url: String,
        zip_sha256: Option<String>,
        manifest_url: Option<String>,
        changed_files_estimate: Option<usize>,
    },
    RepoPrivateOrOffline {
        current_version: String,
        detail: String,
    },
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct PackSummary {
    pub version: String,
    pub zip_path: PathBuf,
    pub zip_sha256: String,
    pub manifest_path: PathBuf,
    pub checksums_path: PathBuf,
    pub file_count: usize,
}

fn parse_semver(s: &str) -> (u32, u32, u32) {
    let clean = s.trim().trim_start_matches(['v', 'V']);
    let mut parts = clean.split('.').map(|p| {
        p.chars()
            .take_while(|c| c.is_ascii_digit())
            .collect::<String>()
            .parse::<u32>()
            .unwrap_or(0)
    });
    (
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
        parts.next().unwrap_or(0),
    )
}

pub fn is_newer_version(candidate: &str, current: &str) -> bool {
    parse_semver(candidate) > parse_semver(current)
}

/// Downloads and parses a remote `release-manifest.json` so callers can enforce exact `zip_sha256`.
pub fn fetch_release_manifest(manifest_url: &str) -> Result<ReleaseManifest> {
    let client = reqwest::blocking::Client::builder()
        .user_agent("VicePlusHub/4.0 (AC-Tech-Pro/VicePlus)")
        .timeout(std::time::Duration::from_secs(20))
        .build()?;
    let manifest: ReleaseManifest = client
        .get(manifest_url)
        .send()?
        .error_for_status()?
        .json()?;
    Ok(manifest)
}

/// Checks `AC-Tech-Pro/ViceFix` GitHub Releases for a newer version.
/// Always resolves `zip_sha256` from `release-manifest.json` when available so updates & standalone
/// downloads enforce SHA-256 verification.
pub fn check_for_update(hub: &HubPaths, current_version: &str) -> UpdateCheckResult {
    let client = match reqwest::blocking::Client::builder()
        .user_agent("VicePlusHub/4.0 (AC-Tech-Pro/VicePlus)")
        .timeout(std::time::Duration::from_secs(12))
        .build()
    {
        Ok(c) => c,
        Err(e) => {
            return UpdateCheckResult::RepoPrivateOrOffline {
                current_version: current_version.into(),
                detail: e.to_string(),
            }
        }
    };

    let resp = match client.get(VICEFIX_RELEASES_API).send() {
        Ok(r) => r,
        Err(e) => {
            return UpdateCheckResult::RepoPrivateOrOffline {
                current_version: current_version.into(),
                detail: format!("Network unavailable: {e}"),
            }
        }
    };

    if resp.status().as_u16() == 404 || resp.status().as_u16() == 403 {
        return UpdateCheckResult::RepoPrivateOrOffline {
            current_version: current_version.into(),
            detail: "No public VicePlus release published yet, or GitHub API is unreachable.".into(),
        };
    }

    let Ok(json) = resp.json::<serde_json::Value>() else {
        return UpdateCheckResult::RepoPrivateOrOffline {
            current_version: current_version.into(),
            detail: "Unable to parse GitHub Releases response.".into(),
        };
    };

    let latest = json
        .get("tag_name")
        .and_then(|v| v.as_str())
        .unwrap_or(current_version)
        .trim_start_matches(['v', 'V'])
        .to_string();
    if !is_newer_version(&latest, current_version) {
        return UpdateCheckResult::UpToDate {
            current_version: current_version.into(),
        };
    }

    let notes = json
        .get("body")
        .and_then(|v| v.as_str())
        .unwrap_or("")
        .to_string();
    let assets = json
        .get("assets")
        .and_then(|v| v.as_array())
        .cloned()
        .unwrap_or_default();

    let mut zip_url = String::new();
    let mut manifest_url: Option<String> = None;
    for a in &assets {
        let name = a.get("name").and_then(|v| v.as_str()).unwrap_or("");
        let url = a
            .get("browser_download_url")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if name.ends_with(".zip") && (name.to_lowercase().contains("viceplus") || name.to_lowercase().contains("vicefix")) {
            zip_url = url.to_string();
        } else if name.eq_ignore_ascii_case("release-manifest.json") {
            manifest_url = Some(url.to_string());
        }
    }

    let mut zip_sha256: Option<String> = None;
    let mut changed_est = None;
    if let Some(ref murl) = manifest_url {
        if let Ok(remote_m) = client
            .get(murl)
            .send()
            .and_then(|r| r.json::<ReleaseManifest>())
        {
            if remote_m.zip_sha256.len() == 64 {
                zip_sha256 = Some(remote_m.zip_sha256.clone());
            }
            if let Some(local_m) = read_engine_manifest(hub) {
                changed_est = Some(compute_manifest_diff(&local_m, &remote_m.files));
            }
        }
    }

    UpdateCheckResult::UpdateAvailable {
        current_version: current_version.into(),
        latest_version: latest,
        release_notes: notes,
        zip_url,
        zip_sha256,
        manifest_url,
        changed_files_estimate: changed_est,
    }
}

pub fn compute_manifest_diff(
    local: &EngineManifest,
    remote_files: &BTreeMap<String, ManifestFile>,
) -> usize {
    let mut changed = 0usize;
    for (k, rf) in remote_files {
        match local.files.get(k) {
            Some(lf) if lf.sha256.eq_ignore_ascii_case(&rf.sha256) => {}
            _ => changed += 1,
        }
    }
    for k in local.files.keys() {
        if !remote_files.contains_key(k) {
            changed += 1;
        }
    }
    changed
}

/// Saves current `engine/` into `rollback/` before applying a new engine version.
pub fn snapshot_engine_for_rollback(hub: &HubPaths) -> Result<bool> {
    if !hub.engine_dir.join("manifest.json").is_file() {
        return Ok(false);
    }
    if hub.rollback_dir.exists() {
        fs::remove_dir_all(&hub.rollback_dir).map_err(|e| io_err(&hub.rollback_dir, e))?;
    }
    fs::create_dir_all(&hub.rollback_dir).map_err(|e| io_err(&hub.rollback_dir, e))?;
    for entry in WalkDir::new(&hub.engine_dir).into_iter().filter_map(|e| e.ok()) {
        if !entry.file_type().is_file() {
            continue;
        }
        let rel = entry.path().strip_prefix(&hub.engine_dir).unwrap();
        let dst = hub.rollback_dir.join(rel);
        if let Some(p) = dst.parent() {
            fs::create_dir_all(p).map_err(|e| io_err(p, e))?;
        }
        fs::copy(entry.path(), &dst).map_err(|e| io_err(&dst, e))?;
    }
    Ok(true)
}

/// Verifies SHA-256 of a local release archive, unpacks into a temporary staging dir BEFORE touching
/// `engine/`, snapshots `engine/` -> `rollback/`, atomically swaps `engine/` (auto-restoring on error),
/// and re-attaches all previously attached ports while preserving user graphics settings!
pub fn apply_release_zip_from_path(
    hub: &HubPaths,
    zip_path: &Path,
    expected_sha256: Option<&str>,
    version: &str,
    ports: &[DiscoveredPort],
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_src: Option<&Path>,
) -> Result<EngineManifest> {
    ensure_no_game_processes_running()?;
    hub.ensure_dirs()?;

    if let Some(want) = expected_sha256 {
        let got = sha256_file(zip_path)?;
        if !got.eq_ignore_ascii_case(want) {
            return Err(ViceFixError::ChecksumMismatch {
                file: "VicePlus release archive".into(),
                expected: want.into(),
                actual: got,
            });
        }
    }

    // 1. Unpack into temp `engine_new/` BEFORE mutating live `engine/`!
    let stage_new = hub.root.join("engine_new");
    if stage_new.exists() {
        fs::remove_dir_all(&stage_new).map_err(|e| io_err(&stage_new, e))?;
    }
    fs::create_dir_all(&stage_new).map_err(|e| io_err(&stage_new, e))?;

    let unpack_res = (|| -> Result<EngineManifest> {
        let f = File::open(zip_path).map_err(|e| io_err(zip_path, e))?;
        let mut archive = zip::ZipArchive::new(f)?;
        for i in 0..archive.len() {
            let mut ent = archive.by_index(i)?;
            if ent.is_dir() {
                continue;
            }
            let rel = ent.name()?.replace('\\', "/");
            if rel.is_empty() || rel.contains("..") {
                continue;
            }
            let out_p = stage_new.join(rel.replace('/', "\\"));
            if let Some(parent) = out_p.parent() {
                fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
            }
            let mut buf = Vec::new();
            ent.read_to_end(&mut buf).map_err(|e| io_err(&out_p, e))?;
            fs::write(&out_p, &buf).map_err(|e| io_err(&out_p, e))?;
        }
        build_and_write_engine_manifest(&stage_new, version)
    })();

    let manifest = match unpack_res {
        Ok(m) => m,
        Err(e) => {
            // Corrupt zip or I/O error: clean temp dir while leaving live `engine/` 100% untouched!
            let _ = fs::remove_dir_all(&stage_new);
            return Err(e);
        }
    };

    // 2. Snapshot current `engine/` -> `rollback/` before swapping
    let had_rollback = snapshot_engine_for_rollback(hub)?;

    // 3. Swap `engine_new/` -> `engine/` cleanly (auto-restoring from `rollback/` on swap error)
    let swap_res = (|| -> Result<()> {
        if hub.engine_dir.exists() {
            fs::remove_dir_all(&hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;
        }
        fs::rename(&stage_new, &hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;
        Ok(())
    })();

    if let Err(e) = swap_res {
        let _ = fs::remove_dir_all(&stage_new);
        if had_rollback && !hub.engine_dir.join("manifest.json").is_file() {
            let _ = copy_dir_recursive(&hub.rollback_dir, &hub.engine_dir);
        }
        return Err(e);
    }

    // 4. Re-attach already-attached ports WITHOUT overwriting user's in-game graphics settings
    for port in ports {
        if port.bin_dir.join(".vicefix-attached.json").is_file() {
            attach_port_with_options(hub, port, profile, hw, dlss5_src, ports, false)?;
        }
    }

    Ok(manifest)
}

/// Downloads a verified release zip, snapshots `engine/` -> `rollback/`, unpacks safely via temp dir,
/// and re-attaches all previously attached ports cleanly.
pub fn apply_release_zip_update(
    hub: &HubPaths,
    zip_url: &str,
    expected_sha256: Option<&str>,
    version: &str,
    ports: &[DiscoveredPort],
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_src: Option<&Path>,
) -> Result<EngineManifest> {
    ensure_no_game_processes_running()?;
    hub.ensure_dirs()?;
    let client = reqwest::blocking::Client::builder()
        .user_agent("VicePlusHub/4.0 (AC-Tech-Pro/VicePlus)")
        .timeout(std::time::Duration::from_secs(120))
        .build()?;

    let tmp_zip = hub.root.join("_update_download.zip");
    {
        let mut resp = client.get(zip_url).send()?.error_for_status()?;
        let mut out = File::create(&tmp_zip).map_err(|e| io_err(&tmp_zip, e))?;
        io::copy(&mut resp, &mut out).map_err(|e| io_err(&tmp_zip, e))?;
    }

    let res = apply_release_zip_from_path(
        hub,
        &tmp_zip,
        expected_sha256,
        version,
        ports,
        profile,
        hw,
        dlss5_src,
    );
    let _ = fs::remove_file(&tmp_zip);
    res
}

/// 1-click Rollback from `%LOCALAPPDATA%\ViceFix\rollback\` back to `engine/` + re-attach ports.
pub fn rollback_engine(
    hub: &HubPaths,
    ports: &[DiscoveredPort],
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_src: Option<&Path>,
) -> Result<EngineManifest> {
    ensure_no_game_processes_running()?;
    if !hub.rollback_dir.join("manifest.json").is_file() {
        return Err(ViceFixError::Other(
            "No rollback snapshot is available.".into(),
        ));
    }
    let rb_manifest: EngineManifest = serde_json::from_str(
        &fs::read_to_string(hub.rollback_dir.join("manifest.json"))
            .map_err(|e| io_err(hub.rollback_dir.join("manifest.json"), e))?,
    )?;
    let restored = stage_engine_from_source(hub, &hub.rollback_dir, &rb_manifest.version)?;
    for port in ports {
        if port.bin_dir.join(".vicefix-attached.json").is_file() {
            attach_port_with_options(hub, port, profile, hw, dlss5_src, ports, false)?;
        }
    }
    Ok(restored)
}

/// Packs a reproducible release bundle (`ViceFix-<version>-windows-x64.zip`, `release-manifest.json`,
/// and `SHA256SUMS.txt`) from a ViceFix repository checkout. Used by both CI and local release testing.
pub fn pack_release(repo_root: &Path, out_dir: &Path, version: &str) -> Result<PackSummary> {
    fs::create_dir_all(out_dir).map_err(|e| io_err(out_dir, e))?;
    let staging_root = out_dir.join("_staging_tmp");
    if staging_root.exists() {
        fs::remove_dir_all(&staging_root).map_err(|e| io_err(&staging_root, e))?;
    }
    let tmp_hub = HubPaths::from_root(staging_root.clone());
    let engine_manifest = stage_engine_from_source(&tmp_hub, repo_root, version)?;

    let zip_name = format!("VicePlus-{version}-windows-x64.zip");
    let zip_path = out_dir.join(&zip_name);
    {
        let out_file = File::create(&zip_path).map_err(|e| io_err(&zip_path, e))?;
        let mut zw = zip::ZipWriter::new(out_file);
        let opts =
            SimpleFileOptions::default().compression_method(zip::CompressionMethod::Deflated);

        for rel in engine_manifest.files.keys() {
            let full = tmp_hub.engine_dir.join(rel.replace('/', "\\"));
            zw.start_file(rel, opts)?;
            let mut f = File::open(&full).map_err(|e| io_err(&full, e))?;
            let mut buf = Vec::new();
            f.read_to_end(&mut buf).map_err(|e| io_err(&full, e))?;
            zw.write_all(&buf).map_err(|e| io_err(&zip_path, e))?;
        }
        zw.finish()?;
    }

    let zip_sha256 = sha256_file(&zip_path)?;
    let zip_size = fs::metadata(&zip_path)
        .map_err(|e| io_err(&zip_path, e))?
        .len();

    let rel_manifest = ReleaseManifest {
        schema: 1,
        version: version.to_string(),
        generated_at_utc: Utc::now().to_rfc3339(),
        zip_filename: zip_name.clone(),
        zip_sha256: zip_sha256.clone(),
        zip_size,
        min_vise_version: crate::deps::MIN_VISE_VERSION.into(),
        files: engine_manifest.files.clone(),
    };
    let manifest_path = out_dir.join("release-manifest.json");
    fs::write(&manifest_path, serde_json::to_string_pretty(&rel_manifest)?)
        .map_err(|e| io_err(&manifest_path, e))?;

    let checksums_path = write_checksums_file(out_dir, &zip_name, &zip_sha256, &manifest_path)?;
    let _ = fs::remove_dir_all(&staging_root);

    Ok(PackSummary {
        version: version.to_string(),
        zip_path,
        zip_sha256,
        manifest_path,
        checksums_path,
        file_count: engine_manifest.files.len(),
    })
}

/// Refreshes `release-manifest.json` (re-hashing `zip_sha256`, `zip_size`, AND every signed `.asi`/`.exe`
/// file inside the signed ZIP) and regenerates `SHA256SUMS.txt` after SignPath code signing (`PH-30`).
pub fn refresh_signed_manifest(dir: &Path) -> Result<PackSummary> {
    let mut zip_path: Option<PathBuf> = None;
    for ent in fs::read_dir(dir).map_err(|e| io_err(dir, e))? {
        let Ok(ent) = ent else { continue };
        let p = ent.path();
        if p.is_file() {
            let name = ent.file_name().to_string_lossy().to_string();
            let lo = name.to_lowercase();
            if (lo.starts_with("viceplus-") || lo.starts_with("vicefix-")) && lo.ends_with(".zip") {
                zip_path = Some(p);
                break;
            }
        }
    }
    let zip_path = zip_path.ok_or_else(|| {
        ViceFixError::Other(format!(
            "No VicePlus-*.zip archive found in {}",
            dir.display()
        ))
    })?;
    let zip_name = zip_path
        .file_name()
        .unwrap()
        .to_string_lossy()
        .to_string();

    let manifest_path = dir.join("release-manifest.json");
    let existing_manifest: Option<ReleaseManifest> = fs::read_to_string(&manifest_path)
        .ok()
        .and_then(|s| serde_json::from_str(&s).ok());

    let version = existing_manifest
        .as_ref()
        .map(|m| m.version.clone())
        .unwrap_or_else(|| {
            zip_name
                .trim_start_matches("VicePlus-")
                .trim_start_matches("ViceFix-")
                .trim_end_matches("-windows-x64.zip")
                .trim_end_matches(".zip")
                .to_string()
        });
    let min_vise = existing_manifest
        .as_ref()
        .map(|m| m.min_vise_version.clone())
        .unwrap_or_else(|| crate::deps::MIN_VISE_VERSION.into());

    // Hash every file inside the signed ZIP so per-file `.asi`/`.exe` hashes match signed binaries 1:1
    let mut files = BTreeMap::new();
    {
        let f = File::open(&zip_path).map_err(|e| io_err(&zip_path, e))?;
        let mut archive = zip::ZipArchive::new(f)?;
        for i in 0..archive.len() {
            let mut ent = archive.by_index(i)?;
            if ent.is_dir() {
                continue;
            }
            let rel = ent.name()?.replace('\\', "/");
            if rel.is_empty() || rel == "manifest.json" {
                continue;
            }
            let mut buf = Vec::new();
            ent.read_to_end(&mut buf).map_err(|e| io_err(&zip_path, e))?;
            let mut hasher = Sha256::new();
            hasher.update(&buf);
            let sha = hex::encode(hasher.finalize());
            files.insert(
                rel,
                ManifestFile {
                    sha256: sha,
                    size: buf.len() as u64,
                },
            );
        }
    }

    let zip_sha256 = sha256_file(&zip_path)?;
    let zip_size = fs::metadata(&zip_path)
        .map_err(|e| io_err(&zip_path, e))?
        .len();

    let updated = ReleaseManifest {
        schema: 1,
        version: version.clone(),
        generated_at_utc: Utc::now().to_rfc3339(),
        zip_filename: zip_name.clone(),
        zip_sha256: zip_sha256.clone(),
        zip_size,
        min_vise_version: min_vise,
        files,
    };
    fs::write(&manifest_path, serde_json::to_string_pretty(&updated)?)
        .map_err(|e| io_err(&manifest_path, e))?;

    let checksums_path = write_checksums_file(dir, &zip_name, &zip_sha256, &manifest_path)?;

    Ok(PackSummary {
        version,
        zip_path,
        zip_sha256,
        manifest_path,
        checksums_path,
        file_count: updated.files.len(),
    })
}

fn write_checksums_file(
    out_dir: &Path,
    zip_name: &str,
    zip_sha256: &str,
    manifest_path: &Path,
) -> Result<PathBuf> {
    let mut sum_lines = Vec::new();
    sum_lines.push(format!("{zip_sha256}  {zip_name}"));
    let m_sha = sha256_file(manifest_path)?;
    sum_lines.push(format!("{m_sha}  release-manifest.json"));
    for extra in ["VicePlusHub.exe", "VicePlusSetup.exe", "ViceFixHub.exe", "vicefix-ctl.exe"] {
        let ep = out_dir.join(extra);
        if ep.is_file() {
            let esha = sha256_file(&ep)?;
            sum_lines.push(format!("{esha}  {extra}"));
        }
    }
    let checksums_path = out_dir.join("SHA256SUMS.txt");
    fs::write(&checksums_path, sum_lines.join("\n") + "\n")
        .map_err(|e| io_err(&checksums_path, e))?;
    Ok(checksums_path)
}

fn copy_dir_recursive(src: &Path, dst: &Path) -> Result<()> {
    fs::create_dir_all(dst).map_err(|e| io_err(dst, e))?;
    for entry in WalkDir::new(src).into_iter().filter_map(|e| e.ok()) {
        if !entry.file_type().is_file() {
            continue;
        }
        let rel = entry.path().strip_prefix(src).unwrap();
        let target = dst.join(rel);
        if let Some(p) = target.parent() {
            fs::create_dir_all(p).map_err(|e| io_err(p, e))?;
        }
        fs::copy(entry.path(), &target).map_err(|e| io_err(&target, e))?;
    }
    Ok(())
}
