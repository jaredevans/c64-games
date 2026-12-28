"""places/<name>.txt + maps/<map>.txt + dialogue/<name>/*.txt -> everything the game loads for one location.

places/list.txt names the locations on the disk; a name's line number, from 0, is its place number.
places/<name>.txt (';' starts a comment):

  title CINDERHILL                    for the status line, at most 10 characters
  arrive the squad arrives.           message on arriving (all messages: at most 40 characters)
  known REACTOR VOSS                  words the squad knows on arriving, besides the shared ones
  map testmap                         the map, if it isn't maps/<name>.txt
  room CELLAR DAMP CELLAR             a room: its key, and its name for the status line (14 characters); the
                                      map is maps/<map>-<key>.txt
  way 34 4 to CELLAR 8 5              a step onto this cell leads to that one: cells of the town, or of a
    say <text>                          room if its key comes first. One line for each direction.
  person|wander|place|exit ...        more lines for the end of the map file (tools/make_map.py)
  cast h HESPER colour 3 shape adult portrait hesper     a townsperson (shape adult or kid); letter,
  cast v VOSS tiles VOSS_BODY VOSS_HEAD portrait Abel-Voss   name, look: a sprite, or tiles on the map
  use ROOK on ROAD                    what U does for this leader: on a tile, beside a tile (up to
  use DIALS beside HATCH needs HATCH    three) or next to 'person <letter>'. 'needs' as in a dialogue
  use MAREN person j once               script. 'once': no spot any more after the first use
    learn TRACKS                        a word joins the Known list (of several uses in one spot, U makes
                                        the first new one that is open)
    set TREATED                         a flag is set
    open GATE                           every such tile becomes the (passable) tile below it
    become HATCH_OPEN                   the tile used becomes this one, everywhere on the map
    say <text>                          the message
    again <text>                        ... from the second time on (without it: 'say' again)
  use ANY beside VALVE needs WHEEL    whoever leads, and
    else <text>                         what U says while none of the needs is met
  find GAUGE at 7 16 by DIALS         on or beside this cell, U with this leader finds a word (without
    say chalk on the gauge.             'by': any leader); the line has the word in it. 'again' as above.
  find RAG in CELLAR at 9 4           ... in a room
  look at 52 41                       on or beside this cell, U has the leader say something: a line per
    ROOK locked.                        member, or ALL for everyone without one
    ALL it's a door.
  kind BARREL STALL                   ... beside or on any tile of these kinds (DOME: the whole dome)
    ALL ...
                                      The game puts the speaker's name in front of these lines; name and
                                      line together have 40 columns.
  scene after flag TOLD               from when this flag, set in a conversation, is set and the conversation left (of
    say <text>                          several the last in the file counts): people stand somewhere else, from
    person b 35 42 after flag PAID      then on or once 'after' is met too, and the map changes, in the town or in
    tile SHED 22 10 BARREL              a room
  hear in CELLAR 3 3 9 5 after WORD until flag SHUT once     a line on entering this rectangle (of the town
    say <text>                          without 'in'), from when a word is known or a flag is set ('after' takes
                                      two words, too) until another is. 'once': the first time only. All three
                                      are optional; of several the first in the file counts that has its time
  ending 30 43                        after the confession (dialogue/<name>/confront.txt) dialogue/<name>/ending.txt
                                      is shown; then the squad stands here, if the player stays

Words: ids 0-15 are shared by all locations (dialogue/shared.txt), 16 and up belong to this one: the
known ones, then every word an answer reveals, then what the spots and the finds teach. Only its find
teaches a find's word.

Usage: python3 tools/make_place.py [name]     (tools/build_game.py builds the whole game)"""
import json
import re
import sys
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import genfile  # noqa: E402
import make_dialogue  # noqa: E402
import make_map  # noqa: E402
import make_tiles  # noqa: E402

MEMBERS = make_dialogue.MEMBERS
HOWS = ['person', 'beside', 'on']
SHARED_N = 16                   # word ids 0-15 are shared
MAX_LOCAL, MAX_FLAGS, MAX_SPOTS, MAX_CAST, MAX_PLACES = 48, 64, 16, 8, 8
MAX_KNOWN = 16
MAX_FINDS, MAX_LOOKS, MAX_KINDTILES, MAX_SETS, MAX_HEARS = 16, 16, 64, 48, 24
MAX_ROOMS, MAX_WAYS, ROOM_NAME_W = 8, 24, 14
MAX_SCENES, MAX_SCENE_PEOPLE, MAX_SCENE_CELLS = 4, 7, 63      # (scene.asm: 4 bytes per cell, one-byte index)
PLAIN = ('GROUND', 'ROAD', 'FLOOR', 'DARK')      # tiles with nothing to see on them
MAX_CELLS = 85                  # map cells one spot changes (spots.asm: 3 bytes each, one-byte index)
TITLE_W, MSG_W = 10, 40
MAP_LINES = ('person', 'wander', 'place', 'exit')


def place_list(root=NL):
    """The names in places/list.txt; index = place number."""
    lines = [ln.split(';', 1)[0].strip() for ln in (Path(root) / 'places' / 'list.txt').read_text().splitlines()]
    names = [ln for ln in lines if ln]
    if not 1 <= len(names) <= MAX_PLACES or len(set(names)) != len(names):
        raise ValueError(f'places/list.txt: 1 to {MAX_PLACES} different names')
    return names


def shared_words(root=NL):
    """(all shared words in id order, those known from the start)"""
    path = Path(root) / 'dialogue' / 'shared.txt'
    words, known = [], []
    for ln in path.read_text().splitlines():
        f = ln.split(';', 1)[0].split()
        if f:
            words.append(f[0])
            if f[1:] == ['known']:
                known.append(f[0])
            elif f[1:]:
                raise ValueError(f'{path}: {ln!r}')
    if len(words) > SHARED_N:
        raise ValueError(f'{path}: {len(words)} shared words, at most {SHARED_N}')
    return words, known


def _until(f, stops):
    """Split the token list before the first token that is in stops."""
    i = next((i for i, t in enumerate(f) if t in stops), len(f))
    return f[:i], f[i:]


def _parse(path, tiles):
    """The place file as a dict. Every error names the file and the line."""
    p = {'title': None, 'arrive': None, 'map': None, 'rooms': [], 'ways': [], 'known': [], 'cast': [],
         'spots': [], 'finds': [], 'looks': [], 'kinds': [], 'hears': [], 'scenes': [], 'ending': None, 'map_lines': []}
    spot = find = remarks = told = scene = None     # what the indented lines belong to
    n = 0

    def bad(msg):
        raise ValueError(f'{path}, line {n}: {msg}')

    def message(text, who=None):
        size = len(text) + (len(who) + 2 if who else 0)
        if not text or size > MSG_W:
            bad(f"{size} characters of text{' with the name' if who else ''}, 1 to {MSG_W} fit")
        try:
            make_dialogue.upper_scr(text)
        except ValueError as e:
            bad(e)
        return text

    def tile(t):
        if t not in tiles:
            bad(f'unknown tile {t}')
        return t

    def letters():
        return [c['letter'] for c in p['cast']]

    for n, raw in enumerate(path.read_text().splitlines(), 1):
        line = raw.split(';', 1)[0].rstrip()
        if not line.strip():
            continue
        word, _, rest = line.strip().partition(' ')
        rest = rest.strip()
        f = rest.split()
        if line[0].isspace():
            if find is not None:
                if word not in ('say', 'again'):
                    bad(f'unknown line {raw.strip()!r}')
                find[word] = message(rest, word == 'say' and find['by'] or max(MEMBERS, key=len))
            elif remarks is not None:
                who = word.upper()
                if who not in MEMBERS and who != 'ALL' or who in remarks['lines']:
                    bad(f'{word}: a line each for {", ".join(MEMBERS)}, or ALL')
                remarks['lines'][who] = message(rest, max(MEMBERS, key=len) if who == 'ALL' else who)
            elif told is not None:
                if word != 'say':
                    bad(f'unknown line {raw.strip()!r}')
                told['say'] = message(rest)
            elif scene is not None:
                if word == 'say':
                    scene['say'] = message(rest)
                elif word == 'person':
                    m = re.fullmatch(r'(\S) (\d+) (\d+)(?: after (.+))?', rest)
                    c = next((c for c in p['cast'] if m and c['letter'] == m[1]), None)
                    if not c:
                        bad(f'person {m[1]}: not in the cast' if m else 'person <cast letter> X Y [after WORD or flag FLAG]')
                    if c['tiles']:
                        bad(f"{c['name']} is drawn on the map: use tile")
                    if m[1] in [w['letter'] for w in scene['people']]:
                        bad(f"{c['name']} is in this scene twice")
                    scene['people'].append({'letter': m[1], 'name': c['name'], 'at': (int(m[2]), int(m[3])), 'line': n,
                                            'after': make_dialogue.parse_needs(f'{path}, line {n}', m[4], 1) if m[4] else []})
                elif word == 'tile':
                    m = re.fullmatch(r'(?:([A-Z]+) )?(\d+) (\d+) (\S+)', rest)
                    if not m:
                        bad('tile [ROOM] X Y TILE')
                    scene['tiles'].append({'room': m[1], 'x': int(m[2]), 'y': int(m[3]), 'tile': tile(m[4]), 'line': n})
                    if len(scene['tiles']) > MAX_SCENE_CELLS:
                        bad(f'more than {MAX_SCENE_CELLS} tiles in a scene')
                else:
                    bad(f'unknown line {raw.strip()!r}')
            elif spot is None:
                bad(f'indented line outside a way, scene, hear, use, find, look or kind: {raw.strip()!r}')
            elif word in ('say', 'again', 'else'):
                if word == 'else' and not spot['needs']:
                    bad('else is for a use with needs')
                spot[word] = message(rest)
            elif word in ('learn', 'set') and len(f) == 1:
                spot[word] = f[0]
            elif word == 'open' and len(f) == 1:
                spot['open'] = tile(f[0])
            elif word == 'become' and len(f) == 1:
                if spot['how'] == 'person' or len(spot['what']) > 2:
                    bad('become works on one or two tiles')
                spot['become'] = tile(f[0])
            else:
                bad(f'unknown line {raw.strip()!r}')
            continue
        spot = find = remarks = told = scene = None
        if word == 'title':
            if not 1 <= len(rest) <= TITLE_W:
                bad(f'title {rest!r}: 1 to {TITLE_W} characters')
            p['title'] = message(rest)
        elif word == 'arrive':
            p[word] = message(rest)
        elif word == 'room':
            m = re.fullmatch(r'([A-Z]+) (.+)', rest)
            if not m or m[1] in [r['key'] for r in p['rooms']] or len(m[2]) > ROOM_NAME_W:
                bad(f'room KEY NAME, a key of its own in capitals and a name of at most {ROOM_NAME_W} characters')
            p['rooms'].append({'key': m[1], 'name': message(m[2]), 'line': n})
            if len(p['rooms']) > MAX_ROOMS:
                bad(f'more than {MAX_ROOMS} rooms')
        elif word == 'way':
            m = re.fullmatch(r'(?:([A-Z]+) )?(\d+) (\d+) to (?:([A-Z]+) )?(\d+) (\d+)', rest)
            if not m:
                bad('way [ROOM] X Y to [ROOM] X Y')
            told = {'from': (m[1], int(m[2]), int(m[3])), 'to': (m[4], int(m[5]), int(m[6])), 'say': None, 'line': n}
            p['ways'].append(told)
            if len(p['ways']) > MAX_WAYS:
                bad(f'more than {MAX_WAYS} ways')
        elif word == 'map':
            p['map'] = rest
        elif word == 'known':
            p['known'] += f
        elif word in MAP_LINES:
            p['map_lines'].append(line)
        elif word == 'cast':
            name, args = _until(f[1:], ('colour', 'shape', 'tiles', 'portrait'))
            c = {'letter': f[0] if f else '', 'name': ' '.join(name), 'colour': None, 'shape': 'adult', 'tiles': [],
                 'portrait': None, 'line': n}
            if not re.fullmatch('[a-z]', c['letter']) or c['letter'] in letters() or not name:
                bad('cast needs a letter of its own and a name')
            message(c['name'])
            while args:
                key = args[0]
                val, args = _until(args[1:], ('colour', 'shape', 'tiles', 'portrait'))
                if key == 'colour' and len(val) == 1 and val[0].isdigit() and int(val[0]) < 16:
                    c['colour'] = int(val[0])
                elif key == 'shape' and val in (['adult'], ['kid']):
                    c['shape'] = val[0]
                elif key == 'tiles' and 1 <= len(val) <= 2:
                    c['tiles'] = [tile(t) for t in val]
                elif key == 'portrait' and len(val) == 1:
                    c['portrait'] = val[0]
                else:
                    bad(f'{key} {" ".join(val)}?')
            if (c['colour'] is None) == (not c['tiles']):
                bad('a cast member has either a colour or tiles')
            p['cast'].append(c)
            if len(p['cast']) > MAX_CAST:
                bad(f'more than {MAX_CAST} cast members')
        elif word == 'use':
            once = f[-1:] == ['once']
            f = f[:-1] if once else f
            f, needs = _until(f, ('needs',))
            if len(f) < 3 or f[0] not in [*MEMBERS, 'ANY'] or f[1] not in HOWS:
                bad(f'use {"|".join(MEMBERS)}|ANY {"|".join(HOWS)} ...')
            if f[1] == 'person' and (len(f) != 3 or f[2] not in letters()):
                bad(f'person {" ".join(f[2:])}: not in the cast')
            if f[1] != 'person':
                for t in f[2:]:
                    tile(t)
                if len(f) > 5:
                    bad('at most three tiles')
            spot = {'member': f[0], 'how': f[1], 'what': f[2:], 'needs': [], 'once': once, 'line': n, 'learn': None,
                    'set': None, 'open': None, 'become': None, 'say': None, 'again': None, 'else': None}
            if needs:
                spot['needs'] = make_dialogue.parse_needs(f'{path}, line {n}', ' '.join(needs[1:]))
            p['spots'].append(spot)
            if len(p['spots']) > MAX_SPOTS:
                bad(f'more than {MAX_SPOTS} spots')
        elif word == 'find':
            m = re.fullmatch(r'([A-Z]+)(?: in ([A-Z]+))? at (\d+) (\d+)(?: by ([A-Z]+))?', rest)
            if not m or m[5] and m[5] not in MEMBERS:
                bad(f'find WORD [in ROOM] at X Y by {"|".join(MEMBERS)}')
            find = {'word': m[1], 'room': m[2], 'x': int(m[3]), 'y': int(m[4]), 'by': m[5], 'say': None, 'again': None, 'line': n}
            p['finds'].append(find)
            if len(p['finds']) > MAX_FINDS:
                bad(f'more than {MAX_FINDS} finds')
        elif word == 'look':
            m = re.fullmatch(r'(?:in ([A-Z]+) )?at (\d+) (\d+)', rest)
            if not m:
                bad('look [in ROOM] at X Y')
            remarks = {'room': m[1], 'x': int(m[2]), 'y': int(m[3]), 'lines': {}, 'line': n}
            p['looks'].append(remarks)
            if len(p['looks']) > MAX_LOOKS:
                bad(f'more than {MAX_LOOKS} looks')
        elif word == 'kind':
            names = [t for k in f for t in ([d for d in tiles if d.startswith('DOME_')] if k == 'DOME' else [tile(k)])]
            twice = [t for t in names if names.count(t) > 1 or any(t in k['tiles'] for k in p['kinds'])]
            if not names or twice:
                bad(f'kind {" ".join(f)}: ' + (f'{twice[0]} has a kind already' if twice else 'which tiles?'))
            remarks = {'tiles': names, 'lines': {}, 'line': n}
            p['kinds'].append(remarks)
        elif word == 'hear':
            m = re.fullmatch(r'(?:in ([A-Z]+) )?(\d+) (\d+) (\d+) (\d+)(?: after (.+?))?(?: until (.+?))?( once)?', rest)
            if not m or int(m[2]) > int(m[4]) or int(m[3]) > int(m[5]):
                bad('hear [in ROOM] X0 Y0 X1 Y1 [after WORD [WORD] or flag FLAG] [until WORD or flag FLAG] [once]')
            told = {'room': m[1], 'rect': [int(v) for v in m.groups()[1:5]], 'say': None, 'line': n,
                    'after': make_dialogue.parse_needs(f'{path}, line {n}', m[6], make_dialogue.MAX_AFTER) if m[6] else [],
                    'until': make_dialogue.parse_needs(f'{path}, line {n}', m[7]) if m[7] else [], 'once': bool(m[8])}
            if len(told['until']) > 1:
                bad('until takes one word or flag')
            p['hears'].append(told)
            if len(p['hears']) > MAX_HEARS:
                bad(f'more than {MAX_HEARS} sounds')
        elif word == 'scene':
            m = re.fullmatch(r'after (flag [A-Z]+)', rest)
            if not m:
                bad('scene after flag FLAG')
            scene = {'after': m[1], 'say': None, 'people': [], 'tiles': [], 'line': n}
            p['scenes'].append(scene)
            if len(p['scenes']) > MAX_SCENES:
                bad(f'more than {MAX_SCENES} scenes')
        elif word == 'ending':
            m = re.fullmatch(r'(\d+) (\d+)', rest)
            if not m or p['ending']:
                bad('once: ending X Y, the cell in the town where the squad stands afterwards')
            p['ending'] = {'at': (int(m[1]), int(m[2])), 'line': n}
        else:
            bad(f'unknown line {raw!r}')
    for k in ('title', 'arrive'):
        if p[k] is None:
            raise ValueError(f'{path}: no {k}')
    for s in p['spots']:
        if s['say'] is None:
            raise ValueError(f"{path}, line {s['line']}: this use has no say")
    for kind in ('way', 'hear', 'scene'):
        for w in p[kind + 's']:
            n = w['line']
            if w['say'] is None:
                bad(f'this {kind} has no say')
    for x in p['finds']:
        n = x['line']
        if x['say'] is None:
            bad('this find has no say')
        x['again'] = x['again'] or message(x['say'], max(MEMBERS, key=len))      # (anyone can say it)
    for r in [*p['looks'], *p['kinds']]:
        n, every = r['line'], r['lines'].pop('ALL', None)
        r['lines'] = {m: r['lines'].get(m, every) for m in MEMBERS}
        left = [m for m, text in r['lines'].items() if text is None]
        if left:
            bad(f'nothing for {" ".join(left)} to say (ALL is for everyone else)')
    if len(p['looks']) + len(p['kinds']) > MAX_SETS or sum(len(k['tiles']) for k in p['kinds']) > MAX_KINDTILES:
        raise ValueError(f'{path}: at most {MAX_SETS} looks and kinds together, and {MAX_KINDTILES} tiles in all kinds')
    return p


def rows_of(room):
    """Where the rows of a room (0: the town) start in a location's grid: the town, then its rooms."""
    return make_map.H + (room - 1) * make_map.ROOM_H if room else 0


def room_at(row):
    """The room a row of that grid is in."""
    return (row - make_map.H) // make_map.ROOM_H + 1 if row >= make_map.H else 0


def _number_rooms(p, bad):
    """Rooms by number instead of key everywhere, and every cell inside its room."""
    numbers = {None: 0, **{r['key']: i for i, r in enumerate(p['rooms'], 1)}}

    def number(line, key, *cells):
        if key not in numbers:
            bad(line, f'there is no room {key}')
        for x, y in cells:
            if not (x < (make_map.ROOM_W if key else make_map.W) and y < (make_map.ROOM_H if key else make_map.H)):
                bad(line, f'{x} {y} is off the map')
        return numbers[key]
    for w in p['ways']:
        for k in ('from', 'to'):
            w[k] = (number(w['line'], w[k][0], w[k][1:]), *w[k][1:])
    for x in [*p['finds'], *p['looks']]:
        x['room'] = number(x['line'], x['room'], (x['x'], x['y']))
    for s in p['scenes']:
        for who in s['people']:
            number(who['line'], None, who['at'])
        for x in s['tiles']:
            x['room'] = number(x['line'], x['room'], (x['x'], x['y']))
    for h in p['hears']:
        h['room'] = number(h['line'], h['room'], h['rect'][:2], h['rect'][2:])


def _check_ways(p, grid, names, bad):
    """No way that leads into something or straight on."""
    m = p['map']

    def code(at):
        return grid[(rows_of(at[0]) + at[2]) * make_map.W + at[1]]
    opened = {(x, y) for s in p['spots'] for x, y, c in s['cells'] if c < make_tiles.BLOCK_BASE}
    starts = [w['from'] for w in p['ways']]
    for w in p['ways']:
        room, x, y = w['from']
        if starts.count(w['from']) > 1:
            bad(w['line'], f'two ways start at {x} {y}')
        if code(w['from']) >= make_tiles.BLOCK_BASE and (x, rows_of(room) + y) not in opened:
            bad(w['line'], f"{names[code(w['from'])]} at {x} {y} never opens")
        if not room and [x, y] == m['start']:
            bad(w['line'], 'the squad starts there')
        room, x, y = w['to']
        if w['to'] in starts:
            bad(w['line'], f'{x} {y}, where it leads, is a way too')
        if code(w['to']) >= make_tiles.BLOCK_BASE:
            bad(w['line'], f'nobody can stand at {x} {y}')
        if not room:
            if [x, y] in m['hot']:
                bad(w['line'], f'{x} {y} is a hot spot')
            for who in m['people']:
                box = who['box'] or (who['x'], who['y'], who['x'], who['y'])
                if box[0] <= x <= box[2] and box[1] <= y <= box[3]:
                    bad(w['line'], f"{x} {y} is where {who['name']} is")
        for e in m['exits']:
            if any(not r and e['rect'][0] <= x <= e['rect'][2] and e['rect'][1] <= y <= e['rect'][3] for r, x, y in (w['from'], w['to'])):
                bad(w['line'], 'there is an exit at that cell')


def scene_grid(p, scene, grid):
    """This grid (a location's town and rooms) as a scene changes it."""
    grid = bytearray(grid)
    for x in scene['tiles'] if scene else ():
        grid[(rows_of(x['room']) + x['y']) * make_map.W + x['x']] = p['tiles'][x['tile']]
    return grid


def _check_scenes(p, grid, bad):
    """In every scene people stand where somebody can stand, each in a cell of their own, and no doorway is shut."""
    m = p['map']
    said = {t['set'] for who in p['people'].values() for t in who['topics'].values()} | {p['face'] and p['face']['until']}
    ways = {k: {w[k] for w in p['ways']} for k in ('from', 'to')}
    exits = {(0, x, y) for e in m['exits'] for x in range(e['rect'][0], e['rect'][2] + 1) for y in range(e['rect'][1], e['rect'][3] + 1)}
    for s in p['scenes']:
        if s['after'][5:] not in said:
            bad(s['line'], f"{s['after']} is not set in a conversation, and a scene begins when one is left")
        for x in s['tiles']:
            if p['tiles'][x['tile']] >= make_tiles.BLOCK_BASE and (x['room'], x['x'], x['y']) in ways['from'] | ways['to'] | exits:
                bad(x['line'], f"{x['x']} {x['y']} is a way or an exit, or where one leads")
        there = scene_grid(p, s, grid)
        placed = {w['letter']: w for w in s['people']}
        cells = {}                      # where everybody may be in this scene
        for w in m['people']:
            x0, y0, x1, y1 = w['box'] or (w['x'], w['y'], w['x'], w['y'])
            new = placed.get(w['letter'])
            cells[w['name']] = ({new['at']} if new else set()) | (set() if new and not new['after'] else
                                {(x, y) for x in range(x0, x1 + 1) for y in range(y0, y1 + 1)})
        for w in s['people']:
            x, y = w['at']
            if w['name'] not in cells:
                bad(w['line'], f"{w['name']} is nowhere on the map")
            if there[y * make_map.W + x] >= make_tiles.BLOCK_BASE:
                bad(w['line'], f'nobody can stand at {x} {y}')
            if [x, y] in [list(h) for h in m['hot']]:
                bad(w['line'], f'{x} {y} is a hot spot')
            if (0, x, y) in ways['from'] | ways['to'] | exits:
                bad(w['line'], f'{x} {y} is a way or an exit, or where one leads')
            for name, at in cells.items():
                if name != w['name'] and (x, y) in at:
                    bad(w['line'], f'{x} {y} is where {name} is')


def _check_ending(p, grid, bad):
    """After the ending the squad stands somewhere in the town, in a scene that begins with the confession."""
    (x, y), line, after = p['ending']['at'], p['ending']['line'], f"flag {p['face']['until']}"
    scene = next((s for s in p['scenes'] if s['after'] == after), None)
    if not scene:
        bad(line, f'an ending needs a scene after {after}: its line is what the squad reads then')
    if not (x < make_map.W and y < make_map.H) or scene_grid(p, scene, grid)[y * make_map.W + x] >= make_tiles.BLOCK_BASE or \
            [x, y] in [list(h) for h in p['map']['hot']]:
        bad(line, f'nobody can stand at {x} {y}')
    placed = {w['letter']: w for w in scene['people']}
    for w in p['map']['people']:
        x0, y0, x1, y1 = w['box'] or (w['x'], w['y'], w['x'], w['y'])
        new = placed.get(w['letter'])
        if new and new['at'] == (x, y) or not (new and not new['after']) and x0 <= x <= x1 and y0 <= y <= y1:
            bad(line, f"{x} {y} is where {w['name']} is")
    if any((0, x, y) == w['from'] for w in p['ways']) or any(e['rect'][0] <= x <= e['rect'][2] and e['rect'][1] <= y <= e['rect'][3] for e in p['map']['exits']):
        bad(line, f'{x} {y} is a way or an exit')


def hidden(who, known=(), end_flag=None):
    """Answers that another version of the topic would hide for good: a version has to teach the words and set
    the flags of the topics behind it. Not counted: versions after end_flag, words in known, and what a
    version itself waits for (it is there already). A version that is harder to open than the topic behind it
    gives nothing for certain."""
    out = []

    def gives(t):
        return {*t['reveals'], *(t['aside'] or {'reveals': []})['reveals'], *([f"flag {t['set']}"] if t['set'] else [])}
    for i, name in enumerate(who['order']):
        v = who['topics'][name]
        if not v['after'] or v['after'] == [f'flag {end_flag}']:
            continue
        there = set(known) | (set(v['after']) if len(v['after']) == 1 else set())
        for other in who['order'][i + 1:]:
            t = who['topics'][other]
            opens = not v['needs'] or t['needs'] and set(t['needs']) <= set(v['needs'])
            if any(make_dialogue.matches(a, b) for a in v['keys'] for b in t['keys']):
                out += [f"{who['name']}, topic {name}: hides {x}, which topic {other} gives" for x in sorted(gives(t) - there - (gives(v) if opens else set()))]
    return out


def load(name, root=NL, extra_meta=()):
    """Read and check one location. The result has the place file's parts plus: people (dialogue by cast
    letter), keywords (index = word id, '' = unused shared id), known_ids, flags, map (make_map.convert), the rooms'
    data (make_map.room), the grid (the town's rows, then each room's: rows_of) and each spot's cells in it
    [(x, y, tile code)]."""
    root = Path(root)
    tiles = make_tiles.main()
    codes = {k: v for k, v in tiles.items() if not k.startswith('_')}
    path = root / 'places' / f'{name}.txt'
    p = _parse(path, codes)
    p['name'] = name
    for r in p['rooms']:
        r['data'] = make_map.room(p['map'] or name, r['key'], root)
    m = p['map'] = make_map.convert(p['map'] or name, p['cast'], [*p['map_lines'], *extra_meta], root)
    letters = [c['letter'] for c in p['cast']]

    def bad(line, msg):
        raise ValueError(f'{path}, line {line}: {msg}')
    _number_rooms(p, bad)

    # what people say
    talk = root / 'dialogue' / name
    said = {}
    for f in sorted(talk.glob('*.txt')) if talk.is_dir() else ():
        if f.name not in ('ending.txt', 'confront.txt'):
            who = make_dialogue.parse(f)
            if who['letter'] not in letters:
                raise ValueError(f"{f}: person {who['letter']} is not in the cast of {path}")
            said[who['letter']] = who
    p['people'] = {c: said[c] for c in letters if c in said}
    for c in p['cast']:
        if c['letter'] in said and not c['portrait']:
            bad(c['line'], f"{c['name']} talks, so there has to be a portrait")

    # ... and one of them confronted (dialogue/README.md)
    face = p['face'] = None
    if (talk / 'confront.txt').exists():
        face = p['face'] = make_dialogue.parse_confront(talk / 'confront.txt', {c['name'].split()[-1]: c['name'].split()[-1] for c in p['cast']})
        if face['letter'] not in said:
            raise ValueError(f"{talk}/confront.txt: person {face['letter']} has no file of their own")

    # words and flags
    shared, at_start = shared_words(root)
    words = shared + [''] * (SHARED_N - len(shared))
    reveals = [w for who in p['people'].values() for t in who['order'] for w in who['topics'][t]['reveals']]
    asides = [(who, t, w) for who in p['people'].values() for t in who['order'] if who['topics'][t]['aside']
              for w in who['topics'][t]['aside']['reveals']]
    reveals += [w for _, _, w in asides]
    learned = [s['learn'] for s in p['spots'] if s['learn']]
    found = [x['word'] for x in p['finds']]
    for w in [*p['known'], *reveals, *learned, *found]:
        if w not in words:
            words.append(w)
    if len(words) - SHARED_N > MAX_LOCAL:
        raise ValueError(f'{path}: {len(words) - SHARED_N} words of its own, at most {MAX_LOCAL}')
    p['keywords'] = words
    p['known_ids'] = [words.index(w) for w in at_start + p['known']]
    if len(p['known_ids']) > MAX_KNOWN:
        raise ValueError(f'{path}: {len(p["known_ids"])} words known on arrival, at most {MAX_KNOWN}')
    p['flags'] = list(dict.fromkeys([*(s['set'] for s in p['spots'] if s['set']),
                                     *(t['set'] for who in p['people'].values() for t in who['topics'].values() if t['set'])]))
    def bad_face(msg):
        raise ValueError(f'dialogue/{name}/confront.txt: {msg}')
    if face:
        if face['until'] in p['flags']:
            bad_face(f"flag {face['until']} is for the confession to set, and something else does")
        for who, t, w in asides:
            if any(w in d['by'] for d in face['denials']):
                bad_face(f"{w} answers a denial, so nobody in the squad can just say it ({who['name']}, topic {t})")
        p['flags'].append(face['until'])
    n = len(p['flags'])             # after them everything that is done or heard once has one of its own
    for x in [*p['spots'], *p['hears']]:
        x['flag'] = n if x.get('once') or x in p['spots'] else None
        n += x['flag'] is not None
    if face:                        # ... begun, then one per denial
        face['done'] = n
        n += 1 + len(face['denials'])
    if n > MAX_FLAGS:
        raise ValueError(f"{path}: {n} flags, at most {MAX_FLAGS} (one per spot, per 'once', per set and per denial)")

    # a find's word: only from there, not to be mistaken for another word, and in the line that gives it
    for x in p['finds']:
        if (at_start + p['known'] + reveals + learned + found).count(x['word']) > 1:
            bad(x['line'], f"{x['word']} is found, said or known somewhere else too")
        near = [w for w in words if w and w != x['word'] and make_dialogue.matches(w, x['word'])]
        if near:
            bad(x['line'], f"{x['word']} and {near[0]} start with the same 4 letters")
    for word, x in [*((x['word'], x) for x in p['finds']), *((s['learn'], s) for s in p['spots'] if s['learn'])]:
        if not re.search(rf'\b{word}\b', x['say'].upper()):
            bad(x['line'], f'the line has to have {word} in it: it lights up for the player')

    def needs_ok(needs, bad_need):
        for need in needs:
            if need.startswith('flag '):
                if need[5:] not in p['flags']:
                    bad_need(f'needs {need}: nothing sets it')
            elif need not in words:
                bad_need(f'needs {need}, a word nobody can find')
    for h in p['hears']:
        needs_ok(h['after'] + h['until'], lambda msg, h=h: bad(h['line'], msg))
    if face:
        needs_ok([f"flag {face['after']}", *(x for d in face['denials'] for x in d['by']),
                  *(x for d in face['denials'] for r in d['replies'] for x in r['after']),
                  *(x for t in face['topics'].values() for x in t['after']), *(x for after, _ in face['greets'] for x in after)], bad_face)
    for s in p['scenes']:
        needs_ok([s['after']], lambda msg, s=s: bad(s['line'], msg))
        for w in s['people']:
            needs_ok(w['after'], lambda msg, w=w: bad(w['line'], msg))
    for s in p['spots']:
        needs_ok(s['needs'], lambda msg, s=s: bad(s['line'], msg))
    for who in p['people'].values():
        for t in who['order']:
            def bad_need(msg, who=who, t=t):
                raise ValueError(f"dialogue/{name}, {who['name']}, topic {t}: {msg}")
            needs_ok(who['topics'][t]['needs'] + who['topics'][t]['after'], bad_need)
        for needs, _ in who['greets']:
            def bad_greeting(msg, who=who):
                raise ValueError(f"dialogue/{name}, {who['name']}, greeting: {msg}")
            needs_ok(needs, bad_greeting)
        for lost in hidden(who, at_start + p['known'], face and face['until']):
            raise ValueError(f'dialogue/{name}, {lost}')

    # where finds and looks are: something to be seen, with room for the squad beside or on it
    grid = p['grid'] = m['data'] + b''.join(r['data'] for r in p['rooms'])
    names = {v: k for k, v in codes.items()}
    through = {(x, rows_of(r) + y) for r, x, y in (w['from'] for w in p['ways'])}      # no standing in a doorway or exit
    through |= {(x, y) for e in m['exits'] for x in range(e['rect'][0], e['rect'][2] + 1) for y in range(e['rect'][1], e['rect'][3] + 1)}
    for x in [*p['finds'], *p['looks']]:
        cx, cy = x['x'], rows_of(x['room']) + x['y']
        if names[grid[cy * make_map.W + cx]].startswith(PLAIN):
            bad(x['line'], f"{cx} {x['y']} is plain ground: nothing to see there")
        if not any(0 <= a < make_map.W and 0 <= b < len(grid) // make_map.W and room_at(b) == x['room'] and grid[b * make_map.W + a] < make_tiles.BLOCK_BASE and
                   [a, b] not in m['hot'] and (a, b) not in through for a, b in ((cx, cy), (cx, cy - 1), (cx, cy + 1), (cx - 1, cy), (cx + 1, cy))):
            bad(x['line'], f"nobody can stand on or beside {cx} {x['y']}")

    # map changes
    for s in p['spots']:
        s['cells'] = []
        for i, code in enumerate(grid):
            x, y = i % make_map.W, i // make_map.W
            if s['open'] and code == codes[s['open']]:
                under = grid[i + make_map.W] if i + make_map.W < len(grid) else 255
                if under >= make_tiles.BLOCK_BASE:
                    bad(s['line'], f"{s['open']} at {x},{y} has nothing passable below it")
                s['cells'].append((x, y, under))
            if s['become'] and code in [codes[t] for t in s['what']]:
                s['cells'].append((x, y, codes[s['become']]))
        for x, y, code in s['cells']:
            room = room_at(y)
            if room and code < make_tiles.BLOCK_BASE and not 2 <= y - rows_of(room) <= 15:
                bad(s['line'], f"opens {x} {y - rows_of(room)} in {p['rooms'][room - 1]['key']}: the squad can only be in rows 2 to 15 of a room")
        if (s['open'] or s['become']) and not s['cells']:
            bad(s['line'], 'nothing on the map to change')
        where = ['the town' if not r else p['rooms'][r - 1]['key'] for r in sorted({room_at(y) for _, y, _ in s['cells']})]
        if len(where) > 1:
            bad(s['line'], f"changes {' and '.join(where)}: only one of them")
        s['room'] = room_at(s['cells'][0][1]) if s['cells'] else 0
        if len(s['cells']) > MAX_CELLS:
            bad(s['line'], f"changes {len(s['cells'])} cells of the map, at most {MAX_CELLS}")
        if s['become'] and s['become'] not in s['what']:
            s['what'].append(s['become'])       # still the same spot once it is done
    _check_ways(p, grid, names, bad)
    p['tiles'] = codes

    e = p['ending']
    if e:
        if not face:
            bad(e['line'], f'an ending needs a confession: dialogue/{name}/confront.txt')
        e['text'] = make_dialogue.parse_ending(talk / 'ending.txt')

        def bad_end(msg):
            raise ValueError(f'dialogue/{name}/ending.txt: {msg}')
        needs_ok([x for part in e['text'] for x in part['after']], bad_end)
    _check_scenes(p, grid, bad)
    if e:
        _check_ending(p, grid, bad)
    return p


def check_exits(places):
    """Every exit of these locations (a list of load() results) leads to a cell of one of them where the squad
    can stand: open ground, no radiation, nobody's place, and neither an exit nor a way itself."""
    by_name = {p['name']: p for p in places}
    for p in places:
        for e in p['map']['exits']:
            x, y = e['to']
            where = f"{p['name']}: exit {' '.join(map(str, e['rect']))} to {e['place']} {x} {y}"
            if e['place'] not in by_name:
                raise ValueError(f"{where}: {e['place']} is not in places/list.txt")
            m = by_name[e['place']]['map']
            if not (0 <= x < make_map.W and 0 <= y < make_map.H and m['data'][y * make_map.W + x] < make_tiles.BLOCK_BASE):
                raise ValueError(f'{where}: nobody can stand there')
            if [x, y] in [list(h) for h in m['hot']]:
                raise ValueError(f'{where}: a hot spot')
            if any((w['x'], w['y']) == (x, y) for w in m['people']):
                raise ValueError(f'{where}: somebody stands there')
            if any(r[0] <= x <= r[2] and r[1] <= y <= r[3] for r in (o['rect'] for o in m['exits'])):
                raise ValueError(f'{where}: that is an exit too')
            if any(w['from'] == (0, x, y) for w in by_name[e['place']]['ways']):
                raise ValueError(f'{where}: that is a way into a room')


def _place_asm(p, packed):
    """The location file as assembly: 'PLACE_NO' is the place number (acme -D); packed are the files with the
    town's map and the rooms'."""
    a = ['; generated by tools/make_place.py - do not edit', '!source "hw.inc"', '!source "gen/tiles.inc"',
         '!source "locfmt.inc"']
    data = ['* = loc_data']
    m, codes = p['map'], p['tiles']

    def put(label, *vals, word=False):
        if vals:
            a.append(f'* = {label}\n        {"!word" if word else "!byte"} ' + ', '.join(str(v) for v in vals))

    def text(label, codes, end=(0,)):
        data.append(f'{label} !byte ' + ', '.join(str(c) for c in [*codes, *end]))
        return label
    scr = make_dialogue.upper_scr

    def row(room, y):               # in memory every room is right below the town
        return y + (make_map.H if room else 0)

    put('loc_magic', "'N'", "'L'", 'LOC_VERSION', 'PLACE_NO')
    put('loc_words', 't_words', word=True)
    put('loc_word_n', len(p['keywords']) - SHARED_N)
    put('loc_title_len', len(p['title']), *scr(p['title']))
    put('loc_arrive', text('t_arrive', scr(p['arrive'])), word=True)
    put('loc_known_n', len(p['known_ids']), *p['known_ids'])
    put('map_start_x', *m['start'])

    def names(prefix, table, texts, end=(0,)):
        labels = [text(f'{prefix}{i}', scr(t), end) for i, t in enumerate(texts)]
        put(f'{table}_lo', *(f'<{lb}' for lb in labels))
        put(f'{table}_hi', *(f'>{lb}' for lb in labels))
    for i, f in enumerate(packed):
        data.append(f't_map{i} !binary "{f}"')
    put('loc_map', 't_map0', word=True)
    rooms, ways = p['rooms'], p['ways']
    put('room_n', len(rooms))
    put('room_map_lo', *(f'<t_map{i}' for i in range(1, len(rooms) + 1)))
    put('room_map_hi', *(f'>t_map{i}' for i in range(1, len(rooms) + 1)))
    names('t_room', 'room_name', [r['name'].ljust(14) for r in rooms], ())
    put('way_n', len(ways))
    for table, k, i in (('way_from', 'from', 0), ('way_x', 'from', 1), ('way_y', 'from', 2),
                        ('way_to', 'to', 0), ('way_tx', 'to', 1), ('way_ty', 'to', 2)):
        put(table, *(row(w[k][0], w[k][2]) if i == 2 else w[k][i] for w in ways))
    names('t_way', 'way_say', [w['say'] for w in ways])
    rects = [r['rect'] or [0, 0, make_map.W - 1, make_map.H - 1] for r in m['places']]
    put('place_last', len(rects) - 1)
    for i, k in enumerate(('x0', 'y0', 'x1', 'y1')):
        put(f'place_{k}', *(r[i] for r in rects))
    names('t_area', 'place_name', [r['name'].ljust(14) for r in m['places']], ())

    who = m['people']
    letters = [c['letter'] for c in p['cast']]
    put('people_n', len(who))
    put('people_x0', *(w['x'] for w in who))
    put('people_y0', *(w['y'] for w in who))
    put('people_col', *(w['colour'] for w in who))
    put('people_ptr', *({'adult': 'SPR_ADULT_PTR', 'kid': 'SPR_KID_PTR'}[w['shape']] for w in who))
    put('people_cast', *(letters.index(w['letter']) for w in who))
    for i, k in enumerate(('bx0', 'by0', 'bx1', 'by1')):
        put(f'people_{k}', *(w['box'][i] if w['box'] else 255 if i == 0 else 0 for w in who))

    put('cast_n', len(letters))
    put('cast_letter', *(ord(c.upper()) for c in letters))
    put('cast_talk', *(int(c in p['people']) for c in letters))
    for i in (0, 1):
        put(f'cast_tile{i}', *(codes[c['tiles'][min(i, len(c['tiles']) - 1)]] if c['tiles'] else 0 for c in p['cast']))
    names('t_cast', 'cast_name', [c['name'] for c in p['cast']])

    put('exit_n', len(m['exits']))
    for i, k in enumerate(('x0', 'y0', 'x1', 'y1')):
        put(f'exit_{k}', *(e['rect'][i] for e in m['exits']))
    put('exit_place', *(f'TO_{e["place"]}' for e in m['exits']))
    put('exit_ax', *(e['to'][0] for e in m['exits']))
    put('exit_ay', *(e['to'][1] for e in m['exits']))

    spots = p['spots']
    none = make_dialogue.NEED_NONE
    put('spot_n', len(spots))
    put('spot_member', *(MEMBERS.index(s['member']) if s['member'] != 'ANY' else none for s in spots))
    put('spot_room', *(s['room'] for s in spots))
    put('spot_how', *(HOWS.index(s['how']) for s in spots))
    for s in spots:
        s['codes'] = [letters.index(s['what'][0])] if s['how'] == 'person' else [codes[t] for t in s['what']]
        s['need_codes'] = [make_dialogue.need_code(x, p['keywords'], p['flags']) for x in s['needs']]
    for i in range(3):
        put(f'spot_what{i}', *((s['codes'] + [none] * 3)[i] for s in spots))
        put(f'spot_need{i}', *((s['need_codes'] + [none] * 3)[i] for s in spots))
    put('spot_once', *(int(s['once']) for s in spots))
    put('spot_done', *(s['flag'] for s in spots))
    put('spot_learn', *(p['keywords'].index(s['learn']) if s['learn'] else none for s in spots))
    put('spot_set', *(p['flags'].index(s['set']) if s['set'] else none for s in spots))
    for key, table in (('cells', 'spot_cells'), ('say', 'spot_say'), ('again', 'spot_again'), ('else', 'spot_else')):
        labels = []
        for i, s in enumerate(spots):
            if key == 'cells':
                labels.append(text(f't_cells{i}', [v for x, y, c in s['cells'] for v in (x, row(s['room'], y - rows_of(s['room'])), c)], (255,)))
            elif key == 'else' and not s['else']:
                labels.append('0')
            else:
                labels.append(text(f't_{key}{i}', scr(s[key] or s['say'])))
        put(f'{table}_lo', *(f'<{lb}' for lb in labels))
        put(f'{table}_hi', *(f'>{lb}' for lb in labels))

    finds = p['finds']
    put('find_n', len(finds))
    put('find_room', *(x['room'] for x in finds))
    put('find_x', *(x['x'] for x in finds))
    put('find_y', *(row(x['room'], x['y']) for x in finds))
    put('find_by', *(MEMBERS.index(x['by']) if x['by'] else none for x in finds))
    put('find_word', *(p['keywords'].index(x['word']) for x in finds))
    names('t_find', 'find_say', [x['say'] for x in finds])
    names('t_refind', 'find_again', [x['again'] for x in finds])
    put('look_n', len(p['looks']))
    put('look_room', *(x['room'] for x in p['looks']))
    put('look_x', *(x['x'] for x in p['looks']))
    put('look_y', *(row(x['room'], x['y']) for x in p['looks']))
    put('look_set', *range(len(p['looks'])))
    kinds = [(codes[t], i) for i, k in enumerate(p['kinds'], len(p['looks'])) for t in k['tiles']]
    put('kind_n', len(kinds))
    put('kind_tile', *(c for c, _ in kinds))
    put('kind_set', *(i for _, i in kinds))
    names('t_set', 'set_say', [r['lines'][who] for r in [*p['looks'], *p['kinds']] for who in MEMBERS])

    hears = p['hears']
    put('hear_n', len(hears))
    put('hear_room', *(h['room'] for h in hears))
    for i, k in enumerate(('x0', 'y0', 'x1', 'y1')):
        put(f'hear_{k}', *(row(h['room'], h['rect'][i]) if i % 2 else h['rect'][i] for h in hears))
    put('hear_until', *(make_dialogue.need_code(h['until'][0], p['keywords'], p['flags']) if h['until'] else none for h in hears))
    for i in range(2):
        put(f'hear_after{i}', *(([make_dialogue.need_code(x, p['keywords'], p['flags']) for x in h['after']] + [none] * 2)[i] for h in hears))
    put('hear_done', *(none if h['flag'] is None else h['flag'] for h in hears))
    names('t_hear', 'hear_say', [h['say'] for h in hears])

    scenes, n = p['scenes'], MAX_SCENE_PEOPLE
    put('scene_n', len(scenes))
    put('scene_after', *(make_dialogue.need_code(s['after'], p['keywords'], p['flags']) for s in scenes))
    at = [next((w for w in s['people'] if i < len(who) and w['letter'] == who[i]['letter']), None) for s in scenes for i in range(n)]
    put('scene_x', *(w['at'][0] if w else none for w in at))
    put('scene_y', *(w['at'][1] if w else 0 for w in at))
    put('scene_need', *(make_dialogue.need_code(w['after'][0], p['keywords'], p['flags']) if w and w['after'] else none for w in at))
    cells = [text(f't_scene_cells{i}', [v for x in s['tiles'] for v in (x['room'], x['x'], row(x['room'], x['y']), codes[x['tile']])], (255,))
             for i, s in enumerate(scenes)]
    put('scene_cells_lo', *(f'<{lb}' for lb in cells))
    put('scene_cells_hi', *(f'>{lb}' for lb in cells))
    names('t_scene', 'scene_say', [s['say'] for s in scenes])

    face = p['face']
    put('face_cast', *([letters.index(face['letter']), make_dialogue.need_code(f"flag {face['after']}", p['keywords'], p['flags']),
                        p['flags'].index(face['until']), face['done']] if face else [none]))

    e = p['ending']
    if e:
        put('end_x', *e['at'])
        text('t_end', [c for part in e['text'] for c in (
            make_dialogue.need_code(part['after'][0], p['keywords'], p['flags']) if part['after'] else none,
            *(c for ln in part['lines'] for c in scr(ln) + [0]), 255)], (make_dialogue.END_LIST,))
        put('end_text', 't_end', word=True)
    else:
        put('end_x', none)
    data.append('t_words')
    data += ['        !byte ' + ', '.join(str(c) for c in make_dialogue.word_codes(w)) for w in p['keywords'][SHARED_N:]]
    data.append('!if * > LOC_END {\n        !error "this location is too big for memory (LOC_END)"\n}')
    return '\n'.join(a + data) + '\n'


def _ids(p):
    """Constants for the test hooks: word ids, flags, cast indexes and topic indexes."""
    a = ['; generated by tools/make_place.py for test hooks - do not edit']
    a += [f'KW_{w} = {i}' for i, w in enumerate(p['keywords']) if w]
    a += [f'FLAG_{f} = {i}' for i, f in enumerate(p['flags'])]
    a += [f'CAST_{c["letter"].upper()} = {i}' for i, c in enumerate(p['cast'])]
    a += [f'TOPIC_{c.upper()}_{t.replace(" ", "_")} = {i}' for c, who in p['people'].items() for i, t in enumerate(who['order'])]
    return '\n'.join(a) + '\n'


def write_shared(root=NL, gen=NL / 'gen'):
    """gen/shared.inc: the shared words and the constants of the dialogue format."""
    words, _ = shared_words(root)
    a = ['; generated by tools/make_place.py from dialogue/shared.txt - do not edit', f'SHARED_N = {SHARED_N}',
         *make_dialogue.constants(), 'shared_words']
    a += ['        !byte ' + ', '.join(str(c) for c in make_dialogue.word_codes(w))
          for w in words + [''] * (SHARED_N - len(words))]
    genfile.write(Path(gen) / 'shared.inc', '\n'.join(a) + '\n')


def build(name, root=NL, gen=None, extra_meta=()):
    """load() plus its generated files in gen/: the maps (<name>.bin, <name>_<room>.bin and <name>.json for
    the tests, .pak as they go into the file), place_<name>.asm, talk_<name>_<letter>.asm, face_<name>.asm, <name>_ids.inc and shared.inc. Adds 'sizes', the
    bytes of each person's dialogue block, and 'gen'."""
    p = load(name, root, extra_meta)
    gen = Path(gen or NL / 'gen')
    gen.mkdir(parents=True, exist_ok=True)
    m = p['map']
    files = []
    for part, suffix in ((m['data'], ''), *((r['data'], f"_{r['key'].lower()}") for r in p['rooms'])):
        genfile.write(gen / f'{name}{suffix}.bin', part)
        f = gen / f'{name}{suffix}.pak'
        genfile.write(f, make_map.pack(part))
        files.append(f.relative_to(NL) if f.is_relative_to(NL) else f)
    genfile.write(gen / f'{name}.json', json.dumps({k: v for k, v in m.items() if k != 'data'}, indent=1) + '\n')
    genfile.write(gen / f'place_{name}.asm', _place_asm(p, files))
    genfile.write(gen / f'{name}_ids.inc', _ids(p))
    write_shared(root)
    p['sizes'] = {}
    for c, who in p['people'].items():
        block = make_dialogue.block(c, who, p['keywords'], p['flags'])
        p['sizes'][c] = make_dialogue.data_size(block)
        if p['sizes'][c] > make_dialogue.DLG_MAX:
            raise ValueError(f"dialogue/{name}, {who['name']}: {p['sizes'][c]} bytes, at most {make_dialogue.DLG_MAX}")
        genfile.write(gen / f'talk_{name}_{c}.asm', make_dialogue.block_file(block))
    if p['face']:
        block = make_dialogue.block(p['face']['letter'], p['face'], p['keywords'], p['flags'])
        p['face']['size'] = make_dialogue.data_size(block)
        if p['face']['size'] > make_dialogue.DLG_MAX:
            raise ValueError(f"dialogue/{name}/confront.txt: {p['face']['size']} bytes, at most {make_dialogue.DLG_MAX}")
        genfile.write(gen / f'face_{name}.asm', make_dialogue.block_file(block))
    p['gen'] = gen
    return p


if __name__ == '__main__':
    for nm in sys.argv[1:] or place_list():
        r = build(nm)
        print(f"{nm}: {len(r['cast'])} cast, {len(r['spots'])} spots, {len(r['keywords']) - SHARED_N} words of its own")
