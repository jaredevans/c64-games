"""Finds, looks and remarks in a place file (tools/make_place.py): Cinderhill's are as written, mistakes are
refused with file and line, and there is something to examine wherever the squad goes in town."""
import sys
import tempfile
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path[:0] = [str(NL / 'tools'), str(NL / 'tests')]
import make_map  # noqa: E402
import make_place  # noqa: E402
import solve_place  # noqa: E402
from test_place import check, copy_root  # noqa: E402

PLACE = 'places/cinderhill.txt'
GAUGE = 'find GAUGE at 7 16 by DIALS\n  say chalk on the gauge. going down.\n'


def refused(why, word, *changes, line=None):
    """Cinderhill with these (file, old, new) changes; 'line' starts the line the error has to name."""
    with tempfile.TemporaryDirectory() as td:
        root = copy_root(td)
        for f, old, new in changes:
            text = (root / f).read_text()
            assert text.count(old) == 1, (why, old, text.count(old))
            (root / f).write_text(text.replace(old, new))
        lines = (root / PLACE).read_text().splitlines()
        n = next(i for i, ln in enumerate(lines, 1) if ln.startswith(line)) if line else None
        try:
            make_place.load('cinderhill', root)
        except ValueError as e:
            m = str(e).split('places/')[-1]
            check(word in m and (n is None or f'cinderhill.txt, line {n}:' in m), f'refused: {why} ({m})')
        else:
            check(False, f'refused: {why}')


def something_everywhere():
    """Wherever the camera can be in town, a cell in view has something to say to a squad that can get to it."""
    p = make_place.load('cinderhill')
    w = solve_place._Place(p, set())
    for s in p['spots']:
        for x, y, code in s['cells']:
            w.grid[y * make_map.W + x] = code
    seen = solve_place._reach({'cinderhill': w}, 'cinderhill', tuple(p['map']['start']))[0]['cinderhill']
    codes = {p['tiles'][t] for k in p['kinds'] for t in k['tiles']}
    cells = {(f['x'], make_place.rows_of(f['room']) + f['y']) for f in [*p['finds'], *p['looks']]}
    cells |= {(i % make_map.W, i // make_map.W) for i, c in enumerate(p['grid']) if c in codes}
    cells = {c for c in cells if c in seen or any(n in seen for n in solve_place._sides(c))}
    empty = [(cx, cy) for cy in range(make_map.CAM_MAX_Y + 1) for cx in range(make_map.CAM_MAX_X + 1)
             if not any(cx <= x < cx + 38 and cy <= y < cy + 17 for x, y in cells)]
    check(not empty, f'something to examine wherever the camera is ({len(cells)} cells; none at {empty[:3]})')
    for n, r in enumerate(p['rooms'], 1):
        here = [c for c in cells if make_place.rows_of(n) <= c[1] < make_place.rows_of(n + 1)]
        check(here, f"something to examine in {r['key']} ({len(here)} cells)")
    check(all((f['x'], make_place.rows_of(f['room']) + f['y']) in cells for f in [*p['finds'], *p['looks']]), 'every find and look can be reached')


def main():
    p = make_place.load('cinderhill')
    f = {x['word']: x for x in p['finds']}
    check(set(f) == {'GAUGE', 'RUNOFF', 'STAMP', 'BOLT', 'BISCUIT', 'LOGBOOK', 'KNOCK'}, f'seven finds: {" ".join(f)}')
    check([(f[w]['x'], f[w]['y'], f[w]['by']) for w in ('GAUGE', 'RUNOFF', 'STAMP', 'BOLT', 'BISCUIT')] ==
          [(7, 16, 'DIALS'), (47, 33, 'MAREN'), (58, 25, 'VESNA'), (15, 6, None), (42, 42, 'ROOK')], 'where they are, and whose')
    check([(p['rooms'][f[w]['room'] - 1]['key'], f[w]['x'], f[w]['y'], f[w]['by']) for w in ('LOGBOOK', 'KNOCK')] ==
          [('HOUSE', 16, 8, None), ('HOUSE', 15, 4, 'VESNA')], "two of them in Voss's house")
    check(f['GAUGE']['say'] == 'chalk on the gauge. going down.' and f['GAUGE']['again'] == 'same marks. still going down.', 'their lines')
    check(all(w in p['keywords'] for w in f), 'their words belong to the location')
    look = next(k for k in p['looks'] if (k['x'], k['y']) == (52, 41))
    check(look['lines'] == dict.fromkeys(make_place.MEMBERS, 'smells of wet earth and beans.'), 'ALL is everyone')
    dome = next(k for k in p['kinds'] if 'DOME_00' in k['tiles'])
    check(len(dome['tiles']) == 24 and dome['lines']['ROOK'] == 'no way in. try round the back.', 'DOME is all of the dome')
    road = make_place.load('testroad')
    check(next(iter(road['looks']))['lines']['ROOK'] == 'someone shot at this one.' and road['looks'][0]['lines']['DIALS'] ==
          'test road. drive slowly.', 'a named member goes before ALL')
    check(next(x for x in road['finds'] if x['word'] == 'NAIL')['again'] == 'a nail, bent but good.', 'no again: say again')
    something_everywhere()
    check(not any('HATCH_OPEN' in k['tiles'] for k in p['kinds'] if 'HATCH' in k['tiles']), 'nobody calls the open hatch shut')

    # 33 letters fit after "dials: ", 34 don't
    refused('41 columns with the name', '41', (PLACE, 'say chalk on the gauge. going down.', 'say chalk on the gauge. ' + 'x' * 14), line='  say chalk on')
    refused('a remark of 41 columns', '41', (PLACE, 'ROOK fresh mud. these barrels move.', 'ROOK ' + 'x' * 35), line='  ROOK xxx')
    # (anyone can come across a find that is made: the longest name has to fit)
    refused('an again of 41 columns with another name', '41', (PLACE, 'again paw prints. the dog went home.', 'again ' + 'x' * 34), line='  again xxx')
    refused('a say of 41 columns with another name, said again', '41', (PLACE, '  say biscuit! come out of there, dog.\n  again paw prints. the dog went home.',
            '  say biscuit! ' + 'x' * 25), line='find BISCUIT')
    refused('a find on plain ground', 'nothing to see', (PLACE, 'GAUGE at 7 16', 'GAUGE at 6 16'), line='find GAUGE')
    refused('a look at plain road', 'nothing to see', (PLACE, 'look at 52 41', 'look at 32 22'), line='look at 32')
    refused('a find nobody gets to', 'stand', (PLACE, 'GAUGE at 7 16', 'GAUGE at 32 7'), line='find GAUGE')
    refused('a find off the map', '64', (PLACE, 'GAUGE at 7 16', 'GAUGE at 64 16'), line='find GAUGE')
    refused('a find whose line lacks its word', 'GAUGE', (PLACE, 'chalk on the gauge.', 'chalk on the glass.'), line='find GAUGE')
    refused('a skill spot whose line lacks its word', 'TAPPED', (PLACE, 'someone tapped the', 'someone opened the'), line='use DIALS beside VALVE')
    refused('a find without a say', 'no say', (PLACE, '  say chalk on the gauge. going down.\n', ''), line='find GAUGE')
    refused('a word somebody says too', 'GAUGE', ('dialogue/cinderhill/pip.txt', 'I found a GHOST once', 'I found a GHOST and a GAUGE once'),
            line='find GAUGE')
    refused('two finds of one word', 'GAUGE', (PLACE, GAUGE, GAUGE + GAUGE.replace('7 16', '15 6')))
    refused('a find word too close to another word', 'GREENHOUSE', (PLACE, 'find BOLT at 15 6\n  say a shiny bolt,', 'find GREEN at 15 6\n  say a green bolt,'),
            line='find GREEN')
    refused('a kind that leaves somebody out', 'ROOK', (PLACE, '  ROOK fresh mud. these barrels move.\n', ''), line='kind BARREL')
    refused('a tile in two kinds', 'BARREL', (PLACE, 'kind STALL', 'kind STALL BARREL'), line='kind STALL')
    refused('an unknown tile', 'STOOL', (PLACE, 'kind STALL', 'kind STOOL'), line='kind STOOL')
    refused('a remark by a stranger', 'BROOK', (PLACE, 'ROOK fresh mud', 'BROOK fresh mud'), line='  BROOK')
    many = ''.join(f'find Q{chr(65 + i)}Q at 15 6\n  say q{chr(97 + i)}q.\n' for i in range(12))
    refused('17 finds', '16 finds', (PLACE, GAUGE, many + GAUGE))


if __name__ == '__main__':
    main()
