#!/usr/bin/env python3
"""Build the DMA-load check image: dmacheck.asm's code plus the pattern it
checks, byte = (address low) XOR (address high) for 0100-7FFF, as Intel HEX.

usage: dmacheck.py OUT.hex
"""
import os, subprocess, sys, tempfile

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))


def main():
    out = sys.argv[1]
    with tempfile.TemporaryDirectory() as tmp:
        code = os.path.join(tmp, 'code.hex')
        subprocess.run([sys.executable, os.path.join(ROOT, 'tools', 'asm1802.py'),
                        os.path.join(HERE, 'dmacheck.asm'), code], check=True, stdout=subprocess.DEVNULL)
        image = {}
        for line in open(code):
            if line.startswith(':'):
                b = bytes.fromhex(line[1:].strip())
                if b[3] == 0:
                    for i in range(b[0]):
                        image[(b[1] << 8 | b[2]) + i] = b[4 + i]
    assert max(image) < 0x100, 'the code must stay in page 0'
    for a in range(0x100, 0x8000):
        image[a] = (a & 0xFF) ^ (a >> 8)
    with open(out, 'w') as f:
        addrs = sorted(image)
        i = 0
        while i < len(addrs):
            a = addrs[i]
            run = [image[a]]
            while i + len(run) < len(addrs) and len(run) < 16 and addrs[i + len(run)] == a + len(run):
                run.append(image[a + len(run)])
            rec = bytes([len(run), a >> 8, a & 0xFF, 0]) + bytes(run)
            f.write(':%s%02X\n' % (rec.hex().upper(), -sum(rec) & 0xFF))
            i += len(run)
        f.write(':00000001FF\n')


if __name__ == '__main__':
    main()
