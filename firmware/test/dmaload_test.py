#!/usr/bin/env python3
"""Host test for tools/vdp-dmaload.py's stream: a program in a 32 KB host
appears at its address in both copies of the RAM, the fill elsewhere, and
a 64 KB host gets it once. usage: dmaload_test.py PROGRAM.hex"""
import importlib.util, pathlib, sys

root = pathlib.Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location('dl', root / 'tools' / 'vdp-dmaload.py')
dl = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dl)
image = dl.read_hex(sys.argv[1])
bad = []
s32 = dl.stream(image, 32768, 0xC4)
s64 = dl.stream(image, 65536, 0x00)
for a in range(65536):
    want32 = image.get(a & 0x7FFF, 0xC4)
    want64 = image.get(a, 0x00)
    if s32[a] != want32 or s64[a] != want64:
        bad.append(a)
if len(s32) != 65536 or bad:
    print('FAIL dmaload stream: %d addresses wrong, first %04X' % (len(bad), bad[0] if bad else 0))
    sys.exit(1)
print('ok   dmaload stream: %d program bytes, mirrored over 32 KB, once over 64 KB' % len(image))

# send() and wait() (shared with tools/vdp-gui.py) against a fake card that
# speaks loader.c's DMA commands: the RAM it would load must be the stream.
class FakeCard:
    def __init__(self):
        self.mem, self.fill, self.out, self.polls = None, None, b'', 0
    def write(self, b):
        c = b[:1]
        if c == b'I':
            self.out += b'cosmac-loader 1 test\r\n'
        elif c == b'S':
            self.polls += 1
            self.out += (b'armed\r\n' if self.polls < 4 else b'done, 65536 bytes\r\n') if self.mem else b'idle\r\n'
        elif c == b'F':
            self.fill = b[1]
            self.mem = bytearray([b[1]]) * 65536
            self.out += b'K'
        elif c == b'M':
            at, n = b[1] | b[2] << 8, b[3]
            self.mem[at:at + n] = b[4:4 + n]
            self.out += b'K'
        elif c in (b'A', b'X'):
            self.out += b'K'
    def read(self, n, timeout=2.0):
        r, self.out = self.out[:n], self.out[n:]
        return r
    def line(self, timeout=2.0):
        i = self.out.find(b'\r\n')
        r, self.out = self.out[:i + 2], self.out[i + 2:]
        return r.decode().strip()
    cmd = dl.Port.cmd

card = FakeCard()
said = []
dl.time.sleep = lambda s: None
dl.send(card, s32, 0xC4, 1790, 60, say=said.append)
if bytes(card.mem) != s32 or not dl.wait(card, say=said.append) or said[-1] != 'card: done, 65536 bytes':
    print('FAIL dmaload send/wait: the fake card got a different image or no done (%r)' % said[-1:])
    sys.exit(1)
print('ok   dmaload send/wait: a fake card loaded the same 64 KB and reported done')
