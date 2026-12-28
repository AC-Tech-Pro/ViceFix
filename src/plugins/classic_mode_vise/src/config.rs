use std::fs;
use std::path::{Path, PathBuf};
use std::time::SystemTime;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Config {
    pub free_combat: bool,
    pub steal_any_car: bool,
    pub kill_essential: bool,
    pub kill_allies: bool,
    pub mission_exception: bool,
    pub lock_profile_professional: bool,
    pub free_karma: bool,
}

impl Default for Config {
    fn default() -> Self {
        Self {
            free_combat: true,
            steal_any_car: false,
            kill_essential: true,
            kill_allies: true,
            mission_exception: true,
            lock_profile_professional: true,
            free_karma: false,
        }
    }
}

const DEFAULT_INI: &str = "\
; Classic Mode for VISE (enhanced with Mission Exception & Criminal Profile Lock)
; 1 = enabled, 0 = disabled. Changes are picked up live every 2 seconds (and from VISE Menu).

; Draw and fire any weapons anywhere (indoors, safehouses, clubs, shops, safe zones).
free_combat = 1

; Shoot literally anybody (including companions, tenants, shopkeepers, story NPCs).
kill_essential = 1

; Shoot friendly/ally NPCs too.
kill_allies = 1

; Automatically keep NPCs/allies protected during active missions so missions don't break.
mission_exception = 1

; Lock Jason & Lucia's Criminal Profile to Professional (4.0, no drops; leaves Relationship untouched).
lock_profile_professional = 1

; Steal any vehicle including locked/neighborhood cars (0 = vanilla car theft rules).
steal_any_car = 0

; Prevent negative relationship changes too (0 = vanilla Relationship system).
free_karma = 0
";

pub fn config_path(dir: &Path) -> PathBuf {
    dir.join("classic_mode_vise.ini")
}

pub fn json_overlay_path(dir: &Path) -> Option<PathBuf> {
    Some(dir.parent()?.join("scripts").join(".data").join("freedom_control.json"))
}

fn mtime_of(p: &Path) -> Option<SystemTime> {
    fs::metadata(p).and_then(|m| m.modified()).ok()
}

fn load_merged(dir: &Path) -> Config {
    let ini_path = config_path(dir);
    let mut cfg = fs::read_to_string(&ini_path)
        .map(|s| parse(&s))
        .unwrap_or_default();
    if let Some(jp) = json_overlay_path(dir) {
        if let Ok(jtxt) = fs::read_to_string(&jp) {
            let ini_t = mtime_of(&ini_path);
            let json_t = mtime_of(&jp);
            if ini_t.is_none() || json_t >= ini_t {
                apply_json_overlay(&mut cfg, &jtxt);
            }
        }
    }
    cfg
}

pub fn load_or_create(dir: &Path) -> (Config, (Option<SystemTime>, Option<SystemTime>)) {
    let path = config_path(dir);
    if !path.exists() {
        let _ = fs::write(&path, DEFAULT_INI);
    }
    let m1 = mtime_of(&path);
    let m2 = json_overlay_path(dir).and_then(|p| mtime_of(&p));
    (load_merged(dir), (m1, m2))
}

pub fn load_if_changed(
    dir: &Path,
    last_mtimes: &mut (Option<SystemTime>, Option<SystemTime>),
) -> Option<Config> {
    let m1 = mtime_of(&config_path(dir));
    let m2 = json_overlay_path(dir).and_then(|p| mtime_of(&p));
    if *last_mtimes == (m1, m2) {
        return None;
    }
    *last_mtimes = (m1, m2);
    Some(load_merged(dir))
}

fn apply_json_overlay(cfg: &mut Config, json: &str) {
    let find_bool = |key: &str| -> Option<bool> {
        let needle = format!("\"{key}\"");
        let idx = json.find(&needle)?;
        let rest = &json[idx + needle.len()..];
        let colon = rest.find(':')?;
        let val = rest[colon + 1..].trim_start();
        if val.starts_with("true") {
            Some(true)
        } else if val.starts_with("false") {
            Some(false)
        } else {
            None
        }
    };
    if let Some(v) = find_bool("free_combat") { cfg.free_combat = v; }
    if let Some(v) = find_bool("steal_any_car") { cfg.steal_any_car = v; }
    if let Some(v) = find_bool("kill_essential") { cfg.kill_essential = v; }
    if let Some(v) = find_bool("kill_allies") { cfg.kill_allies = v; }
    if let Some(v) = find_bool("mission_exception") { cfg.mission_exception = v; }
    if let Some(v) = find_bool("lock_profile_professional") { cfg.lock_profile_professional = v; }
    if let Some(v) = find_bool("free_karma") { cfg.free_karma = v; }
}

fn parse_bool(val: &str) -> Option<bool> {
    match val.trim().to_ascii_lowercase().as_str() {
        "1" | "true" | "yes" | "on" => Some(true),
        "0" | "false" | "no" | "off" => Some(false),
        _ => None,
    }
}

fn parse(text: &str) -> Config {
    let mut cfg = Config::default();
    for raw_line in text.lines() {
        let line = raw_line.trim();
        if line.is_empty() || line.starts_with(';') || line.starts_with('#') || line.starts_with('[')
        {
            continue;
        }
        let Some((k, v)) = line.split_once('=') else {
            continue;
        };
        let Some(b) = parse_bool(v) else {
            continue;
        };
        match k.trim().to_ascii_lowercase().as_str() {
            "free_combat" => cfg.free_combat = b,
            "steal_any_car" => cfg.steal_any_car = b,
            "kill_essential" => cfg.kill_essential = b,
            "kill_allies" => cfg.kill_allies = b,
            "mission_exception" => cfg.mission_exception = b,
            "lock_profile_professional" => cfg.lock_profile_professional = b,
            "free_karma" => cfg.free_karma = b,
            _ => {}
        }
    }
    cfg
}
