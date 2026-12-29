"""M2 Task 1: generated map data obeys the spec's rules (pure Python, no VICE).

Both maps: 2-row blocked top/bottom border, an unclamped start, hot tiles never cut off any reachable cell (gate shut or open),
every reachable cell has a place name, the charset budget holds. Cinderhill: the seven townspeople in
sprite order, each reachable without crossing a hot tile, Pip's wander box, hot-spot clusters, the
reactor dome. Test map: the M1 layout plus two hot tiles and no people."""
import json
import sys
from collections import deque
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_map  # noqa: E402
import make_place  # noqa: E402
from vice import check  # noqa: E402

W, H = 64, 48


def inc_consts(path):
    out = {}
    for line in path.read_text().splitlines():
        if '=' in line and not line.lstrip().startswith(';'):
            k, v = (s.strip() for s in line.split('=', 1))
            out[k] = int(v.lstrip('$'), 16) if v.startswith('$') else int(v)
    return out


def check_map(name):
    meta = make_place.build(name)['map']
    meta = {k: v for k, v in meta.items() if k != 'data'}
    gen = NL / 'gen'
    tiles = inc_consts(gen / 'tiles.inc')
    bb = tiles['BLOCK_BASE']
    mp = (gen / f'{name}.bin').read_bytes()
    js = json.loads((gen / f'{name}.json').read_text())
    check(js == json.loads(json.dumps(meta)), f'{name}: the json is what the map tool found')
    check(len(mp) == W * H, f'{name}: 64x48 map')

    gate = {tiles[k] for k in tiles if k.startswith('T_GATE')}

    def code(x, y):
        return mp[y * W + x]

    def blocked(x, y, gate_open=False):
        c = code(x, y)
        return c >= bb and not (gate_open and c in gate)

    hot = {tuple(h) for h in meta['hot']}
    border = [(x, y) for y in range(H) for x in range(W) if x in (0, W - 1) or y in (0, 1, H - 2, H - 1)]
    out = {(x, y) for x0, y0, x1, y1 in (e['rect'] for e in meta['exits']) for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)}
    check(all(blocked(x, y) or (x, y) in out for x, y in border), f'{name}: border (cols 0/63, rows 0,1,46,47) all blocked, but for the exits')
    check(all(not blocked(x, y) for x, y in hot), f'{name}: hot tiles are passable')

    sx, sy = meta['start']
    check(not blocked(sx, sy) and 19 <= sx <= 44 and 9 <= sy <= 39, f'{name}: start {sx},{sy} passable, camera unclamped')

    people = meta['people']
    pcells = {(p['x'], p['y']) for p in people}

    def reach(avoid_hot=False, gate_open=False):
        seen = {(sx, sy)}
        q = deque(seen)
        while q:
            x, y = q.popleft()
            if (x, y) in out:                                   # leads away, not further on
                continue
            for dx, dy in ((0, -1), (0, 1), (-1, 0), (1, 0)):
                n = (x + dx, y + dy)
                if n in seen or blocked(*n, gate_open=gate_open) or n in pcells or (avoid_hot and n in hot):
                    continue
                seen.add(n)
                q.append(n)
        return seen

    for g in (False, True):
        check(reach(True, g) == reach(False, g) - hot,
              f'{name}: hot tiles never cut anything off (gate {"open" if g else "shut"})')

    def place_of(c):
        for p in meta['places']:
            r = p['rect']
            if r is None or (r[0] <= c[0] <= r[2] and r[1] <= c[1] <= r[3]):
                return p['name']
        return None
    check(meta['places'][-1]['rect'] is None, f'{name}: last place is the default')
    check(all(place_of(c) for c in reach(gate_open=True)), f'{name}: every reachable cell has a place name')
    check(all(len(p['name']) <= 14 for p in meta['places']), f'{name}: place names <= 14 chars')
    check(tiles['TILE_LAST'] <= 0xff and meta['n_passable'] <= 64 and meta['n_blocked'] <= 128,
          f'{name}: charset budget (last ${tiles["TILE_LAST"]:02x}, {meta["n_passable"]} passable, '
          f'{meta["n_blocked"]} blocked)')
    for g in ('G_BAR0', 'G_BAR1', 'G_BAR2', 'G_BAR3', 'G_BAR4', 'G_METER_OFF', 'G_METER_ON'):
        check(g in tiles, f'{name}: UI glyph {g} exported')
    return meta, mp, hot, reach, blocked, tiles


def main():
    meta, mp, hot, reach, blocked, tiles = check_map('cinderhill')
    people = meta['people']
    check([p['letter'] for p in people] == list('hbtjopc'), 'cinderhill: seven townspeople in sprite order')
    safe = reach(avoid_hot=True)
    start = tuple(meta['start'])
    for p in people:
        c = (p['x'], p['y'])
        nb = [(c[0] + d[0], c[1] + d[1]) for d in ((0, -1), (0, 1), (-1, 0), (1, 0))]
        check(not blocked(*c) and c not in hot and c != start and any(n in safe for n in nb),
              f'cinderhill: {p["name"]} at {c} reachable without crossing a hot spot')
    check(len({(p['x'], p['y']) for p in people}) == 7, 'cinderhill: townspeople on distinct cells')
    check((people[6]['x'], people[6]['y']) == (31, 40) and not blocked(30, 40), 'cinderhill: Corwin beside the town hall door, not in front of it')
    pip = people[5]
    bx0, by0, bx1, by1 = pip['box']
    free = [(x, y) for y in range(by0, by1 + 1) for x in range(bx0, bx1 + 1) if not blocked(x, y) and (x, y) not in hot]
    check(bx0 <= pip['x'] <= bx1 and by0 <= pip['y'] <= by1 and len(free) >= 12,
          f'cinderhill: Pip inside his wander box ({len(free)} free cells)')
    check(all(p['box'] is None for i, p in enumerate(people) if i != 5), 'cinderhill: only Pip wanders')

    def clusters(cells):
        cells, n = set(cells), 0
        while cells:
            n += 1
            q = [cells.pop()]
            while q:
                x, y = q.pop()
                for dx in (-1, 0, 1):
                    for dy in (-1, 0, 1):
                        if (x + dx, y + dy) in cells:
                            cells.remove((x + dx, y + dy))
                            q.append((x + dx, y + dy))
        return n
    near = min(max(abs(h[0] - start[0]), abs(h[1] - start[1])) for h in hot)
    check(12 <= len(hot) <= 30 and clusters(hot) >= 3 and near >= 6,
          f'cinderhill: {len(hot)} hot tiles in {clusters(hot)} clusters, nearest {near} cells from the start')
    dome = sorted((i % 64, i // 64) for i, c in enumerate(mp) if f'T_DOME_00' in tiles and
                  tiles['T_DOME_00'] <= c <= tiles['T_DOME_35'])
    xs, ys = {d[0] for d in dome}, {d[1] for d in dome}
    check(len(dome) == 24 and len(xs) == 6 and len(ys) == 4 and max(xs) - min(xs) == 5 and max(ys) - min(ys) == 3,
          'cinderhill: reactor dome is one 6x4 picture')
    x0, y0 = min(xs), min(ys)
    check(all(mp[(y0 + r) * 64 + x0 + c] == tiles[f'T_DOME_{r}{c}'] for r in range(4) for c in range(6)),
          'cinderhill: dome cells in picture order')

    # M5 skill spots. Dials's valve and hatch are behind the dome, inside the compound: reachable
    # only through the open gate, each with a free side, and no cell is beside both (U there would be
    # ambiguous). Rook's cart tracks are outside the back fence, reachable with the gate shut.
    shut, opened = reach(), reach(gate_open=True)

    def cells(t):
        return [(i % 64, i // 64) for i, c in enumerate(mp) if c == tiles[t]]

    def sides(c):
        return [(c[0] + d[0], c[1] + d[1]) for d in ((0, -1), (0, 1), (-1, 0), (1, 0))]
    valve, hatch, ruts = cells('T_VALVE'), cells('T_HATCH'), cells('T_RUTS_H') + cells('T_RUTS_V')
    ditch = cells('T_DITCH')
    check(len(ditch) == 7 and all(c in shut and c not in hot for c in ditch), f'cinderhill: the runoff ditch {ditch}, nowhere a hot spot')
    check(len(valve) == 1 and len(hatch) == 1, f'cinderhill: one valve {valve}, one hatch {hatch}')
    for what, c in (('valve', valve[0]), ('hatch', hatch[0])):
        check(blocked(*c) and not any(n in shut for n in sides(c)) and any(n in opened for n in sides(c)),
              f'cinderhill: the {what} at {c} is blocked and reachable only through the open gate')
    check(not set(sides(valve[0])) & set(sides(hatch[0])), 'cinderhill: no cell is beside both valve and hatch')
    check(len(ruts) >= 8 and all(not blocked(*c) and c in shut for c in ruts),
          f'cinderhill: {len(ruts)} cart-track cells, all passable and reachable with the gate shut')
    check(all(any(n in ruts for n in sides(c)) for c in ruts), 'cinderhill: whoever stands on the tracks is beside them too')
    check(valve[0][1] - 1 == min(y for _, y in ruts) + 1, 'cinderhill: the tracks run just outside the back fence')
    gates = cells('T_GATE')
    spots = make_place.load('cinderhill')['spots']
    opens = next(sp['cells'] for sp in spots if sp['open'] == 'GATE')
    check(opens == [(x, y, mp[(y + 1) * 64 + x]) for x, y in gates] and len(gates) == 3 and
          all(c < tiles['BLOCK_BASE'] for _, _, c in opens),
          'cinderhill: each of the three gate cells opens to the passable tile below it')
    brandt = next(p for p in people if p['letter'] == 'b')
    check(any(n in shut for n in sides((brandt['x'], brandt['y']))), 'cinderhill: Brandt has a free side outside the gate')

    # rooms: one screen each, sealed off, every open cell in view columns 1-37 and rows 2-15 (the leader's
    # sprite stays clear of the raster splits), and all of it reached from any way in
    p = make_place.load('cinderhill')
    check(all(tiles[t] < tiles['BLOCK_BASE'] for t in ('T_HATCH_OPEN', 'T_STAIRS_UP', 'T_FLOOR')) and
          all(tiles[t] >= tiles['BLOCK_BASE'] for t in ('T_VOSS_HEAD', 'T_VOSS_BODY', 'T_DARK')),
          'cinderhill: open hatch, stairs and floor are passable; Voss and the dark are not')
    for n, r in enumerate(p['rooms'], 1):
        d = r['data']
        free = {(i % 64, i // 64) for i, c in enumerate(d) if c < tiles['BLOCK_BASE']}
        arrive = [w['to'][1:] for w in p['ways'] if w['to'][0] == n]
        check(len(d) == 18 * 64 and (NL / 'gen' / f"cinderhill_{r['key'].lower()}.bin").read_bytes() == d, f"{r['key']}: 18 rows of 64")
        check(all(1 <= x <= 37 and 2 <= y <= 15 for x, y in free), f"{r['key']}: open cells in columns 1-37, rows 2-15")
        for a in arrive:
            seen, q = {a}, deque([a])
            while q:
                for c in sides(q.popleft()):
                    if c in free and c not in seen:
                        seen.add(c)
                        q.append(c)
            check(seen == free, f"{r['key']}: from {a} everywhere can be reached ({len(free)} cells)")
        for i in (i for i, c in enumerate(d) if c == tiles['T_VOSS_BODY']):
            check(d[i - 64] == tiles['T_VOSS_HEAD'] and any(c in free for c in sides((i % 64, i // 64))), 'Voss: head above, a free side')
    for w in p['ways']:
        if w['from'][0] == 0:
            check(w['from'][1:] not in opened or not blocked(*w['from'][1:]), f"the way at {w['from'][1:]} is an opening")
    back = next(w['to'][1:] for w in p['ways'] if w['to'][0] == 0 and w['say'].endswith('yard.'))
    check(back in opened and hatch[0] in sides(back), f'cinderhill: coming up, the squad lands at {back}, beside the hatch, inside the yard')

    # packed as they are in the location file
    road = make_place.load('testroad')
    for what, data in [('the town', p['map']['data']), ('the test road', road['map']['data']),
                       *((r['key'], r['data']) for r in p['rooms'] + road['rooms'])]:
        packed = make_map.pack(data)
        check(make_map.unpack(packed) == data and len(packed) < len(data) // 2, f'{what}: {len(data)} bytes, {len(packed)} packed, and back')
    noise = bytes(tiles['BLOCK_BASE'] + i % 7 for i in range(64)) + bytes([tiles['T_ROAD']] * 200)
    check(make_map.unpack(make_map.pack(noise)) == noise, 'single tiles and long runs, too')

    check_map('fortunion')

    meta, mp, hot, *_ = check_map('testmap')
    check(make_place.load('testmap')['rooms'] == [], 'testmap: no rooms')
    check(hot == {(10, 21), (11, 21)} and tuple(meta['start']) == (29, 19) and meta['people'] == [],
          'testmap: hot tiles (10,21),(11,21), start (29,19), nobody else')


if __name__ == '__main__':
    main()
