//! The card over USB: finding its two serial ports, the console connection
//! (a reader thread appending to a shared log), the loader port as a
//! dmaload::Link, and reflashing through BOOTSEL.
use std::io::{Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, AtomicU64, AtomicUsize, Ordering};
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use serialport::{SerialPort, SerialPortType};

pub const VID: u16 = 0x2E8A; // firmware/src/usb_descriptors.c
pub const PID: u16 = 0x0009;
const LOG_KEEP: usize = 4 << 20;

/// The card's (console, loader) ports, and every serial port seen. The
/// console is interface 0 (data 1), the loader 2 (data 3); where the OS
/// gives neither names nor numbers, the order of the port names.
pub fn find_ports() -> (Option<String>, Option<String>, Vec<String>) {
    let ports = serialport::available_ports().unwrap_or_default();
    let all: Vec<String> = ports.iter().map(|p| p.port_name.clone()).collect();
    let (mut con, mut lod, mut rest) = (None, None, vec![]);
    for p in &ports {
        let SerialPortType::UsbPort(u) = &p.port_type else { continue };
        if u.vid != VID || u.pid != PID {
            continue;
        }
        let name = u.product.clone().unwrap_or_default().to_lowercase();
        // macOS lists /dev/tty.* and /dev/cu.*: the cu device is the one to open
        if p.port_name.starts_with("/dev/tty.") {
            continue;
        }
        match (u.interface, name.contains("console"), name.contains("loader")) {
            (_, true, _) | (Some(0 | 1), _, _) => con = Some(p.port_name.clone()),
            (_, _, true) | (Some(2 | 3), _, _) => lod = Some(p.port_name.clone()),
            _ => rest.push(p.port_name.clone()),
        }
    }
    rest.sort();
    let mut rest = rest.into_iter();
    if con.is_none() {
        con = rest.next();
    }
    if lod.is_none() {
        lod = rest.next();
    }
    (con, lod, all)
}

/// Everything the console printed, as a stream: `dropped` bytes have been
/// let go from the front, so a position is dropped + an index.
#[derive(Default)]
pub struct Log {
    pub buf: Vec<u8>,
    pub dropped: usize,
}

impl Log {
    pub fn end(&self) -> usize {
        self.dropped + self.buf.len()
    }
    pub fn since(&self, at: usize) -> &[u8] {
        &self.buf[at.saturating_sub(self.dropped).min(self.buf.len())..]
    }
}

/// The console, shared by the window and the jobs.
#[derive(Default)]
pub struct Console {
    pub log: Mutex<Log>,
    port: Mutex<Option<Box<dyn SerialPort>>>,
    pub name: Mutex<String>,
    generation: AtomicU64,
    /// Reader threads still holding a handle on the port.
    readers: AtomicUsize,
    /// Bytes also go to this file while it is set (Capture).
    pub capture: Mutex<Option<std::fs::File>>,
    pub repaint: Mutex<Option<eframe::egui::Context>>,
}

impl Console {
    pub fn is_open(&self) -> bool {
        self.port.lock().unwrap().is_some()
    }

    pub fn open(self: &Arc<Self>, name: &str) -> Result<(), String> {
        let mut p = serialport::new(name, 115200)
            .timeout(Duration::from_millis(50))
            .open()
            .map_err(|e| format!("{name}: {e}"))?;
        let _ = p.write_data_terminal_ready(true); // the card prints only with DTR
        let mut r = p.try_clone().map_err(|e| e.to_string())?;
        let gen = self.generation.fetch_add(1, Ordering::SeqCst) + 1;
        *self.port.lock().unwrap() = Some(p);
        *self.name.lock().unwrap() = name.to_string();
        let me = self.clone();
        self.readers.fetch_add(1, Ordering::SeqCst);
        std::thread::spawn(move || {
            let mut buf = [0u8; 4096];
            while me.generation.load(Ordering::SeqCst) == gen {
                match r.read(&mut buf) {
                    Ok(0) => {}
                    Ok(n) => me.got(&buf[..n]),
                    Err(e) if e.kind() == std::io::ErrorKind::TimedOut => {}
                    Err(_) => {
                        if me.generation.load(Ordering::SeqCst) == gen {
                            *me.port.lock().unwrap() = None; // lost: the window reconnects
                        }
                        break;
                    }
                }
            }
            drop(r);
            me.readers.fetch_sub(1, Ordering::SeqCst);
            me.poke();
        });
        Ok(())
    }

    fn got(&self, b: &[u8]) {
        {
            let mut l = self.log.lock().unwrap();
            l.buf.extend_from_slice(b);
            if l.buf.len() > LOG_KEEP {
                let cut = l.buf.len() - LOG_KEEP / 2;
                l.buf.drain(..cut);
                l.dropped += cut;
            }
        }
        if let Some(f) = self.capture.lock().unwrap().as_mut() {
            let _ = f.write_all(b);
        }
        self.poke();
    }

    fn poke(&self) {
        if let Some(c) = self.repaint.lock().unwrap().as_ref() {
            c.request_repaint();
        }
    }

    pub fn close(&self) {
        self.generation.fetch_add(1, Ordering::SeqCst);
        *self.port.lock().unwrap() = None;
        // the reader holds a second handle: the port is free only once it
        // has gone (Windows refuses to open a port that is still open)
        let t = Instant::now();
        while self.readers.load(Ordering::SeqCst) > 0 && t.elapsed() < Duration::from_secs(2) {
            std::thread::sleep(Duration::from_millis(10));
        }
        std::thread::sleep(Duration::from_millis(100)); // and the OS a moment to let it go
    }

    pub fn send(&self, b: &[u8]) -> Result<(), String> {
        match self.port.lock().unwrap().as_mut() {
            Some(p) => p.write_all(b).map_err(|e| e.to_string()),
            None => Err("the console is not connected".into()),
        }
    }

    /// Position in the log, for since().
    pub fn mark(&self) -> usize {
        self.log.lock().unwrap().end()
    }

    pub fn text_since(&self, at: usize) -> String {
        let l = self.log.lock().unwrap();
        String::from_utf8_lossy(l.since(at)).replace("\r\n", "\n").replace('\r', "")
    }

    /// Wait for output to start and then stop for `quiet`; at most `max`.
    pub fn wait_quiet(&self, from: usize, quiet: Duration, max: Duration) {
        let start = Instant::now();
        let (mut seen, mut changed) = (from, Instant::now());
        while start.elapsed() < max {
            std::thread::sleep(Duration::from_millis(40));
            let end = self.mark();
            if end != seen {
                seen = end;
                changed = Instant::now();
            } else if seen > from && changed.elapsed() >= quiet {
                return;
            }
        }
    }
}

/// The loader port, for dmaload.
pub struct LoaderPort(Box<dyn SerialPort>);

impl LoaderPort {
    pub fn open(name: &str) -> Result<Self, String> {
        let p = serialport::new(name, 115200)
            .timeout(Duration::from_millis(100))
            .open()
            .map_err(|e| format!("{name}: {e}"))?;
        let _ = p.clear(serialport::ClearBuffer::Input);
        Ok(LoaderPort(p))
    }
}

impl crate::dmaload::Link for LoaderPort {
    fn put(&mut self, b: &[u8]) -> Result<(), String> {
        self.0.write_all(b).map_err(|e| e.to_string())
    }
    fn get(&mut self, t: Duration) -> Option<u8> {
        let end = Instant::now() + t;
        let mut b = [0u8];
        loop {
            match self.0.read(&mut b) {
                Ok(1) => return Some(b[0]),
                _ if Instant::now() >= end => return None,
                _ => {}
            }
        }
    }
}

/// Mounted RP2350 BOOTSEL drives: folders whose INFO_UF2.TXT names the RP2350.
pub fn uf2_drives() -> Vec<PathBuf> {
    let mut cands: Vec<PathBuf> = vec![];
    if cfg!(windows) {
        for c in b'D'..=b'Z' {
            cands.push(PathBuf::from(format!("{}:\\", c as char)));
        }
    } else {
        let user = std::env::var("USER").unwrap_or_default();
        let dirs = if cfg!(target_os = "macos") {
            vec!["/Volumes".to_string()]
        } else {
            vec![format!("/media/{user}"), format!("/run/media/{user}"), "/media".into(), "/mnt".into()]
        };
        for d in dirs {
            if let Ok(rd) = std::fs::read_dir(d) {
                cands.extend(rd.flatten().map(|e| e.path()));
            }
        }
    }
    cands
        .into_iter()
        .filter(|d| {
            std::fs::read_to_string(d.join("INFO_UF2.TXT"))
                .map(|s| s.contains("RP2350"))
                .unwrap_or(false)
        })
        .collect()
}

/// Reflash: BOOTSEL through the console port at 1200 baud (unless a drive is
/// already there), the UF2 copied to the drive, or picotool if no drive
/// mounts; then wait for the card's console port to come back.
pub fn flash(uf2: &Path, console_port: &str, say: &mut dyn FnMut(String)) -> Result<(), String> {
    let mut drives = uf2_drives();
    if drives.is_empty() {
        // the card's console port as it is listed now: the name kept from an
        // earlier session can be stale (Windows renumbers COM ports)
        let found = |fallback: &str| find_ports().0.unwrap_or_else(|| fallback.to_string());
        let mut port = found(console_port);
        say(format!("card to BOOTSEL ({port} at 1200 baud)"));
        // try for a few seconds: a port just closed can take a moment to free.
        // On Windows the open itself can set 1200 baud and reset the card, then
        // fail as the port goes ("cannot find the file"): the drive tells.
        let t = Instant::now();
        loop {
            match serialport::new(&port, 1200).timeout(Duration::from_millis(100)).open() {
                Ok(p) => {
                    std::thread::sleep(Duration::from_millis(200));
                    drop(p); // the port vanishes as the card resets: errors here are normal
                    break;
                }
                Err(_) if !uf2_drives().is_empty() => break, // it went to BOOTSEL anyway
                Err(e) if t.elapsed() > Duration::from_secs(8) => {
                    let (_, _, all) = find_ports();
                    let listed = if all.is_empty() { "none".to_string() } else { all.join(", ") };
                    return Err(format!("could not open {port} for the 1200 baud touch: {e} (ports now: {listed}). \
                                        Close any other program using it, or hold BOOTSEL and tap RESET"));
                }
                Err(_) => {
                    std::thread::sleep(Duration::from_millis(250));
                    port = found(&port);
                }
            }
        }
        let t = Instant::now();
        while drives.is_empty() && t.elapsed() < Duration::from_secs(20) {
            std::thread::sleep(Duration::from_millis(500));
            drives = uf2_drives();
        }
    }
    if let Some(d) = drives.first() {
        say(format!("copying {} to {}", uf2.file_name().unwrap_or_default().to_string_lossy(), d.display()));
        let data = std::fs::read(uf2).map_err(|e| format!("{}: {e}", uf2.display()))?;
        let dest = d.join(uf2.file_name().unwrap_or_default());
        let mut f = std::fs::File::create(&dest).map_err(|e| format!("{}: {e}", dest.display()))?;
        f.write_all(&data).map_err(|e| e.to_string())?;
        let _ = f.sync_all(); // the card reboots as the last block lands
    } else if which("picotool") {
        say("no RP2350 drive mounted: trying picotool".into());
        let out = std::process::Command::new("picotool")
            .args(["load", "-x", "-t", "uf2"])
            .arg(uf2)
            .output()
            .map_err(|e| e.to_string())?;
        say(String::from_utf8_lossy(&out.stdout).trim().to_string());
        if !out.status.success() {
            return Err(format!("picotool: {}", String::from_utf8_lossy(&out.stderr).trim()));
        }
    } else {
        return Err("no RP2350 drive appeared in 20 s. Hold BOOTSEL, tap RESET on the module, \
                    check the drive is mounted, and try again"
            .into());
    }
    say("waiting for the card to come back".into());
    let t = Instant::now();
    while t.elapsed() < Duration::from_secs(20) {
        std::thread::sleep(Duration::from_millis(500));
        if find_ports().0.is_some() {
            std::thread::sleep(Duration::from_secs(1));
            return Ok(());
        }
    }
    Err("flashed, but the card has not come back in 20 s".into())
}

fn which(cmd: &str) -> bool {
    let exe = if cfg!(windows) { format!("{cmd}.exe") } else { cmd.to_string() };
    std::env::var_os("PATH")
        .map(|p| std::env::split_paths(&p).any(|d| d.join(&exe).is_file()))
        .unwrap_or(false)
}

/// Is a flash or load running (the window keeps off the console meanwhile)?
pub static FLASHING: AtomicBool = AtomicBool::new(false);
