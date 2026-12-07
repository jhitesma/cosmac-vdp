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
