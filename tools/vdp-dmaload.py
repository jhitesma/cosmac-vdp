#!/usr/bin/env python3
"""Load a program into an 1802 host by DMA through the COSMAC VDP card
(SPEC §3.4): build the 64 KB stream the card drives into 0000-FFFF from an
Intel HEX file and the host's memory map, send it over the card's loader
serial port (commands F, M, A, S: firmware/src/loader.h), arm the card, and
wait while you take the host through RESET to RUN.

The memory map: --ram-size K says the host's RAM repeats every K KB
(incomplete address decoding), so the image is written at every copy and
the stream lands the same bytes on every pass. Stock AVI Elf II: 32 (A15
not decoded; less if its DIP switch limits the size). A host whose memory
card decodes all 64 K (ELF II SD card, Hyperboard, Elf 2K disk card): 64,
and the program is started from that card's ROM monitor, since R(0) wraps
to 0000, where its ROM sits after reset. RAM not covered by the image is
filled with --fill.

usage: vdp-dmaload.py PROGRAM.hex [--port /dev/ttyACM1] [--ram-size 32]
                      [--fill 00] [--clock-khz 0] [--timeout 60]
       vdp-dmaload.py PROGRAM.hex --stream OUT.bin   (write the stream, no card)
No dependencies: the serial port is opened raw with termios (Linux, macOS).
"""
import argparse, os, sys, time


def read_hex(path):
    image = {}
    for line in open(path):
        line = line.strip()
        if not line.startswith(':'):
            continue
        b = bytes.fromhex(line[1:])
        n, addr, kind = b[0], b[1] << 8 | b[2], b[3]
        if sum(b) & 0xFF:
            sys.exit('%s: bad checksum: %s' % (path, line))
        if kind == 0:
            for i in range(n):
                image[(addr + i) & 0xFFFF] = b[4 + i]
        elif kind == 1:
            break
    return image


def stream(image, size, fill):
    """The 65,536 bytes for 0000-FFFF: each image byte at its address in
    every copy of the RAM (size bytes), fill elsewhere."""
    if size < 256 or size > 65536 or size & (size - 1):
        sys.exit('--ram-size must be a power of two from 0.25 to 64 (KB)')
    for a in image:
        if a >= size:
            sys.exit('the program reaches %04X, past %d bytes of RAM' % (a, size))
    out = bytearray([fill]) * 65536
    for a, v in image.items():
        for base in range(0, 65536, size):
            out[base + a] = v
    return bytes(out)


class Port:
    def __init__(self, path):
        import termios, tty
        self.fd = os.open(path, os.O_RDWR | os.O_NOCTTY)
        tty.setraw(self.fd)
        attrs = termios.tcgetattr(self.fd)
        attrs[4] = attrs[5] = termios.B115200      # ignored by USB CDC
        termios.tcsetattr(self.fd, termios.TCSANOW, attrs)
        termios.tcflush(self.fd, termios.TCIOFLUSH)

    def write(self, b):
        os.write(self.fd, b)

    def read(self, n, timeout=2.0):
        import select
        out = b''
        end = time.time() + timeout
        while len(out) < n and time.time() < end:
            r, _, _ = select.select([self.fd], [], [], max(0, end - time.time()))
            if r:
                out += os.read(self.fd, n - len(out))
        return out

    def line(self, timeout=2.0):
        out = b''
        while not out.endswith(b'\r\n'):
            c = self.read(1, timeout)
            if not c:
                break
            out += c
        return out.decode(errors='replace').strip()

    def cmd(self, b, what):
        self.write(b)
        r = self.read(1)
        if r != b'K':
            raise LoadError('card: %s failed (%r)' % (what, r))


class LoadError(Exception):
    pass


def send(p, data, fill, clock_khz, timeout, say=print, progress=None):
    """Send the stream to the card on port p (write, read, line, cmd) and arm
    it. Only 64-byte blocks that differ from the fill go over. The bench app
    has the same steps in tools/vdp-bench/src/dmaload.rs."""
    p.write(b'I')
    ident = p.line()
    if not ident.startswith('cosmac-loader'):
        raise LoadError('no cosmac-loader on that port (%r)' % ident)
    p.write(b'S')
    if p.line() == '':
        raise LoadError('this loader has no DMA loading (firmware too old?)')
    p.cmd(b'F' + bytes([fill]), 'fill')
    sent = 0
    for at in range(0, 65536, 64):
        chunk = data[at:at + 64]
        if chunk != bytes([fill]) * 64:
            p.cmd(b'M' + bytes([at & 0xFF, at >> 8, 64]) + chunk, 'write %04X' % at)
            sent += 64
        if progress:
            progress((at + 64) / 65536)
    p.cmd(b'A' + bytes([clock_khz & 0xFF, clock_khz >> 8, min(timeout, 255)]), 'arm')
    say('%d bytes sent; armed. Now take the host through RESET to RUN' % sent)
    say('(AVI Elf II: RUN down, LOAD down, then RUN up).')
    return sent


def wait(p, say=print, stop=None):
    """Poll the card's loader state until the load ends; True if done."""
    last = ''
    while not (stop and stop()):
        time.sleep(0.2)
        p.write(b'S')
        s = p.line()
        if s != last:
            say('card: ' + s)
            last = s
        if s.startswith('done') or s.startswith('aborted') or s == 'idle':
            return s.startswith('done')
    p.cmd(b'X', 'cancel')          # stopped: disarm the card
    return False


def main():
    ap = argparse.ArgumentParser(description=__doc__.split('\n\n')[0])
    ap.add_argument('hex')
    ap.add_argument('--port', default='/dev/ttyACM1', help="the card's loader port (its second USB serial port)")
    ap.add_argument('--ram-size', type=float, default=32, help='KB of RAM, repeating across 64 K (default 32)')
    ap.add_argument('--fill', default='00', help='hex byte for RAM outside the program (default 00)')
    ap.add_argument('--clock-khz', type=int, default=0,
                    help="the host's 1802 clock; 0 (default) asks the card, which measures it (SPEC 4.7; "
                         "firmware before SPEC v0.3 needs it given: 1790 for the Elf II)")
    ap.add_argument('--timeout', type=int, default=60, help='seconds to wait for RESET/RUN (default 60)')
    ap.add_argument('--stream', help='write the 64 KB stream to this file instead of loading')
    a = ap.parse_args()
    data = stream(read_hex(a.hex), int(a.ram_size * 1024), int(a.fill, 16))
    if a.stream:
        open(a.stream, 'wb').write(data)
        return
    p = Port(a.port)
    try:
        send(p, data, int(a.fill, 16), a.clock_khz, a.timeout)
    except LoadError as e:
        sys.exit('%s: %s' % (a.port, e))
    sys.exit(0 if wait(p) else 1)

if __name__ == '__main__':
    main()
