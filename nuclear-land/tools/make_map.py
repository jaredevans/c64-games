"""maps/<name>.txt -> the map's tile codes and everything placed on it (convert(), for make_place.py).

Map file: 48 grid rows of 64 legend chars (the town), optionally 18 more (the basement, below the
town in memory; walk.asm pins the camera there), then meta lines:
  start X Y                     leader's start cell (camera must not be clamped there)
  place X0 Y0 X1 Y1 NAME        inclusive rect; first match wins
  place * NAME                  default place (last)
  person LETTER X Y             a townsperson (LETTER from the place file's cast; sprites in cast order)
  wander LETTER X0 Y0 X1 Y1     that person wanders inside this inclusive box
  down X Y / up X Y             basement only: where the squad lands going down the open hatch /
                                coming up the stairs
  bcam X                        basement only: the pinned camera's column (its row is 48)
  exit X0 Y0 X1 Y1 PLACE AX AY  a step into this inclusive rect leads to cell (AX, AY) of PLACE
A place file can add person, wander, place and exit lines of its own.
Legend: see LEGEND. '.' ground and '^' hot spot pick a variant by position; '@' cells form one 6x4
rectangle that becomes the reactor dome."""
import sys
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import make_tiles  # noqa: E402

W, H = 64, 48
LEADER_COL, LEADER_ROW = 19, 9
CAM_MAX_X, CAM_MAX_Y = W - 40 + 1, H - 18
LEGEND = {
    '=': 'ROAD', '-': 'ROAD_LANE_H', '|': 'ROAD_LANE_V', '%': 'ROAD_CRACK',
    ':': 'RUBBLE', '#': 'WALL', 'C': 'CONCRETE', 'W': 'WINDOW', 'D': 'DOOR',
    'R': 'ROOF', 'E': 'ROOF_EDGE', 'F': 'FENCE_H', 'V': 'FENCE_V', '+': 'POST', 'G': 'GATE',
    '!': 'SIGN', 'o': 'BARREL', 'g': 'GLASS', '*': 'PLANTS', '[': 'CAR_L', ']': 'CAR_R',
    'P': 'PUMP', 'S': 'STALL', 'T': 'TENT', 'K': 'CART',
    ',': 'RUTS_H', "'": 'RUTS_V', '~': 'DITCH', 'Q': 'PIPE', 'Y': 'VALVE', 'H': 'HATCH',
    'f': 'FLOOR', 'U': 'STAIRS_UP', 'X': 'DARK', 'L': 'LAMP', 'a': 'VOSS_HEAD', 'b': 'VOSS_BODY',
}
BELOW = 18                              # basement rows


def parse(name, extra=(), root=NL):
    lines = (Path(root) / 'maps' / f'{name}.txt').read_text().splitlines()
    n = next((i for i, ln in enumerate(lines) if len(ln) != W), len(lines))
    grid = lines[:n]
    assert n in (H, H + BELOW), f'{name}: {n} grid rows, want {H} or {H + BELOW}'
    meta = {'start': None, 'places': [], 'people': {}, 'wander': {}, 'down': None, 'up': None, 'bcam': None,
            'exits': []}
    own = [f for f in (ln.split() for ln in extra) if f[0] == 'place']      # (first match wins: before the map's)
    for line in [*(' '.join(f) for f in own), *lines[n:], *(ln for ln in extra if ln.split()[0] != 'place')]:
        f = line.split()
        if not f or f[0].startswith(';'):
            continue
        if f[0] == 'start':
            meta['start'] = [int(f[1]), int(f[2])]
        elif f[0] == 'place' and f[1] == '*':
            meta['places'].append({'name': ' '.join(f[2:]), 'rect': None})
        elif f[0] == 'place':
            meta['places'].append({'name': ' '.join(f[5:]), 'rect': [int(v) for v in f[1:5]]})
        elif f[0] == 'person':
            meta['people'][f[1]] = (int(f[2]), int(f[3]))
        elif f[0] == 'wander':
            meta['wander'][f[1]] = [int(v) for v in f[2:6]]
        elif f[0] in ('down', 'up'):
            meta[f[0]] = [int(f[1]), int(f[2])]
        elif f[0] == 'bcam':
            meta['bcam'] = [int(f[1]), H]
        elif f[0] == 'exit':
            meta['exits'].append({'rect': [int(v) for v in f[1:5]], 'place': f[5], 'to': [int(f[6]), int(f[7])]})
        else:
            raise ValueError(f'{name}: unknown meta line {line!r}')
    return grid, meta


def convert(name, cast=(), extra=(), root=NL):
    """The map with its people: a dict of start, rows, data and below (tile codes), hot, places, people,
    down, up, bcam and exits. 'cast' is make_place.py's list; 'extra' are more meta lines."""
    codes = make_tiles.main()
    grid, m = parse(name, extra, root)
    out = bytearray()
    hot = []
    dome = [(x, y) for y, line in enumerate(grid) for x, ch in enumerate(line) if ch == '@']
    dx0 = dy0 = 0
    if dome:
        dx0, dy0 = min(d[0] for d in dome), min(d[1] for d in dome)
        assert sorted(dome) == sorted((dx0 + c, dy0 + r) for r in range(4) for c in range(6)), \
            f'{name}: @ cells must form one 6x4 rectangle'
    for y, line in enumerate(grid):
        for x, ch in enumerate(line):
            if ch == '^' and y >= H:
                raise ValueError(f'{name} ({x},{y}): no hot spots in the basement')
            if ch == '.':
                out.append(codes[f'GROUND{(x * 7 + y * 13) % 3}'])
            elif ch == '^':
                out.append(codes[f'HOT{(x + y) % 2}'])
                hot.append([x, y])
            elif ch == '@':
                out.append(codes[f'DOME_{y - dy0}{x - dx0}'])
            elif ch in LEGEND:
                out.append(codes[LEGEND[ch]])
            else:
                raise ValueError(f'{name} ({x},{y}): unknown {ch!r}')
    bb = make_tiles.BLOCK_BASE
    sx, sy = m['start']
    assert out[sy * W + sx] < bb, f'{name}: start {sx},{sy} is blocked'
    assert 0 <= sx - LEADER_COL <= CAM_MAX_X and 0 <= sy - LEADER_ROW <= CAM_MAX_Y, \
        f'{name}: start {sx},{sy} would clamp the camera'
    assert m['places'] and m['places'][-1]['rect'] is None, f'{name}: last place must be "place * NAME"'
    assert all(len(p['name']) <= 14 for p in m['places']), f'{name}: place name > 14 chars'
    assert len(m['people']) <= 7, f'{name}: more than 7 people'
    people = []
    sprites = {c['letter']: c for c in cast if not c['tiles']}
    for letter, c in sprites.items():
        if letter in m['people']:
            x, y = m['people'][letter]
            assert out[y * W + x] < bb, f"{name}: {c['name']} at {x},{y} stands on a blocked tile"
            people.append({'letter': letter, 'name': c['name'], 'x': x, 'y': y, 'colour': c['colour'],
                           'shape': c['shape'], 'box': m['wander'].get(letter)})
    assert set(m['people']) <= set(sprites), f'{name}: a person who is not in the cast'

    below = out[W * H:]
    out = out[:W * H]
    has_below = bool(below)
    assert has_below == all(m[k] is not None for k in ('down', 'up', 'bcam')), \
        f'{name}: a basement needs down, up and bcam (and only a basement may have them)'
    if has_below:
        full = out + below
        for k, (x, y) in (('down', m['down']), ('up', m['up'])):
            assert full[y * W + x] < bb and (y >= H) == (k == 'down'), f'{name}: {k} cell {x},{y} is wrong'
    for e in m['exits']:
        x0, y0, x1, y1 = e['rect']
        assert 0 <= x0 <= x1 < W and 0 <= y0 <= y1 < H and all(
            out[y * W + x] < bb for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)), \
            f"{name}: exit {x0},{y0}-{x1},{y1} has a cell nobody can walk on"
        assert not (x0 <= sx <= x1 and y0 <= sy <= y1), f'{name}: the start is in an exit'
    assert len(m['exits']) <= 8 and len(m['places']) <= 16, f'{name}: at most 8 exits and 16 places'
    return {'start': [sx, sy], 'rows': len(grid), 'data': bytes(out), 'below': bytes(below), 'people': people,
            'places': m['places'], 'hot': hot, 'down': m['down'], 'up': m['up'], 'bcam': m['bcam'], 'exits': m['exits'],
            'n_passable': codes['_n_passable'], 'n_blocked': codes['_n_blocked']}
