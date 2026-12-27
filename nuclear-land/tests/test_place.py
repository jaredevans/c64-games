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
    got = [(s['member'], s['how'], s['what'], s['needs'], s['once'], s['learn'], s['set'], s['cells'], s['say'], s['again'])
           for s in p['spots']]
    want = [
        ('VESNA', 'person', ['b'], [], False, None, None,
         [(31, 13, t['ROAD']), (32, 13, t['ROAD_LANE_V']), (33, 13, t['ROAD'])],
         'vesna talks brandt into opening up.', 'the gate stands open.'),
        ('DIALS', 'beside', ['VALVE'], [], False, 'TAPPED', None, [], 'dials: someone tapped the coolant line!', None),
        ('DIALS', 'beside', ['HATCH', 'HATCH_OPEN'], ['HATCH'], False, None, None, [(34, 4, t['HATCH_OPEN'])],
         'dials forces the hatch. stairs go down.', 'the hatch stands open.'),
        ('MAREN', 'person', ['j'], [], True, None, 'TREATED', [], "maren treats jory's fever.", None),
        ('ROOK', 'beside', ['RUTS_H', 'RUTS_V'], [], False, 'TRACKS', None, [], 'rook: cart tracks lead to the storehouse', None),
    ]
    for g, w in zip(got, want, strict=True):
        check(g == w, f'spot: {w[0]} {w[1]} {" ".join(w[2])}' + ('' if g == w else f': {g}'))
    kw = p['keywords']
    check(kw[:3] == ['NAME', 'JOB', 'CINDERHILL'] and len(kw) == 16 + 31 and kw[16:18] == ['REACTOR', 'VOSS'],
          'shared words have ids 0-15, Cinderhill\'s own 16 and up')
    check([kw[i] for i in p['known_ids']] == ['NAME', 'JOB', 'REACTOR', 'VOSS'], 'known on arrival: NAME JOB REACTOR VOSS')
    check(p['flags'] == ['TREATED'], 'one named flag')
    e = p['ending']
    check((e['who'], e['topic'], e['proofs'], e['need']) == ('v', 'CORWIN', ['CARTS', 'BARRELS', 'TRACKS', 'TAPPED'], 2), 'the ending')
    check([c['letter'] for c in p['cast']] == list('hbtjopcv') and p['cast'][7]['tiles'] == ['VOSS_BODY', 'VOSS_HEAD'], 'the cast')
    check(make_place.place_list() == ['cinderhill'], 'Cinderhill is place 0, and the only one on the disk')
    size = len(make_disk.place_file(p, 0, {'cinderhill': 0})) - 2
    check(0x6880 - 0x5800 < size <= 0xa200 - 0x5800, f'the location file fits ({size} bytes)')

    broken('an unknown tile', 'beside VALVE', 'beside VALVES', 'VALVES')
    broken('someone who is not in the cast', 'person j once', 'person z once', 'person z')
    broken('an unknown squad member', 'use ROOK', 'use BROOK', 'VESNA')
    broken('a word nobody can find', 'needs HATCH', 'needs HATCHET', 'HATCHET')
    broken('a flag nobody sets', 'needs HATCH', 'needs flag OPENED', 'OPENED')
    broken('a 41-letter message', 'say rook: cart tracks lead to the storehouse', 'say ' + 'x' * 41, '41')
    broken('an 11-letter title', 'title CINDERHILL', 'title CINDERHILLS', 'CINDERHILLS')
    broken('9 in the cast', 'cast v VOSS', 'cast w WALT colour 1\ncast v VOSS', '8 cast', line=17)
    broken('17 spots', '; outside the back fence\n', 'use ROOK on ROAD\n  say x\n' * 13, '16 spots', line=False)
    broken('49 local words', 'known REACTOR VOSS', 'known REACTOR VOSS ' + ' '.join(f'W{chr(65 + i // 26)}{chr(65 + i % 26)}'
                                                                                 for i in range(18)), '49', line=False)
    broken('an ending on a topic that does not exist', 'after v CORWIN', 'after v MONEY', 'MONEY')
    broken('something to open that is not on the map', 'open GATE', 'open HATCH_OPEN', 'nothing on the map',
           line=next(s['line'] for s in p['spots']))
    broken('a spot that changes 86 cells or more', 'learn TRACKS', 'learn TRACKS\n  become ROAD_CRACK', '85', line=False,
           also=('use ROOK beside RUTS_H RUTS_V', 'use ROOK on ROAD'))
    broken('an unknown line', 'learn TRACKS', 'teach TRACKS', 'teach')

    # exits are checked with every location at hand
    def exits(line, word):
        ps = [make_place.load('cinderhill', extra_meta=[line]), make_place.load('testroad')]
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
