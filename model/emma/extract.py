"""Extract Emma 02's CDP1802 execution code for the headless reference build.

usage: extract.py cdp1802.cpp out.inc

Emma 02's src/cdp1802.cpp is tied to its wxWidgets GUI. This copies out only the
functions that execute instructions and take interrupts, and the 1802 cycle table,
so shim.cpp can compile them against stubs. Emma 02 is not committed to this repo:
the Makefile fetches the file at a pinned commit (see EMMA_* in the Makefile).
"""
import re
import sys

FUNCS = ['setEf', 'interrupt', 'cpuCycleFetch', 'cpuCycleExecute1',
         'cpuCycleExecute1_LBR', 'cpuCycleExecute2_LBR', 'cpuCycleFinalize']

src = open(sys.argv[1], encoding='latin-1').read().split('\n')
out = ['// Extracted from Emma 02 src/cdp1802.cpp by model/emma/extract.py. Not for commit.',
       '// Emma 02 is copyright Marcel van Tongeren; its 1802 code is based on the Elf',
       '// emulator by Michael H Riley. See the notice at the top of cdp1802.cpp.', '']
found = set()
i = 0
while i < len(src):
    line = src[i]
    m = re.match(r'^\w[\w\s\*]*\s+Cdp1802::(\w+)\s*\(', line)
    if m and m.group(1) in FUNCS:
        j = i
        while src[j] != '}':
            j += 1
        out += src[i:j + 1] + ['']
        found.add(m.group(1))
        i = j
    elif line.startswith('int numberOfCycles1802[]'):
        j = i
        while not src[j].startswith('};'):
            j += 1
        out += ['static ' + line] + src[i + 1:j + 1] + ['']
        found.add('numberOfCycles1802')
        i = j
    i += 1

missing = set(FUNCS + ['numberOfCycles1802']) - found
if missing:
    sys.exit(f'extract.py: not found in {sys.argv[1]}: {", ".join(sorted(missing))}')
open(sys.argv[2], 'w').write('\n'.join(out))
