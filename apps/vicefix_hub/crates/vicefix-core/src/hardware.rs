use serde::{Deserialize, Serialize};
use windows::core::{Interface, BOOL};
use windows::Win32::Foundation::{LPARAM, RECT};
use windows::Win32::Graphics::Dxgi::{
    CreateDXGIFactory1, IDXGIAdapter1, IDXGIAdapter3, IDXGIFactory4, DXGI_ADAPTER_FLAG_SOFTWARE,
    DXGI_MEMORY_SEGMENT_GROUP_LOCAL, DXGI_QUERY_VIDEO_MEMORY_INFO,
};
use windows::Win32::Graphics::Gdi::{
    EnumDisplayMonitors, GetMonitorInfoW, HDC, HMONITOR, MONITORINFOEXW,
};
use windows::Win32::System::SystemInformation::{
    GetSystemInfo, GlobalMemoryStatusEx, MEMORYSTATUSEX, SYSTEM_INFO,
};

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct MonitorInfo {
    pub index: usize,
    pub device_name: String,
    pub width: i32,
    pub height: i32,
    pub is_primary: bool,
    pub is_ultrawide: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
pub struct HardwareProfile {
    pub gpu_name: String,
    pub dedicated_vram_mb: u64,
    pub os_budget_mb: u64,
    pub is_nvidia: bool,
    pub is_amd: bool,
    pub is_intel: bool,
    pub is_rtx_50: bool,
    pub is_rtx_40: bool,
    pub cpu_threads: u32,
    pub sys_ram_gb: f32,
    pub perf_score: f32,
    pub recommended_preset: String,
    pub recommended_summary: String,
    pub monitors: Vec<MonitorInfo>,
}

unsafe extern "system" fn enum_mon_cb(
    hmon: HMONITOR,
    _: HDC,
    _: *mut RECT,
    lparam: LPARAM,
) -> BOOL {
    let list = &mut *(lparam.0 as *mut Vec<MonitorInfo>);
    let mut mi = MONITORINFOEXW::default();
    mi.monitorInfo.cbSize = std::mem::size_of::<MONITORINFOEXW>() as u32;
    if GetMonitorInfoW(hmon, &mut mi.monitorInfo as *mut _ as *mut _).as_bool() {
        let rc = mi.monitorInfo.rcMonitor;
        let w = (rc.right - rc.left).max(1);
        let h = (rc.bottom - rc.top).max(1);
        let name_end = mi
            .szDevice
            .iter()
            .position(|&c| c == 0)
            .unwrap_or(mi.szDevice.len());
        let device_name = String::from_utf16_lossy(&mi.szDevice[..name_end]);
        let is_primary = (mi.monitorInfo.dwFlags & 1) != 0;
        let is_ultrawide = (w as f32 / h as f32) >= 2.05;
        let idx = list.len();
        list.push(MonitorInfo {
            index: idx,
            device_name,
            width: w,
            height: h,
            is_primary,
            is_ultrawide,
        });
    }
    BOOL(1)
}

pub fn probe_hardware() -> HardwareProfile {
    let mut gpu_name = "PC GPU".to_string();
    let mut dedicated_vram_mb = 8192u64;
    let mut os_budget_mb = 7600u64;
    let mut is_nvidia = false;
    let mut is_amd = false;
    let mut is_intel = false;

    let cpu_threads: u32;
    let mut sys_ram_gb = 16.0f32;
    let mut monitors: Vec<MonitorInfo> = Vec::new();

    unsafe {
        let mut si = SYSTEM_INFO::default();
        GetSystemInfo(&mut si);
        cpu_threads = si.dwNumberOfProcessors.max(2);

        let mut ms = MEMORYSTATUSEX {
            dwLength: std::mem::size_of::<MEMORYSTATUSEX>() as u32,
            ..Default::default()
        };
        if GlobalMemoryStatusEx(&mut ms).is_ok() {
            sys_ram_gb = (ms.ullTotalPhys as f64 / (1024.0 * 1024.0 * 1024.0)) as f32;
        }

        let _ = EnumDisplayMonitors(
            None,
            None,
            Some(enum_mon_cb),
            LPARAM(&mut monitors as *mut _ as isize),
        );

        if let Ok(factory) = CreateDXGIFactory1::<IDXGIFactory4>() {
            let mut best_adapter: Option<IDXGIAdapter1> = None;
            let mut best_vram = 0usize;
            let mut idx = 0u32;
            while let Ok(ad) = factory.EnumAdapters1(idx) {
                idx += 1;
                if let Ok(desc) = ad.GetDesc1() {
                    if (desc.Flags & (DXGI_ADAPTER_FLAG_SOFTWARE.0 as u32)) == 0
                        && desc.DedicatedVideoMemory > best_vram
                    {
                        best_vram = desc.DedicatedVideoMemory;
                        best_adapter = Some(ad);
                    }
                }
            }
            if let Some(best) = best_adapter {
                if let Ok(desc) = best.GetDesc1() {
                    let end = desc
                        .Description
                        .iter()
                        .position(|&c| c == 0)
                        .unwrap_or(desc.Description.len());
                    let s = String::from_utf16_lossy(&desc.Description[..end]);
                    if !s.trim().is_empty() {
                        gpu_name = s.trim().to_string();
                    }
                    dedicated_vram_mb = (desc.DedicatedVideoMemory as u64) / (1024 * 1024);
                    os_budget_mb = (dedicated_vram_mb as f64 * 0.94) as u64;
                    is_nvidia = desc.VendorId == 0x10DE;
                    is_amd = desc.VendorId == 0x1002;
                    is_intel = desc.VendorId == 0x8086;
                }
                if let Ok(ad3) = best.cast::<IDXGIAdapter3>() {
                    let mut vmi = DXGI_QUERY_VIDEO_MEMORY_INFO::default();
                    if ad3
                        .QueryVideoMemoryInfo(0, DXGI_MEMORY_SEGMENT_GROUP_LOCAL, &mut vmi)
                        .is_ok()
                        && vmi.Budget > 0
                    {
                        let b_mb = vmi.Budget / (1024 * 1024);
                        os_budget_mb = b_mb.max((dedicated_vram_mb as f64 * 0.94) as u64);
                    }
                }
            }
        }
    }

    let lo = gpu_name.to_lowercase();
    if lo.contains("nvidia") || lo.contains("geforce") || lo.contains("rtx") {
        is_nvidia = true;
    }
    let is_rtx_50 = lo.contains("rtx 50") || lo.contains("rtx pro 6000");
    let is_rtx_40 = lo.contains("rtx 40");

    let mut perf_score: f32 = if lo.contains("5090") {
        3.10
    } else if lo.contains("5080") || lo.contains("4090") {
        2.55
    } else if lo.contains("5070 ti") || lo.contains("4080") {
        2.05
    } else if lo.contains("5070") || lo.contains("4070 ti") || lo.contains("7900 xtx") {
        1.72
    } else if lo.contains("4070")
        || lo.contains("3090")
        || lo.contains("3080 ti")
        || lo.contains("7900 xt")
        || lo.contains("9070")
    {
        1.48
    } else if lo.contains("3080")
        || lo.contains("4060 ti")
        || lo.contains("7800 xt")
        || lo.contains("6800 xt")
    {
        1.22
    } else if lo.contains("3070")
        || lo.contains("4060")
        || lo.contains("7700 xt")
        || lo.contains("6800")
    {
        1.00
    } else if lo.contains("3060") || lo.contains("2080") || lo.contains("6700") {
        0.78
    } else {
        (dedicated_vram_mb as f32 / 10240.0).clamp(0.45, 2.20)
    };
    if lo.contains("laptop") || lo.contains("mobile") {
        perf_score *= 0.74;
    }

    let (recommended_preset, recommended_summary) = if perf_score >= 2.0 && dedicated_vram_mb >= 14000 {
        (
            "ultra_rt".into(),
            format!(
                "Ultra RT + {} Quality calibrated for {} ({} GB VRAM)",
                if is_nvidia { "DLSS" } else { "FSR" },
                gpu_name,
                (dedicated_vram_mb as f32 / 1024.0).round()
            ),
        )
    } else if perf_score >= 1.15 && dedicated_vram_mb >= 10000 {
        (
            "quality".into(),
            format!(
                "High/Quality + {} Balanced calibrated for {} ({} GB VRAM)",
                if is_nvidia { "DLSS" } else { "FSR" },
                gpu_name,
                (dedicated_vram_mb as f32 / 1024.0).round()
            ),
        )
    } else {
        (
            "performance".into(),
            format!(
                "Performance + {} Performance targeting smooth 60 FPS on {} ({} GB VRAM)",
                if is_nvidia { "DLSS" } else { "FSR" },
                gpu_name,
                (dedicated_vram_mb as f32 / 1024.0).round()
            ),
        )
    };

    HardwareProfile {
        gpu_name,
        dedicated_vram_mb,
        os_budget_mb,
        is_nvidia,
        is_amd,
        is_intel,
        is_rtx_50,
        is_rtx_40,
        cpu_threads,
        sys_ram_gb: (sys_ram_gb * 10.0).round() / 10.0,
        perf_score,
        recommended_preset,
        recommended_summary,
        monitors,
    }
}
