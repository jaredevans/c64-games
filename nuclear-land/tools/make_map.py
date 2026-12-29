"""maps/<name>.txt -> the map's tile codes and everything placed on it (convert(), for make_place.py).

Map file: 48 rows of 64 legend chars, then meta lines:
  start X Y                     leader's start cell (camera must not be clamped there)
  place X0 Y0 X1 Y1 NAME        inclusive rect; first match wins
  place * NAME                  default place (last)
  person LETTER X Y             a townsperson (LETTER from the place file's cast; sprites in cast order)
  wander LETTER X0 Y0 X1 Y1     that person wanders inside this inclusive box
  exit X0 Y0 X1 Y1 PLACE AX AY  a step into this inclusive rect leads to cell (AX, AY) of PLACE
A place file can add person, wander, place and exit lines of its own.
Legend: see LEGEND. '.' ground and '^' hot spot pick a variant by position; '@' cells form one 6x4
rectangle that becomes the reactor dome.

A room of that map is maps/<name>-<key>.txt (room()): 18 rows of 40 legend chars, one screen. The squad
can only be in columns 1-37 of rows 2-15 (its sprite must stay clear of the border and the raster splits), and
columns 0, 38 and 39 are dark ('X'), because the border covers them."""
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
    'O': 'DOORWAY', 'p': 'PLANK', 'B': 'BOLTED', 'd': 'DESK', 't': 'TABLE', 'j': 'BOOK', 's': 'SHELF', 'u': 'BED', 'e': 'NOTE',
    'c': 'SACKS', 'n': 'DRUM', 'k': 'TINS', 'r': 'GRATE', 'x': 'ROCK',
    # the missile base
    '_': 'FLAGSTONE', '(': 'CABLE_H', ')': 'CABLE_V', **{str(n): f'LID{n}' for n in range(1, 10)}, '0': 'PADLOCK',
    'A': 'SILO_DOOR', 'N': 'FLOWERS', 'l': 'FLAG_L', 'm': 'FLAG_R', 'i': 'FLAGPOLE', '{': 'ALTAR_L', '$': 'ALTAR_M', '}': 'ALTAR_R',
    'I': 'BARS', 'Z': 'SENTRY', 'v': 'VENT', 'J': 'KNEEL', 'h': 'PEW', 'w': 'CANDLES', 'q': 'WRITING', 'z': 'BUNK', 'y': 'PICTURE',
    'M': 'SEAL', '/': 'NOSE_L', '\\': 'NOSE_R', '&': 'HULL_L', '"': 'HULL_R', '`': 'FIN_L', '?': 'FIN_R', '>': 'PANEL', '<': 'CONSOLE',
}
ROOM_W, ROOM_H = 40, 18                 # a room: one screen
MAX_RUN = 63                            # pack()


def parse(name, extra=(), root=NL):
    lines = (Path(root) / 'maps' / f'{name}.txt').read_text().splitlines()
    n = next((i for i, ln in enumerate(lines) if len(ln) != W), len(lines))
    grid = lines[:n]
    assert n == H, f'{name}: {n} grid rows, want {H}'
    meta = {'start': None, 'places': [], 'people': {}, 'wander': {}, 'exits': []}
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
        elif f[0] == 'exit':
            meta['exits'].append({'rect': [int(v) for v in f[1:5]], 'place': f[5], 'to': [int(f[6]), int(f[7])]})
        else:
            raise ValueError(f'{name}: unknown meta line {line!r}')
    return grid, meta


def convert(name, cast=(), extra=(), root=NL):
    """The map with its people: a dict of start, data (tile codes), hot, places, people and
    exits. 'cast' is make_place.py's list; 'extra' are more meta lines."""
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

    for e in m['exits']:
        x0, y0, x1, y1 = e['rect']
        assert 0 <= x0 <= x1 < W and 0 <= y0 <= y1 < H and all(
            out[y * W + x] < bb for y in range(y0, y1 + 1) for x in range(x0, x1 + 1)), \
            f"{name}: exit {x0},{y0}-{x1},{y1} has a cell nobody can walk on"
        assert not (x0 <= sx <= x1 and y0 <= sy <= y1), f'{name}: the start is in an exit'
    assert len(m['exits']) <= 8 and len(m['places']) <= 16, f'{name}: at most 8 exits and 16 places'
    return {'start': [sx, sy], 'data': bytes(out), 'people': people, 'places': m['places'], 'hot': hot, 'exits': m['exits'],
            'n_passable': codes['_n_passable'], 'n_blocked': codes['_n_blocked']}


def room(name, key, root=NL):
    """maps/<name>-<key>.txt -> its 18 rows as 64 tile codes each, dark to the right of the 40 drawn."""
    path = Path(root) / 'maps' / f'{name}-{key.lower()}.txt'
    if not path.exists():
        raise ValueError(f'maps/{path.name}: there is no such file, and room {key} needs a map')
    codes = make_tiles.main()
    grid = path.read_text().splitlines()
    if len(grid) != ROOM_H or any(len(ln) != ROOM_W for ln in grid):
        raise ValueError(f'maps/{path.name}: a room is {ROOM_H} rows of {ROOM_W} characters')
    out = bytearray()
    for y, line in enumerate(grid):
        for x, ch in enumerate(line):
            if ch not in LEGEND:
                raise ValueError(f'maps/{path.name} ({x},{y}): {ch!r} is nothing to be found indoors')
            if x in (0, ROOM_W - 2, ROOM_W - 1) and ch != 'X':
                raise ValueError(f'maps/{path.name} ({x},{y}): column {x} has to be dark (X)')
            code = codes[LEGEND[ch]]
            if code < make_tiles.BLOCK_BASE and not 2 <= y <= 15:
                raise ValueError(f'maps/{path.name} ({x},{y}): open floor only in rows 2 to 15')
            out.append(code)
        out += bytes([codes['DARK']] * (W - ROOM_W))
    return bytes(out)


def pack(data):
    """Map rows of 64 tiles, packed for the location file: a byte from 1 to 63 says how many times the next
    one comes, 64 and up is one tile, 0 ends it. The three kinds of ground, which change from cell to cell
    (convert()), all count as the first (room.asm map_unpack does the opposite of this)."""
    ground = [make_tiles.main()[f'GROUND{i}'] for i in range(3)]
    flat = bytes(ground[0] if c == ground[i % 3] else c for i, c in enumerate(data))    # (64 % 3 = 1: a row on is a cell on)
    out, i = bytearray(), 0
    while i < len(flat):
        n = 1
        while n < MAX_RUN and flat[i + n:i + n + 1] == flat[i:i + 1]:
            n += 1
        out += flat[i:i + 1] if n == 1 else bytes([n, flat[i]])
        i += n
    return bytes(out) + b'\0'


def unpack(packed):
    ground = make_tiles.main()['GROUND0']
    out, i = bytearray(), 0
    while packed[i]:
        n = packed[i] if packed[i] <= MAX_RUN else 1
        i += packed[i] <= MAX_RUN
        for _ in range(n):
            out.append(ground + len(out) % 3 if packed[i] == ground else packed[i])
        i += 1
    return bytes(out)
