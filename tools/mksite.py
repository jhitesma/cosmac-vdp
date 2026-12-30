#!/usr/bin/env python3
"""Build the GitHub Pages site into a directory (default dist/).

usage: mksite.py [out_dir]

The site:
  index.html          the project's landing page (web/home.html), with web/img/
  emulator/           the browser emulator: web/index.html, the model's ES
                      modules (model/*.js, not its tests) and the example
                      programs: web/examples/*.asm (interactive demos) first,
                      then conformance/*.asm (the suite), with
                      examples/index.json for the page's menu, titled from
                      each program's first comment line
  bringup/            the build guides, hdmi.html, bus.html and bustest.html

web/img/ holds the landing page's photos, a KiCad render of the elf2-card
branch's board and emulator screenshots: static files, replaced by hand.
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
emu = out / 'emulator'
(emu / 'model').mkdir(parents=True)
(emu / 'examples').mkdir()
shutil.copy(root / 'web' / 'home.html', out / 'index.html')
shutil.copytree(root / 'web' / 'img', out / 'img')
shutil.copy(root / 'web' / 'index.html', emu / 'index.html')
(out / 'bringup').mkdir()
shutil.copy(root / 'bringup' / 'hdmi.html', out / 'bringup' / 'hdmi.html')
shutil.copy(root / 'bringup' / 'bus.html', out / 'bringup' / 'bus.html')
shutil.copy(root / 'bringup' / 'bustest.html', out / 'bringup' / 'bustest.html')
for f in sorted((root / 'model').glob('*.js')):
    shutil.copy(f, emu / 'model' / f.name)

order = {'out2.asm': 0, 'out2-pe-copper.asm': 1, 'out2-pe.asm': 2, 'bounce.asm': 3, 'elf-panel.asm': 4,
         'snake.asm': 5, 'gems.asm': 6, 'lander.asm': 7, 'artillery.asm': 8,
         'vaults.asm': 9, 'fractal.asm': 10}
examples = []
for group, folder in (('Demos', root / 'web' / 'examples'), ('Conformance suite', root / 'conformance')):
    files = sorted(folder.glob('*.asm'), key=lambda f: (order.get(f.name, 11), f.name))
    for f in files:
        # the first sentence of the header comment, past any rule of = or -
        words = []
        for line in f.read_text().splitlines():
            if not line.startswith(';'):
                break
            text = line[1:].strip()
            if not words and not re.search(r'[A-Za-z0-9]', text):
                continue
            if not text or not re.search(r'[A-Za-z0-9]', text):
                break
            words.append(text)
        first = ' '.join(' '.join(words).split()) or f.stem
        title = re.sub(r'^(Demo|Conformance):\s*', '', first).split('. ')[0].rstrip('.')
        title = re.sub(r'\s*\(SPEC\.md[^)]*\)', '', title)
        name = f.name if group == 'Demos' else 'conformance-' + f.name
        shutil.copy(f, emu / 'examples' / name)
        examples.append({'file': name, 'group': group, 'title': f'{f.stem}: {title}'})
(emu / 'examples' / 'index.json').write_text(json.dumps(examples, indent=1) + '\n')
print(f'wrote {out}: index.html, emulator/ ({len(list((emu / "model").iterdir()))} modules, '
      f'{len(examples)} examples), bringup/')
