//! Controllers read straight from evdev, for Linux systems where WebKitGTK's own gamepad path finds
//! nothing. libmanette goes through libevdev, which gives up on a device that does not answer every
//! capability query; the evdev shim DroidDeck puts in front of its on-screen and physical pads answers
//! only the common ones (no EV_LED), so the page never sees a controller there. This reader asks only for
//! the name, the key and axis bits and the axis ranges, and sends the state to the page as `pad-native`
//! in the standard mapping. The page uses it only while `navigator.getGamepads()` has nothing.
//!
//! OBSIDIAN_PAD_LOG=1 prints what the reader finds to stderr.

use std::collections::HashSet;
use std::ffi::CString;
use std::sync::{Arc, Mutex};
use std::time::Duration;

use serde::Serialize;
use tauri::Emitter;

const EV_SYN: u16 = 0x00;
const EV_KEY: u16 = 0x01;
const EV_ABS: u16 = 0x03;
const SYN_REPORT: u16 = 0;
const SYN_DROPPED: u16 = 3;

const BTN_SOUTH: u16 = 0x130;
const BTN_EAST: u16 = 0x131;
const BTN_C: u16 = 0x132;
const BTN_NORTH: u16 = 0x133; // the left face button (X on Xbox pads, by the kernel's names)
const BTN_WEST: u16 = 0x134; // the top face button (Y)
const BTN_TL: u16 = 0x136;
const BTN_TR: u16 = 0x137;
const BTN_TL2: u16 = 0x138;
const BTN_TR2: u16 = 0x139;
const BTN_SELECT: u16 = 0x13a;
const BTN_START: u16 = 0x13b;
const BTN_MODE: u16 = 0x13c;
const BTN_THUMBL: u16 = 0x13d;
const BTN_THUMBR: u16 = 0x13e;
const BTN_DPAD_UP: u16 = 0x220;
const BTN_DPAD_DOWN: u16 = 0x221;
const BTN_DPAD_LEFT: u16 = 0x222;
const BTN_DPAD_RIGHT: u16 = 0x223;

const ABS_X: u16 = 0x00;
const ABS_Y: u16 = 0x01;
const ABS_Z: u16 = 0x02;
const ABS_RX: u16 = 0x03;
const ABS_RY: u16 = 0x04;
const ABS_RZ: u16 = 0x05;
const ABS_HAT0X: u16 = 0x10;
const ABS_HAT0Y: u16 = 0x11;

/// The buttons of the standard mapping, by index.
const BUTTONS: usize = 17;

fn log(msg: impl AsRef<str>) {
    if std::env::var_os("OBSIDIAN_PAD_LOG").is_some() {
        eprintln!("[pad] {}", msg.as_ref());
    }
}

/// `_IOC(_IOC_READ, 'E', nr, size)`.
const fn eviocr(nr: u32, size: u32) -> libc::c_ulong {
    ((2u32 << 30) | (size << 16) | ((b'E' as u32) << 8) | nr) as libc::c_ulong
}

#[repr(C)]
#[derive(Default, Clone, Copy)]
struct AbsInfo {
    value: i32,
    minimum: i32,
    maximum: i32,
    fuzz: i32,
    flat: i32,
    resolution: i32,
}

#[repr(C)]
#[derive(Clone, Copy)]
struct InputEvent {
    time: libc::timeval,
    kind: u16,
    code: u16,
    value: i32,
}

fn bit(bits: &[u8], n: u16) -> bool {
    bits.get(n as usize / 8).is_some_and(|b| b & (1 << (n % 8)) != 0)
}

/// The capability bits of one event type, or None when the device does not answer.
fn bits(fd: i32, ev: u32, len: usize) -> Option<Vec<u8>> {
    let mut buf = vec![0u8; len];
    // SAFETY: the buffer is `len` bytes long and the request says so.
    let r = unsafe { libc::ioctl(fd, eviocr(0x20 + ev, len as u32), buf.as_mut_ptr()) };
    (r >= 0).then_some(buf)
}

fn name(fd: i32) -> String {
    let mut buf = [0u8; 256];
    // SAFETY: as in `bits`.
    let r = unsafe { libc::ioctl(fd, eviocr(0x06, buf.len() as u32), buf.as_mut_ptr()) };
    if r <= 0 {
        return "Controller".into();
    }
    let end = buf.iter().position(|&b| b == 0).unwrap_or(buf.len());
    String::from_utf8_lossy(&buf[..end]).trim().to_string()
}

fn absinfo(fd: i32, code: u16) -> Option<AbsInfo> {
    let mut info = AbsInfo::default();
    // SAFETY: the struct matches the kernel's input_absinfo.
    let r = unsafe { libc::ioctl(fd, eviocr(0x40 + code as u32, std::mem::size_of::<AbsInfo>() as u32), &mut info) };
    (r >= 0 && info.maximum > info.minimum).then_some(info)
}

#[derive(Serialize, Clone, PartialEq)]
struct PadFrame {
    /// The device path, so the page tells two pads apart.
    path: String,
    id: String,
    connected: bool,
    buttons: Vec<f32>,
    axes: [f32; 4],
}

struct Pad {
    frame: PadFrame,
    ranges: [Option<AbsInfo>; 0x12],
}

impl Pad {
    /// An axis from -1 to 1, or 0 to 1 for a trigger, from its range (Xbox ranges when the device does
    /// not say).
    fn scale(&self, code: u16, v: i32) -> f32 {
        let (lo, hi) = match self.ranges.get(code as usize).copied().flatten() {
            Some(i) => (i.minimum, i.maximum),
            None => match code {
                ABS_Z | ABS_RZ => (0, 255),
                ABS_HAT0X | ABS_HAT0Y => (-1, 1),
                _ => (-32768, 32767),
            },
        };
        let t = (v - lo) as f32 / (hi - lo) as f32;
        if matches!(code, ABS_Z | ABS_RZ) && lo >= 0 { t.clamp(0.0, 1.0) } else { (t * 2.0 - 1.0).clamp(-1.0, 1.0) }
    }

    fn apply(&mut self, e: &InputEvent) {
        match e.kind {
            EV_KEY => {
                let v = if e.value != 0 { 1.0 } else { 0.0 };
                let i = match e.code {
                    BTN_SOUTH => 0,
                    BTN_EAST => 1,
                    BTN_NORTH => 2,
                    BTN_WEST => 3,
                    BTN_TL => 4,
                    BTN_TR => 5,
                    BTN_TL2 => 6,
                    BTN_TR2 => 7,
                    BTN_SELECT => 8,
                    BTN_START => 9,
                    BTN_THUMBL => 10,
                    BTN_THUMBR => 11,
                    BTN_DPAD_UP => 12,
                    BTN_DPAD_DOWN => 13,
                    BTN_DPAD_LEFT => 14,
                    BTN_DPAD_RIGHT => 15,
                    BTN_MODE => 16,
                    _ => return,
                };
                self.frame.buttons[i] = v;
            }
            EV_ABS => {
                let s = self.scale(e.code, e.value);
                let on = |c: bool| if c { 1.0 } else { 0.0 };
                let b = &mut self.frame.buttons;
                let mut set = |i: usize, v: f32| b[i] = v;
                match e.code {
                    ABS_X => self.frame.axes[0] = s,
                    ABS_Y => self.frame.axes[1] = s,
                    ABS_RX => self.frame.axes[2] = s,
                    ABS_RY => self.frame.axes[3] = s,
                    ABS_Z => set(6, s),
                    ABS_RZ => set(7, s),
                    ABS_HAT0X => {
                        set(14, on(s < -0.5));
                        set(15, on(s > 0.5));
                    }
                    ABS_HAT0Y => {
                        set(12, on(s < -0.5));
                        set(13, on(s > 0.5));
                    }
                    _ => {}
                }
            }
            _ => {}
        }
    }
}

/// Opens `path` if it is a gamepad: the south button among its keys. Returns the fd and the pad.
fn open(path: &str) -> Option<(i32, Pad)> {
    let c = CString::new(path).ok()?;
    // SAFETY: a valid C string; the fd is closed by the reader thread.
    let fd = unsafe { libc::open(c.as_ptr(), libc::O_RDONLY | libc::O_CLOEXEC) };
    if fd < 0 {
        log(format!("{path}: open failed ({})", std::io::Error::last_os_error()));
        return None;
    }
    let keys = bits(fd, EV_KEY as u32, 0x300 / 8);
    let pad = keys.as_deref().is_some_and(|k| bit(k, BTN_SOUTH) || bit(k, BTN_C));
    if !pad {
        log(format!("{path}: not a gamepad (keys answered: {})", keys.is_some()));
        // SAFETY: fd came from open above.
        unsafe { libc::close(fd) };
        return None;
    }
    let abs = bits(fd, EV_ABS as u32, 0x40 / 8).unwrap_or_default();
    let mut ranges = [None; 0x12];
    for code in [ABS_X, ABS_Y, ABS_Z, ABS_RX, ABS_RY, ABS_RZ, ABS_HAT0X, ABS_HAT0Y] {
        if bit(&abs, code) {
            ranges[code as usize] = absinfo(fd, code);
        }
    }
    let id = name(fd);
    log(format!("{path}: gamepad \"{id}\", ranges answered: {}", ranges.iter().filter(|r| r.is_some()).count()));
    let frame = PadFrame { path: path.into(), id, connected: true, buttons: vec![0.0; BUTTONS], axes: [0.0; 4] };
    Some((fd, Pad { frame, ranges }))
}

fn read_pad(app: tauri::AppHandle, fd: i32, mut pad: Pad, open_now: Arc<Mutex<HashSet<String>>>) {
    let _ = app.emit("pad-native", &pad.frame);
    let mut sent = pad.frame.clone();
    let size = std::mem::size_of::<InputEvent>();
    let mut buf = vec![0u8; size * 64];
    loop {
        // SAFETY: reads into a buffer of the given length.
        let n = unsafe { libc::read(fd, buf.as_mut_ptr().cast(), buf.len()) };
        if n <= 0 {
            let err = std::io::Error::last_os_error();
            if n < 0 && err.kind() == std::io::ErrorKind::Interrupted {
                continue;
            }
            log(format!("{}: closed ({err})", pad.frame.path));
            break;
        }
        for chunk in buf[..n as usize].chunks_exact(size) {
            // SAFETY: the chunk is exactly one input_event, read unaligned.
            let e: InputEvent = unsafe { std::ptr::read_unaligned(chunk.as_ptr().cast()) };
            if e.kind == EV_SYN && (e.code == SYN_REPORT || e.code == SYN_DROPPED) {
                if pad.frame != sent {
                    let _ = app.emit("pad-native", &pad.frame);
                    sent = pad.frame.clone();
                }
            } else {
                pad.apply(&e);
            }
        }
    }
    // SAFETY: fd came from open.
    unsafe { libc::close(fd) };
    pad.frame.connected = false;
    let _ = app.emit("pad-native", &pad.frame);
    open_now.lock().unwrap().remove(&pad.frame.path);
}

/// Looks for new controllers every 3 seconds and reads each on a thread of its own.
pub fn start(app: tauri::AppHandle) {
    let open_now: Arc<Mutex<HashSet<String>>> = Arc::default();
    std::thread::spawn(move || {
        let mut refused = HashSet::new();
        loop {
            if let Ok(dir) = std::fs::read_dir("/dev/input") {
                let mut paths: Vec<String> = dir
                    .flatten()
                    .filter(|e| e.file_name().to_string_lossy().starts_with("event"))
                    .map(|e| e.path().to_string_lossy().into_owned())
                    .collect();
                paths.sort();
                for path in paths {
                    if open_now.lock().unwrap().contains(&path) || refused.contains(&path) {
                        continue;
                    }
                    match open(&path) {
                        Some((fd, pad)) => {
                            open_now.lock().unwrap().insert(path);
                            let (app, set) = (app.clone(), open_now.clone());
                            std::thread::spawn(move || read_pad(app, fd, pad, set));
                        }
                        None => {
                            refused.insert(path);
                        }
                    }
                }
            }
            std::thread::sleep(Duration::from_secs(3));
            // A device that was not a pad may be one after a replug under the same name.
            if refused.len() > 64 {
                refused.clear();
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    fn pad() -> Pad {
        Pad {
            frame: PadFrame { path: "x".into(), id: "x".into(), connected: true, buttons: vec![0.0; BUTTONS], axes: [0.0; 4] },
            ranges: [None; 0x12],
        }
    }
    fn ev(kind: u16, code: u16, value: i32) -> InputEvent {
        InputEvent { time: libc::timeval { tv_sec: 0, tv_usec: 0 }, kind, code, value }
    }

    #[test]
    fn ioctl_numbers_match_the_kernel_headers() {
        assert_eq!(eviocr(0x06, 256), 0x8100_4506); // EVIOCGNAME(256)
        assert_eq!(eviocr(0x20 + 0x11, 8), 0x8008_4531); // EVIOCGBIT(EV_LED, 8)
        assert_eq!(eviocr(0x40, 24), 0x8018_4540); // EVIOCGABS(ABS_X)
    }

    #[test]
    fn xbox_events_land_on_the_standard_mapping() {
        let mut p = pad();
        p.apply(&ev(EV_KEY, BTN_SOUTH, 1));
        p.apply(&ev(EV_KEY, BTN_WEST, 1));
        p.apply(&ev(EV_KEY, BTN_TR, 1));
        p.apply(&ev(EV_ABS, ABS_RZ, 255));
        p.apply(&ev(EV_ABS, ABS_HAT0Y, -1));
        p.apply(&ev(EV_ABS, ABS_X, 32767));
        p.apply(&ev(EV_ABS, ABS_Y, -32768));
        let b = &p.frame.buttons;
        assert_eq!((b[0], b[3], b[5], b[7], b[12], b[13]), (1.0, 1.0, 1.0, 1.0, 1.0, 0.0));
        assert_eq!(p.frame.axes[0], 1.0);
        assert_eq!(p.frame.axes[1], -1.0);
        p.apply(&ev(EV_ABS, ABS_HAT0Y, 0));
        assert_eq!(p.frame.buttons[12], 0.0);
    }
}
