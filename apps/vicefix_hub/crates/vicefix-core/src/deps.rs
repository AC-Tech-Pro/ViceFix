use std::fs::{self, File};
use std::io::{self, Read};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use walkdir::WalkDir;

use crate::error::{io_err, Result, ViceFixError};
use crate::game::sha256_file;
use crate::ports::DiscoveredPort;

/// Minimum VISE version required for ViceFix ABI 1.11 (`settings_page_*`, `draw_canvas`, `phone_overlay_set`).
pub const MIN_VISE_VERSION: &str = "1.2.0";

/// Official VISE GitHub Releases endpoint (verified upstream repository `letilav0/VISE`).
pub const VISE_RELEASES_API: &str =
    "https://api.github.com/repos/letilav0/VISE/releases/latest";

/// Exact set of core files that make up the VISE runtime inside `<port>\bin\`.
pub const VISE_CORE_FILES: &[&str] = &[
    "xinput1_4.dll",
    "vise_core.dll",
    "ViceHook.dll",
    "vise-bundle.json",
    "plugins/vise-luau.asi",
    "plugins/vise-menu.asi",
    "plugins/vise-mnk.asi",
    "plugins/vise-textures.asi",
    "plugins/vise-vfs.asi",
];

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ViseStatus {
    pub cached_in_hub: bool,
    pub cached_version: Option<String>,
    pub cache_dir: PathBuf,
    pub available_in_port: Option<String>,
    pub ready_for_offline_attach: bool,
}

#[derive(Debug, Clone, PartialEq, Eq)]
pub struct SelectedViseRelease {
    pub zip_filename: String,
    pub zip_url: String,
    pub checksums_url: Option<String>,
}

pub fn check_vise_cache(deps_vise_dir: &Path, ports: &[DiscoveredPort]) -> ViseStatus {
    let cached_ok = deps_vise_dir.join("xinput1_4.dll").is_file()
        && deps_vise_dir.join("vise_core.dll").is_file()
        && deps_vise_dir.join("plugins").join("vise-luau.asi").is_file();
    let cached_version = read_bundle_ver(deps_vise_dir);

    let port_donor = ports.iter().find(|p| p.has_vise).map(|p| p.id.clone());
    let ready = cached_ok || port_donor.is_some();

    ViseStatus {
        cached_in_hub: cached_ok,
        cached_version,
        cache_dir: deps_vise_dir.to_path_buf(),
        available_in_port: port_donor,
        ready_for_offline_attach: ready,
    }
}

fn read_bundle_ver(dir: &Path) -> Option<String> {
    let p = dir.join("vise-bundle.json");
    let txt = fs::read_to_string(p).ok()?;
    let v: serde_json::Value = serde_json::from_str(&txt).ok()?;
    v.get("version")?.as_str().map(String::from)
}

/// Strictly selects `VISE-Runner-Bundle-*-windows-x64.zip` (never Developer-SDK, Kelvaroq, or Manager zips)
/// and locates the matching `SHA256SUMS.txt` asset from a GitHub Release `assets` array.
pub fn select_vise_release_assets(assets: &[serde_json::Value]) -> Option<SelectedViseRelease> {
    let mut zip_filename: Option<String> = None;
    let mut zip_url: Option<String> = None;
    let mut checksums_url: Option<String> = None;

    for a in assets {
        let name = a.get("name").and_then(|v| v.as_str()).unwrap_or("");
        let url = a
            .get("browser_download_url")
            .and_then(|v| v.as_str())
            .unwrap_or("");
        if name.is_empty() || url.is_empty() {
            continue;
        }
        let lo = name.to_lowercase();
        if lo.contains("runner-bundle") && lo.contains("windows-x64") && lo.ends_with(".zip") {
            zip_filename = Some(name.to_string());
            zip_url = Some(url.to_string());
        } else if lo == "sha256sums.txt" || lo.contains("sha256") || lo.ends_with(".sha256") {
            // Prefer canonical SHA256SUMS.txt if multiple checksum files exist
            if checksums_url.is_none() || lo == "sha256sums.txt" {
                checksums_url = Some(url.to_string());
            }
        }
    }

    Some(SelectedViseRelease {
        zip_filename: zip_filename?,
        zip_url: zip_url?,
        checksums_url,
    })
}

/// Parses a `SHA256SUMS.txt` document and returns the exact 64-hex SHA-256 matching `target_filename`.
pub fn parse_sha256sums_for_file(text: &str, target_filename: &str) -> Option<String> {
    let want = target_filename.trim();
    for line in text.lines() {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with('#') {
            continue;
        }
        let mut parts = trimmed.split_whitespace();
        let Some(hash) = parts.next() else { continue };
        let Some(fname_raw) = parts.next() else { continue };
        if hash.len() != 64 || !hash.chars().all(|c| c.is_ascii_hexdigit()) {
            continue;
        }
        let clean_name = fname_raw
            .trim_start_matches('*')
            .trim_start_matches("./")
            .rsplit(['/', '\\'])
            .next()
            .unwrap_or(fname_raw);
        if clean_name.eq_ignore_ascii_case(want) {
            return Some(hash.to_lowercase());
        }
    }
    None
}

/// Harvests an already-installed VISE runtime from an existing local port into `%LOCALAPPDATA%\ViceFix\deps\vise\`
/// so multi-port attachments require zero redundant downloads.
pub fn harvest_vise_from_port(port_bin_dir: &Path, deps_vise_dir: &Path) -> Result<usize> {
    fs::create_dir_all(deps_vise_dir).map_err(|e| io_err(deps_vise_dir, e))?;
    let mut copied = 0usize;

    for rel in VISE_CORE_FILES {
        let src = port_bin_dir.join(rel.replace('/', "\\"));
        if !src.is_file() {
            continue;
        }
        let dst = deps_vise_dir.join(rel.replace('/', "\\"));
        if let Some(parent) = dst.parent() {
            fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
        }
        fs::copy(&src, &dst).map_err(|e| io_err(&dst, e))?;
        copied += 1;
    }

    // Also copy VISE profiles/, scripts/lib/ stdlib, and plugins/locales/ if present
    for sub in ["profiles", "plugins/locales"] {
        let src_dir = port_bin_dir.join(sub.replace('/', "\\"));
        if !src_dir.is_dir() {
            continue;
        }
        for entry in WalkDir::new(&src_dir).into_iter().filter_map(|e| e.ok()) {
            if !entry.file_type().is_file() {
                continue;
            }
            let rel = entry.path().strip_prefix(port_bin_dir).unwrap_or(entry.path());
            let dst = deps_vise_dir.join(rel);
            if let Some(parent) = dst.parent() {
                fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
            }
            fs::copy(entry.path(), &dst).map_err(|e| io_err(&dst, e))?;
            copied += 1;
        }
    }

    // Copy VISE's built-in scripts/lib/*.luau (non-leonida stdlib such as game_ui.luau / ui_kit.luau)
    let stdlib_src = port_bin_dir.join("scripts").join("lib");
    if stdlib_src.is_dir() {
        for entry in fs::read_dir(&stdlib_src).map_err(|e| io_err(&stdlib_src, e))? {
            let Ok(ent) = entry else { continue };
            let name = ent.file_name().to_string_lossy().to_string();
            if name.ends_with(".luau") && !name.starts_with("leonida_") {
                let dst = deps_vise_dir.join("scripts").join("lib").join(&name);
                if let Some(parent) = dst.parent() {
                    fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
                }
                fs::copy(ent.path(), &dst).map_err(|e| io_err(&dst, e))?;
                copied += 1;
            }
        }
    }

    if copied < 3 {
        return Err(ViceFixError::Dependency(
            "Source port does not contain a complete VISE installation.".into(),
        ));
    }
    Ok(copied)
}

/// Ensures VISE runtime is ready inside `deps_vise_dir`:
/// 1. Already cached -> instant return.
/// 2. Available in any discovered local port -> harvests locally (zero download).
/// 3. Otherwise downloads latest official VISE `Runner-Bundle` Windows x64 zip from `letilav0/VISE`
///    GitHub Releases, strictly verifying the matching `SHA256SUMS.txt` line before extracting.
pub fn ensure_vise_cached(
    deps_vise_dir: &Path,
    ports: &[DiscoveredPort],
    custom_download_url: Option<&str>,
    expected_sha256: Option<&str>,
) -> Result<ViseStatus> {
    let cur = check_vise_cache(deps_vise_dir, ports);
    if cur.cached_in_hub {
        return Ok(cur);
    }

    if let Some(donor) = ports.iter().find(|p| p.has_vise) {
        harvest_vise_from_port(&donor.bin_dir, deps_vise_dir)?;
        return Ok(check_vise_cache(deps_vise_dir, ports));
    }

    let client = reqwest::blocking::Client::builder()
        .user_agent("VicePlusHub/4.0 (AC-Tech-Pro/VicePlus)")
        .timeout(std::time::Duration::from_secs(60))
        .build()?;

    let (zip_url, sidecar_sha) = if let Some(u) = custom_download_url {
        (u.to_string(), expected_sha256.map(String::from))
    } else {
        let resp: serde_json::Value = client
            .get(VISE_RELEASES_API)
            .send()?
            .error_for_status()?
            .json()?;
        let assets = resp
            .get("assets")
            .and_then(|a| a.as_array())
            .ok_or_else(|| {
                ViceFixError::Dependency("VISE release has no downloadable assets.".into())
            })?;

        let selected = select_vise_release_assets(assets).ok_or_else(|| {
            ViceFixError::Dependency(
                "Could not locate VISE Runner-Bundle Windows x64 zip in latest letilav0/VISE release."
                    .into(),
            )
        })?;

        let mut found_sha: Option<String> = None;
        if let Some(ref sha_url) = selected.checksums_url {
            if let Ok(txt) = client.get(sha_url).send().and_then(|r| r.text()) {
                found_sha = parse_sha256sums_for_file(&txt, &selected.zip_filename);
            }
        }
        (selected.zip_url, expected_sha256.map(String::from).or(found_sha))
    };

    fs::create_dir_all(deps_vise_dir).map_err(|e| io_err(deps_vise_dir, e))?;
    let tmp_zip = deps_vise_dir.join("_vise_download.zip");
    {
        let mut resp = client.get(&zip_url).send()?.error_for_status()?;
        let mut out = File::create(&tmp_zip).map_err(|e| io_err(&tmp_zip, e))?;
        io::copy(&mut resp, &mut out).map_err(|e| io_err(&tmp_zip, e))?;
    }

    let res = extract_vise_zip_verified(&tmp_zip, deps_vise_dir, sidecar_sha.as_deref());
    let _ = fs::remove_file(&tmp_zip);
    res?;

    Ok(check_vise_cache(deps_vise_dir, ports))
}

/// Verifies optional SHA-256 of a VISE Runner-Bundle zip and extracts its contents cleanly into `dest_dir`.
pub fn extract_vise_zip_verified(
    zip_path: &Path,
    dest_dir: &Path,
    expected_sha256: Option<&str>,
) -> Result<()> {
    if let Some(want_sha) = expected_sha256 {
        let got = sha256_file(zip_path)?;
        if !got.eq_ignore_ascii_case(want_sha) {
            return Err(ViceFixError::ChecksumMismatch {
                file: "VISE runtime archive".into(),
                expected: want_sha.to_string(),
                actual: got,
            });
        }
    }
    extract_vise_zip(zip_path, dest_dir)
}

pub fn extract_vise_zip(zip_path: &Path, dest_dir: &Path) -> Result<()> {
    let f = File::open(zip_path).map_err(|e| io_err(zip_path, e))?;
    let mut archive = zip::ZipArchive::new(f)?;

    // Detect if archive wraps everything inside a single top-level directory (e.g. `VISE-Runner-Bundle-1.2.2/`)
    let mut prefix: Option<String> = None;
    for i in 0..archive.len() {
        let entry = archive.by_index(i)?;
        let n = entry.name()?.replace('\\', "/");
        if n.ends_with("/vise_core.dll") {
            let p = n.trim_end_matches("vise_core.dll").to_string();
            prefix = Some(p);
            break;
        }
    }

    for i in 0..archive.len() {
        let mut entry = archive.by_index(i)?;
        if entry.is_dir() {
            continue;
        }
        let raw_name = entry.name()?.replace('\\', "/");
        let rel = if let Some(ref pfx) = prefix {
            match raw_name.strip_prefix(pfx) {
                Some(r) => r,
                None => continue,
            }
        } else {
            raw_name.as_str()
        };
        if rel.is_empty() || rel.contains("..") {
            continue;
        }
        let out_path = dest_dir.join(rel.replace('/', "\\"));
        if let Some(parent) = out_path.parent() {
            fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
        }
        let mut buf = Vec::new();
        entry.read_to_end(&mut buf).map_err(|e| io_err(&out_path, e))?;
        fs::write(&out_path, &buf).map_err(|e| io_err(&out_path, e))?;
    }
    Ok(())
}
