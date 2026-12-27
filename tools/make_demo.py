#!/usr/bin/env python3
"""Makes up ski days on real pistes for the screenshots: make_demo.py DIR (see build_pistes.py for DIR).

Nobody skied these. The result is a Ski Tracks backup, so the screenshots also exercise the importer."""
import io, json, math, random, sys, zipfile
from datetime import datetime, timedelta, timezone
from pathlib import Path

DAYS = [('Ischgl', '2025-01-18', 9), ('Ischgl', '2025-01-19', 12), ('Zermatt', '2025-02-21', 8), ('Zermatt', '2025-02-22', 11), ('Zermatt', '2025-02-23', 7),
        ('Lech', '2025-12-13', 6), ('Lech', '2025-12-14', 12), ('Lech', '2025-12-15', 10), ('Zermatt', '2026-01-24', 9), ('Zermatt', '2026-01-25', 13)]
PLACES = {'Ischgl': (10.25, 46.93, 10.40, 47.02), 'Zermatt': (7.68, 45.93, 7.83, 46.04), 'Lech': (10.05, 47.12, 10.25, 47.25)}

def dist(a, b): return math.hypot((a[0] - b[0]) * 111195 * math.cos(math.radians(a[1])), (a[1] - b[1]) * 111195)

def load(folder, box):
    out = {'runs': [], 'lifts': []}
    for n in out:
        for line in open(Path(folder) / f'{n}.geojson', encoding='utf-8'):
            i = line.find('"coordinates":[['); 
            if i < 0 or line[i + 16] == '[': continue
            x, y = map(float, line[i + 16:].split(']')[0].split(',')[:2])
            if not (box[0] < x < box[2] and box[1] < y < box[3]): continue
            f = json.loads(line.rstrip().rstrip(',')); p, c = f['properties'], f['geometry']['coordinates']
            if p['status'] != 'operating' or len(c[0]) < 3: continue
            if n == 'runs' and ('downhill' not in p['uses'] or not p['name'] and not p['ref'] or p['difficulty'] not in ('easy', 'intermediate', 'advanced')): continue
            if c[-1][2] > c[0][2] if n == 'runs' else c[-1][2] < c[0][2]: c = c[::-1]
            if abs(c[-1][2] - c[0][2]) > (40 if n == 'runs' else 120): out[n].append(c)
    return out

def day(r, place, start, runs):
    t, pts = start, []
    def go(line, speed):
        nonlocal t
        v = speed * 0.5; phase = r.random() * 9
        for a, b in zip(line, line[1:]):
            l = dist(a, b); done = 0
            while done < l:
                goal = speed * (1 + 0.35 * math.sin(phase + t / 17) + 0.25 * math.sin(t / 7.3)) if speed > 6 else speed
                v += (goal - v) * 0.3; f = done / l
                pts.append((t, a[1] + (b[1] - a[1]) * f + r.gauss(0, 1.2e-5), a[0] + (b[0] - a[0]) * f + r.gauss(0, 1.5e-5), a[2] + (b[2] - a[2]) * f + r.gauss(0, 0.5), v))
                t += 2; done += v * 2
    def wait(s):
        nonlocal t
        p = pts[-1]
        for _ in range(int(s / 5)): t += 5; pts.append((t, p[1] + r.gauss(0, 1e-5), p[2] + r.gauss(0, 1e-5), p[3] + r.gauss(0, 0.4), 0.0))
    lift = max(place['lifts'], key=lambda l: sum(dist(l[-1], x[0]) < 150 for x in place['runs']) + r.random() * 3)
    n = tries = 0
    while n < runs and tries < 90:
        tries += 1
        go(lift, 5.2); wait(r.choice([20, 40, 60]))
        at, down = lift[-1], 0
        for _ in range(6):
            near = [(min(range(len(x)), key=lambda i: dist(at, x[i])), x) for x in place['runs']]
            near = [(i, x) for i, x in near if dist(at, x[i]) < 160 and x[i][2] - x[-1][2] > 40]
            if not near: break
            i, x = r.choice(near); go([at] + x[i:], r.uniform(8.5, 15)); down += x[i][2] - x[-1][2]; at = x[-1]
            if any(dist(at, l[0]) < 160 for l in place['lifts']) and r.random() < 0.75: break
        n += down > 60
        lifts = sorted(place['lifts'], key=lambda l: dist(at, l[0]))[:3]
        lift = lifts[0] if dist(at, lifts[1][0]) > 200 else r.choice(lifts[:2])
        wait(r.choice([30, 60, 120, 180]))
        if n == runs // 2 and down > 60: wait(2700)
        if dist(at, lift[0]) > 600: lift = min(place['lifts'], key=lambda l: dist(at, l[0]))
        if dist(at, lift[0]) > 15: go([at, lift[0]], 2.2)
    return pts

def main(folder):
    r = random.Random(7); places = {k: load(folder, b) for k, b in PLACES.items()}
    out = io.BytesIO()
    with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED) as z:
        for k, (name, date, runs) in enumerate(DAYS):
            start = datetime.fromisoformat(date).replace(tzinfo=timezone(timedelta(hours=1))) + timedelta(hours=8, minutes=50 + r.randrange(60))
            p = day(r, places[name], start.timestamp(), runs)
            b = io.BytesIO()
            with zipfile.ZipFile(b, 'w', zipfile.ZIP_DEFLATED) as y:
                y.writestr('Track.xml', f'<track name="Day {k} - 2025/2026" tz="+01:00"><metrics><maxspeed>{max(q[4] for q in p):.2f}</maxspeed><totaldescent>0</totaldescent><distance>0</distance><descents>{runs}</descents></metrics></track>')
                y.writestr('Nodes.csv', ''.join(f'{q[0]:.0f},{q[1]:.6f},{q[2]:.6f},{q[3]:.1f},-1,{q[4]:.2f},4.0,3.0\n' for q in p))
            z.writestr(f'Backup/{date}.skiz', b.getvalue())
            print(name, date, len(p), 'points')
    target = Path(__file__).resolve().parent.parent / 'ios/UITests/demo/Backup.zip'
    target.parent.mkdir(exist_ok=True); target.write_bytes(out.getvalue()); print(len(out.getvalue()) // 1000, 'kB')

main(sys.argv[1])
