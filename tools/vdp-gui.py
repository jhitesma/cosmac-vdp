#!/usr/bin/env python3
"""COSMAC VDP bench tool: the card's console, DMA loading and reflashing in
one window, on Windows, Linux and macOS.

- Console: the card's first USB serial port. Click the console and type: the
  card's commands are single keys (s, c, H, ...), sent as you press them. The
  buttons under it send the common ones. "Log" records everything it prints
  to build/console/.
- DMA load: an Intel HEX file loaded into the host through the card (SPEC
  §3.4), over its second USB serial port; the same steps as
  tools/vdp-dmaload.py, which this imports.
- Flash: the card to BOOTSEL (the port opened at 1200 baud), the UF2 copied
  to the RP2350 drive when it appears (or picotool, if the drive is not
  mounted and picotool is on PATH), then the console reconnects.

Needs Python 3.8+ with Tk (python.org's installers for Windows and macOS have
it; Debian/Ubuntu: apt install python3-tk) and pyserial (pip install
pyserial; Debian/Ubuntu: apt install python3-serial).

usage: python3 tools/vdp-gui.py      (Windows: py tools\\vdp-gui.py)
Settings (ports, files, load options) are kept in ~/.cosmac-vdp-gui.json.
"""
import glob, importlib.util, json, os, queue, re, shutil, subprocess, sys, threading, time
from pathlib import Path

try:
    import tkinter as tk
    from tkinter import ttk, filedialog, messagebox
except ImportError:
    sys.exit('vdp-gui needs Tk: on Debian/Ubuntu, apt install python3-tk')
try:
    import serial
    import serial.tools.list_ports
except ImportError:
    msg = 'vdp-gui needs pyserial: pip install pyserial (Debian/Ubuntu: apt install python3-serial)'
    try:
        r = tk.Tk(); r.withdraw(); messagebox.showerror('COSMAC VDP', msg)
    except Exception:
        pass
    sys.exit(msg)

ROOT = Path(__file__).resolve().parent.parent
_spec = importlib.util.spec_from_file_location('vdp_dmaload', ROOT / 'tools' / 'vdp-dmaload.py')
dmaload = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(dmaload)

VID, PID = 0x2E8A, 0x0009          # firmware/src/usb_descriptors.c
SETTINGS = Path.home() / '.cosmac-vdp-gui.json'
MAX_LINES = 20000                  # console scrollback


# ---------------------------------------------------------------- ports

def card_ports():
    """(console, loader) device names of a connected card, None where not
    found. The card is VID 2E8A PID 0009 with interfaces "COSMAC VDP
    console" (0) and "COSMAC VDP loader" (2); not every OS reports the
    names, so the interface number from the USB location is the fallback,
    and the order of the device names the last resort."""
    found = [p for p in serial.tools.list_ports.comports() if p.vid == VID and p.pid == PID]
    con = lod = None
    rest = []
    for p in found:
        name = ' '.join(x for x in (p.interface, p.description) if x).lower()
        m = re.search(r'[:.](\d+)\.(\d+)$', p.location or '') or re.search(r'MI_(\d+)', p.hwid or '')
        itf = int(m.groups()[-1]) if m else None
        if 'console' in name or itf == 0:
            con = p.device
        elif 'loader' in name or itf == 2:
            lod = p.device
        else:
            rest.append(p.device)
    rest.sort()
    if con is None and rest:
        con = rest.pop(0)
    if lod is None and rest:
        lod = rest.pop(0)
    return con, lod


def all_ports():
    return sorted(p.device for p in serial.tools.list_ports.comports())


def uf2_drives():
    """Mounted RP2350 BOOTSEL drives (folders holding INFO_UF2.TXT that says
    RP2350)."""
    if os.name == 'nt':
        cands = ['%s:\\' % c for c in 'DEFGHIJKLMNOPQRSTUVWXYZ']
    elif sys.platform == 'darwin':
        cands = glob.glob('/Volumes/*/')
    else:
        user = os.environ.get('USER', '*')
        cands = (glob.glob('/media/%s/*/' % user) + glob.glob('/run/media/%s/*/' % user)
                 + glob.glob('/media/*/') + glob.glob('/mnt/*/'))
    out = []
    for d in cands:
        info = os.path.join(d, 'INFO_UF2.TXT')
        try:
            with open(info, errors='replace') as f:
                if 'RP2350' in f.read():
                    out.append(d)
        except OSError:
            pass
    return out


class LoaderPort:
    """The loader port as tools/vdp-dmaload.py's send() and wait() want it."""
    def __init__(self, device):
        self.s = serial.Serial(device, 115200, timeout=0.1)
        self.s.reset_input_buffer()

    def write(self, b):
        self.s.write(b)

    def read(self, n, timeout=2.0):
        out = b''
        end = time.time() + timeout
        while len(out) < n and time.time() < end:
            out += self.s.read(n - len(out))
        return out

    def line(self, timeout=2.0):
        out = b''
        end = time.time() + timeout
        while not out.endswith(b'\r\n') and time.time() < end:
            out += self.s.read(1)
        return out.decode(errors='replace').strip()

    cmd = dmaload.Port.cmd

    def close(self):
        self.s.close()


# ---------------------------------------------------------------- the window

class App:
    def __init__(self, root):
        self.root = root
        self.q = queue.Queue()          # (kind, payload) from the worker threads
        self.con = None                 # the console's serial.Serial
        self.con_dev = None
        self.want_console = True        # reconnect when the port comes back
        self.busy = None                # 'load' / 'flash' while a worker runs
        self.stop_load = False
        self.log = None
        self.cfg = self.load_cfg()

        root.title('COSMAC VDP')
        root.geometry(self.cfg.get('geometry', '1100x700'))
        root.protocol('WM_DELETE_WINDOW', self.quit)
        ttk.Style().configure('Key.TButton', padding=(4, 1))
        mono = ('Consolas', 10) if os.name == 'nt' else ('Menlo', 11) if sys.platform == 'darwin' else ('DejaVu Sans Mono', 10)

        top = ttk.Frame(root, padding=(6, 6, 6, 0))
        top.pack(fill='x')
        ttk.Label(top, text='Console').pack(side='left')
        self.v_con = tk.StringVar(value=self.cfg.get('console', ''))
        self.cb_con = ttk.Combobox(top, textvariable=self.v_con, width=16)
        self.cb_con.pack(side='left', padx=(4, 10))
        ttk.Label(top, text='Loader').pack(side='left')
        self.v_lod = tk.StringVar(value=self.cfg.get('loader', ''))
        self.cb_lod = ttk.Combobox(top, textvariable=self.v_lod, width=16)
        self.cb_lod.pack(side='left', padx=(4, 10))
        self.v_auto = tk.BooleanVar(value=self.cfg.get('auto', True))
        ttk.Checkbutton(top, text='Find the card', variable=self.v_auto, command=self.find).pack(side='left')
        ttk.Button(top, text='Refresh', command=self.find).pack(side='left', padx=6)
        self.b_conn = ttk.Button(top, text='Connect', command=self.toggle_console)
        self.b_conn.pack(side='left')
        self.v_state = tk.StringVar(value='')
        ttk.Label(top, textvariable=self.v_state).pack(side='left', padx=10)
        ttk.Button(top, text='Clear', command=lambda: self.text.delete('1.0', 'end')).pack(side='right')
        self.v_log = tk.BooleanVar(value=False)
        ttk.Checkbutton(top, text='Log to build/console', variable=self.v_log,
                        command=self.toggle_log).pack(side='right', padx=6)

        body = ttk.Frame(root, padding=6)
        body.pack(fill='both', expand=True)
        body.columnconfigure(0, weight=1)
        body.rowconfigure(0, weight=1)

        # the console
        tf = ttk.Frame(body)
        tf.grid(row=0, column=0, sticky='nsew')
        self.text = tk.Text(tf, font=mono, wrap='char', bg='#101418', fg='#d8dee4',
                            insertbackground='#d8dee4', undo=False)
        sb = ttk.Scrollbar(tf, command=self.text.yview)
        self.text.configure(yscrollcommand=sb.set)
        self.text.pack(side='left', fill='both', expand=True)
        sb.pack(side='right', fill='y')
        self.text.tag_configure('me', foreground='#7fd1ff')
        self.text.tag_configure('err', foreground='#ff8080')
        self.text.bind('<Key>', self.key)
        self.text.bind('<Control-c>', lambda e: None)        # copy still works
        self.text.bind('<Control-v>', self.paste)
        self.text.bind('<Command-v>', self.paste)

        keys = ttk.Frame(body)
        keys.grid(row=1, column=0, sticky='ew', pady=(4, 0))
        for k, tip in (('s', 'status'), ('c', 'clear counters'), ('H', 'hold 100 ms'),
                       ('h', 'help'), ('+', 'clock up'), ('-', 'clock down'), ('m', 'monitor')):
            ttk.Button(keys, text='%s  %s' % (k, tip), style='Key.TButton',
                       command=lambda k=k: self.send(k)).pack(side='left', padx=(0, 3))

        # the side panel
        side = ttk.Frame(body, padding=(8, 0, 0, 0))
        side.grid(row=0, column=1, rowspan=2, sticky='ns')

        lf = ttk.LabelFrame(side, text='DMA load', padding=6)
        lf.pack(fill='x')
        self.v_hex = tk.StringVar(value=self.cfg.get('hex', str(ROOT / 'build' / 'out2.hex')))
        self.file_row(lf, self.v_hex, [('Intel HEX', '*.hex'), ('All files', '*')], 'build')
        g = ttk.Frame(lf)
        g.pack(fill='x', pady=4)
        self.v_ram = tk.StringVar(value=self.cfg.get('ram', '32'))
        self.v_fill = tk.StringVar(value=self.cfg.get('fill', '00'))
        self.v_clk = tk.StringVar(value=self.cfg.get('clock', '1790'))
        self.v_tmo = tk.StringVar(value=self.cfg.get('timeout', '60'))
        for i, (lab, var, w, vals) in enumerate((
                ('RAM KB', self.v_ram, 6, ['0.25', '1', '2', '4', '8', '16', '32', '64']),
                ('Fill (hex)', self.v_fill, 6, None),
                ('Clock kHz', self.v_clk, 6, None),
                ('Wait s', self.v_tmo, 6, None))):
            ttk.Label(g, text=lab).grid(row=i, column=0, sticky='w')
            (ttk.Combobox(g, textvariable=var, width=w, values=vals) if vals
             else ttk.Entry(g, textvariable=var, width=w + 2)).grid(row=i, column=1, sticky='w', pady=1)
        self.pb = ttk.Progressbar(lf, length=220, maximum=1.0)
        self.pb.pack(fill='x', pady=4)
        r = ttk.Frame(lf)
        r.pack(fill='x')
        self.b_load = ttk.Button(r, text='Load', command=self.start_load)
        self.b_load.pack(side='left')
        self.b_cancel = ttk.Button(r, text='Cancel', command=self.cancel_load, state='disabled')
        self.b_cancel.pack(side='left', padx=4)
        ttk.Label(lf, text='Elf II: JP9 on, M/P down, RUN down;\nLoad, then RUN up when it says armed.',
                  foreground='#666').pack(anchor='w', pady=(6, 0))

        ff = ttk.LabelFrame(side, text='Flash the card', padding=6)
        ff.pack(fill='x', pady=(10, 0))
        self.v_uf2 = tk.StringVar(value=self.cfg.get('uf2', str(ROOT / 'build' / 'fw' / 'cosmac_vdp.uf2')))
        self.file_row(ff, self.v_uf2, [('UF2', '*.uf2'), ('All files', '*')], 'build/fw')
        self.b_flash = ttk.Button(ff, text='Flash', command=self.start_flash)
        self.b_flash.pack(anchor='w', pady=(4, 0))
        self.v_file = tk.StringVar()
        ttk.Label(ff, textvariable=self.v_file, foreground='#666', wraplength=230).pack(anchor='w', pady=(4, 0))
        self.v_uf2.trace_add('write', lambda *a: self.show_uf2())
        self.show_uf2()

        self.find()
        self.root.after(50, self.pump)
        self.root.after(1000, self.watch)
        self.text.focus_set()

    # -------------------------------------------------- small pieces

    def file_row(self, parent, var, types, start):
        r = ttk.Frame(parent)
        r.pack(fill='x')
        e = ttk.Entry(r, textvariable=var, width=30)
        e.pack(side='left', fill='x', expand=True)
        var.trace_add('write', lambda *a: e.xview_moveto(1))     # show the file name end
        e.after(100, lambda: e.xview_moveto(1))
        def browse():
            cur = Path(var.get())
            d = cur.parent if cur.parent.is_dir() else ROOT / start
            f = filedialog.askopenfilename(initialdir=str(d), filetypes=types)
            if f:
                var.set(f)
        ttk.Button(r, text='…', width=3, command=browse).pack(side='left', padx=(4, 0))

    def show_uf2(self):
        p = Path(self.v_uf2.get())
        try:
            t = time.strftime('%Y-%m-%d %H:%M', time.localtime(p.stat().st_mtime))
            self.v_file.set('%s, %d KB, built %s' % (p.name, p.stat().st_size // 1024, t))
        except OSError:
            self.v_file.set('no such file')

    def say(self, s, tag='me'):
        """A line of our own in the console pane (from any thread)."""
        self.q.put(('say', (s, tag)))

    def put(self, s, tag=None):
        at_end = self.text.yview()[1] > 0.999
        self.text.insert('end', s, tag)
        n = int(self.text.index('end-1c').split('.')[0])
        if n > MAX_LINES:
            self.text.delete('1.0', '%d.0' % (n - MAX_LINES))
        if at_end:
            self.text.see('end')

    def load_cfg(self):
        try:
            return json.loads(SETTINGS.read_text())
        except (OSError, ValueError):
            return {}

    def save_cfg(self):
        c = dict(console=self.v_con.get(), loader=self.v_lod.get(), auto=self.v_auto.get(),
                 hex=self.v_hex.get(), ram=self.v_ram.get(), fill=self.v_fill.get(),
                 clock=self.v_clk.get(), timeout=self.v_tmo.get(), uf2=self.v_uf2.get(),
                 geometry=self.root.geometry())
        try:
            SETTINGS.write_text(json.dumps(c, indent=1))
        except OSError:
            pass

    # -------------------------------------------------- ports and the console

    def find(self):
        ports = all_ports()
        self.cb_con['values'] = ports
        self.cb_lod['values'] = ports
        if self.v_auto.get():
            con, lod = card_ports()
            if con:
                self.v_con.set(con)
            if lod:
                self.v_lod.set(lod)

    def open_console(self):
        dev = self.v_con.get()
        if not dev:
            return False
        try:
            s = serial.Serial(dev, 115200, timeout=0.05)
        except (serial.SerialException, OSError) as e:
            self.v_state.set('%s: not open' % dev)
            return False
        self.con, self.con_dev = s, dev
        self.v_state.set('console on %s' % dev)
        self.b_conn.configure(text='Disconnect')
        threading.Thread(target=self.reader, args=(s,), daemon=True).start()
        return True

    def close_console(self):
        s, self.con = self.con, None
        if s:
            try:
                s.close()
            except Exception:
                pass
        self.v_state.set('console closed')
        self.b_conn.configure(text='Connect')

    def toggle_console(self):
        if self.con:
            self.want_console = False
            self.close_console()
        else:
            self.want_console = True
            self.open_console()

    def reader(self, s):
        while True:
            try:
                b = s.read(4096)
            except Exception:
                self.q.put(('lost', s))
                return
            if b:
                self.q.put(('rx', b))
            elif not s.is_open:
                return

    def send(self, b):
        if isinstance(b, str):
            b = b.encode('latin-1', 'replace')
        if not self.con:
            self.say('(console not connected)\n', 'err')
            return
        try:
            self.con.write(b)
        except Exception as e:
            self.say('console: %s\n' % e, 'err')

    def key(self, e):
        if e.keysym in ('Up', 'Down', 'Left', 'Right', 'Prior', 'Next', 'Home', 'End'):
            return None                       # scroll the pane
        if e.state & 0x4 and e.keysym.lower() in ('c', 'a'):
            return None                       # copy, select all
        if e.char:
            self.send('\r' if e.char == '\n' else e.char)
        return 'break'

    def paste(self, e):
        try:
            self.send(self.root.clipboard_get())
        except tk.TclError:
            pass
        return 'break'

    def toggle_log(self):
        if self.v_log.get():
            d = ROOT / 'build' / 'console'
            d.mkdir(parents=True, exist_ok=True)
            p = d / time.strftime('gui-%Y%m%d-%H%M%S.txt')
            self.log = open(p, 'ab')
            self.say('logging to %s\n' % p)
        elif self.log:
            self.log.close()
            self.log = None
            self.say('log closed\n')

    def watch(self):
        """Once a second: keep the console connected while it is wanted."""
        if not self.con and self.want_console and not self.busy == 'flash':
            if self.v_auto.get():
                self.find()
            self.open_console()
        self.root.after(1000, self.watch)

    def pump(self):
        try:
            while True:
                kind, x = self.q.get_nowait()
                if kind == 'rx':
                    if self.log:
                        self.log.write(x)
                        self.log.flush()
                    self.put(x.decode('utf-8', 'replace').replace('\r\n', '\n').replace('\r', ''))
                elif kind == 'say':
                    self.put(*x)
                elif kind == 'lost':
                    if x is self.con:
                        self.close_console()
                        self.v_state.set('console lost: waiting for it')
                elif kind == 'progress':
                    self.pb['value'] = x
                elif kind == 'done':
                    self.end_work()
                elif kind == 'close_console':
                    self.close_console()
                    x.set()
        except queue.Empty:
            pass
        self.root.after(30, self.pump)

    # -------------------------------------------------- DMA load

    def start_load(self):
        if self.busy:
            return
        try:
            ram = int(float(self.v_ram.get()) * 1024)
            fill = int(self.v_fill.get(), 16)
            clk = int(self.v_clk.get())
            tmo = int(self.v_tmo.get())
            if not 0 <= fill <= 255 or not 100 <= clk <= 65535 or not 1 <= tmo <= 255:
                raise ValueError
        except ValueError:
            messagebox.showerror('DMA load', 'RAM KB, fill (hex 00-FF), clock (kHz) and wait (1-255 s) must be numbers')
            return
        path = self.v_hex.get()
        try:
            data = dmaload.stream(dmaload.read_hex(path), ram, fill)
        except SystemExit as e:              # read_hex / stream report with sys.exit
            messagebox.showerror('DMA load', str(e))
            return
        except OSError as e:
            messagebox.showerror('DMA load', str(e))
            return
        dev = self.v_lod.get()
        if not dev:
            messagebox.showerror('DMA load', 'No loader port: connect the card, or pick its second port')
            return
        self.save_cfg()
        self.begin_work('load')
        self.stop_load = False
        self.say('\n== DMA load %s (%s KB RAM, fill %02X, %d kHz) on %s\n'
                 % (Path(path).name, self.v_ram.get(), fill, clk, dev))
        threading.Thread(target=self.load_worker, args=(dev, data, fill, clk, tmo), daemon=True).start()

    def load_worker(self, dev, data, fill, clk, tmo):
        p = None
        try:
            p = LoaderPort(dev)
            dmaload.send(p, data, fill, clk, tmo, say=lambda s: self.say(s + '\n'),
                         progress=lambda f: self.q.put(('progress', f)))
            ok = dmaload.wait(p, say=lambda s: self.say(s + '\n'), stop=lambda: self.stop_load)
            self.say('== %s\n' % ('loaded' if ok else 'cancelled' if self.stop_load else 'not loaded'),
                     'me' if ok else 'err')
        except (dmaload.LoadError, serial.SerialException, OSError) as e:
            self.say('== load failed: %s\n' % e, 'err')
        finally:
            if p:
                p.close()
            self.q.put(('done', None))

    def cancel_load(self):
        self.stop_load = True

    # -------------------------------------------------- flash

    def start_flash(self):
        if self.busy:
            return
        uf2 = self.v_uf2.get()
        if not os.path.isfile(uf2):
            messagebox.showerror('Flash', 'No such file: %s' % uf2)
            return
        self.save_cfg()
        self.begin_work('flash')
        self.say('\n== flash %s\n' % Path(uf2).name)
        threading.Thread(target=self.flash_worker, args=(uf2, self.v_con.get()), daemon=True).start()

    def flash_worker(self, uf2, dev):
        try:
            done = threading.Event()
            self.q.put(('close_console', done))
            done.wait(5)
            drives = uf2_drives()
            if not drives:
                if not dev:
                    raise RuntimeError('no console port to reset the card through')
                self.say('card to BOOTSEL (%s at 1200 baud)\n' % dev)
                try:
                    s = serial.Serial(dev, 1200)
                    time.sleep(0.2)
                    s.close()
                except Exception:
                    pass                          # the port vanishes as the card resets: normal
                end = time.time() + 20
                while not drives and time.time() < end:
                    time.sleep(0.5)
                    drives = uf2_drives()
            if drives:
                dest = os.path.join(drives[0], Path(uf2).name)
                self.say('copying to %s\n' % drives[0])
                with open(uf2, 'rb') as src, open(dest, 'wb') as out:
                    shutil.copyfileobj(src, out)
                    out.flush()
                    try:
                        os.fsync(out.fileno())
                    except OSError:
                        pass                      # the card reboots as the last block lands
            elif shutil.which('picotool'):
                self.say('no RP2350 drive mounted: trying picotool\n')
                r = subprocess.run(['picotool', 'load', '-x', '-t', 'uf2', uf2],
                                   capture_output=True, text=True, timeout=120)
                self.say(r.stdout + r.stderr)
                if r.returncode:
                    raise RuntimeError('picotool failed')
            else:
                raise RuntimeError('no RP2350 drive appeared in 20 s. Hold BOOTSEL and tap RESET on '
                                   'the module, make sure the drive is mounted, and try again')
            self.say('waiting for the card to come back\n')
            end = time.time() + 20
            while time.time() < end:
                time.sleep(0.5)
                if card_ports()[0]:
                    time.sleep(1.0)
                    self.say('== flashed; the card is back\n')
                    return
            self.say('== flashed, but the card has not come back in 20 s\n', 'err')
        except Exception as e:
            self.say('== flash failed: %s\n' % e, 'err')
        finally:
            self.q.put(('done', None))

    # -------------------------------------------------- both

    def begin_work(self, what):
        self.busy = what
        self.pb['value'] = 0
        for b in (self.b_load, self.b_flash):
            b.configure(state='disabled')
        if what == 'load':
            self.b_cancel.configure(state='normal')

    def end_work(self):
        was, self.busy = self.busy, None
        for b in (self.b_load, self.b_flash):
            b.configure(state='normal')
        self.b_cancel.configure(state='disabled')
        if was == 'flash':
            self.want_console = True
            self.show_uf2()

    def quit(self):
        self.save_cfg()
        self.stop_load = True
        self.close_console()
        if self.log:
            self.log.close()
        self.root.destroy()


def main():
    root = tk.Tk()
    try:
        ttk.Style().theme_use('vista' if os.name == 'nt' else 'aqua' if sys.platform == 'darwin' else 'clam')
    except tk.TclError:
        pass
    App(root)
    if len(sys.argv) > 1 and sys.argv[1] == '--smoke':   # make test: build the window, then close it
        root.after(500, root.destroy)
    root.mainloop()


if __name__ == '__main__':
    main()
