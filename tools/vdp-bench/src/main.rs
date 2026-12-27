//! COSMAC VDP bench: the card's console, one-click checks that capture the
//! answer (status, the hold test, PSRAM, draw costs, any keys), console
//! capture to a file, DMA load and reflash, in one window. Windows, Linux,
//! macOS; a single executable. See tools/vdp-bench/README.md.
#![cfg_attr(windows, windows_subsystem = "windows")]

mod card;
mod dmaload;

use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::mpsc::{channel, Receiver, Sender};
use std::sync::Arc;
use std::time::{Duration, Instant, SystemTime};

use eframe::egui;
use serde::{Deserialize, Serialize};

use card::{Console, FLASHING};

/// One-click checks: keys for the console, then the answer is captured
/// until the card has been quiet for `quiet` ms (at most `max` ms).
struct Quick {
    label: &'static str,
    tip: &'static str,
    keys: &'static str,
    quiet: u64,
    max: u64,
}

const QUICK: &[Quick] = &[
    Quick { label: "Status", tip: "s: the status report", keys: "s", quiet: 400, max: 5000 },
    Quick { label: "Clear counters", tip: "c", keys: "c", quiet: 300, max: 2000 },
    Quick {
        label: "Hold test",
        tip: "c, H five times (the main loop held 100 ms each), then s: blit rescue (Q-27)",
        keys: "c 300ms H 300ms H 300ms H 300ms H 300ms H 600ms s",
        quiet: 400,
        max: 8000,
    },
    Quick { label: "PSRAM test", tip: "M: tests the PSRAM nothing uses (Elf idle; ~3 s)", keys: "M", quiet: 3500, max: 15000 },
    Quick { label: "Draw costs", tip: "k: what the screen on show costs to draw", keys: "k", quiet: 800, max: 10000 },
    Quick {
        label: "Power-on reset",
        tip: "p: the card to its power-on state (registers, palette, VRAM cleared, SPEC 5). Elf idle",
        keys: "p",
        quiet: 400,
        max: 4000,
    },
    Quick { label: "Help", tip: "h: the console's keys", keys: "h", quiet: 300, max: 3000 },
];

#[derive(Serialize, Deserialize, Clone)]
#[serde(default)]
struct Settings {
    console: String,
    loader: String,
    find: bool,
    hex: String,
    ram_kb: String,
    fill: String,
    clock_khz: String,
    wait_s: String,
    uf2: String,
    custom: String,
    /// Folders; empty = the default (Dirs).
    prog_dir: String,
    fw_dir: String,
    out_dir: String,
}

impl Default for Settings {
    fn default() -> Self {
        Settings {
            console: String::new(),
            loader: String::new(),
            find: true,
            hex: String::new(),
            ram_kb: "32".into(),
            fill: "00".into(),
            clock_khz: "0".into(),
            wait_s: "60".into(),
            uf2: String::new(),
            custom: "s".into(),
            prog_dir: String::new(),
            fw_dir: String::new(),
            out_dir: String::new(),
        }
    }
}

enum Msg {
    Say(String),
    Progress(f32),
    Result { title: String, text: String, path: Option<PathBuf> },
    Done,
}

struct Shown {
    title: String,
    text: String,
    path: Option<PathBuf>,
    open: bool,
}

struct App {
    dirs: Dirs,
    s: Settings,
    last_list: Instant,
    con: Arc<Console>,
    want_console: bool,
    ports: Vec<String>,
    state: String,
    last_try: Instant,
    tx: Sender<Msg>,
    rx: Receiver<Msg>,
    busy: Option<&'static str>,
    /// Flash pressed while a job ran: flash once it has stopped.
    flash_after: bool,
    stop: Arc<AtomicBool>,
    progress: f32,
    activity: Vec<String>,
    results: Vec<Shown>,
    view: String,
    view_end: usize,
    /// The console was the last thing clicked: keys go to the card even if
    /// egui let its focus go (leaving the window and coming back).
    console_active: bool,
    capture: Option<PathBuf>,
    hexes: Vec<String>,
    uf2s: Vec<String>,
}

/// Where things are by default. In the repo (a folder up from the
/// executable or the working folder holds SPEC.md and firmware/): its
/// build folders. Elsewhere (a release): programs/ and firmware/ beside
/// the executable if they are there (else the executable's folder),
/// output in Documents/COSMAC VDP, settings in the user's config folder.
struct Dirs {
    prog: PathBuf,
    fw: PathBuf,
    out: PathBuf,
    settings: PathBuf,
}

fn find_repo() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok().and_then(|p| p.parent().map(Path::to_path_buf));
    exe.into_iter().chain(std::env::current_dir().ok()).find_map(|start| {
        start
            .ancestors()
            .find(|d| d.join("SPEC.md").is_file() && d.join("firmware").is_dir())
            .map(Path::to_path_buf)
    })
}

fn home() -> Option<PathBuf> {
    std::env::var_os(if cfg!(windows) { "USERPROFILE" } else { "HOME" }).map(PathBuf::from)
}

impl Dirs {
    fn find() -> Dirs {
        if let Some(r) = find_repo() {
            let b = r.join("build");
            return Dirs { prog: b.clone(), fw: b.join("fw"), out: b.join("console"), settings: b.join("vdp-bench.json") };
        }
        let exe = std::env::current_exe()
            .ok()
            .and_then(|p| p.parent().map(Path::to_path_buf))
            .unwrap_or_else(|| PathBuf::from("."));
        let beside = |n: &str| if exe.join(n).is_dir() { exe.join(n) } else { exe.clone() };
        let docs = home().map(|h| if h.join("Documents").is_dir() { h.join("Documents") } else { h });
        let config = if cfg!(windows) {
            std::env::var_os("APPDATA").map(PathBuf::from)
        } else if cfg!(target_os = "macos") {
            home().map(|h| h.join("Library").join("Application Support"))
        } else {
            std::env::var_os("XDG_CONFIG_HOME").map(PathBuf::from).or_else(|| home().map(|h| h.join(".config")))
        };
        Dirs {
            prog: beside("programs"),
            fw: beside("firmware"),
            out: docs.unwrap_or_else(|| exe.clone()).join("COSMAC VDP"),
            settings: config.map(|c| c.join("cosmac-vdp")).unwrap_or_else(|| exe.clone()).join("vdp-bench.json"),
        }
    }
}

/// A folder setting: its value, or the default when empty.
fn or_default(v: &str, d: &Path) -> PathBuf {
    if v.trim().is_empty() { d.to_path_buf() } else { PathBuf::from(v.trim()) }
}

/// YYYYMMDD-HHMMSS (UTC), for file names.
fn stamp() -> String {
    let t = SystemTime::now().duration_since(SystemTime::UNIX_EPOCH).unwrap_or_default().as_secs() as i64;
    let (d, s) = (t.div_euclid(86400), t.rem_euclid(86400));
    // days to a civil date (H. Hinnant's algorithm)
    let z = d + 719468;
    let era = z.div_euclid(146097);
    let doe = z - era * 146097;
    let yoe = (doe - doe / 1460 + doe / 36524 - doe / 146096) / 365;
    let doy = doe - (365 * yoe + yoe / 4 - yoe / 100);
    let mp = (5 * doy + 2) / 153;
    let day = doy - (153 * mp + 2) / 5 + 1;
    let month = if mp < 10 { mp + 3 } else { mp - 9 };
    let year = yoe + era * 400 + if month <= 2 { 1 } else { 0 };
    format!("{year:04}{month:02}{day:02}-{:02}{:02}{:02}", s / 3600, s / 60 % 60, s % 60)
}

fn age(p: &Path) -> String {
    match std::fs::metadata(p).and_then(|m| Ok((m.len(), m.modified()?))) {
        Ok((n, t)) => {
            let a = t.elapsed().unwrap_or_default().as_secs();
            let ago = match a {
                0..=119 => format!("{a} s"),
                120..=7199 => format!("{} min", a / 60),
                7200..=172799 => format!("{} h", a / 3600),
                _ => format!("{} days", a / 86400),
            };
            format!("{} KB, built {ago} ago", n / 1024)
        }
        Err(_) => "no such file".into(),
    }
}

fn list(dir: &Path, ext: &str) -> Vec<String> {
    let mut v: Vec<String> = std::fs::read_dir(dir)
        .map(|rd| {
            rd.flatten()
                .map(|e| e.path())
                .filter(|p| p.extension().is_some_and(|e| e == ext))
                .map(|p| p.to_string_lossy().into_owned())
                .collect()
        })
        .unwrap_or_default();
    v.sort();
    v
}

fn file_name(p: &str) -> String {
    Path::new(p).file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_else(|| p.to_string())
}

/// Send a key sequence: space-separated tokens, "300ms" waits, anything
/// else is keys, each sent alone with a short gap.
fn run_keys(con: &Console, keys: &str) -> Result<(), String> {
    for tok in keys.split_whitespace() {
        if let Some(ms) = tok.strip_suffix("ms").and_then(|n| n.parse::<u64>().ok()) {
            std::thread::sleep(Duration::from_millis(ms));
            continue;
        }
        for c in tok.chars() {
            let mut b = [0u8; 4];
            con.send(c.encode_utf8(&mut b).as_bytes())?;
            std::thread::sleep(Duration::from_millis(120));
        }
    }
    Ok(())
}

impl App {
    fn new(cc: &eframe::CreationContext<'_>) -> Self {
        let dirs = Dirs::find();
        let s: Settings = std::fs::read_to_string(&dirs.settings)
            .ok()
            .and_then(|t| serde_json::from_str(&t).ok())
            .unwrap_or_default();
        let con = Arc::new(Console::default());
        *con.repaint.lock().unwrap() = Some(cc.egui_ctx.clone());
        let (tx, rx) = channel();
        let mut app = App {
            dirs,
            s,
            last_list: Instant::now(),
            con,
            want_console: true,
            ports: vec![],
            state: String::new(),
            last_try: Instant::now() - Duration::from_secs(5),
            tx,
            rx,
            busy: None,
            stop: Arc::new(AtomicBool::new(false)),
            flash_after: false,
            progress: 0.0,
            activity: vec![],
            results: vec![],
            view: String::new(),
            view_end: usize::MAX,
            console_active: false,
            capture: None,
            hexes: vec![],
            uf2s: vec![],
        };
        app.rescan();
        app.pick_defaults();
        app
    }

    fn prog_dir(&self) -> PathBuf {
        or_default(&self.s.prog_dir, &self.dirs.prog)
    }
    fn fw_dir(&self) -> PathBuf {
        or_default(&self.s.fw_dir, &self.dirs.fw)
    }

    /// The program and firmware files when none is chosen or the chosen one
    /// is gone: out2.hex / cosmac_vdp.uf2 if there, else the first listed.
    fn pick_defaults(&mut self) {
        let pick = |cur: &str, dir: PathBuf, name: &str, all: &[String]| -> String {
            if !cur.is_empty() && Path::new(cur).is_file() {
                return cur.to_string();
            }
            let p = dir.join(name);
            if p.is_file() {
                return p.to_string_lossy().into_owned();
            }
            all.first().cloned().unwrap_or_default()
        };
        self.s.hex = pick(&self.s.hex, self.prog_dir(), "out2.hex", &self.hexes);
        self.s.uf2 = pick(&self.s.uf2, self.fw_dir(), "cosmac_vdp.uf2", &self.uf2s);
    }

    fn save_settings(&self) {
        if let Some(d) = self.dirs.settings.parent() {
            let _ = std::fs::create_dir_all(d);
        }
        if let Ok(t) = serde_json::to_string_pretty(&self.s) {
            let _ = std::fs::write(&self.dirs.settings, t);
        }
    }

    /// The output folder, made if missing; None (and said) if it cannot be.
    fn out_dir(&mut self) -> Option<PathBuf> {
        let d = or_default(&self.s.out_dir, &self.dirs.out);
        match std::fs::create_dir_all(&d) {
            Ok(()) => Some(d),
            Err(e) => {
                self.say(format!("output folder {}: {e} (set it under Folders)", d.display()));
                None
            }
        }
    }

    fn list_files(&mut self) {
        self.hexes = list(&self.prog_dir(), "hex");
        self.uf2s = list(&self.fw_dir(), "uf2");
        self.last_list = Instant::now();
    }

    fn rescan(&mut self) {
        let (con, lod, all) = card::find_ports();
        self.ports = all;
        if self.s.find {
            if let Some(c) = con {
                self.s.console = c;
            }
            if let Some(l) = lod {
                self.s.loader = l;
            }
        }
        self.list_files();
    }

    fn say(&mut self, s: impl Into<String>) {
        self.activity.push(s.into());
        if self.activity.len() > 300 {
            self.activity.drain(..100);
        }
    }

    /// Once a second: keep the console connected while it is wanted.
    fn keep_connected(&mut self) {
        if self.con.is_open() || !self.want_console || FLASHING.load(Ordering::Relaxed) {
            return;
        }
        if self.last_try.elapsed() < Duration::from_secs(1) {
            return;
        }
        self.last_try = Instant::now();
        self.rescan();
        if self.s.console.is_empty() {
            self.state = "no card found: plug it in, or pick its port".into();
            return;
        }
        let name = self.s.console.clone();
        match self.con.open(&name) {
            Ok(()) => self.state = format!("console on {name}"),
            Err(e) => self.state = e,
        }
    }

    fn start(&mut self, what: &'static str) -> bool {
        if self.busy.is_some() {
            return false;
        }
        self.busy = Some(what);
        self.stop.store(false, Ordering::Relaxed);
        self.progress = 0.0;
        true
    }

    fn quick(&mut self, title: String, keys: String, quiet: u64, max: u64) {
        if !self.con.is_open() {
            self.say("the console is not connected");
            return;
        }
        if !self.start("quick") {
            return;
        }
        let dir = self.out_dir();
        let (con, tx) = (self.con.clone(), self.tx.clone());
        std::thread::spawn(move || {
            let at = con.mark();
            let r = run_keys(&con, &keys);
            if let Err(e) = r {
                let _ = tx.send(Msg::Say(format!("{title}: {e}")));
            } else {
                con.wait_quiet(at, Duration::from_millis(quiet), Duration::from_millis(max));
                let text = con.text_since(at);
                let slug: String = title.to_lowercase().chars().map(|c| if c.is_alphanumeric() { c } else { '-' }).collect();
                let path = dir.map(|d| d.join(format!("{slug}-{}.txt", stamp())));
                let path = path.filter(|p| std::fs::write(p, &text).is_ok());
                let _ = tx.send(Msg::Result { title, text, path });
            }
            let _ = tx.send(Msg::Done);
        });
    }

    fn load(&mut self) {
        let parsed = (|| -> Result<(Vec<u8>, u8, u16, u8), String> {
            let ram = (self.s.ram_kb.trim().parse::<f64>().map_err(|_| "RAM KB is not a number")? * 1024.0) as usize;
            let fill = u8::from_str_radix(self.s.fill.trim(), 16).map_err(|_| "fill must be hex 00-FF")?;
            let clk = self.s.clock_khz.trim().parse::<u16>().map_err(|_| "clock must be kHz, 0 (ask the card) or 100-65535")?;
            let wait = self.s.wait_s.trim().parse::<u8>().map_err(|_| "wait must be 1-255 s")?;
            let text = std::fs::read_to_string(&self.s.hex).map_err(|e| format!("{}: {e}", self.s.hex))?;
            let img = dmaload::read_hex(&text)?;
            Ok((dmaload::stream(&img, ram, fill)?, fill, clk, wait))
        })();
        let (data, fill, clk, wait) = match parsed {
            Ok(x) => x,
            Err(e) => return self.say(format!("load: {e}")),
        };
        if self.s.loader.is_empty() {
            return self.say("load: no loader port (the card's second port)");
        }
        if !self.start("load") {
            return;
        }
        self.save_settings();
        let (port, tx, stop) = (self.s.loader.clone(), self.tx.clone(), self.stop.clone());
        self.say(format!("load {} ({} KB, fill {fill:02X}, {clk} kHz) on {port}", file_name(&self.s.hex), self.s.ram_kb));
        std::thread::spawn(move || {
            let r = (|| -> Result<bool, String> {
                let mut p = card::LoaderPort::open(&port)?;
                let t2 = tx.clone();
                let n = dmaload::send(&mut p, &data, fill, clk, wait, &mut |f| {
                    let _ = t2.send(Msg::Progress(f));
                })?;
                let _ = tx.send(Msg::Say(format!("{n} bytes sent; armed: RUN down if it is up, then RUN up on the Elf")));
                let t3 = tx.clone();
                dmaload::wait(&mut p, &mut |s| { let _ = t3.send(Msg::Say(s)); }, &stop)
            })();
            let _ = tx.send(Msg::Say(match r {
                Ok(true) => "loaded".into(),
                Ok(false) => "not loaded".into(),
                Err(e) => format!("load failed: {e}"),
            }));
            let _ = tx.send(Msg::Done);
        });
    }

    fn flash(&mut self) {
        let uf2 = PathBuf::from(&self.s.uf2);
        if !uf2.is_file() {
            return self.say(format!("flash: no such file {}", uf2.display()));
        }
        match self.busy {
            Some("flash") => return,
            Some(job) => {
                // stop it first (a load is cancelled), then flash
                self.stop.store(true, Ordering::Relaxed);
                self.flash_after = true;
                return self.say(format!("flash: stopping the {job} first"));
            }
            None => {}
        }
        if self.capture.is_some() {
            self.toggle_capture(); // saved, as if Capture were pressed
        }
        if !self.start("flash") {
            return;
        }
        self.save_settings();
        FLASHING.store(true, Ordering::Relaxed);
        let port = if self.con.is_open() { self.con.name.lock().unwrap().clone() } else { self.s.console.clone() };
        self.con.close();
        self.say(format!("flash {}", file_name(&self.s.uf2)));
        let tx = self.tx.clone();
        std::thread::spawn(move || {
            let t2 = tx.clone();
            let r = card::flash(&uf2, &port, &mut |s| { let _ = t2.send(Msg::Say(s)); });
            FLASHING.store(false, Ordering::Relaxed);
            let _ = tx.send(Msg::Say(match r {
                Ok(()) => "flashed; the card is back".into(),
                Err(e) => format!("flash failed: {e}"),
            }));
            let _ = tx.send(Msg::Done);
        });
    }

    fn toggle_capture(&mut self) {
        if let Some(p) = self.capture.take() {
            *self.con.capture.lock().unwrap() = None;
            let text = std::fs::read_to_string(&p).unwrap_or_default();
            self.say(format!("capture saved: {}", p.display()));
            self.results.push(Shown { title: "Capture".into(), text, path: Some(p), open: true });
        } else {
            let Some(d) = self.out_dir() else { return };
            let p = d.join(format!("capture-{}.txt", stamp()));
            match std::fs::File::create(&p) {
                Ok(f) => {
                    *self.con.capture.lock().unwrap() = Some(f);
                    self.say(format!("capturing to {}", p.display()));
                    self.capture = Some(p);
                }
                Err(e) => self.say(format!("capture: {e}")),
            }
        }
    }

    fn drain(&mut self) {
        while let Ok(m) = self.rx.try_recv() {
            match m {
                Msg::Say(s) => self.say(s),
                Msg::Progress(f) => self.progress = f,
                Msg::Result { title, text, path } => {
                    for r in &mut self.results {
                        r.open = false;
                    }
                    self.results.push(Shown { title, text, path, open: true });
                    if self.results.len() > 30 {
                        self.results.remove(0);
                    }
                }
                Msg::Done => {
                    if self.busy == Some("flash") {
                        self.want_console = true;
                        self.last_try = Instant::now() - Duration::from_secs(5);
                    }
                    self.busy = None;
                    if std::mem::take(&mut self.flash_after) {
                        self.flash();
                    }
                }
            }
        }
    }

    fn top_bar(&mut self, ui: &mut egui::Ui) {
        ui.horizontal(|ui| {
            ui.label("Console");
            port_box(ui, "con", &mut self.s.console, &self.ports);
            ui.label("Loader");
            port_box(ui, "lod", &mut self.s.loader, &self.ports);
            ui.checkbox(&mut self.s.find, "Find the card").on_hover_text("pick the card's two ports by its USB IDs");
            let open = self.con.is_open();
            if ui.button(if open { "Disconnect" } else { "Connect" }).clicked() {
                if open {
                    self.want_console = false;
                    self.con.close();
                    self.state = "console closed".into();
                } else {
                    self.want_console = true;
                    self.last_try = Instant::now() - Duration::from_secs(5);
                }
            }
            let (c, word) = if open {
                (egui::Color32::from_rgb(60, 200, 90), "connected")
            } else {
                (egui::Color32::from_rgb(220, 90, 70), "not connected")
            };
            ui.colored_label(c, word);
            ui.label(egui::RichText::new(&self.state).weak());
            ui.with_layout(egui::Layout::right_to_left(egui::Align::Center), |ui| {
                if ui.button("Clear").on_hover_text("clear the console view").clicked() {
                    // The log's end doesn't move, so console_view would not
                    // redraw: empty the view here too.
                    let mut l = self.con.log.lock().unwrap();
                    let n = l.buf.len();
                    l.buf.clear();
                    l.dropped += n;
                    drop(l);
                    self.view.clear();
                }
                let cap = self.capture.is_some();
                if cap {
                    ui.colored_label(egui::Color32::from_rgb(220, 90, 70), "recording");
                }
                let label = if cap { "Stop capture" } else { "Capture" };
                if ui
                    .button(label)
                    .on_hover_text("record everything the console prints to capture-*.txt in the output folder")
                    .clicked()
                {
                    self.toggle_capture();
                }
            });
        });
    }

    fn side(&mut self, ui: &mut egui::Ui) {
        egui::ScrollArea::vertical().show(ui, |ui| {
            let idle = self.busy.is_none();
            let open = self.con.is_open();
            ui.heading("Quick checks");
            ui.label(egui::RichText::new("The answer opens in a window, ready to copy").weak());
            egui::Grid::new("quick").num_columns(2).spacing([6.0, 6.0]).show(ui, |ui| {
                for (i, q) in QUICK.iter().enumerate() {
                    let b = ui.add_enabled(idle && open, egui::Button::new(q.label).min_size([128.0, 26.0].into()));
                    if b.on_hover_text(q.tip).clicked() {
                        self.quick(q.label.into(), q.keys.into(), q.quiet, q.max);
                    }
                    if i % 2 == 1 {
                        ui.end_row();
                    }
                }
            });
            ui.horizontal(|ui| {
                ui.label("Keys");
                ui.add(egui::TextEdit::singleline(&mut self.s.custom).desired_width(150.0))
                    .on_hover_text("sent one at a time; \"300ms\" waits. E.g.: c 500ms b s");
                if ui.add_enabled(idle && open, egui::Button::new("Run")).clicked() {
                    let k = self.s.custom.clone();
                    self.quick(format!("Keys {k}"), k, 500, 10000);
                }
            });
            if !self.results.is_empty() {
                ui.horizontal_wrapped(|ui| {
                    ui.label("Earlier:");
                    for r in self.results.iter_mut().rev().take(8) {
                        if ui.small_button(&r.title).clicked() {
                            r.open = true;
                        }
                    }
                });
            }
            ui.separator();

            ui.heading("DMA load");
            file_pick(ui, "hex", &mut self.s.hex, &self.hexes, "Intel HEX", "hex");
            egui::Grid::new("load").num_columns(4).show(ui, |ui| {
                ui.label("RAM KB");
                egui::ComboBox::from_id_salt("ram").selected_text(&self.s.ram_kb).width(60.0).show_ui(ui, |ui| {
                    for v in ["0.25", "1", "2", "4", "8", "16", "32", "64"] {
                        ui.selectable_value(&mut self.s.ram_kb, v.to_string(), v);
                    }
                });
                ui.label("Fill");
                ui.add(egui::TextEdit::singleline(&mut self.s.fill).desired_width(40.0));
                ui.end_row();
                ui.label("Clock kHz").on_hover_text("0: the card measures the Elf's clock (firmware with SPEC v0.3). Older firmware: 1790");
                ui.add(egui::TextEdit::singleline(&mut self.s.clock_khz).desired_width(60.0));
                ui.label("Wait s");
                ui.add(egui::TextEdit::singleline(&mut self.s.wait_s).desired_width(40.0));
                ui.end_row();
            });
            ui.horizontal(|ui| {
                if ui.add_enabled(idle, egui::Button::new("Load").min_size([80.0, 26.0].into())).clicked() {
                    self.load();
                }
                if ui.add_enabled(self.busy == Some("load"), egui::Button::new("Cancel")).clicked() {
                    self.stop.store(true, Ordering::Relaxed);
                }
                if self.busy == Some("load") {
                    ui.add(egui::ProgressBar::new(self.progress).desired_width(120.0));
                }
            });
            ui.label(egui::RichText::new("Elf II: JP9 on, M/P down; Load, then RUN down (if up) and RUN up when it says armed.").weak());
            ui.separator();

            ui.heading("Flash the card");
            file_pick(ui, "uf2", &mut self.s.uf2, &self.uf2s, "UF2", "uf2");
            ui.label(egui::RichText::new(age(Path::new(&self.s.uf2))).weak());
            if ui.add_enabled(idle, egui::Button::new("Flash").min_size([80.0, 26.0].into())).clicked() {
                self.flash();
            }
            ui.separator();

            egui::CollapsingHeader::new("Folders").show(ui, |ui| {
                let (dp, df, dout) = (self.dirs.prog.clone(), self.dirs.fw.clone(), self.dirs.out.clone());
                let mut changed = false;
                changed |= folder_row(ui, "Programs (.hex)", &mut self.s.prog_dir, &dp);
                changed |= folder_row(ui, "Firmware (.uf2)", &mut self.s.fw_dir, &df);
                folder_row(ui, "Output (captures)", &mut self.s.out_dir, &dout);
                if changed {
                    self.list_files();
                    self.pick_defaults();
                }
                ui.label(egui::RichText::new(format!("settings: {}", self.dirs.settings.display())).weak().size(11.0));
            });
            ui.separator();

            ui.heading("Activity");
            egui::ScrollArea::vertical().id_salt("act").max_height(180.0).stick_to_bottom(true).show(ui, |ui| {
                for a in &self.activity {
                    ui.label(egui::RichText::new(a).monospace().size(11.0));
                }
            });
        });
    }

    fn console_view(&mut self, ui: &mut egui::Ui) {
        let end = self.con.mark();
        if end != self.view_end {
            self.view_end = end;
            let l = self.con.log.lock().unwrap();
            let from = l.buf.len().saturating_sub(256 * 1024);
            self.view = String::from_utf8_lossy(&l.buf[from..]).replace("\r\n", "\n").replace('\r', "");
        }
        ui.label(egui::RichText::new("Click the console and type: keys go straight to the card.").weak());
        let mut console_id = None;
        egui::ScrollArea::vertical().auto_shrink([false, false]).stick_to_bottom(true).show(ui, |ui| {
            let r = ui.add(
                egui::TextEdit::multiline(&mut self.view.as_str())
                    .font(egui::TextStyle::Monospace)
                    .desired_width(f32::INFINITY)
                    .desired_rows(30)
                    .id_salt("console"),
            );
            if r.clicked() || r.has_focus() {
                self.console_active = true;
            }
            console_id = Some(r.id);
        });
        // Another text box (Keys, Clock kHz, ...) takes the keys while it has focus,
        // and clicking one hands the console's role over to it.
        let other_text = ui.ctx().text_edit_focused() && ui.ctx().memory(|m| m.focused()) != console_id;
        if other_text {
            self.console_active = false;
        }
        if self.console_active && !other_text && self.con.is_open() {
            let events = ui.input(|i| i.events.clone());
            for e in events {
                let b: Option<Vec<u8>> = match e {
                    egui::Event::Text(t) => Some(t.into_bytes()),
                    egui::Event::Key { key: egui::Key::Enter, pressed: true, .. } => Some(b"\r".to_vec()),
                    egui::Event::Key { key: egui::Key::Backspace, pressed: true, .. } => Some(vec![8]),
                    egui::Event::Key { key: egui::Key::Escape, pressed: true, .. } => Some(vec![27]),
                    egui::Event::Paste(t) => Some(t.into_bytes()),
                    _ => None,
                };
                if let Some(b) = b {
                    let _ = self.con.send(&b);
                }
            }
        }
    }

    fn result_windows(&mut self, ctx: &egui::Context) {
        let mut copy = None;
        for (i, r) in self.results.iter_mut().enumerate() {
            if !r.open {
                continue;
            }
            let mut open = true;
            egui::Window::new(&r.title)
                .id(egui::Id::unique(("result", i)))
                .open(&mut open)
                .default_size([760.0, 520.0])
                .resizable(true)
                .show(ctx, |ui| {
                    ui.horizontal(|ui| {
                        if ui.button("Copy").on_hover_text("to the clipboard, to paste into the chat").clicked() {
                            copy = Some(r.text.clone());
                        }
                        if let Some(p) = &r.path {
                            ui.label(egui::RichText::new(format!("saved as {}", p.display())).weak());
                        }
                    });
                    egui::ScrollArea::both().auto_shrink([false, false]).show(ui, |ui| {
                        ui.add(
                            egui::TextEdit::multiline(&mut r.text.as_str())
                                .font(egui::TextStyle::Monospace)
                                .desired_width(f32::INFINITY),
                        );
                    });
                });
            r.open = open;
        }
        if let Some(t) = copy {
            ctx.copy_text(t);
            self.say("copied to the clipboard");
        }
    }
}

/// A folder setting: shows the folder in use (the default when empty);
/// Browse picks one, Default clears it, Open shows it. True if changed.
fn folder_row(ui: &mut egui::Ui, label: &str, v: &mut String, default: &Path) -> bool {
    let mut changed = false;
    ui.label(label);
    ui.horizontal(|ui| {
        let shown = or_default(v, default);
        let mut text = shown.to_string_lossy().into_owned();
        let r = ui.add(egui::TextEdit::singleline(&mut text).desired_width(170.0));
        if r.changed() {
            *v = text;
            changed = true;
        }
        if ui.small_button("Browse…").clicked() {
            if let Some(p) = rfd::FileDialog::new().set_directory(&shown).pick_folder() {
                *v = p.to_string_lossy().into_owned();
                changed = true;
            }
        }
        if ui.add_enabled(!v.is_empty(), egui::Button::new("Default").small()).clicked() {
            v.clear();
            changed = true;
        }
        if ui.small_button("Open").clicked() {
            let _ = std::fs::create_dir_all(&shown);
            let cmd = if cfg!(windows) { "explorer" } else if cfg!(target_os = "macos") { "open" } else { "xdg-open" };
            let _ = std::process::Command::new(cmd).arg(&shown).spawn();
        }
    });
    if !or_default(v, default).is_dir() {
        ui.label(egui::RichText::new("(not there yet)").weak().size(11.0));
    }
    changed
}

fn port_box(ui: &mut egui::Ui, id: &str, v: &mut String, ports: &[String]) {
    egui::ComboBox::from_id_salt(id).selected_text(if v.is_empty() { "(none)" } else { v.as_str() }).width(130.0).show_ui(ui, |ui| {
        for p in ports {
            ui.selectable_value(v, p.clone(), p);
        }
    });
}

fn file_pick(ui: &mut egui::Ui, id: &str, v: &mut String, files: &[String], kind: &str, ext: &str) {
    ui.horizontal(|ui| {
        let shown = if v.is_empty() { "(none: Browse, or set Folders)".to_string() } else { file_name(v) };
        egui::ComboBox::from_id_salt(id).selected_text(shown).width(190.0).show_ui(ui, |ui| {
            for f in files {
                ui.selectable_value(v, f.clone(), file_name(f));
            }
        });
        if ui.button("Browse…").clicked() {
            let mut d = rfd::FileDialog::new().add_filter(kind, &[ext]);
            if let Some(dir) = Path::new(v.as_str()).parent() {
                d = d.set_directory(dir);
            }
            if let Some(p) = d.pick_file() {
                *v = p.to_string_lossy().into_owned();
            }
        }
    });
}

impl eframe::App for App {
    fn ui(&mut self, ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        self.drain();
        self.keep_connected();
        if self.last_list.elapsed() > Duration::from_secs(2) {
            self.list_files();
        }
        let ctx = ui.ctx().clone();
        egui::Panel::top("top").show(ui, |ui| {
            ui.add_space(4.0);
            self.top_bar(ui);
            ui.add_space(2.0);
        });
        egui::Panel::right("side").default_size(330.0).resizable(true).show(ui, |ui| self.side(ui));
        egui::CentralPanel::default().show(ui, |ui| self.console_view(ui));
        self.result_windows(&ctx);
        // poll the port list and jobs while nothing else wakes the window
        ctx.request_repaint_after(Duration::from_millis(if self.busy.is_some() { 100 } else { 1000 }));
    }

    fn on_exit(&mut self, _gl: Option<&eframe::glow::Context>) {
        self.save_settings();
        self.con.close();
    }
}

fn main() -> eframe::Result {
    let opts = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_title("COSMAC VDP bench")
            .with_inner_size([1180.0, 760.0])
            .with_min_inner_size([800.0, 500.0]),
        ..Default::default()
    };
    eframe::run_native("COSMAC VDP bench", opts, Box::new(|cc| Ok(Box::new(App::new(cc)))))
}

#[cfg(all(test, unix))]
mod tests {
    use super::*;
    use serialport::SerialPort;
    use std::io::{Read, Write};

    /// A quick check against a fake console on a pty: the keys arrive one
    /// at a time and the whole answer, sent in two bursts, is captured.
    #[test]
    fn quick_check_captures_the_answer() {
        let (mut master, slave) = serialport::TTYPort::pair().unwrap();
        let name = slave.name().unwrap();
        std::thread::spawn(move || {
            let mut b = [0u8; 1];
            loop {
                if master.read(&mut b).is_ok() && b[0] == b's' {
                    master.write_all(b"COSMAC VDP v0.2, frame 1\r\n  main loop: ok\r\n").unwrap();
                    std::thread::sleep(Duration::from_millis(150));
                    master.write_all(b"  memory: PSRAM 8192 KB\r\n").unwrap();
                }
            }
        });
        let con = Arc::new(Console::default());
        con.open(&name).unwrap();
        let at = con.mark();
        run_keys(&con, "s").unwrap();
        con.wait_quiet(at, Duration::from_millis(400), Duration::from_millis(4000));
        let t = con.text_since(at);
        assert!(t.starts_with("COSMAC VDP v0.2") && t.ends_with("PSRAM 8192 KB\n"), "{t:?}");
        con.close();
        drop(slave);
    }

    #[test]
    fn stamp_is_a_date() {
        let s = stamp();
        assert_eq!(s.len(), 15);
        assert!(s.starts_with("20"));
    }
}
