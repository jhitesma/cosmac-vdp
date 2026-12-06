#!/usr/bin/env python3
"""Build the browser emulator into a directory (default dist/).

usage: mksite.py [out_dir]

Copies web/index.html, the model's ES modules (model/*.js, not its tests) and the
example programs: web/examples/*.asm (interactive demos) first, then
conformance/*.asm (the suite), and the bring-up HDMI wiring guide
(bringup/hdmi.html and bus.html, served under bringup/). Writes examples/index.json for the page's menu,
titled from each program's first comment line.
"""
import json
import pathlib
import re
import shutil
import sys

root = pathlib.Path(__file__).resolve().parent.parent
out = pathlib.Path(sys.argv[1] if len(sys.argv) > 1 else root / 'dist')
if out.exists():
    shutil.rmtree(out)
(out / 'model').mkdir(parents=True)
(out / 'examples').mkdir()
shutil.copy(root / 'web' / 'index.html', out / 'index.html')
(out / 'bringup').mkdir()
shutil.copy(root / 'bringup' / 'hdmi.html', out / 'bringup' / 'hdmi.html')
shutil.copy(root / 'bringup' / 'bus.html', out / 'bringup' / 'bus.html')
for f in sorted((root / 'model').glob('*.js')):
    shutil.copy(f, out / 'model' / f.name)

order = {'out2.asm': 0, 'out2-pe-copper.asm': 1, 'out2-pe.asm': 2, 'bounce.asm': 3, 'elf-panel.asm': 4}
examples = []
for group, folder in (('Demos', root / 'web' / 'examples'), ('Conformance suite', root / 'conformance')):
    files = sorted(folder.glob('*.asm'), key=lambda f: (order.get(f.name, 9), f.name))
    for f in files:
        first = next((l for l in f.read_text().splitlines() if l.startswith(';')), '; ' + f.stem)
        title = re.sub(r'^;\s*(Demo|Conformance):\s*', '', first).split('. ')[0].rstrip('.')
        title = re.sub(r'\s*\(SPEC\.md[^)]*\)', '', title)
        name = f.name if group == 'Demos' else 'conformance-' + f.name
        shutil.copy(f, out / 'examples' / name)
        examples.append({'file': name, 'group': group, 'title': f'{f.stem}: {title}'})
(out / 'examples' / 'index.json').write_text(json.dumps(examples, indent=1) + '\n')
print(f'wrote {out}: index.html, {len(list((out / "model").iterdir()))} modules, {len(examples)} examples')
