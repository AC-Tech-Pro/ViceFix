#![windows_subsystem = "windows"]

// ViceFix Out-of-Process WebView2 3D Phone Renderer (`vicefix_phone_host.exe`)
//
// Launched lazily by `vicefix_phone.asi`. Hosts Microsoft Edge WebView2 in a hidden offscreen
// Win32 tool window, exposes the 100% `rgvi-phone` wire-compatible `window.phone` JS API,
// and streams RGBA8888 frames through shared memory (`Local\ViceFixPhoneFB_<pid>`) to GTA VI.

use std::cell::RefCell;
use std::collections::VecDeque;
use std::env;
use std::ffi::OsStr;
use std::io::{BufRead, BufReader, Cursor, Write};
use std::os::windows::ffi::OsStrExt;
use std::os::windows::io::{FromRawHandle, RawHandle};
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
use windows::Win32::Foundation::{CloseHandle, HANDLE, HWND, LPARAM, LRESULT, RECT, WPARAM};
use windows::Win32::Storage::FileSystem::{
    CreateFileW, FILE_ATTRIBUTE_NORMAL, FILE_GENERIC_READ, FILE_GENERIC_WRITE, FILE_SHARE_NONE,
    OPEN_EXISTING,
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
use windows::Win32::System::Threading::{OpenProcess, WaitForSingleObject, PROCESS_SYNCHRONIZE};
use windows::Win32::UI::WindowsAndMessaging::{
    CreateWindowExW, DefWindowProcW, DispatchMessageW, GetMessageW, KillTimer, PostMessageW,
    PostQuitMessage, RegisterClassW, SetTimer, ShowWindow, TranslateMessage, CW_USEDEFAULT, MSG,
    SW_SHOWNOACTIVATE, WM_APP, WM_DESTROY, WM_TIMER, WNDCLASSW, WS_EX_NOACTIVATE,
    WS_EX_TOOLWINDOW, WS_POPUP,
};

const FB_MAGIC: u32 = 0x5646_5048; // "VFPH"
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
    const cbs = listeners.get(p.name) || [];
    for (const cb of cbs) {
      try { cb(p.v); } catch (_) {}
    }
  };

  function getFocusable() {
    const dlg = document.querySelector('dialog[open]');
    const root = dlg || document.querySelector('.screen:not([hidden])') || document.body;
    const raw = [...root.querySelectorAll('button:not([disabled]):not([hidden]), [tabindex]:not([hidden])')];
    return raw.filter((el) => {
      if (el.closest('[hidden]')) return false;
      const r = el.getBoundingClientRect();
      return r.width > 0 && r.height > 0;
    });
  }

  window.__vfNav = (dir) => {
    if (dir === 'back') {
      const dlg = document.querySelector('dialog[open]');
      if (dlg) {
        try { dlg.close(); } catch (_) {}
        return;
      }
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
      const target = idx >= 0 ? items[idx] : items[0];
      target.focus();
      target.click();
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
      try { target.scrollIntoView({ block: 'nearest', behavior: 'instant' }); } catch (_) {}
    }
  };

  window.addEventListener('hashchange', () => {
    setTimeout(() => {
      const items = getFocusable();
      if (items.length && !items.includes(document.activeElement)) {
        items[0].focus();
      }
    }, 60);
  });
})();
"#;

struct PipeWriter {
    file: std::fs::File,
}

impl PipeWriter {
    fn send_json(&mut self, val: &Value) {
        if let Ok(mut s) = serde_json::to_string(val) {
            s.push('\n');
            let _ = self.file.write_all(s.as_bytes());
            let _ = self.file.flush();
        }
    }
}

struct AppState {
    hwnd: HWND,
    width: u32,
    height: u32,
    fb: Option<Arc<SharedFb>>,
    writer: Arc<Mutex<Option<PipeWriter>>>,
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

fn parse_args() -> (String, String, u32, u32, u32) {
    let args: Vec<String> = env::args().collect();
    let mut pipe = String::new();
    let mut shm = String::new();
    let mut pid: u32 = 0;
    let mut w: u32 = 360;
    let mut h: u32 = 640;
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
                w = args[i + 1].parse().unwrap_or(360);
                i += 2;
            }
            "--h" if i + 1 < args.len() => {
                h = args[i + 1].parse().unwrap_or(640);
                i += 2;
            }
            _ => i += 1,
        }
    }
    (pipe, shm, pid, w, h)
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

    if sw == tw && sh == th {
        return Some(rgba_src);
    }

    // Fast nearest-box downsample/rescale into target framebuffer dimensions
    let mut out = vec![0u8; tw * th * 4];
    for y in 0..th {
        let sy = (y * sh) / th.max(1);
        for x in 0..tw {
            let sx = (x * sw) / tw.max(1);
            let si = (sy * sw + sx) * 4;
            let di = (y * tw + x) * 4;
            out[di..di + 4].copy_from_slice(&rgba_src[si..si + 4]);
        }
    }
    Some(out)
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
                        SetTimer(Some(st.hwnd), TIMER_CAPTURE_ID, 50, None);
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
            if hr.is_err() {
                return Ok(());
            }
            let Some(env_obj) = env_opt else {
                return Ok(());
            };
            let ctrl_handler = CreateCoreWebView2ControllerCompletedHandler::create(Box::new(
                move |hr2, ctrl_opt: Option<ICoreWebView2Controller>| {
                    if hr2.is_err() {
                        return Ok(());
                    }
                    let Some(ctrl) = ctrl_opt else {
                        return Ok(());
                    };
                    unsafe {
                        let _ = ctrl.SetBounds(RECT {
                            left: 0,
                            top: 0,
                            right: width as i32,
                            bottom: height as i32,
                        });
                        let _ = ctrl.SetIsVisible(true);
                        let Ok(wv) = ctrl.CoreWebView2() else {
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
                                                if let Ok(mut guard) = st.writer.lock() {
                                                    if let Some(w) = guard.as_mut() {
                                                        w.send_json(&val);
                                                    }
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
                    }
                    Ok(())
                },
            ));
            unsafe {
                let _ = env_obj.CreateCoreWebView2Controller(hwnd, &ctrl_handler);
            }
            Ok(())
        },
    ));

    unsafe {
        let _ = CreateCoreWebView2EnvironmentWithOptions(
            PCWSTR::null(),
            &user_data_h,
            None,
            &env_handler,
        );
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
    queue: Arc<Mutex<VecDeque<Value>>>,
    writer_slot: Arc<Mutex<Option<PipeWriter>>>,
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

        let read_file = unsafe { std::fs::File::from_raw_handle(h.0 as RawHandle) };
        if let Ok(write_file) = read_file.try_clone() {
            if let Ok(mut g) = writer_slot.lock() {
                *g = Some(PipeWriter { file: write_file });
            }
        }

        let reader = BufReader::new(read_file);
        for line in reader.lines().map_while(Result::ok) {
            if let Ok(val) = serde_json::from_str::<Value>(&line) {
                if let Ok(mut q) = queue.lock() {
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

        unsafe {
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

        let hwnd = CreateWindowExW(
            WS_EX_TOOLWINDOW | WS_EX_NOACTIVATE,
            cls_name,
            w!("ViceFixPhoneHost"),
            WS_POPUP,
            -32000,
            -32000,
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

        let _ = ShowWindow(hwnd, SW_SHOWNOACTIVATE);

        let fb = SharedFb::open(&shm, width, height).map(Arc::new);
        let queue = Arc::new(Mutex::new(VecDeque::new()));
        let writer = Arc::new(Mutex::new(None));

        STATE.with(|cell| {
            *cell.borrow_mut() = Some(AppState {
                hwnd,
                width,
                height,
                fb,
                writer: writer.clone(),
                cmd_queue: queue.clone(),
                webview: None,
                controller: None,
                current_app: String::new(),
                pending_open: None,
                visible: false,
                capture_busy: Arc::new(AtomicBool::new(false)),
            });
        });

        init_webview(hwnd, width, height);
        spawn_pipe_client(pipe, hwnd.0 as usize, queue, writer);
        spawn_parent_watchdog(pid, hwnd.0 as usize);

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
