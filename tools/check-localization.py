#!/usr/bin/env python3
"""Validate complete native UI tables and format arguments without launching UI."""
import json, pathlib, re, subprocess
root = pathlib.Path(__file__).resolve().parents[1]
tables = {}
for lang in ('fr', 'en'):
    path = root / 'app/Resources' / (lang + '.lproj') / 'Localizable.strings'
    tables[lang] = json.loads(subprocess.check_output(['plutil','-convert','json','-o','-',str(path)]))
assert tables['fr'].keys() == tables['en'].keys(), 'FR/EN keys differ'
pattern = re.compile(r'UX2L\(@("(?:[^"\\]|\\.)*")\)')
for path in (root/'app').glob('*.m'):
    for match in pattern.finditer(path.read_text()):
        key = json.loads(match[1])
        assert key in tables['fr'], f'{path.name}: missing {key}'
formats = re.compile(r'%(?:\d+\$)?(?:[-+0 #]*)(?:\d+|\*)?(?:\.(?:\d+|\*))?(?:ll|l|z)?[@diuoxXfFeEgGsc%]')
for key in tables['fr']:
    assert formats.findall(tables['fr'][key]) == formats.findall(tables['en'][key]), f'format mismatch: {key}'
print(f'PASS: {len(tables["fr"])} matching FR/EN keys, format placeholders and all UI lookup coverage.')
