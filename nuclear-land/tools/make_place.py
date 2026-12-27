"""places/<name>.txt + maps/<map>.txt + dialogue/<name>/*.txt -> everything the game loads for one location.

places/list.txt names the locations on the disk; a name's line number, from 0, is its place number.
places/<name>.txt (';' starts a comment):

  title CINDERHILL                    for the status line, at most 10 characters
  arrive the squad arrives.           message on arriving (all messages: at most 40 characters)
  descend <text>                      ... on going down to the basement, if the map has one
  climb <text>                        ... and on coming back up
  known REACTOR VOSS                  words the squad knows on arriving, besides the shared ones
  map testmap                         the map, if it isn't maps/<name>.txt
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
  find GAUGE at 7 16 by DIALS         on or beside this cell, U with this leader finds a word (without
    say chalk on the gauge.             'by': any leader); the line has the word in it. 'again' as above.
  look at 52 41                       on or beside this cell, U has the leader say something: a line per
    ROOK locked.                        member, or ALL for everyone without one
    ALL it's a door.
  kind BARREL STALL                   ... beside or on any tile of these kinds (DOME: the whole dome)
    ALL ...
                                      The game puts the speaker's name in front of these lines; name and
                                      line together have 40 columns.
  ending after v CORWIN proofs CARTS BARRELS need 2     leaving v once CORWIN is answered ends the
                                      game: dialogue/<name>/ending.txt, 'good' with 2 of the proofs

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
MAX_KNOWN, MAX_PROOFS = 16, 8
MAX_FINDS, MAX_LOOKS, MAX_KINDTILES, MAX_SETS = 16, 16, 64, 32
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
    p = {'title': None, 'arrive': None, 'descend': None, 'climb': None, 'map': None, 'known': [], 'cast': [],
         'spots': [], 'finds': [], 'looks': [], 'kinds': [], 'ending': None, 'map_lines': []}
    spot = find = remarks = None        # what the indented lines belong to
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
            elif spot is None:
                bad(f'indented line outside a use, find, look or kind: {raw.strip()!r}')
            elif word in ('say', 'again'):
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
        spot = find = remarks = None
        if word == 'title':
            if not 1 <= len(rest) <= TITLE_W:
                bad(f'title {rest!r}: 1 to {TITLE_W} characters')
            p['title'] = message(rest)
        elif word in ('arrive', 'descend', 'climb'):
            p[word] = message(rest)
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
            if len(f) < 3 or f[0] not in MEMBERS or f[1] not in HOWS:
                bad(f'use {"|".join(MEMBERS)} {"|".join(HOWS)} ...')
            if f[1] == 'person' and (len(f) != 3 or f[2] not in letters()):
                bad(f'person {" ".join(f[2:])}: not in the cast')
            if f[1] != 'person':
                for t in f[2:]:
                    tile(t)
                if len(f) > 5:
                    bad('at most three tiles')
            spot = {'member': f[0], 'how': f[1], 'what': f[2:], 'needs': [], 'once': once, 'line': n, 'learn': None,
                    'set': None, 'open': None, 'become': None, 'say': None, 'again': None}
            if needs:
                spot['needs'] = make_dialogue.parse_needs(f'{path}, line {n}', ' '.join(needs[1:]))
            p['spots'].append(spot)
            if len(p['spots']) > MAX_SPOTS:
                bad(f'more than {MAX_SPOTS} spots')
        elif word == 'find':
            m = re.fullmatch(r'([A-Z]+) at (\d+) (\d+)(?: by ([A-Z]+))?', rest)
            if not m or m[4] and m[4] not in MEMBERS:
                bad(f'find WORD at X Y by {"|".join(MEMBERS)}')
            find = {'word': m[1], 'x': int(m[2]), 'y': int(m[3]), 'by': m[4], 'say': None, 'again': None, 'line': n}
            p['finds'].append(find)
            if len(p['finds']) > MAX_FINDS:
                bad(f'more than {MAX_FINDS} finds')
        elif word == 'look':
            m = re.fullmatch(r'at (\d+) (\d+)', rest)
            if not m:
                bad('look at X Y')
            remarks = {'x': int(m[1]), 'y': int(m[2]), 'lines': {}, 'line': n}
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
        elif word == 'ending':
            m = re.fullmatch(r'after (\S) (\S+) proofs (.+) need (\d+)', rest)
            if not m or m[1] not in letters() or not 1 <= int(m[4]) <= len(m[3].split()) <= MAX_PROOFS:
                bad('ending after <cast letter> <TOPIC> proofs <WORDS> need <how many>')
            p['ending'] = {'who': m[1], 'topic': m[2], 'proofs': m[3].split(), 'need': int(m[4]), 'line': n}
        else:
            bad(f'unknown line {raw!r}')
    for k in ('title', 'arrive'):
        if p[k] is None:
            raise ValueError(f'{path}: no {k}')
    for s in p['spots']:
        if s['say'] is None:
            raise ValueError(f"{path}, line {s['line']}: this use has no say")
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


def load(name, root=NL, extra_meta=()):
    """Read and check one location. The result has the place file's parts plus: people (dialogue by cast
    letter), keywords (index = word id, '' = unused shared id), known_ids, flags, map (make_map.convert),
    and each spot's cells [(x, y, tile code)]."""
    root = Path(root)
    tiles = make_tiles.main()
    codes = {k: v for k, v in tiles.items() if not k.startswith('_')}
    path = root / 'places' / f'{name}.txt'
    p = _parse(path, codes)
    p['name'] = name
    m = p['map'] = make_map.convert(p['map'] or name, p['cast'], [*p['map_lines'], *extra_meta], root)
    letters = [c['letter'] for c in p['cast']]

    def bad(line, msg):
        raise ValueError(f'{path}, line {line}: {msg}')

    # what people say
    talk = root / 'dialogue' / name
    said = {}
    for f in sorted(talk.glob('*.txt')) if talk.is_dir() else ():
        if f.name != 'ending.txt':
            who = make_dialogue.parse(f)
            if who['letter'] not in letters:
                raise ValueError(f"{f}: person {who['letter']} is not in the cast of {path}")
            said[who['letter']] = who
    p['people'] = {c: said[c] for c in letters if c in said}
    for c in p['cast']:
        if c['letter'] in said and not c['portrait']:
            bad(c['line'], f"{c['name']} talks, so there has to be a portrait")

    # words and flags
    shared, at_start = shared_words(root)
    words = shared + [''] * (SHARED_N - len(shared))
    reveals = [w for who in p['people'].values() for t in who['order'] for w in who['topics'][t]['reveals']]
    asides = [(who, t, w) for who in p['people'].values() for t in who['order'] if who['topics'][t]['aside']
              for w in who['topics'][t]['aside']['reveals']]
    for who, t, w in asides if p['ending'] else ():
        if w in p['ending']['proofs']:
            raise ValueError(f"dialogue/{name}, {who['name']}, topic {t}: {w} is a proof: nobody in the squad can just say it")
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
    p['flags'] = list(dict.fromkeys(s['set'] for s in p['spots'] if s['set']))
    if len(p['flags']) + len(p['spots']) > MAX_FLAGS:
        raise ValueError(f'{path}: more than {MAX_FLAGS} flags (one per spot and per set)')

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
                    bad_need(f'needs {need}: no spot sets it')
            elif need not in words:
                bad_need(f'needs {need}, a word nobody can find')
    for s in p['spots']:
        needs_ok(s['needs'], lambda msg, s=s: bad(s['line'], msg))
    for who in p['people'].values():
        for t in who['order']:
            def bad_need(msg, who=who, t=t):
                raise ValueError(f"dialogue/{name}, {who['name']}, topic {t}: {msg}")
            needs_ok(who['topics'][t]['needs'], bad_need)

    # where finds and looks are: something to be seen, with room for the squad beside or on it
    grid = m['data'] + m['below']
    names = {v: k for k, v in codes.items()}
    for x in [*p['finds'], *p['looks']]:
        cx, cy, rows = x['x'], x['y'], len(grid) // make_map.W
        if not (cx < make_map.W and cy < rows):
            bad(x['line'], f'{cx} {cy} is off the map')
        if names[grid[cy * make_map.W + cx]].startswith(PLAIN):
            bad(x['line'], f'{cx} {cy} is plain ground: nothing to see there')
        if not any(0 <= a < make_map.W and 0 <= b < rows and grid[b * make_map.W + a] < make_tiles.BLOCK_BASE and
                   [a, b] not in m['hot'] for a, b in ((cx, cy), (cx, cy - 1), (cx, cy + 1), (cx - 1, cy), (cx + 1, cy))):
            bad(x['line'], f'nobody can stand on or beside {cx} {cy}')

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
        if (s['open'] or s['become']) and not s['cells']:
            bad(s['line'], 'nothing on the map to change')
        if len(s['cells']) > MAX_CELLS:
            bad(s['line'], f"changes {len(s['cells'])} cells of the map, at most {MAX_CELLS}")
        if s['become'] and s['become'] not in s['what']:
            s['what'].append(s['become'])       # still the same spot once it is done

    e = p['ending']
    if e:
        if e['who'] not in p['people'] or e['topic'] not in p['people'][e['who']]['order']:
            bad(e['line'], f"{e['who']} has no topic {e['topic']}")
        for w in e['proofs']:
            if w not in words:
                bad(e['line'], f'proof {w}, a word nobody can find')
        e['texts'] = make_dialogue.parse_ending(talk / 'ending.txt')
        if set(e['texts']) != {'good', 'open'}:
            raise ValueError(f'{talk}/ending.txt: needs a good and an open ending')
    if m['down'] and not (p['descend'] and p['climb']):
        raise ValueError(f'{path}: the map has a basement, so descend and climb need a text')
    p['tiles'] = codes
    return p


def check_exits(places):
    """Every exit of these locations (a list of load() results) leads to a cell of one of them where the squad
    can stand: open ground, no radiation, nobody's place, and not in an exit itself."""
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


def _place_asm(p, map_files):
    """The location file as assembly: 'PLACE_NO' is the place number (acme -D)."""
    a = ['; generated by tools/make_place.py - do not edit', '!source "hw.inc"', '!source "gen/tiles.inc"',
         '!source "locfmt.inc"', '* = map_data', f'!binary "{map_files[0]}"', '* = map_below',
         f'!binary "{map_files[1]}"' if map_files[1] else f'!fill {make_map.W * make_map.BELOW}, 0']
    data = ['* = loc_data']
    m, codes = p['map'], p['tiles']

    def put(label, *vals, word=False):
        if vals:
            a.append(f'* = {label}\n        {"!word" if word else "!byte"} ' + ', '.join(str(v) for v in vals))

    def text(label, codes, end=(0,)):
        data.append(f'{label} !byte ' + ', '.join(str(c) for c in [*codes, *end]))
        return label
    scr = make_dialogue.upper_scr
    nowhere = text('t_none', [])

    put('loc_magic', "'N'", "'L'", 'LOC_VERSION', 'PLACE_NO')
    put('loc_words', 't_words', word=True)
    put('loc_word_n', len(p['keywords']) - SHARED_N)
    put('loc_title_len', len(p['title']), *scr(p['title']))
    for k in ('arrive', 'descend', 'climb'):
        put(f'loc_{k}', text(f't_{k}', scr(p[k])) if p[k] else nowhere, word=True)
    put('loc_known_n', len(p['known_ids']), *p['known_ids'])
    put('map_start_x', *m['start'], int(bool(m['down'])), *(m['down'] or (0, 0)), *(m['up'] or (0, 0)), *(m['bcam'] or (0, 0)))

    def names(prefix, table, texts, end=(0,)):
        labels = [text(f'{prefix}{i}', scr(t), end) for i, t in enumerate(texts)]
        put(f'{table}_lo', *(f'<{lb}' for lb in labels))
        put(f'{table}_hi', *(f'>{lb}' for lb in labels))
    rects = [r['rect'] or [0, 0, make_map.W - 1, m['rows'] - 1] for r in m['places']]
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
    put('spot_member', *(MEMBERS.index(s['member']) for s in spots))
    put('spot_how', *(HOWS.index(s['how']) for s in spots))
    for s in spots:
        s['codes'] = [letters.index(s['what'][0])] if s['how'] == 'person' else [codes[t] for t in s['what']]
        s['need_codes'] = [make_dialogue.need_code(x, p['keywords'], p['flags']) for x in s['needs']]
    for i in range(3):
        put(f'spot_what{i}', *((s['codes'] + [none] * 3)[i] for s in spots))
        put(f'spot_need{i}', *((s['need_codes'] + [none] * 3)[i] for s in spots))
    put('spot_once', *(int(s['once']) for s in spots))
    put('spot_done', *(len(p['flags']) + i for i in range(len(spots))))
    put('spot_learn', *(p['keywords'].index(s['learn']) if s['learn'] else none for s in spots))
    put('spot_set', *(p['flags'].index(s['set']) if s['set'] else none for s in spots))
    for key, table in (('cells', 'spot_cells'), ('say', 'spot_say'), ('again', 'spot_again')):
        labels = []
        for i, s in enumerate(spots):
            if key == 'cells':
                labels.append(text(f't_cells{i}', [v for c in s['cells'] for v in c], (255,)))
            else:
                labels.append(text(f't_{key}{i}', scr(s[key] or s['say'])))
        put(f'{table}_lo', *(f'<{lb}' for lb in labels))
        put(f'{table}_hi', *(f'>{lb}' for lb in labels))

    finds = p['finds']
    put('find_n', len(finds))
    put('find_x', *(x['x'] for x in finds))
    put('find_y', *(x['y'] for x in finds))
    put('find_by', *(MEMBERS.index(x['by']) if x['by'] else none for x in finds))
    put('find_word', *(p['keywords'].index(x['word']) for x in finds))
    names('t_find', 'find_say', [x['say'] for x in finds])
    names('t_refind', 'find_again', [x['again'] for x in finds])
    put('look_n', len(p['looks']))
    put('look_x', *(x['x'] for x in p['looks']))
    put('look_y', *(x['y'] for x in p['looks']))
    put('look_set', *range(len(p['looks'])))
    kinds = [(codes[t], i) for i, k in enumerate(p['kinds'], len(p['looks'])) for t in k['tiles']]
    put('kind_n', len(kinds))
    put('kind_tile', *(c for c, _ in kinds))
    put('kind_set', *(i for _, i in kinds))
    names('t_set', 'set_say', [r['lines'][who] for r in [*p['looks'], *p['kinds']] for who in MEMBERS])

    e = p['ending']
    if e:
        order = p['people'][e['who']]['order']
        put('end_cast', letters.index(e['who']), order.index(e['topic']), e['need'], len(e['proofs']),
            *(p['keywords'].index(w) for w in e['proofs']))
        for k, lines in e['texts'].items():
            text(f't_end_{k}', [c for ln in lines for c in scr(ln) + [0]], (255,))
            put(f'end_{k}', f't_end_{k}', word=True)
    else:
        put('end_cast', 255)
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
    a += [f'TOPIC_{c.upper()}_{t} = {i}' for c, who in p['people'].items() for i, t in enumerate(who['order'])]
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
    """load() plus its generated files in gen/: the map (<name>.bin, <name>_below.bin, <name>.json for the
    tests), place_<name>.asm, talk_<name>_<letter>.asm, <name>_ids.inc and shared.inc. Adds 'sizes', the
    bytes of each person's dialogue block, and 'gen'."""
    p = load(name, root, extra_meta)
    gen = Path(gen or NL / 'gen')
    gen.mkdir(parents=True, exist_ok=True)
    m = p['map']
    files = []
    for part, suffix in ((m['data'], ''), (m['below'], '_below')):
        if part:
            f = gen / f'{name}{suffix}.bin'
            genfile.write(f, part)
            files.append(f.relative_to(NL) if f.is_relative_to(NL) else f)
        else:
            files.append(None)
    genfile.write(gen / f'{name}.json', json.dumps({k: v for k, v in m.items() if k not in ('data', 'below')}, indent=1) + '\n')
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
    p['gen'] = gen
    return p


if __name__ == '__main__':
    for nm in sys.argv[1:] or place_list():
        r = build(nm)
        print(f"{nm}: {len(r['cast'])} cast, {len(r['spots'])} spots, {len(r['keywords']) - SHARED_N} words of its own")
