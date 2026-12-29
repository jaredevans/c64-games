"""A location is data (tools/make_place.py): Cinderhill's skill spots, words and ending come out of
places/cinderhill.txt as written, mistakes in a place file are reported with file and line, and the
engine's own source knows nobody from Cinderhill."""
import re
import shutil
import sys
import tempfile
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import make_disk  # noqa: E402
import make_place  # noqa: E402


def check(cond, msg):
    print(('ok: ' if cond else 'FAIL: ') + msg)
    if not cond:
        sys.exit(1)


def copy_root(td):
    """places/, maps/ and dialogue/ copied to td, for tests that break something."""
    for d in ('places', 'maps', 'dialogue'):
        shutil.copytree(NL / d, Path(td) / d)
    return Path(td)


def broken(why, old, new, word, line=None, also=()):
    """Cinderhill with 'old' replaced by 'new' in its place file must be refused, naming file and line."""
    with tempfile.TemporaryDirectory() as td:
        root = copy_root(td)
        f = root / 'places' / 'cinderhill.txt'
        text = f.read_text()
        assert text.count(old) == 1, (why, old)
        text = text.replace(old, new)
        if also:
            assert text.count(also[0]) == 1, (why, also)
            text = text.replace(*also)
        f.write_text(text)
        if line is None:            # the line that changed
            line = text[:text.index(new)].count('\n') + 1 + new[:len(new) - len(new.lstrip('\n'))].count('\n')
        try:
            make_place.load('cinderhill', root)
        except ValueError as e:
            m = str(e)
            check('cinderhill' in m and word in m and (line is False or f'line {line}:' in m), f'refused: {why} ({m.split("places/")[-1]})')
        else:
            check(False, f'refused: {why}')


def main():
    p = make_place.build('cinderhill')
    t = p['tiles']

    def row(key, y):
        return make_place.rows_of([r['key'] for r in p['rooms']].index(key) + 1) + y
    got = [(s['member'], s['how'], s['what'], s['needs'], s['once'], s['learn'], s['set'], s['cells'], s['say'], s['again'])
           for s in p['spots']]
    want = [
        ('VESNA', 'person', ['b'], [], False, None, 'INSIDE',
         [(31, 13, t['ROAD']), (32, 13, t['ROAD_LANE_V']), (33, 13, t['ROAD'])],
         'vesna talks brandt into opening up.', 'the gate stands open.'),
        ('DIALS', 'beside', ['VALVE'], [], False, 'TAPPED', None, [], 'dials: someone tapped the coolant line!', None),
        ('DIALS', 'beside', ['HATCH', 'HATCH_OPEN'], ['HATCH'], False, None, None, [(34, 4, t['HATCH_OPEN'])],
         'dials forces the hatch. stairs go down.', 'the hatch stands open.'),
        ('MAREN', 'person', ['j'], [], True, None, 'TREATED', [], "maren treats jory's fever.", None),
        ('ROOK', 'beside', ['RUTS_H', 'RUTS_V'], [], False, 'TRACKS', None, [], 'rook: cart tracks lead to the storehouse', None),
        ('ROOK', 'beside', ['PLANK', 'GAP'], ['TRACKS'], False, None, None, [(43, 40, t['GAP'])],
         'rook pulls a loose board. a way in.', 'the loose board hangs open.'),
        ('DIALS', 'beside', ['DESK', 'DESK_OPEN'], [], False, 'LEDGER', None,
         [(x, row('HALL', 6), t['DESK_OPEN']) for x in (19, 20, 21)],
         'dials: a ledger. forty barrels a week!', 'the desk drawer hangs open.'),
        ('MAREN', 'beside', ['DRUM'], [], False, 'DRUMS', None, [], "maren: warm drums. it's reactor water.", "still warm. this week's water."),
        ('ROOK', 'beside', ['GRATE', 'TUNNEL'], [], False, None, None, [(19, row('CELLAR', 4), t['TUNNEL'])],
         'rook shifts a grate behind the pipes.', 'the way behind the pipes is open.'),
        ('ANY', 'beside', ['BOLTED', 'UNBOLTED'], ['KNOCK'], False, None, 'OPENED', [(36, row('TUNNELS', 13), t['UNBOLTED'])],
         'two knocks, then three. bolts slide.', 'the door stands open.'),
    ]
    for g, w in zip(got, want, strict=True):
        check(g == w, f'spot: {w[0]} {w[1]} {" ".join(w[2])}' + ('' if g == w else f': {g}'))
    kw = p['keywords']
    check(kw[:3] == ['NAME', 'JOB', 'CINDERHILL'] and len(kw) == 16 + 36 and kw[16:18] == ['REACTOR', 'VOSS'],
          'shared words have ids 0-15, Cinderhill\'s own 16 and up')
    check([kw[i] for i in p['known_ids']] == ['NAME', 'JOB', 'REACTOR', 'VOSS'], 'known on arrival: NAME JOB REACTOR VOSS')
    check(p['flags'] == ['INSIDE', 'TREATED', 'OPENED', 'READS', 'NIGHT', 'NAMED', 'COMING', 'ENDED'], 'the flags that spots and answers set')
    check(p['ending']['at'] == (30, 43) and p['face']['until'] == 'ENDED', 'after the ending the squad stands in front of the town hall')
    check([c['letter'] for c in p['cast']] == list('hbtjopcv') and p['cast'][7]['tiles'] == ['VOSS_BODY', 'VOSS_HEAD'], 'the cast')
    check(make_place.place_list() == ['cinderhill', 'fortunion'], 'Cinderhill is place 0, where the game starts, and Fort Union place 1')
    size = len(make_disk.place_file(p, 0, {'cinderhill': 0, 'fortunion': 1})) - 2
    check(3000 < size <= 0x9180 - 0x5800, f'the location file fits ({size} bytes)')

    broken('an ending on a wall', 'ending 30 43', 'ending 30 38', 'nobody can stand')
    broken('an ending where somebody stands', 'ending 30 43', 'ending 32 40', 'WARDEN BRANDT')
    broken('an ending in no scene', 'scene after flag ENDED', 'scene after flag NAMED', 'scene after flag ENDED',
           line=(NL / 'places' / 'cinderhill.txt').read_text().split('ending 30 43')[0].count('\n') + 1)
    broken('an unknown tile', 'beside VALVE', 'beside VALVES', 'VALVES')
    broken('someone who is not in the cast', 'person j once', 'person z once', 'person z')
    broken('an unknown squad member', 'use ROOK beside RUTS_H', 'use BROOK beside RUTS_H', 'VESNA')
    broken('a word nobody can find', 'needs HATCH', 'needs HATCHET', 'HATCHET')
    broken('a flag nobody sets', 'needs HATCH', 'needs flag UNSET', 'UNSET')
    broken('a 41-letter message', 'say rook: cart tracks lead to the storehouse', 'say ' + 'x' * 41, '41')
    broken('an 11-letter title', 'title CINDERHILL', 'title CINDERHILLS', 'CINDERHILLS')
    broken('9 in the cast', 'cast v VOSS', 'cast w WALT colour 1\ncast v VOSS', '8 cast', line=15)
    broken('17 spots', '; outside the back fence\n', 'use ROOK on ROAD\n  say x\n' * 11, '16 spots', line=False)
    broken('49 local words', 'known REACTOR VOSS', 'known REACTOR VOSS ' + ' '.join(f'W{chr(65 + i // 26)}{chr(65 + i % 26)}'
                                                                                 for i in range(13)), '49', line=False)
    broken('something to open that is not on the map', 'open GATE', 'open HATCH_OPEN', 'nothing on the map',
           line=next(s['line'] for s in p['spots']))
    broken('a spot that changes 86 cells or more', 'learn TRACKS', 'learn TRACKS\n  become ROAD_CRACK', '85', line=False,
           also=('use ROOK beside RUTS_H RUTS_V', 'use ROOK on ROAD'))
    broken('an unknown line', 'learn TRACKS', 'teach TRACKS', 'teach')

    # rooms and ways
    down = 'way 34 4 to CELLAR 9 4\n'
    broken('a 15-letter room name', 'room CELLAR CELLAR', 'room CELLAR CELLAR UNDERNEATH', '14')
    broken('a room without a map', 'room CELLAR CELLAR', 'room CELLAR CELLAR\nroom ATTIC ATTIC', 'cinderhill-attic.txt', line=False)
    broken('nine rooms', 'room CELLAR CELLAR', 'room CELLAR CELLAR' + ''.join(f'\nroom R{c} ROOM' for c in 'ABCDEFGH'), '8 rooms', line=False)
    broken('a way from nowhere', down, 'way ATTIC 8 4 to CELLAR 9 4\n', 'ATTIC')
    broken('a way to nowhere', down, 'way 34 4 to ATTIC 8 5\n', 'ATTIC')
    broken('a way out of a wall', down, 'way 40 40 to CELLAR 9 4\n', 'never opens')
    for why, to, word in (('a wall', '40 40', 'stand'), ('a hot spot', '7 5', 'hot'), ("Corwin's place", '31 40', 'CORWIN'),
                          ("Pip's round", '10 24', 'PIP'), ('another way', '34 4', 'a way too'), ('off the map', '64 5', 'off the map')):
        broken(f'a way into {why}', down, f'way 21 24 to {to}\n  say x\n' + down, word, line=False)
    broken('a way without a message', '  say the squad climbs down into the dark.\n', '', 'no say', line=False)
    broken('25 ways', down, ''.join(f'way {x} 24 to 32 26\n  say x\n' for x in range(21, 45) if x != 32) * 2 + down, '24 ways', line=False)
    for why, old, new, word in (('17 rows', '\n', None, '18 rows'), ('an open edge', '\nXXXXXXX#', '\nfXXXXXX#', 'column 0'),
                                ('a 41st column', '\nXXXXXXX#', '\nXXXXXXXX#', '40')):
        with tempfile.TemporaryDirectory() as td:
            f = copy_root(td) / 'maps' / 'cinderhill-cellar.txt'
            text = f.read_text()
            f.write_text(text[text.index('\n') + 1:] if new is None else text.replace(old, new, 1))
            try:
                make_place.load('cinderhill', Path(td))
            except ValueError as e:
                check(word in str(e) and 'cinderhill-cellar' in str(e), f'refused: a room with {why} ({e})')
            else:
                check(False, f'refused: a room with {why}')

    # a skill spot can't open floor where the squad must not be
    for why, row, x, word in (('above the rows on screen', 1, 5, 'rows 2 to 15'), ('below them', 16, 5, 'rows 2 to 15')):
        with tempfile.TemporaryDirectory() as td:
            f = copy_root(td) / 'maps' / 'cinderhill-tunnels.txt'
            lines = f.read_text().split('\n')
            lines[row] = lines[row][:x] + 'B' + lines[row][x + 1:]
            f.write_text('\n'.join(lines))
            try:
                make_place.load('cinderhill', Path(td))
            except ValueError as e:
                check(word in str(e) and 'TUNNELS' in str(e), f'refused: a spot that opens floor {why} ({str(e).split("places/")[-1]})')
            else:
                check(False, f'refused: a spot that opens floor {why}')

    # things in rooms
    rook = 'use ROOK beside RUTS_H RUTS_V\n'
    hear = 'hear in CELLAR 7 3 9 5\n  say x\n'
    broken('a look in an unknown room', 'look at 52 41', 'look in ATTIC at 5 5', 'ATTIC')
    broken('a look off its room', 'look at 52 41', 'look in CELLAR at 40 5', 'off the map')
    broken('a tile to change in the town and in a room', '  learn TRACKS', '  learn TRACKS\n  become ROAD', 'CELLAR', line=False,
           also=('use ROOK beside RUTS_H RUTS_V', 'use ROOK beside BARREL'))
    broken('else without needs', rook, rook + '  else x\n', 'needs', line=False)
    broken('a sound outside its room', rook, 'hear in CELLAR 7 3 40 5\n  say x\n' + rook, 'off the map')
    broken('a sound in an unknown room', rook, 'hear in ATTIC 7 3 9 5\n  say x\n' + rook, 'ATTIC')
    broken('a sound until something nobody finds', rook, 'hear 7 3 9 5 until FOREVER\n  say x\n' + rook, 'FOREVER')
    broken('a sound after something nobody finds', rook, 'hear 7 3 9 5 after FOREVER once\n  say x\n' + rook, 'FOREVER')
    broken('a sound after three words', rook, 'hear 7 3 9 5 after NAME JOB VOSS until HATCH\n  say x\n' + rook, '1 to 2 words')
    broken('25 sounds', rook, hear * 25 + rook, '24 sounds', line=False)
    flags = [x['flag'] for x in [*p['spots'], *p['hears']] if x['flag'] is not None]
    check(sorted(flags) == list(range(len(p['flags']), len(p['flags']) + len(flags))) and len(p['flags']) + len(flags) <= 64,
          f'every spot and every sound heard once has a flag of its own ({len(p["flags"]) + len(flags)} of 64)')

    # scenes: somebody has to be able to stand there
    def scene(why, word, *lines, line=False, after='flag READS'):
        broken(why, rook, f'scene after {after}\n' + ''.join(f'  {ln}\n' for ln in lines) + rook, word, line=line)
    for why, at, word in (('on a wall', '40 40', 'stand'), ('on a hot spot', '7 5', 'hot'), ('in a doorway', '30 39', 'way'),
                          ("in Corwin's place", '31 40', 'CORWIN'), ("on Pip's round", '10 24', 'PIP')):
        scene(f'a scene with somebody {why}', word, 'say x', f'person h {at}')
    scene('a scene with two people in one cell', 'BRANDT', 'say x', 'person h 32 44', 'person b 32 44')
    scene('a scene with somebody in two places', 'BRANDT', 'say x', 'person b 32 44', 'person b 33 44')
    scene('a scene with somebody drawn on the map', 'tile', 'say x', 'person v 32 44')
    scene('a scene with nobody we know', 'person z', 'say x', 'person z 32 44')
    scene('a scene after something nobody sets', 'FOREVER', 'say x', after='flag FOREVER')
    scene('a scene that only a skill spot begins', 'conversation', 'say x', after='flag INSIDE')
    scene('a scene after a word', 'scene after flag', 'say x', after='CARTS')
    scene('a scene without a message', 'no say', 'person b 32 44')
    scene('a scene with a tile in an unknown room', 'ATTIC', 'say x', 'tile ATTIC 5 5 FLOOR')
    scene('a scene that shuts a doorway', 'way', 'say x', 'tile 30 39 BARREL')
    broken('five scenes', rook, 'scene after flag READS\n  say x\n' * 5 + rook, '4 scenes', line=False)

    # exits are checked with every location at hand
    def exits(line, word):
        ps = [make_place.load('cinderhill', extra_meta=[line]), make_place.load('fortunion'), make_place.load('testroad')]
        try:
            make_place.check_exits(ps)
        except ValueError as e:
            check(word in str(e), f'refused: {line} ({e})')
        else:
            check(word == '', f'accepted: {line}')
    exits('exit 5 41 5 41 testroad 29 18', '')
    exits('exit 5 41 5 41 nowhere 29 18', 'nowhere')
    exits('exit 5 41 5 41 testroad 0 0', 'stand')
    exits('exit 5 41 5 41 testroad 10 21', 'hot')
    exits('exit 5 41 5 41 testroad 30 18', 'somebody')
    exits('exit 5 41 5 41 testroad 25 19', 'an exit')
    way = next(w['from'] for w in make_place.load('testroad')['ways'] if not w['from'][0])
    exits(f'exit 5 41 5 41 testroad {way[1]} {way[2]}', 'a way')
    for line, word in (('exit 7 41 7 41 testroad 29 18', 'walk'), ('exit 32 24 32 24 testroad 29 18', 'start')):
        try:
            make_place.load('cinderhill', extra_meta=[line])
            check(False, f'refused: {line}')
        except (ValueError, AssertionError) as e:
            check(word in str(e), f'refused: {line} ({e})')

    # the engine: outside !ifdef test hooks, no word, topic or person of Cinderhill's
    names = [w for c in p['cast'] for w in c['name'].lower().split() if w not in ('warden', 'mayor')]
    pat = re.compile(r'\bKW_(?!LEN\b)\w+|TOPIC_[A-Z]_|\bCAST_[A-Z]|(?i:cinderhill|\b(' + '|'.join(names) + r')\b)')
    for f in sorted(NL.glob('*.asm')):
        depth, bad = 0, []
        for n, ln in enumerate(f.read_text().splitlines(), 1):
            code = ln.split(';', 1)[0]
            if depth or re.match(r'\s*(!ifdef|!if (AUTOWALK|TYPESCRIPT))', code):
                depth += code.count('{') - code.count('}')
                continue
            if pat.search(code):
                bad.append(f'{f.name}:{n} {code.strip()}')
        check(not bad, f'{f.name} knows nobody from Cinderhill {bad[:3] or ""}')


if __name__ == '__main__':
    main()
