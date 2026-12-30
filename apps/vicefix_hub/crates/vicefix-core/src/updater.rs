use std::collections::BTreeMap;
use std::fs::{self, File};
use std::io::{self, Read, Write};
use std::path::{Path, PathBuf};

use chrono::Utc;
use serde::{Deserialize, Serialize};
use walkdir::WalkDir;
use zip::write::SimpleFileOptions;

use crate::config::UserProfile;
use crate::error::{io_err, Result, ViceFixError};
use crate::game::sha256_file;
use crate::hardware::HardwareProfile;
use crate::installer::{
    attach_port, build_and_write_engine_manifest, read_engine_manifest, stage_engine_from_source,
    EngineManifest, HubPaths, ManifestFile,
};
use crate::ports::DiscoveredPort;

pub const VICEFIX_RELEASES_API: &str =
    "https://api.github.com/repos/AC-Tech-Pro/ViceFix/releases/latest";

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

/// Checks `AC-Tech-Pro/ViceFix` GitHub Releases for a newer version.
/// Gracefully reports `RepoPrivateOrOffline` when offline or while the repository is private (HTTP 404).
pub fn check_for_update(hub: &HubPaths, current_version: &str) -> UpdateCheckResult {
    let client = match reqwest::blocking::Client::builder()
        .user_agent("ViceFixHub/4.0 (AC-Tech-Pro/ViceFix)")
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
            detail: "Repository is currently private or has no public release yet.".into(),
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
        if name.ends_with(".zip") && name.to_lowercase().contains("vicefix") {
            zip_url = url.to_string();
        } else if name.eq_ignore_ascii_case("release-manifest.json") {
            manifest_url = Some(url.to_string());
        }
    }

    let mut changed_est = None;
    if let (Some(ref murl), Some(local_m)) = (&manifest_url, read_engine_manifest(hub)) {
        if let Ok(remote_m) = client
            .get(murl)
            .send()
            .and_then(|r| r.json::<ReleaseManifest>())
        {
            let diff = compute_manifest_diff(&local_m, &remote_m.files);
            changed_est = Some(diff);
        }
    }

    UpdateCheckResult::UpdateAvailable {
        current_version: current_version.into(),
        latest_version: latest,
        release_notes: notes,
        zip_url,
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

/// Downloads a verified release zip, snapshots `engine/` -> `rollback/`, unpacks the update,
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
    hub.ensure_dirs()?;
    let client = reqwest::blocking::Client::builder()
        .user_agent("ViceFixHub/4.0 (AC-Tech-Pro/ViceFix)")
        .timeout(std::time::Duration::from_secs(120))
        .build()?;

    let tmp_zip = hub.root.join("_update_download.zip");
    {
        let mut resp = client.get(zip_url).send()?.error_for_status()?;
        let mut out = File::create(&tmp_zip).map_err(|e| io_err(&tmp_zip, e))?;
        io::copy(&mut resp, &mut out).map_err(|e| io_err(&tmp_zip, e))?;
    }

    if let Some(want) = expected_sha256 {
        let got = sha256_file(&tmp_zip)?;
        if !got.eq_ignore_ascii_case(want) {
            let _ = fs::remove_file(&tmp_zip);
            return Err(ViceFixError::ChecksumMismatch {
                file: "ViceFix release archive".into(),
                expected: want.into(),
                actual: got,
            });
        }
    }

    let _ = snapshot_engine_for_rollback(hub)?;

    if hub.engine_dir.exists() {
        fs::remove_dir_all(&hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;
    }
    fs::create_dir_all(&hub.engine_dir).map_err(|e| io_err(&hub.engine_dir, e))?;

    {
        let f = File::open(&tmp_zip).map_err(|e| io_err(&tmp_zip, e))?;
        let mut archive = zip::ZipArchive::new(f)?;
        for i in 0..archive.len() {
            let mut ent = archive.by_index(i)?;
            if ent.is_dir() {
                continue;
            }
            let rel = ent.name().replace('\\', "/");
            if rel.contains("..") {
                continue;
            }
            let out_p = hub.engine_dir.join(rel.replace('/', "\\"));
            if let Some(parent) = out_p.parent() {
                fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
            }
            let mut buf = Vec::new();
            ent.read_to_end(&mut buf).map_err(|e| io_err(&out_p, e))?;
            fs::write(&out_p, &buf).map_err(|e| io_err(&out_p, e))?;
        }
    }
    let _ = fs::remove_file(&tmp_zip);

    let manifest = build_and_write_engine_manifest(&hub.engine_dir, version)?;

    for port in ports {
        if port.bin_dir.join(".vicefix-attached.json").is_file() {
            attach_port(hub, port, profile, hw, dlss5_src, ports)?;
        }
    }

    Ok(manifest)
}

/// 1-click Rollback from `%LOCALAPPDATA%\ViceFix\rollback\` back to `engine/` + re-attach ports.
pub fn rollback_engine(
    hub: &HubPaths,
    ports: &[DiscoveredPort],
    profile: &UserProfile,
    hw: &HardwareProfile,
    dlss5_src: Option<&Path>,
) -> Result<EngineManifest> {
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
            attach_port(hub, port, profile, hw, dlss5_src, ports)?;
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

    let zip_name = format!("ViceFix-{version}-windows-x64.zip");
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

    // Build SHA256SUMS.txt covering the engine zip, release-manifest.json, and any built exes in out_dir
    let mut sum_lines = Vec::new();
    sum_lines.push(format!("{zip_sha256}  {zip_name}"));
    let m_sha = sha256_file(&manifest_path)?;
    sum_lines.push(format!("{m_sha}  release-manifest.json"));
    for extra in ["ViceFixHub.exe", "vicefix-ctl.exe"] {
        let ep = out_dir.join(extra);
        if ep.is_file() {
            let esha = sha256_file(&ep)?;
            sum_lines.push(format!("{esha}  {extra}"));
        }
    }
    let checksums_path = out_dir.join("SHA256SUMS.txt");
    fs::write(&checksums_path, sum_lines.join("\n") + "\n")
        .map_err(|e| io_err(&checksums_path, e))?;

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
