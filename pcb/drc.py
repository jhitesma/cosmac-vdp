#!/usr/bin/env python3
"""Run KiCad's DRC on a board and summarise it.

Fails on any DRC error. Unrouted connections are counted, not failed, until
the board is routed: pass --routed to fail on those too.

Run: python3 pcb/drc.py BOARD.kicad_pcb REPORT.json [--routed]"""
import collections, json, subprocess, sys

board, report = sys.argv[1], sys.argv[2]
subprocess.run(['kicad-cli', 'pcb', 'drc', '--format', 'json', '-o', report, board],
               check=True, capture_output=True)
d = json.load(open(report))
bad = [v for v in d['violations'] if v['severity'] == 'error']
warn = collections.Counter(v['type'] for v in d['violations'] if v['severity'] != 'error')
unrouted = len(d.get('unconnected_items', []))
for v in bad:
    print('FAIL DRC %s: %s' % (v['type'], ' / '.join(i['description'] for i in v['items'])))
if '--routed' in sys.argv and unrouted:
    bad.append(None)
    print('FAIL DRC: %d connections unrouted' % unrouted)
if not bad:
    print('ok   DRC %s: no errors; %d unrouted; warnings: %s' %
          (board, unrouted, ', '.join('%s %d' % kv for kv in sorted(warn.items())) or 'none'))
sys.exit(1 if bad else 0)
