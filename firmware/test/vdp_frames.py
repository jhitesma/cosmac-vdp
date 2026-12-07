#!/usr/bin/env python3
"""Hash the C core's final frames (vdp_test.c, DIR/NAME.rgba) against the
reference model's: conformance/expected.json, and for the demos DIR/NAME.sha
(vdp_trace.mjs). usage: vdp_frames.py DIR"""
import hashlib, json, pathlib, sys

root = pathlib.Path(__file__).resolve().parents[2]
expected = json.loads((root / 'conformance' / 'expected.json').read_text())
d = pathlib.Path(sys.argv[1])
bad = []
for name in (d / 'list.txt').read_text().split():
    sha = hashlib.sha256((d / (name + '.rgba')).read_bytes()).hexdigest()
    want = (d / (name + '.sha')).read_text().strip() if name.startswith('demo-') else expected[name]['sha256']
    if want != sha:
        bad.append(name)
if bad:
    print('FAIL vdp core frames differ from the model: ' + ', '.join(bad))
    sys.exit(1)
n = len((d / 'list.txt').read_text().split())
print('ok   vdp core: all %d final frames identical to the model (conformance suite and demos)' % n)
