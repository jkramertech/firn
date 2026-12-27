#!/usr/bin/env python3
"""Fails when a text in the app has no English or German entry, or an entry is no longer used."""
import re, sys
from pathlib import Path
ios = Path(__file__).resolve().parent.parent / 'ios'
used = {m for f in ios.glob('*/**/*.swift') for m in re.findall(r'\bL\("((?:[^"\\]|\\.)*)"', f.read_text())}
bad = False
for lang in ('en', 'de'):
    have = dict(re.findall(r'^"(.*?)" = "(.*)";$', (ios / f'App/Resources/{lang}.lproj/Localizable.strings').read_text(), re.M))
    for k in sorted(used ^ set(have)): bad = True; print(lang, 'missing' if k in used else 'unused', repr(k))
    for k, v in have.items():
        if re.findall(r'%[@d]', k) != re.findall(r'%[@d]', v): bad = True; print(lang, 'placeholders differ', repr(k))
sys.exit(bad)
