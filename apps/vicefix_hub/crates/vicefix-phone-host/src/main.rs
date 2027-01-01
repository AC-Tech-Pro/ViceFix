#![windows_subsystem = "windows"]

// ViceFix Out-of-Process HiDPI WebView2 3D Phone Renderer (`vicefix_phone_host.exe`)
//
// Launched lazily by `vicefix_phone.asi`. Runs Per-Monitor-V2 DPI-aware, hosts Microsoft Edge
// WebView2 in a hidden offscreen Win32 tool window at crisp 540x960 (1.5x HiDPI over 360x640 CSS),
// exposes the 100% `rgvi-phone` wire-compatible `window.phone` JS API, supports full KBM/Mouse/Gamepad
// navigation, and streams RGBA8888 frames through shared memory (`Local\ViceFixPhoneFB_<pid>`).

use std::cell::RefCell;
use std::collections::VecDeque;
use std::env;
use std::ffi::OsStr;
use std::io::Cursor;
use std::os::windows::ffi::OsStrExt;
use std::path::PathBuf;
use std::ptr;
use std::sync::atomic::{AtomicBool, AtomicU32, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;

use serde_json::{json, Value};
use webview2_com::Microsoft::Web::WebView2::Win32::{
    CreateCoreWebView2EnvironmentWithOptions, ICoreWebView2, ICoreWebView2Controller,
    ICoreWebView2Environment, COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG,
};
use webview2_com::{
    CapturePreviewCompletedHandler, CreateCoreWebView2ControllerCompletedHandler,
    CreateCoreWebView2EnvironmentCompletedHandler, WebMessageReceivedEventHandler,
};
use windows::core::{w, HSTRING, PCWSTR, PWSTR};
use windows::Win32::Foundation::{CloseHandle, COLORREF, HANDLE, HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::Storage::FileSystem::{
    CreateFileW, ReadFile, WriteFile, FILE_ATTRIBUTE_NORMAL, FILE_GENERIC_READ, FILE_GENERIC_WRITE,
    FILE_SHARE_NONE, OPEN_EXISTING,
};
use windows::Win32::System::Com::StructuredStorage::CreateStreamOnHGlobal;
use windows::Win32::System::Com::{
    CoInitializeEx, CoUninitialize, IStream, COINIT_APARTMENTTHREADED, STATFLAG_NONAME, STATSTG,
    STREAM_SEEK_SET,
};
use windows::Win32::System::LibraryLoader::GetModuleHandleW;
use windows::Win32::System::Memory::{
    MapViewOfFile, OpenFileMappingW, UnmapViewOfFile, FILE_MAP_ALL_ACCESS,
    MEMORY_MAPPED_VIEW_ADDRESS,
};
use windows::Win32::System::Pipes::PeekNamedPipe;
use windows::Win32::System::Threading::{OpenProcess, WaitForSingleObject, PROCESS_SYNCHRONIZE};
use windows::Win32::UI::HiDpi::{
    SetProcessDpiAwarenessContext, DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2,
};
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DispatchMessageW, GetMessageW, KillTimer, PostMessageW,
    PostQuitMessage, RegisterClassW, SetLayeredWindowAttributes, SetTimer, ShowWindow,
    TranslateMessage, CW_USEDEFAULT, LWA_ALPHA, MSG, SW_SHOWNOACTIVATE, WM_APP, WM_DESTROY,
    WM_TIMER, WNDCLASSW, WS_EX_LAYERED, WS_EX_NOACTIVATE, WS_EX_TOOLWINDOW, WS_EX_TRANSPARENT,
    WS_POPUP,
};

const FB_MAGIC: u32 = 0x5646_5048; // "VFPH"
const DEFAULT_FB_W: u32 = 540;
const DEFAULT_FB_H: u32 = 960;
const WM_PIPE_CMD: u32 = WM_APP + 1;
const TIMER_CAPTURE_ID: usize = 1;

#[repr(C)]
struct PhoneFbHeader {
    magic: u32,
    width: u32,
    height: u32,
    seq: AtomicU32,
    active_slot: u32,
    reserved: [u32; 3],
}

struct SharedFb {
    handle: HANDLE,
    view: MEMORY_MAPPED_VIEW_ADDRESS,
    width: u32,
    height: u32,
}

unsafe impl Send for SharedFb {}
unsafe impl Sync for SharedFb {}

impl SharedFb {
    fn open(name: &str, width: u32, height: u32) -> Option<Self> {
        let wide: Vec<u16> = OsStr::new(name)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect();
        let total = std::mem::size_of::<PhoneFbHeader>() + (width as usize * height as usize * 4) * 2;
        unsafe {
            let handle = OpenFileMappingW(FILE_MAP_ALL_ACCESS.0, false, PCWSTR(wide.as_ptr())).ok()?;
            let view = MapViewOfFile(handle, FILE_MAP_ALL_ACCESS, 0, 0, total);
            if view.Value.is_null() {
                let _ = CloseHandle(handle);
                return None;
            }
            Some(Self {
                handle,
                view,
                width,
                height,
            })
        }
    }

    fn write_rgba(&self, rgba: &[u8]) {
        let expected = self.width as usize * self.height as usize * 4;
        if rgba.len() < expected {
            return;
        }
        unsafe {
            let base = self.view.Value as *mut u8;
            let hdr = &mut *(base as *mut PhoneFbHeader);
            if hdr.magic != FB_MAGIC || hdr.width != self.width || hdr.height != self.height {
                return;
            }
            let cur_seq = hdr.seq.load(Ordering::Relaxed);
            let next_slot = (hdr.active_slot ^ 1) & 1;
            let dst = base
                .add(std::mem::size_of::<PhoneFbHeader>())
                .add(next_slot as usize * expected);

            // Odd seq marks in-progress flip
            hdr.seq.store(cur_seq.wrapping_add(1) | 1, Ordering::Release);
            ptr::copy_nonoverlapping(rgba.as_ptr(), dst, expected);
            hdr.active_slot = next_slot;
            hdr.seq.store(cur_seq.wrapping_add(2) & !1u32, Ordering::Release);
        }
    }
}

impl Drop for SharedFb {
    fn drop(&mut self) {
        unsafe {
            let _ = UnmapViewOfFile(self.view);
            let _ = CloseHandle(self.handle);
        }
    }
}

const PRELOAD_JS: &str = r#"
(() => {
  if (window.phone && window.__vfInstalled) return;
  window.__vfInstalled = true;
  let nextId = 1;
  const pending = new Map();
  const listeners = new Map();

  function post(obj) {
    try {
      window.chrome.webview.postMessage(JSON.stringify(obj));
    } catch (_) {}
  }

  function emitLocal(name, val) {
    const cbs = listeners.get(name) || [];
    for (const cb of cbs) {
      try { cb(val); } catch (_) {}
    }
  }

  window.phone = {
    call(fn, ...args) {
      return new Promise((resolve, reject) => {
        const id = nextId++;
        pending.set(id, { resolve, reject });
        post({ ev: 'call', id, fn: String(fn), args });
        setTimeout(() => {
          if (pending.has(id)) {
            pending.delete(id);
            reject(new Error('timeout'));
          }
        }, 8000);
      });
    },
    on(name, cb) {
      if (typeof cb !== 'function') return;
      if (!listeners.has(name)) listeners.set(name, []);
      listeners.get(name).push(cb);
    },
    emit(name, val) {
      emitLocal(String(name), val);
    },
    close() {
      post({ ev: 'close' });
    },
    log(msg) {
      post({ ev: 'log', msg: String(msg) });
    },
  };

  window.__vfReply = (p) => {
    if (!p || typeof p.id !== 'number') return;
    const item = pending.get(p.id);
    if (!item) return;
    pending.delete(p.id);
    if (p.ok) item.resolve(p.v);
    else item.reject(new Error(typeof p.v === 'string' ? p.v : 'call failed'));
  };

  window.__vfToPage = (p) => {
    if (!p || typeof p.name !== 'string') return;
    emitLocal(p.name, p.v);
  };

  function getFocusable() {
    const dlg = document.querySelector('dialog[open]');
    const root = dlg || document.querySelector('.screen:not([hidden])') || document.body;
    if (!root) return [];
    const raw = [...root.querySelectorAll('button:not([disabled]):not([hidden]), [tabindex]:not([hidden])')];
    return raw.filter((el) => {
      if (el.closest('[hidden]')) return false;
      const r = el.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    });
  }

  function focusFirst() {
    try {
      const items = getFocusable();
      if (items.length && !items.includes(document.activeElement)) {
        const auto = items.find((el) => el.hasAttribute('autofocus')) || items[0];
        auto.focus();
        emitLocal('focus', auto);
      }
    } catch (_) {}
  }

  window.__vfNav = (dir) => {
    if (dir === 'back') {
      const dlg = document.querySelector('dialog[open]');
      if (dlg) {
        try { dlg.close(); } catch (_) {}
        setTimeout(focusFirst, 40);
        return;
      }
      const ev = new CustomEvent('phone-back', { cancelable: true });
      if (!window.dispatchEvent(ev)) return;
      const h = (location.hash || '#home').slice(1);
      if (h && h !== 'home') {
        history.back();
        return;
      }
      post({ ev: 'close' });
      return;
    }

    const items = getFocusable();
    if (!items.length) return;
    let idx = items.indexOf(document.activeElement);
    if (dir === 'ok') {
      if (idx < 0) {
        items[0].focus();
        emitLocal('focus', items[0]);
        return;
      }
      items[idx].click();
      return;
    }
    if (idx < 0) {
      idx = 0;
    } else if (dir === 'down' || dir === 'right') {
      idx = Math.min(items.length - 1, idx + 1);
    } else if (dir === 'up' || dir === 'left') {
      idx = Math.max(0, idx - 1);
    }
    const target = items[idx];
    if (target) {
      target.focus();
      emitLocal('focus', target);
      try { target.scrollIntoView({ block: 'nearest', behavior: 'instant' }); } catch (_) {}
    }
  };

  window.__vfPointer = (type, nx, ny, dy) => {
    if (type === 'wheel') {
      window.scrollBy(0, Number(dy) || 0);
      return;
    }
    const vx = Math.max(0, Math.min(window.innerWidth - 1, (Number(nx) || 0) * window.innerWidth));
    const vy = Math.max(0, Math.min(window.innerHeight - 1, (Number(ny) || 0) * window.innerHeight));
    const raw = document.elementFromPoint(vx, vy);
    if (!raw) return;
    const hit = raw.closest('button:not([disabled]):not([hidden]), [tabindex]:not([hidden])');
    if (type === 'move') {
      if (hit && hit !== document.activeElement) {
        hit.focus({ preventScroll: true });
        emitLocal('focus', hit);
      }
    } else if (type === 'click') {
      if (hit) {
        hit.focus({ preventScroll: true });
        emitLocal('focus', hit);
        hit.click();
      } else {
        raw.click && raw.click();
      }
    }
  };

  window.__vfScroll = (dy) => {
    window.scrollBy(0, Number(dy) || 0);
  };

  window.addEventListener('DOMContentLoaded', () => {
    try { document.documentElement && document.documentElement.focus(); } catch (_) {}
    setTimeout(focusFirst, 120);
  });
  window.addEventListener('load', () => setTimeout(focusFirst, 180));
  window.addEventListener('hashchange', () => setTimeout(focusFirst, 60));
})();
"#;

struct AppState {
    hwnd: HWND,
    width: u32,
    height: u32,
    fb: Option<Arc<SharedFb>>,
    out_queue: Arc<Mutex<VecDeque<Value>>>,
    cmd_queue: Arc<Mutex<VecDeque<Value>>>,
    webview: Option<ICoreWebView2>,
    controller: Option<ICoreWebView2Controller>,
    current_app: String,
    pending_open: Option<(String, String)>,
    visible: bool,
    capture_busy: Arc<AtomicBool>,
}

thread_local! {
    static STATE: RefCell<Option<AppState>> = const { RefCell::new(None) };
}

fn send_event_to_pipe(val: Value) {
    // Non-blocking enqueue to the single dedicated pipe I/O thread (NEVER blocks Win32 UI thread!).
    STATE.with(|cell| {
        if let Some(st) = cell.borrow().as_ref() {
            if let Ok(mut q) = st.out_queue.lock() {
                q.push_back(val);
            }
        }
    });
}

fn send_error_to_pipe(msg: &str) {
    send_event_to_pipe(json!({ "ev": "error", "msg": msg }));
}

fn parse_args() -> (String, String, u32, u32, u32) {
    let args: Vec<String> = env::args().collect();
    let mut pipe = String::new();
    let mut shm = String::new();
    let mut pid: u32 = 0;
    let mut w: u32 = DEFAULT_FB_W;
    let mut h: u32 = DEFAULT_FB_H;
    let mut i = 1;
    while i < args.len() {
        match args[i].as_str() {
            "--pipe" if i + 1 < args.len() => {
                pipe = args[i + 1].clone();
                i += 2;
            }
            "--shm" if i + 1 < args.len() => {
                shm = args[i + 1].clone();
                i += 2;
            }
            "--pid" if i + 1 < args.len() => {
                pid = args[i + 1].parse().unwrap_or(0);
                i += 2;
            }
            "--w" if i + 1 < args.len() => {
                w = args[i + 1].parse().unwrap_or(DEFAULT_FB_W);
                i += 2;
            }
            "--h" if i + 1 < args.len() => {
                h = args[i + 1].parse().unwrap_or(DEFAULT_FB_H);
                i += 2;
            }
            _ => i += 1,
        }
    }
    (pipe, shm, pid, w, h)
}

/// Resamples RGBA8888 using exact area-box averaging when downscaling and bilinear interpolation
/// when upscaling, keeping phone typography and listing thumbnails sharp at any DPI scale.
fn resample_rgba_quality(src: &[u8], sw: usize, sh: usize, tw: usize, th: usize) -> Vec<u8> {
    if sw == tw && sh == th {
        return src.to_vec();
    }
    if sw == 0 || sh == 0 || tw == 0 || th == 0 {
        return vec![0u8; tw * th * 4];
    }

    let mut out = vec![0u8; tw * th * 4];
    if sw >= tw && sh >= th {
        // Area-box filter for crisp anti-aliased downscaling (eliminates text shimmer/aliasing)
        let sx_scale = sw as f32 / tw as f32;
        let sy_scale = sh as f32 / th as f32;
        for ty in 0..th {
            let y0f = ty as f32 * sy_scale;
            let y1f = ((ty + 1) as f32 * sy_scale).min(sh as f32);
            let iy0 = y0f.floor() as usize;
            let iy1 = (y1f.ceil() as usize).min(sh);
            for tx in 0..tw {
                let x0f = tx as f32 * sx_scale;
                let x1f = ((tx + 1) as f32 * sx_scale).min(sw as f32);
                let ix0 = x0f.floor() as usize;
                let ix1 = (x1f.ceil() as usize).min(sw);

                let mut acc = [0.0f32; 4];
                let mut wsum = 0.0f32;
                for sy in iy0..iy1 {
                    let wy = ((sy + 1) as f32).min(y1f) - (sy as f32).max(y0f);
                    if wy <= 0.0 {
                        continue;
                    }
                    let row_off = sy * sw;
                    for sx in ix0..ix1 {
                        let wx = ((sx + 1) as f32).min(x1f) - (sx as f32).max(x0f);
                        let w = wx * wy;
                        if w <= 0.0 {
                            continue;
                        }
                        let si = (row_off + sx) * 4;
                        acc[0] += src[si] as f32 * w;
                        acc[1] += src[si + 1] as f32 * w;
                        acc[2] += src[si + 2] as f32 * w;
                        acc[3] += src[si + 3] as f32 * w;
                        wsum += w;
                    }
                }
                let di = (ty * tw + tx) * 4;
                if wsum > 0.0 {
                    let inv = 1.0 / wsum;
                    out[di] = (acc[0] * inv).round().clamp(0.0, 255.0) as u8;
                    out[di + 1] = (acc[1] * inv).round().clamp(0.0, 255.0) as u8;
                    out[di + 2] = (acc[2] * inv).round().clamp(0.0, 255.0) as u8;
                    out[di + 3] = (acc[3] * inv).round().clamp(0.0, 255.0) as u8;
                }
            }
        }
    } else {
        // Bilinear interpolation for smooth scaling
        let sx_ratio = if tw > 1 { (sw - 1) as f32 / (tw - 1) as f32 } else { 0.0 };
        let sy_ratio = if th > 1 { (sh - 1) as f32 / (th - 1) as f32 } else { 0.0 };
        for ty in 0..th {
            let fy = ty as f32 * sy_ratio;
            let y0 = (fy.floor() as usize).min(sh - 1);
            let y1 = (y0 + 1).min(sh - 1);
            let wy = fy - y0 as f32;
            let iwy = 1.0 - wy;
            for tx in 0..tw {
                let fx = tx as f32 * sx_ratio;
                let x0 = (fx.floor() as usize).min(sw - 1);
                let x1 = (x0 + 1).min(sw - 1);
                let wx = fx - x0 as f32;
                let iwx = 1.0 - wx;

                let p00 = (y0 * sw + x0) * 4;
                let p10 = (y0 * sw + x1) * 4;
                let p01 = (y1 * sw + x0) * 4;
                let p11 = (y1 * sw + x1) * 4;
                let di = (ty * tw + tx) * 4;
                for c in 0..4 {
                    let top = src[p00 + c] as f32 * iwx + src[p10 + c] as f32 * wx;
                    let bot = src[p01 + c] as f32 * iwx + src[p11 + c] as f32 * wx;
                    out[di + c] = (top * iwy + bot * wy).round().clamp(0.0, 255.0) as u8;
                }
            }
        }
    }
    out
}

fn decode_png_to_rgba_sized(bytes: &[u8], target_w: u32, target_h: u32) -> Option<Vec<u8>> {
    let mut dec = png::Decoder::new(Cursor::new(bytes));
    dec.set_transformations(png::Transformations::EXPAND | png::Transformations::ALPHA);
    let mut reader = dec.read_info().ok()?;
    let mut buf = vec![0u8; reader.output_buffer_size()?];
    let info = reader.next_frame(&mut buf).ok()?;
    let src = &buf[..info.buffer_size()];
    let sw = info.width as usize;
    let sh = info.height as usize;
    let tw = target_w as usize;
    let th = target_h as usize;

    let mut rgba_src = Vec::with_capacity(sw * sh * 4);
    match info.color_type {
        png::ColorType::Rgba => rgba_src.extend_from_slice(src),
        png::ColorType::Rgb => {
            for px in src.chunks_exact(3) {
                rgba_src.extend_from_slice(&[px[0], px[1], px[2], 255]);
            }
        }
        _ => return None,
    }

    Some(resample_rgba_quality(&rgba_src, sw, sh, tw, th))
}

fn read_istream_all(stream: &IStream) -> Option<Vec<u8>> {
    unsafe {
        let mut stat = STATSTG::default();
        stream.Stat(&mut stat, STATFLAG_NONAME).ok()?;
        let total = stat.cbSize as usize;
        if total == 0 || total > 16 * 1024 * 1024 {
            return None;
        }
        let mut new_pos = 0u64;
        stream.Seek(0, STREAM_SEEK_SET, Some(&mut new_pos)).ok()?;
        let mut out = vec![0u8; total];
        let mut offset = 0usize;
        while offset < total {
            let mut got = 0u32;
            let hr = stream.Read(
                out[offset..].as_mut_ptr() as *mut _,
                (total - offset) as u32,
                Some(&mut got),
            );
            if hr.is_err() || got == 0 {
                break;
            }
            offset += got as usize;
        }
        out.truncate(offset);
        Some(out)
    }
}

fn trigger_capture() {
    STATE.with(|cell| {
        let borrow = cell.borrow();
        let Some(st) = borrow.as_ref() else { return };
        if !st.visible {
            return;
        }
        let Some(wv) = st.webview.clone() else { return };
        let Some(fb) = st.fb.clone() else { return };
        if st.capture_busy.swap(true, Ordering::AcqRel) {
            return;
        }
        let busy = st.capture_busy.clone();
        let tw = st.width;
        let th = st.height;

        unsafe {
            let Ok(stream) = CreateStreamOnHGlobal(Default::default(), true) else {
                busy.store(false, Ordering::Release);
                return;
            };
            let stream_cb = stream.clone();
            let busy_cb = busy.clone();
            let handler = CapturePreviewCompletedHandler::create(Box::new(move |hr| {
                if hr.is_ok() {
                    if let Some(png_bytes) = read_istream_all(&stream_cb) {
                        if let Some(rgba) = decode_png_to_rgba_sized(&png_bytes, tw, th) {
                            fb.write_rgba(&rgba);
                        }
                    }
                }
                busy_cb.store(false, Ordering::Release);
                Ok(())
            }));
            if wv
                .CapturePreview(COREWEBVIEW2_CAPTURE_PREVIEW_IMAGE_FORMAT_PNG, &stream, &handler)
                .is_err()
            {
                busy.store(false, Ordering::Release);
            }
        }
    });
}

fn apply_command(cmd: Value) {
    let kind = cmd.get("cmd").and_then(|v| v.as_str()).unwrap_or("");
    match kind {
        "quit" => unsafe {
            PostQuitMessage(0);
        },
        "hide" => {
            STATE.with(|cell| {
                if let Some(st) = cell.borrow_mut().as_mut() {
                    st.visible = false;
                    unsafe {
                        let _ = KillTimer(Some(st.hwnd), TIMER_CAPTURE_ID);
                    }
                }
            });
        }
        "open" => {
            let app = cmd
                .get("app")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            let url = cmd
                .get("url")
                .and_then(|v| v.as_str())
                .unwrap_or("")
                .to_string();
            STATE.with(|cell| {
                if let Some(st) = cell.borrow_mut().as_mut() {
                    st.current_app = app.clone();
                    st.visible = true;
                    unsafe {
                        SetTimer(Some(st.hwnd), TIMER_CAPTURE_ID, 42, None);
                    }
                    if let Some(wv) = st.webview.as_ref() {
                        let hurl = HSTRING::from(&url);
                        unsafe {
                            let _ = wv.Navigate(&hurl);
                        }
                    } else {
                        st.pending_open = Some((app, url));
                    }
                }
            });
        }
        "nav" => {
            let dir = cmd.get("dir").and_then(|v| v.as_str()).unwrap_or("");
            let js = format!("window.__vfNav && window.__vfNav({});", json!(dir));
            exec_js(&js);
        }
        "pointer" => {
            let ptype = cmd.get("type").and_then(|v| v.as_str()).unwrap_or("");
            let nx = cmd.get("x").and_then(|v| v.as_f64()).unwrap_or(0.0);
            let ny = cmd.get("y").and_then(|v| v.as_f64()).unwrap_or(0.0);
            let dy = cmd.get("dy").and_then(|v| v.as_f64()).unwrap_or(0.0);
            let js = format!(
                "window.__vfPointer && window.__vfPointer({}, {}, {}, {});",
                json!(ptype),
                nx,
                ny,
                dy
            );
            exec_js(&js);
        }
        "scroll" => {
            let dy = cmd.get("dy").and_then(|v| v.as_f64()).unwrap_or(0.0);
            let js = format!("window.__vfScroll && window.__vfScroll({});", dy);
            exec_js(&js);
        }
        "reply" => {
            if let Some(payload) = cmd.get("payload") {
                let js = format!("window.__vfReply && window.__vfReply({});", payload);
                exec_js(&js);
            }
        }
        "to_page" => {
            if let Some(payload) = cmd.get("payload") {
                let js = format!("window.__vfToPage && window.__vfToPage({});", payload);
                exec_js(&js);
            }
        }
        _ => {}
    }
}

fn exec_js(js: &str) {
    STATE.with(|cell| {
        if let Some(st) = cell.borrow().as_ref() {
            if let Some(wv) = st.webview.as_ref() {
                let hjs = HSTRING::from(js);
                unsafe {
                    let _ = wv.ExecuteScript(&hjs, None);
                }
            }
        }
    });
}

fn init_webview(hwnd: HWND, width: u32, height: u32) {
    let user_data = env::var("LOCALAPPDATA")
        .map(PathBuf::from)
        .unwrap_or_else(|_| env::temp_dir())
        .join("ViceFix")
        .join("cache")
        .join("phone-webview");
    let _ = std::fs::create_dir_all(&user_data);
    let user_data_h = HSTRING::from(user_data.to_string_lossy().as_ref());

    let env_handler = CreateCoreWebView2EnvironmentCompletedHandler::create(Box::new(
        move |hr, env_opt: Option<ICoreWebView2Environment>| {
            if let Err(e) = hr {
                send_error_to_pipe(&format!("WebView2 environment error: {e}"));
                return Ok(());
            }
            let Some(env_obj) = env_opt else {
                send_error_to_pipe("WebView2 runtime returned empty environment");
                return Ok(());
            };
            let ctrl_handler = CreateCoreWebView2ControllerCompletedHandler::create(Box::new(
                move |hr2, ctrl_opt: Option<ICoreWebView2Controller>| {
                    if let Err(e) = hr2 {
                        send_error_to_pipe(&format!("WebView2 controller error: {e}"));
                        return Ok(());
                    }
                    let Some(ctrl) = ctrl_opt else {
                        send_error_to_pipe("WebView2 controller creation returned null");
                        return Ok(());
                    };
                    unsafe {
                        let _ = ctrl.SetBounds(RECT {
                            left: 0,
                            top: 0,
                            right: width as i32,
                            bottom: height as i32,
                        });
                        // Render 360px phone CSS layout at crisp HiDPI zoom (1.5x at 540x960)
                        let zoom = (width as f64 / 360.0).clamp(1.0, 2.5);
                        let _ = ctrl.SetZoomFactor(zoom);
                        let _ = ctrl.SetIsVisible(true);
                        let Ok(wv) = ctrl.CoreWebView2() else {
                            send_error_to_pipe("Failed to acquire CoreWebView2 interface");
                            return Ok(());
                        };
                        if let Ok(settings) = wv.Settings() {
                            let _ = settings.SetAreDevToolsEnabled(false);
                            let _ = settings.SetAreDefaultContextMenusEnabled(false);
                            let _ = settings.SetIsStatusBarEnabled(false);
                            let _ = settings.SetIsZoomControlEnabled(false);
                        }
                        let preload_h = HSTRING::from(PRELOAD_JS);
                        let _ = wv.AddScriptToExecuteOnDocumentCreated(&preload_h, None);

                        let mut token = 0i64;
                        let msg_handler = WebMessageReceivedEventHandler::create(Box::new(
                            move |_, args_opt| {
                                let Some(args) = args_opt else {
                                    return Ok(());
                                };
                                let mut raw = PWSTR::null();
                                if args.TryGetWebMessageAsString(&mut raw).is_ok() && !raw.is_null() {
                                    let text = raw.to_string().unwrap_or_default();
                                    windows::Win32::System::Com::CoTaskMemFree(Some(
                                        raw.0 as *const _,
                                    ));
                                    if let Ok(mut val) = serde_json::from_str::<Value>(&text) {
                                        STATE.with(|cell| {
                                            if let Some(st) = cell.borrow().as_ref() {
                                                if val.get("ev").and_then(|v| v.as_str())
                                                    == Some("call")
                                                {
                                                    if let Some(obj) = val.as_object_mut() {
                                                        obj.insert(
                                                            "app".to_string(),
                                                            json!(st.current_app),
                                                        );
                                                    }
                                                }
                                                if let Ok(mut q) = st.out_queue.lock() {
                                                    q.push_back(val);
                                                }
                                            }
                                        });
                                    }
                                }
                                Ok(())
                            },
                        ));
                        let _ = wv.add_WebMessageReceived(&msg_handler, &mut token);

                        STATE.with(|cell| {
                            if let Some(st) = cell.borrow_mut().as_mut() {
                                st.controller = Some(ctrl);
                                st.webview = Some(wv.clone());
                                if let Some((app, url)) = st.pending_open.take() {
                                    st.current_app = app;
                                    let hurl = HSTRING::from(&url);
                                    let _ = wv.Navigate(&hurl);
                                }
                            }
                        });
                        send_event_to_pipe(json!({ "ev": "ready" }));
                    }
                    Ok(())
                },
            ));
            unsafe {
                if let Err(e) = env_obj.CreateCoreWebView2Controller(hwnd, &ctrl_handler) {
                    send_error_to_pipe(&format!("CreateCoreWebView2Controller failed: {e}"));
                }
            }
            Ok(())
        },
    ));

    unsafe {
        if let Err(e) = CreateCoreWebView2EnvironmentWithOptions(
            PCWSTR::null(),
            &user_data_h,
            None,
            &env_handler,
        ) {
            send_error_to_pipe(&format!(
                "Edge WebView2 Runtime unavailable ({e}). Install Microsoft Edge WebView2."
            ));
        }
    }
}

unsafe extern "system" fn wnd_proc(
    hwnd: HWND,
    msg: u32,
    wparam: WPARAM,
    lparam: LPARAM,
) -> LRESULT {
    match msg {
        WM_PIPE_CMD => {
            loop {
                let next = STATE.with(|cell| {
                    cell.borrow()
                        .as_ref()
                        .and_then(|st| st.cmd_queue.lock().ok()?.pop_front())
                });
                let Some(cmd) = next else { break };
                apply_command(cmd);
            }
            LRESULT(0)
        }
        WM_TIMER => {
            if wparam.0 == TIMER_CAPTURE_ID {
                trigger_capture();
            }
            LRESULT(0)
        }
        WM_DESTROY => {
            PostQuitMessage(0);
            LRESULT(0)
        }
        _ => DefWindowProcW(hwnd, msg, wparam, lparam),
    }
}

fn spawn_pipe_client(
    pipe_name: String,
    hwnd_raw: usize,
    in_queue: Arc<Mutex<VecDeque<Value>>>,
    out_queue: Arc<Mutex<VecDeque<Value>>>,
) {
    thread::spawn(move || {
        let wide: Vec<u16> = OsStr::new(&pipe_name)
            .encode_wide()
            .chain(std::iter::once(0))
            .collect();
        let mut handle = None;
        for _ in 0..80 {
            let res = unsafe {
                CreateFileW(
                    PCWSTR(wide.as_ptr()),
                    (FILE_GENERIC_READ | FILE_GENERIC_WRITE).0,
                    FILE_SHARE_NONE,
                    None,
                    OPEN_EXISTING,
                    FILE_ATTRIBUTE_NORMAL,
                    None,
                )
            };
            if let Ok(h) = res {
                handle = Some(h);
                break;
            }
            thread::sleep(Duration::from_millis(50));
        }
        let Some(h) = handle else {
            unsafe {
                let _ = PostMessageW(Some(HWND(hwnd_raw as *mut _)), WM_DESTROY, WPARAM(0), LPARAM(0));
            }
            return;
        };

        // Single-threaded non-blocking PeekNamedPipe + ReadFile + WriteFile pump:
        // Eliminates the Windows synchronous-pipe ReadFile/WriteFile deadlock completely!
        let mut accum = String::new();
        let mut rbuf = [0u8; 4096];
        loop {
            let mut did_work = false;

            // 1. Drain all queued outgoing events cleanly
            loop {
                let next_out = out_queue.lock().ok().and_then(|mut q| q.pop_front());
                let Some(val) = next_out else { break };
                if let Ok(mut s) = serde_json::to_string(&val) {
                    s.push('\n');
                    let mut written = 0u32;
                    let ok = unsafe { WriteFile(h, Some(s.as_bytes()), Some(&mut written), None).is_ok() };
                    if !ok {
                        unsafe {
                            let _ = CloseHandle(h);
                            let _ = PostMessageW(Some(HWND(hwnd_raw as *mut _)), WM_DESTROY, WPARAM(0), LPARAM(0));
                        }
                        return;
                    }
                    did_work = true;
                }
            }

            // 2. Peek incoming pipe bytes without blocking!
            let mut avail = 0u32;
            let peek_ok = unsafe { PeekNamedPipe(h, None, 0, None, Some(&mut avail), None).is_ok() };
            if !peek_ok {
                break;
            }
            if avail > 0 {
                let to_read = (avail as usize).min(rbuf.len());
                let mut got = 0u32;
                let read_ok = unsafe { ReadFile(h, Some(&mut rbuf[..to_read]), Some(&mut got), None).is_ok() };
                if !read_ok || got == 0 {
                    break;
                }
                accum.push_str(&String::from_utf8_lossy(&rbuf[..got as usize]));
                while let Some(nl) = accum.find('\n') {
                    let mut line = accum[..nl].to_string();
                    if line.ends_with('\r') {
                        line.pop();
                    }
                    accum.drain(..=nl);
                    if let Ok(val) = serde_json::from_str::<Value>(&line) {
                        if let Ok(mut q) = in_queue.lock() {
                            q.push_back(val);
                        }
                        unsafe {
                            let _ = PostMessageW(
                                Some(HWND(hwnd_raw as *mut _)),
                                WM_PIPE_CMD,
                                WPARAM(0),
                                LPARAM(0),
                            );
                        }
                    }
                }
                did_work = true;
            }

            if !did_work {
                thread::sleep(Duration::from_millis(4));
            }
        }

        unsafe {
            let _ = CloseHandle(h);
            let _ = PostMessageW(Some(HWND(hwnd_raw as *mut _)), WM_DESTROY, WPARAM(0), LPARAM(0));
        }
    });
}

fn spawn_parent_watchdog(parent_pid: u32, hwnd_raw: usize) {
    if parent_pid == 0 {
        return;
    }
    thread::spawn(move || unsafe {
        if let Ok(h) = OpenProcess(PROCESS_SYNCHRONIZE, false, parent_pid) {
            WaitForSingleObject(h, u32::MAX);
            let _ = CloseHandle(h);
            let _ = PostMessageW(Some(HWND(hwnd_raw as *mut _)), WM_DESTROY, WPARAM(0), LPARAM(0));
        }
    });
}

fn main() {
    let (pipe, shm, pid, width, height) = parse_args();
    if pipe.is_empty() || shm.is_empty() {
        return;
    }

    unsafe {
        // Opt into Per-Monitor-V2 DPI awareness so WebView2 renders crisp 1:1 physical pixels on 125%/150%/200% displays!
        let _ = SetProcessDpiAwarenessContext(DPI_AWARENESS_CONTEXT_PER_MONITOR_AWARE_V2);
        let _ = CoInitializeEx(None, COINIT_APARTMENTTHREADED);
        let hinst = GetModuleHandleW(None).unwrap_or_default();
        let cls_name = w!("ViceFixPhoneHostWnd");
        let wc = WNDCLASSW {
            lpfnWndProc: Some(wnd_proc),
            hInstance: hinst.into(),
            lpszClassName: cls_name,
            ..Default::default()
        };
        RegisterClassW(&wc);

        // Invisible click-through on-screen DWM-composited tool window (alpha=1/255):
        // Keeps Edge WebView2 compositor 100% live for CapturePreview with zero visual/focus/taskbar footprint!
        let hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE | WS_EX_LAYERED | WS_EX_TRANSPARENT,
            cls_name,
            w!("ViceFixPhoneHost"),
            WS_POPUP,
            0,
            0,
            width as i32,
            height as i32,
            None,
            None,
            Some(hinst.into()),
            None,
        )
        .unwrap_or_else(|_| HWND(CW_USEDEFAULT as *mut _));

        if hwnd.0.is_null() {
            CoUninitialize();
            return;
        }

        let _ = SetLayeredWindowAttributes(hwnd, COLORREF(0), 1, LWA_ALPHA);
        let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);

        let fb = SharedFb::open(&shm, width, height).map(Arc::new);
        let fb_missing = fb.is_none();
        let in_queue = Arc::new(Mutex::new(VecDeque::new()));
        let out_queue = Arc::new(Mutex::new(VecDeque::new()));

        STATE.with(|cell| {
            *cell.borrow_mut() = Some(AppState {
                hwnd,
                width,
                height,
                fb,
                out_queue: out_queue.clone(),
                cmd_queue: in_queue.clone(),
                webview: None,
                controller: None,
                current_app: String::new(),
                pending_open: None,
                visible: false,
                capture_busy: Arc::new(AtomicBool::new(false)),
            });
        });

        spawn_pipe_client(pipe, hwnd.0 as usize, in_queue, out_queue);
        spawn_parent_watchdog(pid, hwnd.0 as usize);
        if fb_missing {
            send_error_to_pipe("Failed to open shared framebuffer mapping");
        }
        init_webview(hwnd, width, height);

        let mut msg = MSG::default();
        while GetMessageW(&mut msg, None, 0, 0).as_bool() {
            let _ = TranslateMessage(&msg);
            DispatchMessageW(&msg);
        }

        STATE.with(|cell| {
            *cell.borrow_mut() = None;
        });
        CoUninitialize();
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn resample_box_downscale_averages_quadrants() {
        // 2x2 image: [0, 200, 100, 100] -> exact box average to 1x1 must be 100 (NOT nearest-neighbor 0!)
        let src = vec![
            0, 0, 0, 255,
            200, 200, 200, 255,
            100, 100, 100, 255,
            100, 100, 100, 255,
        ];
        let out = resample_rgba_quality(&src, 2, 2, 1, 1);
        assert_eq!(out, vec![100, 100, 100, 255]);
    }

    #[test]
    fn resample_bilinear_upscale_interpolates_midpoint() {
        let src = vec![
            0, 0, 0, 255,
            200, 100, 50, 255,
            0, 0, 0, 255,
            200, 100, 50, 255,
        ];
        let out = resample_rgba_quality(&src, 2, 2, 3, 2);
        // Middle column x=1 must be exact average (100, 50, 25, 255)
        let mid = &out[4..8];
        assert_eq!(mid, &[100, 50, 25, 255]);
    }
}
