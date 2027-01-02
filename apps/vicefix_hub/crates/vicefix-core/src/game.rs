use std::fs::File;
use std::io::{Read, Seek, SeekFrom};
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};

use crate::error::{io_err, Result, ViceFixError};

/// Verified GTA VI 1.0.2.1 Scarlett master COFF PE timestamp.
pub const GTAVI_1021_COFF_TIMESTAMP: u32 = 0x6AF7_83D4;

/// Verified NVIDIA DLSS 5 FP16 neural rendering model (`310.9.16.0`) SHA-256.
pub const DLSS5_FP16_SHA256: &str =
    "cdfa6c1ec784867182164c7836f324f087b5c9f374d0c9fe46f54999feabf3ed";

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct GameVerification {
    pub game_dir: PathBuf,
    pub exe_path: PathBuf,
    pub valid: bool,
    pub coff_timestamp: u32,
    pub build_label: String,
    pub dlss5_available: bool,
    pub dlss5_path: Option<PathBuf>,
    pub message: String,
}

/// Computes lowercase hex SHA-256 of any file using streaming 64 KiB reads.
pub fn sha256_file(path: &Path) -> Result<String> {
    let mut file = File::open(path).map_err(|e| io_err(path, e))?;
    let mut hasher = Sha256::new();
    let mut buf = [0u8; 65536];
    loop {
        let n = file.read(&mut buf).map_err(|e| io_err(path, e))?;
        if n == 0 {
            break;
        }
        hasher.update(&buf[..n]);
    }
    Ok(hex::encode(hasher.finalize()))
}

/// Reads the PE COFF `TimeDateStamp` from a Windows executable without mutating it.
pub fn read_pe_coff_timestamp(exe_path: &Path) -> Result<u32> {
    let mut f = File::open(exe_path).map_err(|e| io_err(exe_path, e))?;
    let mut dos = [0u8; 64];
    f.read_exact(&mut dos).map_err(|e| io_err(exe_path, e))?;
    if &dos[0..2] != b"MZ" {
        return Err(ViceFixError::InvalidGame(
            "File is not a valid PE executable (missing MZ header)".into(),
        ));
    }
    let pe_offset = u32::from_le_bytes([dos[60], dos[61], dos[62], dos[63]]) as u64;
    f.seek(SeekFrom::Start(pe_offset))
        .map_err(|e| io_err(exe_path, e))?;
    let mut pe_hdr = [0u8; 24];
    f.read_exact(&mut pe_hdr).map_err(|e| io_err(exe_path, e))?;
    if &pe_hdr[0..4] != b"PE\0\0" {
        return Err(ViceFixError::InvalidGame(
            "File is missing PE\\0\\0 signature".into(),
        ));
    }
    // COFF FileHeader starts at +4: Machine(2), NumberOfSections(2), TimeDateStamp(4) => +8..+12
    Ok(u32::from_le_bytes([
        pe_hdr[8], pe_hdr[9], pe_hdr[10], pe_hdr[11],
    ]))
}

/// Strictly read-only inspection of a GTA VI `Game\` folder (or its parent).
/// Never creates, modifies, or deletes any file inside the game folder.
pub fn verify_game_dir(candidate: &Path) -> GameVerification {
    // Allow user to pick either `...\Grand Theft Auto VI` OR `...\Grand Theft Auto VI\Game`
    let resolved_dir = if candidate.join("game_scarlett_master.exe").is_file() {
        candidate.to_path_buf()
    } else if candidate.join("Game").join("game_scarlett_master.exe").is_file() {
        candidate.join("Game")
    } else {
        candidate.to_path_buf()
    };

    let exe_path = resolved_dir.join("game_scarlett_master.exe");
    if !exe_path.is_file() {
        return GameVerification {
            game_dir: resolved_dir,
            exe_path,
            valid: false,
            coff_timestamp: 0,
            build_label: "Not Found".into(),
            dlss5_available: false,
            dlss5_path: None,
            message: "game_scarlett_master.exe was not found in the selected folder.".into(),
        };
    }

    let coff = match read_pe_coff_timestamp(&exe_path) {
        Ok(ts) => ts,
        Err(e) => {
            return GameVerification {
                game_dir: resolved_dir,
                exe_path,
                valid: false,
                coff_timestamp: 0,
                build_label: "Unreadable".into(),
                dlss5_available: false,
                dlss5_path: None,
                message: e.to_string(),
            };
        }
    };

    let valid = coff == GTAVI_1021_COFF_TIMESTAMP;
    let build_label = if valid {
        "GTA VI 1.0.2.1 (Verified)".into()
    } else {
        format!("Unsupported PE timestamp 0x{coff:08X} (expected 0x{GTAVI_1021_COFF_TIMESTAMP:08X})")
    };

    // Optional read-only check for verified DLSS 5 FP16 neural model
    let dlss_candidate = resolved_dir.join("dlss5-compat").join("nvngx_dlssnr.dll");
    let (dlss5_available, dlss5_path) = if dlss_candidate.is_file() {
        match sha256_file(&dlss_candidate) {
            Ok(hash) if hash.eq_ignore_ascii_case(DLSS5_FP16_SHA256) => {
                (true, Some(dlss_candidate))
            }
            _ => (false, None),
        }
    } else {
        (false, None)
    };

    let message = if valid {
        if dlss5_available {
            "Verified GTA VI 1.0.2.1 installation + verified DLSS 5 FP16 model detected (read-only).".into()
        } else {
            "Verified GTA VI 1.0.2.1 installation (read-only; Game folder will never be modified).".into()
        }
    } else {
        format!(
            "Found game_scarlett_master.exe, but COFF timestamp 0x{coff:08X} does not match supported build 1.0.2.1 (0x{GTAVI_1021_COFF_TIMESTAMP:08X})."
        )
    };

    GameVerification {
        game_dir: resolved_dir,
        exe_path,
        valid,
        coff_timestamp: coff,
        build_label,
        dlss5_available,
        dlss5_path,
        message,
    }
}

/// Automatically searches known port config pointers (`lmb.toml`, `game-dir.txt`) and common install paths.
pub fn auto_discover_game_dir(local_appdata: Option<&Path>) -> Option<GameVerification> {
    let mut candidates: Vec<PathBuf> = Vec::new();

    if let Some(la) = local_appdata {
        for port_folder in [
            "larp-more-better",
            "vodka-continued",
            "vodka",
            "victory",
            "victory-bogdy-n",
            "larp",
            "larp-epoch3-frontier",
        ] {
            let root = la.join(port_folder);
            for dir in [root.clone(), root.join("bin")] {
                for cfg in ["lmb.toml", "vodka.toml", "config.toml", "settings.toml"] {
                    let toml = dir.join(cfg);
                    if let Ok(txt) = std::fs::read_to_string(&toml) {
                        for line in txt.lines() {
                            let trimmed = line.trim();
                            if let Some((lhs, rhs)) = trimmed.split_once('=') {
                                if matches!(lhs.trim(), "game_dir" | "game_exe" | "game_path") {
                                    let val = rhs
                                        .trim()
                                        .trim_matches('"')
                                        .trim_matches('\'')
                                        .replace("\\\\", "\\");
                                    if !val.is_empty() {
                                        let mut pb = PathBuf::from(val);
                                        if pb.is_file() {
                                            pb.pop();
                                        }
                                        candidates.push(pb);
                                    }
                                }
                            }
                        }
                    }
                }
                let gd = dir.join("game-dir.txt");
                if let Ok(txt) = std::fs::read_to_string(&gd) {
                    if let Some(first) = txt.lines().next() {
                        let val = first.trim().trim_matches('"');
                        if !val.is_empty() {
                            candidates.push(PathBuf::from(val));
                        }
                    }
                }
            }
        }
    }

    // Standard common game install locations (zero personal usernames!)
    for drive in ["C", "D", "E", "F", "G", "H", "A"] {
        candidates.push(PathBuf::from(format!(
            "{drive}:\\Games\\Rockstar Games\\Grand Theft Auto VI\\Game"
        )));
        candidates.push(PathBuf::from(format!(
            "{drive}:\\Games\\Grand Theft Auto VI\\Game"
        )));
        candidates.push(PathBuf::from(format!(
            "{drive}:\\Games\\GTA VI\\Game"
        )));
        candidates.push(PathBuf::from(format!(
            "{drive}:\\Games\\GTAVI\\Game"
        )));
        candidates.push(PathBuf::from(format!(
            "{drive}:\\Program Files\\Rockstar Games\\Grand Theft Auto VI\\Game"
        )));
    }

    let mut seen = std::collections::HashSet::new();
    for c in candidates {
        let key = c.to_string_lossy().to_lowercase();
        if !seen.insert(key) {
            continue;
        }
        if c.exists() {
            let ver = verify_game_dir(&c);
            if ver.valid {
                return Some(ver);
            }
        }
    }
    None
}
