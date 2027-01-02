use std::collections::BTreeMap;
use std::fs;
use std::path::{Path, PathBuf};

use serde::{Deserialize, Serialize};

use crate::error::{io_err, Result};
use crate::hardware::HardwareProfile;
use crate::modules::default_enabled_ids;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "snake_case")]
pub enum GraphicsPreset {
    KeepExisting,
    AutoRecommended,
    Performance,
    Quality,
    UltraRt,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct ControlsPreset {
    /// "auto" | "kbm" | "xbox" | "dualsense"
    pub input_glyphs: String,
    pub desktop_mouse_calibration: bool,
    pub skip_intro: bool,
    pub disable_idle_cam: bool,
    pub fp_fov_foot: u32,
    pub fp_fov_vehicle: u32,
    pub fp_toggle_key: String,
    pub fp_controller_shortcut: String,
    pub classic_free_combat: bool,
    pub classic_mission_exception: bool,
    pub classic_lock_professional: bool,
}

impl Default for ControlsPreset {
    fn default() -> Self {
        Self {
            input_glyphs: "auto".into(),
            desktop_mouse_calibration: true,
            skip_intro: true,
            disable_idle_cam: true,
            fp_fov_foot: 90,
            fp_fov_vehicle: 90,
            fp_toggle_key: "F6".into(),
            fp_controller_shortcut: "lb_back".into(),
            classic_free_combat: true,
            classic_mission_exception: true,
            classic_lock_professional: true,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct UserProfile {
    pub schema: u32,
    pub game_dir: Option<PathBuf>,
    pub custom_port_dirs: Vec<PathBuf>,
    pub selected_port_ids: Vec<String>,
    pub enabled_modules: Vec<String>,
    pub graphics_preset: GraphicsPreset,
    pub enable_dlss5_if_verified: bool,
    pub auto_sync_saves: bool,
    /// "auto" | "en" | "pt" | "es" | "fr" | "de" | "it" | "pl" | "ru" | "ko" | "ja" | "zh" | "tr"
    pub language: String,
    pub auto_update: bool,
    pub controls: ControlsPreset,
}

impl Default for UserProfile {
    fn default() -> Self {
        Self {
            schema: 1,
            game_dir: None,
            custom_port_dirs: Vec::new(),
            selected_port_ids: Vec::new(),
            enabled_modules: default_enabled_ids(),
            // UI-18: First install MUST mirror the active port's current settings rather than overwriting settings.ini!
            graphics_preset: GraphicsPreset::KeepExisting,
            enable_dlss5_if_verified: true,
            auto_sync_saves: false,
            language: "auto".into(),
            auto_update: false,
            controls: ControlsPreset::default(),
        }
    }
}

pub fn load_profile(user_dir: &Path) -> UserProfile {
    let p = user_dir.join("profile.json");
    fs::read_to_string(&p)
        .ok()
        .and_then(|s| serde_json::from_str::<UserProfile>(&s).ok())
        .unwrap_or_default()
}

pub fn save_profile(user_dir: &Path, profile: &UserProfile) -> Result<()> {
    fs::create_dir_all(user_dir).map_err(|e| io_err(user_dir, e))?;
    let p = user_dir.join("profile.json");
    let json = serde_json::to_string_pretty(profile)?;
    fs::write(&p, json).map_err(|e| io_err(&p, e))?;
    Ok(())
}

/// Mirrors the active port's existing `settings.ini` into `%LOCALAPPDATA%\ViceFix\graphics_baseline.ini`
/// strictly read-only on first install (`UI-18`), without altering the port's `settings.ini`.
pub fn mirror_port_settings_baseline(hub_root: &Path, port_settings_ini: &Path) -> Result<bool> {
    let baseline = hub_root.join("graphics_baseline.ini");
    if baseline.is_file() || !port_settings_ini.is_file() {
        return Ok(false);
    }
    fs::create_dir_all(hub_root).map_err(|e| io_err(hub_root, e))?;
    fs::copy(port_settings_ini, &baseline).map_err(|e| io_err(&baseline, e))?;
    Ok(true)
}

/// Computes REAL verified GTA VI LMB/Vodka `settings.ini` overrides for an explicitly chosen
/// `GraphicsPreset` + `HardwareProfile`.
/// Returns an empty map for `GraphicsPreset::KeepExisting` (`UI-18` default).
pub fn compute_settings_ini_overrides(
    preset: &GraphicsPreset,
    hw: &HardwareProfile,
) -> BTreeMap<(&'static str, &'static str), String> {
    let mut map = BTreeMap::new();
    let effective = match preset {
        GraphicsPreset::KeepExisting => return map,
        GraphicsPreset::AutoRecommended => match hw.recommended_preset.as_str() {
            "ultra_rt" => GraphicsPreset::UltraRt,
            "quality" => GraphicsPreset::Quality,
            _ => GraphicsPreset::Performance,
        },
        other => other.clone(),
    };

    let upscaler = if hw.is_nvidia {
        "dlss"
    } else if hw.is_intel {
        "xess"
    } else {
        "fsr"
    };

    // Real verified LMB/Vodka [picture] keys
    map.insert(("picture", "display_mode"), "borderless".into());
    map.insert(("picture", "upscaler"), upscaler.into());
    map.insert(("picture", "hud_placement"), "screen edges".into());

    // Real verified LMB/Vodka [picture] upscaler_mode + [untested] shadow/reflection/GI keys
    match effective {
        GraphicsPreset::Performance => {
            map.insert(("picture", "upscaler_mode"), "performance".into());
            map.insert(("untested", "directional_shadow_quality"), "medium".into());
            map.insert(("untested", "local_shadow_quality"), "medium".into());
            map.insert(("untested", "reflection_quality"), "medium".into());
            map.insert(("untested", "global_illumination_quality"), "low".into());
        }
        GraphicsPreset::Quality => {
            map.insert(("picture", "upscaler_mode"), "balanced".into());
            map.insert(("untested", "directional_shadow_quality"), "high".into());
            map.insert(("untested", "local_shadow_quality"), "high".into());
            map.insert(("untested", "reflection_quality"), "high".into());
            map.insert(("untested", "global_illumination_quality"), "medium".into());
        }
        GraphicsPreset::UltraRt => {
            map.insert(("picture", "upscaler_mode"), "quality".into());
            map.insert(("untested", "directional_shadow_quality"), "ultra".into());
            map.insert(("untested", "local_shadow_quality"), "ultra".into());
            map.insert(("untested", "reflection_quality"), "ultra".into());
            map.insert(("untested", "global_illumination_quality"), "high".into());
        }
        _ => {}
    }

    map
}

/// Updates or appends `key = value` pairs inside an INI file while preserving all comments,
/// blank lines, section headers, and untouched user settings!
pub fn patch_ini_preserving_comments(
    ini_path: &Path,
    updates: &BTreeMap<(&'static str, &'static str), String>,
) -> Result<()> {
    if updates.is_empty() {
        return Ok(());
    }
    if let Some(parent) = ini_path.parent() {
        fs::create_dir_all(parent).map_err(|e| io_err(parent, e))?;
    }

    let existing = fs::read_to_string(ini_path).unwrap_or_default();
    let mut lines: Vec<String> = existing.lines().map(|l| l.trim_end_matches('\r').to_string()).collect();
    let mut applied = std::collections::HashSet::new();

    let mut cur_section = String::new();
    for line in &mut lines {
        let trimmed = line.trim();
        if trimmed.starts_with('[') && trimmed.ends_with(']') && trimmed.len() >= 3 {
            cur_section = trimmed[1..trimmed.len() - 1].trim().to_lowercase();
            continue;
        }
        if trimmed.is_empty() || trimmed.starts_with(';') || trimmed.starts_with('#') {
            continue;
        }
        if let Some((k, _)) = trimmed.split_once('=') {
            let kl = k.trim().to_lowercase();
            for ((sec, key), val) in updates {
                if cur_section == *sec && kl == *key {
                    *line = format!("{key} = {val}");
                    applied.insert((*sec, *key));
                }
            }
        }
    }

    // Group remaining unapplied keys by section and append cleanly
    let mut by_sec: BTreeMap<&str, Vec<(&str, &String)>> = BTreeMap::new();
    for ((sec, key), val) in updates {
        if !applied.contains(&(*sec, *key)) {
            by_sec.entry(*sec).or_default().push((*key, val));
        }
    }

    for (sec, kvs) in by_sec {
        // Try to insert right after existing `[sec]` header if present
        let header = format!("[{sec}]");
        if let Some(pos) = lines
            .iter()
            .position(|l| l.trim().eq_ignore_ascii_case(&header))
        {
            let mut insert_at = pos + 1;
            while insert_at < lines.len() && !lines[insert_at].trim().starts_with('[') {
                insert_at += 1;
            }
            for (k, v) in kvs {
                lines.insert(insert_at, format!("{k} = {v}"));
                insert_at += 1;
            }
        } else {
            if !lines.is_empty() && !lines.last().map(|l| l.is_empty()).unwrap_or(true) {
                lines.push(String::new());
            }
            lines.push(header);
            for (k, v) in kvs {
                lines.push(format!("{k} = {v}"));
            }
        }
    }

    let content = lines.join("\r\n") + "\r\n";
    fs::write(ini_path, content).map_err(|e| io_err(ini_path, e))?;
    Ok(())
}

/// Applies ViceFix plugin INIs (`mod_manager_bridge.ini`, `classic_mode_vise.ini`, `NativeFirstPerson.ini`)
/// inside `<port>\bin\plugins\`.
pub fn apply_plugin_configs(plugins_dir: &Path, profile: &UserProfile) -> Result<()> {
    fs::create_dir_all(plugins_dir).map_err(|e| io_err(plugins_dir, e))?;

    // 1. mod_manager_bridge.ini
    let mut bridge_upd = BTreeMap::new();
    bridge_upd.insert(
        ("camera", "disable_idle_cam"),
        if profile.controls.disable_idle_cam { "1" } else { "0" }.into(),
    );
    bridge_upd.insert(("display", "loading_screen_fix"), "1".into());
    bridge_upd.insert(("achievements", "override_port_toasts"), "1".into());
    // Leave cross-port achievements at the installed preference (off on first install).
    bridge_upd.insert(
        ("saves", "auto_sync_saves"),
        if profile.auto_sync_saves { "1" } else { "0" }.into(),
    );
    bridge_upd.insert(("controls", "glyph_override"), profile.controls.input_glyphs.clone());
    bridge_upd.insert(
        ("controls", "desktop_mouse_calibration"),
        if profile.controls.desktop_mouse_calibration { "1" } else { "0" }.into(),
    );
    bridge_upd.insert(
        ("game", "skip_intro"),
        if profile.controls.skip_intro { "1" } else { "0" }.into(),
    );
    bridge_upd.insert(("localization", "language"), profile.language.clone());
    bridge_upd.insert(
        ("updater", "auto_update"),
        if profile.auto_update { "1" } else { "0" }.into(),
    );
    patch_ini_preserving_comments(&plugins_dir.join("mod_manager_bridge.ini"), &bridge_upd)?;

    // 2. classic_mode_vise.ini (flat key = val file with no section)
    let classic_ini = plugins_dir.join("classic_mode_vise.ini");
    if classic_ini.is_file() {
        let mut cm = BTreeMap::new();
        cm.insert(
            ("", "free_combat"),
            if profile.controls.classic_free_combat { "1" } else { "0" }.into(),
        );
        cm.insert(
            ("", "mission_exception"),
            if profile.controls.classic_mission_exception { "1" } else { "0" }.into(),
        );
        cm.insert(
            ("", "lock_profile_professional"),
            if profile.controls.classic_lock_professional { "1" } else { "0" }.into(),
        );
        patch_flat_ini(&classic_ini, &cm)?;
    }

    // 3. NativeFirstPerson.ini (flat key = val file)
    let fp_ini = plugins_dir.join("NativeFirstPerson.ini");
    if fp_ini.is_file() {
        let mut fp = BTreeMap::new();
        fp.insert(("", "fov_on_foot"), profile.controls.fp_fov_foot.clamp(70, 120).to_string());
        fp.insert(
            ("", "fov_in_vehicle"),
            profile.controls.fp_fov_vehicle.clamp(70, 120).to_string(),
        );
        fp.insert(("", "toggle_key"), profile.controls.fp_toggle_key.clone());
        fp.insert(
            ("", "controller_shortcut"),
            profile.controls.fp_controller_shortcut.clone(),
        );
        patch_flat_ini(&fp_ini, &fp)?;
    }

    Ok(())
}

fn patch_flat_ini(path: &Path, updates: &BTreeMap<(&'static str, &'static str), String>) -> Result<()> {
    let existing = fs::read_to_string(path).unwrap_or_default();
    let mut lines: Vec<String> = existing.lines().map(|l| l.trim_end_matches('\r').to_string()).collect();
    let mut applied = std::collections::HashSet::new();
    for line in &mut lines {
        let trimmed = line.trim();
        if trimmed.is_empty() || trimmed.starts_with(';') || trimmed.starts_with('#') {
            continue;
        }
        if let Some((k, _)) = trimmed.split_once('=') {
            let kl = k.trim().to_lowercase();
            for ((_, key), val) in updates {
                if kl == *key {
                    *line = format!("{key} = {val}");
                    applied.insert(*key);
                }
            }
        }
    }
    for ((_, key), val) in updates {
        if !applied.contains(key) {
            lines.push(format!("{key} = {val}"));
        }
    }
    fs::write(path, lines.join("\r\n") + "\r\n").map_err(|e| io_err(path, e))?;
    Ok(())
}
