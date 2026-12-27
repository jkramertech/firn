#!/usr/bin/env python3
"""Writes the small made-up Ski Tracks backup for the core's tests."""
import base64, io, zipfile
from pathlib import Path

def pack(files):
    b = io.BytesIO()
    with zipfile.ZipFile(b, 'w', zipfile.ZIP_DEFLATED) as z:
        for n, d in files.items(): z.writestr(zipfile.ZipInfo(n, (2026, 1, 1, 0, 0, 0)), d, zipfile.ZIP_DEFLATED)
    return b.getvalue()

nodes = ''.join(f'{1767260000 + i}.000,{46 + i * 5e-5:.6f},{8:.6f},{1500 + i:.2f},10.0,5.50,4.0,3.0\n' for i in range(40))
track = '<?xml version="1.0"?>\n<track name="Powder &amp; sun" tz="+01:00"><metrics><maxspeed>15.5</maxspeed><totaldescent>900</totaldescent><distance>5000</distance><descents>3</descents></metrics></track>'
day = pack({'Track.xml': track, 'Nodes.csv': nodes, 'Segment.csv': '4\n'})
outer = pack({'Backup/day.skiz': day, '__MACOSX/Backup/._day.skiz': b'junk', 'Backup/broken.skiz': b'PK broken', 'Backup/summary.csv': 'x'})
s = base64.b64encode(outer).decode()
(Path(__file__).resolve().parent.parent / 'Core/Tests/FirnCoreTests/Fixture.swift').write_text(f'// Written by tools/make_fixture.py\nlet fixture = "{s}"\n')
