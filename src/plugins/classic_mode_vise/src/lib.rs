use std::ffi::c_void;
use std::path::PathBuf;
use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;
use std::time::Duration;

use windows_sys::Win32::Foundation::HINSTANCE;
use windows_sys::Win32::System::LibraryLoader::GetModuleFileNameW;
use windows_sys::Win32::System::Memory::{
    MEM_COMMIT, MEMORY_BASIC_INFORMATION, PAGE_GUARD, PAGE_NOACCESS, PAGE_READONLY, PAGE_READWRITE,
    PAGE_EXECUTE_READ, PAGE_EXECUTE_READWRITE, PAGE_EXECUTE_WRITECOPY, PAGE_WRITECOPY,
    VirtualQuery,
};
use windows_sys::Win32::System::SystemServices::DLL_PROCESS_ATTACH;
use windows_sys::Win32::System::Threading::GetCurrentProcessId;

#[macro_use]
mod log;
mod classic_mode;
mod config;
mod hook;

pub(crate) mod tracing {
    pub(crate) use crate::info;
    pub(crate) use crate::warn;
}

pub(crate) mod bbc_mods {
    pub(crate) fn club_stage_unlock_active() -> bool {
        false
    }

    pub(crate) mod host {
        use std::sync::atomic::AtomicUsize;

        pub(crate) fn detour(
            target: usize,
            entry: &[u8],
            hook: usize,
            original: &AtomicUsize,
        ) -> Result<(), String> {
            unsafe { crate::hook::detour(target, entry, &[], hook, original) }
        }

        pub(crate) fn call_site(target: usize, old: &[u8; 5], hook: usize) -> Result<(), String> {
            unsafe { crate::hook::call_site(target, old, hook) }
        }
    }

    pub(crate) mod switches {
        #[allow(dead_code)]
        pub(crate) struct Switch {
            pub(crate) group: &'static str,
            pub(crate) key: &'static str,
            pub(crate) label: &'static str,
            pub(crate) help: &'static str,
            pub(crate) get: fn() -> bool,
            pub(crate) set: fn(bool),
        }

        pub(crate) fn register(_sw: Switch) {}
    }
}

const TARGET_IMAGE_SIZE: u32 = 184_995_840; // 0x0B06_D000 (build 1.0.2.1; allow >= for extended/native runners)
const TARGET_TIMESTAMP: u32 = 0x6AF7_83D4;

static MODULE_HANDLE: AtomicUsize = AtomicUsize::new(0);
static STARTED: std::sync::atomic::AtomicBool = std::sync::atomic::AtomicBool::new(false);
static VISE_IMAGE_BASE: AtomicUsize = AtomicUsize::new(0);

fn plugin_dir() -> PathBuf {
    let h = MODULE_HANDLE.load(Ordering::Acquire) as HINSTANCE;
    let mut buf = [0u16; 1024];
    let len = unsafe { GetModuleFileNameW(h, buf.as_mut_ptr(), buf.len() as u32) };
    if len == 0 {
        return std::env::current_dir().unwrap_or_else(|_| PathBuf::from("."));
    }
    let s = String::from_utf16_lossy(&buf[..len as usize]);
    PathBuf::from(s)
        .parent()
        .map(|p| p.to_path_buf())
        .unwrap_or_else(|| PathBuf::from("."))
}

fn is_readable(addr: usize, len: usize) -> bool {
    const READ_MASK: u32 = PAGE_READONLY
        | PAGE_READWRITE
        | PAGE_WRITECOPY
        | PAGE_EXECUTE_READ
        | PAGE_EXECUTE_READWRITE
        | PAGE_EXECUTE_WRITECOPY;
    let Some(end) = addr.checked_add(len) else {
        return false;
    };
    let mut mbi = std::mem::MaybeUninit::<MEMORY_BASIC_INFORMATION>::zeroed();
    let got = unsafe {
        VirtualQuery(
            addr as *const c_void,
            mbi.as_mut_ptr(),
            std::mem::size_of::<MEMORY_BASIC_INFORMATION>(),
        )
    };
    if got == 0 {
        return false;
    }
    let mbi = unsafe { mbi.assume_init() };
    let region_end = (mbi.BaseAddress as usize).saturating_add(mbi.RegionSize);
    mbi.State == MEM_COMMIT
        && (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) == 0
        && (mbi.Protect & READ_MASK) != 0
        && region_end >= end
}

unsafe fn matches_target_pe(base: usize) -> bool {
    if !is_readable(base, 0x1000) {
        return false;
    }
    let mz = unsafe { (base as *const u16).read_unaligned() };
    if mz != 0x5A4D {
        return false;
    }
    let e_lfanew = unsafe { ((base + 0x3C) as *const i32).read_unaligned() };
    if e_lfanew <= 0 || e_lfanew > 0xE00 {
        return false;
    }
    let nt = base + e_lfanew as usize;
    if !is_readable(nt, 0x80) {
        return false;
    }
    let sig = unsafe { (nt as *const u32).read_unaligned() };
    if sig != 0x0000_4550 {
        return false;
    }
    let timestamp = unsafe { ((nt + 8) as *const u32).read_unaligned() };
    let opt_magic = unsafe { ((nt + 24) as *const u16).read_unaligned() };
    if opt_magic != 0x20B {
        return false;
    }
    let image_size = unsafe { ((nt + 24 + 56) as *const u32).read_unaligned() };
    timestamp == TARGET_TIMESTAMP && image_size >= TARGET_IMAGE_SIZE
}

fn find_target_image() -> Option<usize> {
    let mut addr: usize = 0x10000;
    let limit: usize = 0x0000_7FFF_FFFF_0000;
    while addr < limit {
        let mut mbi = std::mem::MaybeUninit::<MEMORY_BASIC_INFORMATION>::zeroed();
        let got = unsafe {
            VirtualQuery(
                addr as *const c_void,
                mbi.as_mut_ptr(),
                std::mem::size_of::<MEMORY_BASIC_INFORMATION>(),
            )
        };
        if got == 0 {
            break;
        }
        let mbi = unsafe { mbi.assume_init() };
        let base = mbi.BaseAddress as usize;
        let next = base.saturating_add(mbi.RegionSize);
        if next <= addr {
            break;
        }
        if mbi.State == MEM_COMMIT
            && (mbi.Protect & (PAGE_GUARD | PAGE_NOACCESS)) == 0
            && (base & 0xFFFF) == 0
            && unsafe { matches_target_pe(base) }
        {
            return Some(base);
        }
        addr = next;
    }
    None
}

fn is_online_passthrough_requested() -> bool {
    let Ok(local) = std::env::var("LOCALAPPDATA") else {
        return false;
    };
    let vp = PathBuf::from(&local).join("VicePlus").join("runtime_mode.ini");
    let p = if vp.is_file() { vp } else { PathBuf::from(&local).join("ViceFix").join("runtime_mode.ini") };
    let Ok(txt) = std::fs::read_to_string(p) else {
        return false;
    };
    for line in txt.lines() {
        let t = line.trim();
        if let Some(rest) = t.strip_prefix("disable_sp_hooks") {
            if let Some(val) = rest.split('=').nth(1) {
                let v = val.trim();
                if v == "1" || v.eq_ignore_ascii_case("true") {
                    return true;
                }
            }
        }
    }
    false
}

fn apply_config(cfg: config::Config) {
    let online_safe = is_online_passthrough_requested();
    if online_safe {
        classic_mode::FREE_COMBAT_ON.store(false, Ordering::Release);
        classic_mode::STEAL_ANY_CAR_ON.store(false, Ordering::Release);
        classic_mode::KILL_ESSENTIAL.store(false, Ordering::Release);
        classic_mode::KILL_ALLIES.store(false, Ordering::Release);
        classic_mode::MISSION_EXCEPTION.store(true, Ordering::Release);
        classic_mode::LOCK_PROFILE_PROFESSIONAL.store(false, Ordering::Release);
        classic_mode::FREE_KARMA_ON.store(false, Ordering::Release);
    } else {
        classic_mode::FREE_COMBAT_ON.store(cfg.free_combat, Ordering::Release);
        classic_mode::STEAL_ANY_CAR_ON.store(cfg.steal_any_car, Ordering::Release);
        classic_mode::KILL_ESSENTIAL.store(cfg.kill_essential, Ordering::Release);
        classic_mode::KILL_ALLIES.store(cfg.kill_allies, Ordering::Release);
        classic_mode::MISSION_EXCEPTION.store(cfg.mission_exception, Ordering::Release);
        classic_mode::LOCK_PROFILE_PROFESSIONAL.store(cfg.lock_profile_professional, Ordering::Release);
        classic_mode::FREE_KARMA_ON.store(cfg.free_karma, Ordering::Release);
    }
    classic_mode::apply_patches_public();
}

fn init_thread() {
    let dir = plugin_dir();
    log::init(&dir);
    let pid = unsafe { GetCurrentProcessId() };
    info!(
        "classic_mode_vise starting (pid={pid}, dir={})",
        dir.display()
    );

    let (cfg, mut last_mtime) = config::load_or_create(&dir);
    info!(
        "config loaded: free_combat={} steal_any_car={} kill_essential={} kill_allies={} mission_exception={} lock_profile_professional={} free_karma={}",
        cfg.free_combat, cfg.steal_any_car, cfg.kill_essential, cfg.kill_allies, cfg.mission_exception, cfg.lock_profile_professional, cfg.free_karma
    );

    let mut base = match VISE_IMAGE_BASE.load(Ordering::Acquire) {
        0 => None,
        b => Some(b),
    };
    if let Some(b) = base {
        info!("using VISE-supplied game_scarlett_master.exe 1.0.2.1 base at {b:#x}");
    } else {
        for attempt in 0..120 {
            if let Some(found) = find_target_image() {
                base = Some(found);
                info!("matched game_scarlett_master.exe 1.0.2.1 at {found:#x} (attempt {attempt})");
                break;
            }
            thread::sleep(Duration::from_millis(250));
        }
    }

    let Some(base) = base else {
        warn!("could not locate game_scarlett_master.exe (1.0.2.1, size>={TARGET_IMAGE_SIZE}, ts={TARGET_TIMESTAMP:#x}); aborting");
        return;
    };

    // Wait briefly so early synchronous hooks (e.g. rgvi-jammer.asi) settle cleanly before chaining
    thread::sleep(Duration::from_millis(2500));

    let mut active_cfg = cfg;
    let mut last_online_safe = is_online_passthrough_requested();

    // Apply initial config values before installing hooks so patches match the ini immediately.
    classic_mode::install_with_config(
        base,
        if last_online_safe { false } else { active_cfg.free_combat },
        if last_online_safe { false } else { active_cfg.steal_any_car },
        if last_online_safe { false } else { active_cfg.kill_essential },
        if last_online_safe { false } else { active_cfg.kill_allies },
        if last_online_safe { true } else { active_cfg.mission_exception },
        if last_online_safe { false } else { active_cfg.lock_profile_professional },
        if last_online_safe { false } else { active_cfg.free_karma },
    );
    info!("classic_mode_vise initialized (online_passthrough={last_online_safe})");

    loop {
        thread::sleep(Duration::from_secs(1));
        let now_online_safe = is_online_passthrough_requested();
        let cfg_changed = if let Some(new_cfg) = config::load_if_changed(&dir, &mut last_mtime) {
            active_cfg = new_cfg;
            true
        } else {
            false
        };
        if cfg_changed || now_online_safe != last_online_safe {
            last_online_safe = now_online_safe;
            apply_config(active_cfg);
            info!(
                "config reloaded (online_passthrough={now_online_safe}): free_combat={} steal_any_car={} kill_essential={} kill_allies={} mission_exception={} lock_profile_professional={} free_karma={}",
                active_cfg.free_combat,
                active_cfg.steal_any_car,
                active_cfg.kill_essential,
                active_cfg.kill_allies,
                active_cfg.mission_exception,
                active_cfg.lock_profile_professional,
                active_cfg.free_karma
            );
        }
    }
}

// Minimal VISE ABI 1.2 struct definitions so VISE recognizes classic_mode_vise as a first-class plugin!
#[repr(C)]
pub struct ViseStrView {
    data: *const u8,
    len: usize,
}

#[repr(C)]
pub struct ViseTargetImageInfoV1 {
    size: u32,
    coff_timestamp: u32,
    base_address: u64,
    image_size: u64,
    build: ViseStrView,
}

#[repr(C)]
pub struct VisePluginInfoV1 {
    size: u32,
    abi_major: u16,
    abi_minor: u16,
    name: ViseStrView,
    version: ViseStrView,
    author: ViseStrView,
}

#[repr(C)]
pub struct ViseHostApiPrefix {
    size: u32,
    abi_major: u16,
    abi_minor: u16,
    ctx: *mut c_void,
    _log: usize,
    _register_tick: usize,
    _unregister_tick: usize,
    _query_capability: usize,
    _register_ui: usize,
    _unregister_ui: usize,
    _invoke_native: usize,
    _invoke_interface: usize,
    _resolve_native_name: usize,
    _is_menu_open: usize,
    target_image: Option<unsafe extern "C" fn(*mut c_void, *mut ViseTargetImageInfoV1) -> i32>,
}

fn ensure_started() {
    if !STARTED.swap(true, Ordering::AcqRel) {
        let _ = thread::Builder::new()
            .name("classic-mode-vise".to_owned())
            .spawn(init_thread);
    }
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn vise_plugin_init(
    host: *const ViseHostApiPrefix,
    info: *mut VisePluginInfoV1,
) -> i32 {
    if host.is_null() || info.is_null() {
        return 1; // VISE_ERR_INVALID_ARG
    }
    let h = unsafe { &*host };
    if h.abi_major != 1 {
        return 2; // VISE_ERR_ABI_MISMATCH
    }
    if h.abi_minor >= 2 {
        if let Some(get_img) = h.target_image {
            let mut img = ViseTargetImageInfoV1 {
                size: std::mem::size_of::<ViseTargetImageInfoV1>() as u32,
                coff_timestamp: 0,
                base_address: 0,
                image_size: 0,
                build: ViseStrView { data: std::ptr::null(), len: 0 },
            };
            if unsafe { get_img(h.ctx, &mut img) } == 0
                && img.base_address != 0
                && img.coff_timestamp == TARGET_TIMESTAMP
            {
                VISE_IMAGE_BASE.store(img.base_address as usize, Ordering::Release);
            }
        }
    }
    static NAME: &[u8] = b"ClassicModeFreedom";
    static VER: &[u8] = b"2.0.0";
    static AUTH: &[u8] = b"Leonida Suite";
    unsafe {
        (*info).size = std::mem::size_of::<VisePluginInfoV1>() as u32;
        (*info).abi_major = 1;
        (*info).abi_minor = h.abi_minor.min(2);
        (*info).name = ViseStrView { data: NAME.as_ptr(), len: NAME.len() };
        (*info).version = ViseStrView { data: VER.as_ptr(), len: VER.len() };
        (*info).author = ViseStrView { data: AUTH.as_ptr(), len: AUTH.len() };
    }
    ensure_started();
    0 // VISE_OK
}

#[unsafe(no_mangle)]
pub unsafe extern "C" fn vise_plugin_shutdown(_host: *const c_void) {}

#[unsafe(no_mangle)]
pub unsafe extern "system" fn DllMain(
    hinst: HINSTANCE,
    reason: u32,
    _reserved: *mut c_void,
) -> i32 {
    if reason == DLL_PROCESS_ATTACH {
        MODULE_HANDLE.store(hinst as usize, Ordering::Release);
    }
    1
}
