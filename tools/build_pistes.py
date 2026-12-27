#!/usr/bin/env python3
"""Packs the runs, lifts and ski tours of the Alps into ios/App/Resources/pistes.bin.

  curl --compressed -o DIR/runs.geojson  https://tiles.openskimap.org/geojson/runs.geojson
  curl --compressed -o DIR/lifts.geojson https://tiles.openskimap.org/geojson/lifts.geojson
  tools/build_pistes.py DIR

Data: OpenSkiData / OpenSkiMap.org, (c) OpenStreetMap contributors, ODbL. At most one download a day.
The format is read by Core/Sources/FirnCore/Pistes.swift. Everything is little endian:
  "FIRN" u32 version | u32 n, n x (u16 length, utf8) strings
  u32 n, n x (u32 name, i32 west, south, east, north) ski areas, 1e-5 degrees
  u32 n, n x (u8 kind, u8 grade, u8 flags, u8 0, u32 name, u32 area, u16 points, u16 0,
              i32 lon, i32 lat, (points-1) x (i16 dlon, i16 dlat))
"""
import json, math, re, struct, sys
from concurrent.futures import ProcessPoolExecutor
from pathlib import Path

WEST, SOUTH, EAST, NORTH = 5.0, 43.8, 16.6, 48.3
RUN, LIFT, TOUR = 0, 1, 2
GRADES = {'novice': 1, 'easy': 2, 'intermediate': 3, 'advanced': 4, 'expert': 5, 'freeride': 6, 'extreme': 7}
LIFTS = {'cable_car': 1, 'gondola': 2, 'chair_lift': 3, 'mixed_lift': 4, 'drag_lift': 5, 't-bar': 6, 'j-bar': 7,
         'platter': 8, 'rope_tow': 9, 'magic_carpet': 10, 'funicular': 11, 'railway': 12, 'rack_railway': 12}
FIRST = re.compile(r'"coordinates":\[+(-?[\d.]+),(-?[\d.]+)')


def simplify(p, eps=4 / 111000):
    if len(p) < 3: return p
    k = math.cos(math.radians(p[0][1])); keep = {0, len(p) - 1}; stack = [(0, len(p) - 1)]
    while stack:
        a, b = stack.pop(); ax, ay = p[a][0] * k, p[a][1]; dx, dy = p[b][0] * k - ax, p[b][1] - ay
        l = dx * dx + dy * dy; best = 0; at = 0
        for i in range(a + 1, b):
            x, y = p[i][0] * k - ax, p[i][1] - ay
            t = max(0, min(1, (x * dx + y * dy) / l)) if l else 0
            q = (x - t * dx) ** 2 + (y - t * dy) ** 2
            if q > best: best, at = q, i
        if best > eps * eps: keep.add(at); stack += [(a, at), (at, b)]
    return [p[i] for i in sorted(keep)]


def label(p):
    # "10: Aletsch" and "10 Aletsch" are the same run.
    name, ref = re.sub(r'^(\w{1,4}): *', r'\1 ', (p.get('name') or '').strip()), str(p.get('ref') or '').strip()
    if not name: return ref
    return name if not ref or re.search(rf'(^|\W){re.escape(ref)}(\W|$)', name) else f'{ref} {name}'


def convert(line):
    f = json.loads(line.rstrip().rstrip(',').removesuffix(']}') if line.rstrip().endswith(']}') and not line.rstrip().endswith('}}') else line.rstrip().rstrip(','))
    p, g = f['properties'], f['geometry']
    if p.get('status') not in (None, 'operating'): return []
    if p['type'] == 'lift':
        # Farm and utility cableways are in the data too. What skiers ride belongs to a ski area.
        if not any('downhill' in (a['properties'].get('activities') or []) for a in p.get('skiAreas') or []): return []
        kind, grade = LIFT, LIFTS.get(p.get('liftType'), 0)
    else:
        uses = p.get('uses') or []
        if 'downhill' in uses: kind = RUN
        elif 'skitour' in uses: kind = TOUR
        else: return []
        grade = GRADES.get(p.get('difficulty'), 0)
    t, c = g['type'], g['coordinates']
    lines = [c] if t == 'LineString' else c if t == 'MultiLineString' else [c[0]] if t == 'Polygon' else [q[0] for q in c] if t == 'MultiPolygon' else []
    areas = [(a['properties'].get('name'), 'downhill' in (a['properties'].get('activities') or [])) for a in p.get('skiAreas') or []]
    area = next((n for n, d in areas if n and d), next((n for n, _ in areas if n), None))
    return [(kind, grade, int('Polygon' in t), label(p), area, [(q[0], q[1]) for q in simplify(l)]) for l in lines if len(l) > 1]


def candidates(path):
    with open(path, encoding='utf-8') as f:
        for line in f:
            m = FIRST.search(line)
            if m and WEST <= float(m[1]) <= EAST and SOUTH <= float(m[2]) <= NORTH: yield line


def main(folder):
    feats = []
    with ProcessPoolExecutor() as pool:
        for name in ('lifts', 'runs'):
            for r in pool.map(convert, candidates(Path(folder) / f'{name}.geojson'), chunksize=400): feats += r
    strings, areas = {'': 0}, {}
    index = lambda s: strings.setdefault(s, len(strings))
    body = bytearray()
    for kind, grade, flags, name, area, line in feats:
        q = [(round(x * 1e5), round(y * 1e5)) for x, y in line]
        full = [q[0]]
        for a, b in zip(q, q[1:]):
            n = max(1, math.ceil(max(abs(b[0] - a[0]), abs(b[1] - a[1])) / 32000))
            full += [(round(a[0] + (b[0] - a[0]) * i / n), round(a[1] + (b[1] - a[1]) * i / n)) for i in range(1, n + 1)]
        at = 0xffffffff
        if area:
            xs, ys = [x for x, _ in full], [y for _, y in full]
            box = areas.setdefault(area, [len(areas), 10**9, 10**9, -10**9, -10**9]); at = box[0]
            box[1:] = [min(box[1], *xs), min(box[2], *ys), max(box[3], *xs), max(box[4], *ys)]
        body += struct.pack('<BBBBIIHHii', kind, grade, flags, 0, index(name), at, len(full), 0, *full[0])
        for a, b in zip(full, full[1:]): body += struct.pack('<hh', b[0] - a[0], b[1] - a[1])
    head = struct.pack('<I', len(areas)) + b''.join(struct.pack('<Iiiii', index(n), *b[1:]) for n, b in areas.items())
    text = [s.encode()[:65000] for s in strings]
    out = b'FIRN' + struct.pack('<II', 1, len(text)) + b''.join(struct.pack('<H', len(s)) + s for s in text) + head + struct.pack('<I', len(feats)) + body
    target = Path(__file__).resolve().parent.parent / 'ios/App/Resources/pistes.bin'
    target.write_bytes(out)
    print(f'{len(feats)} lines, {len(areas)} ski areas, {len(out) / 1e6:.1f} MB')


if __name__ == '__main__': main(sys.argv[1])
