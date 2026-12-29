"""Fort Union, the second location (places/fortunion.txt, maps/fortunion*.txt, dialogue/fortunion/): the way there and
back, what lies behind the inner gate, and who finds what where. Pure Python; tests/test_fortunion_way.py walks it."""
import re
import sys
from collections import deque
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_game  # noqa: E402
import make_dialogue  # noqa: E402
import make_map  # noqa: E402
import make_place  # noqa: E402
import make_tiles  # noqa: E402
from talksim import Talk  # noqa: E402
from vice import check  # noqa: E402

BB = make_tiles.BLOCK_BASE
SIDES = ((0, -1), (0, 1), (-1, 0), (1, 0))


def reach(p, start, changes=(), people=True, base=0):
    """The cells of the town (base 0) the squad can get to on foot. changes: (x, y, tile)."""
    grid = bytearray(p['map']['data'])
    for x, y, t in changes:
        if y < 48:
            grid[y * 64 + x] = t
    there = {(w['x'], w['y']) for w in p['map']['people']} if people else set()
    out = [e['rect'] for e in p['map']['exits']]                # a step into one of these leads away, not further on
    seen, q = {start}, deque([start])
    while q:
        x, y = q.popleft()
        if any(x0 <= x <= x1 and y0 <= y <= y1 for x0, y0, x1, y1 in out):
            continue
        for dx, dy in SIDES:
            c = x + dx, y + dy
            if c not in seen and grid[c[1] * 64 + c[0]] < BB and c not in there:
                seen.add(c)
                q.append(c)
    return seen


def area(p, c):
    return next(a['name'] for a in p['map']['places'] if a['rect'] is None or
                (a['rect'][0] <= c[0] <= a['rect'][2] and a['rect'][1] <= c[1] <= a['rect'][3]))


def the_way(town, fort):
    out, back = town['map']['exits'], fort['map']['exits']
    check([(e['rect'], e['place'], e['to']) for e in out] == [([0, 21, 1, 23], 'fortunion', [32, 43])], "Cinderhill's west road leads to the base")
    check([(e['rect'], e['place'], e['to']) for e in back] == [([31, 45, 33, 47], 'cinderhill', [3, 22])], 'and its main gate back')
    for p, e in ((fort, out[0]), (town, back[0])):
        check(tuple(e['to']) not in {tuple(h) for h in p['map']['hot']} and p['map']['data'][e['to'][1] * 64 + e['to'][0]] < BB,
              f"{p['name']}: one can stand at {e['to']}")
    check((1, 22) in reach(town, (32, 24)), 'the west end of the road is in reach from the start')
    shared = make_place.shared_words()[1]
    # the road goes on through the edge of the map, so that it shows where one can leave; and all of it is the exit
    for name, m, cells in (('cinderhill', town['map'], [(0, y) for y in (21, 22, 23)]), ('fortunion', fort['map'], [(x, y) for y in (46, 47) for x in (31, 32, 33)])):
        grid = make_map.parse(name)[0]
        x0, y0, x1, y1 = m['exits'][0]['rect']
        check(all(grid[y][x] in '=-|%' for x, y in cells), f"{name}: the wall is open where the road leaves: {''.join(grid[y][x] for x, y in cells)}")
        check(all(x0 <= x <= x1 and y0 <= y <= y1 for x, y in cells), f'{name}: and a step into the opening leads out')
    check(build_game.stamp(town, shared) == 44902, "Cinderhill's stamp is what it was: saved games go on")


def the_base(fort):
    t = fort['tiles']
    gate = [(x, 17, fort['map']['data'][18 * 64 + x]) for x in range(64) if fort['map']['data'][17 * 64 + x] == t['GATE']]
    check(len(gate) == 3 and all(c < BB for *_, c in gate), 'an inner gate of three cells')
    shut, opened = reach(fort, (32, 43)), reach(fort, (32, 43), gate)
    check(all(y >= 17 or not (4 < x < 59 and y > 3) for x, y in shut), 'shut, it keeps the squad out of the inner yard')
    names = {a['name'] for a in fort['map']['places']}
    check({area(fort, c) for c in opened} == names, f'open, every part of the base is in reach: {", ".join(sorted(names))}')


ROOMS = {'CHAPEL': 'SILO ONE', 'STORES': 'STORES', 'HOUSE': 'WHITE ROOM', 'CREW': 'CREW QUARTERS', 'ANGEL': 'SILO THREE', 'KEYS': 'KEY ROOM'}


def the_rooms(fort):
    keys = [r['key'] for r in fort['rooms']]
    check({r['key']: r['name'] for r in fort['rooms']} == ROOMS, f'six rooms: {", ".join(ROOMS.values())}')
    ways = {(w['from'][0], w['to'][0]): w for w in fort['ways']}
    n = {k: i + 1 for i, k in enumerate(keys)}
    want = {(0, n[k]) for k in keys if k != 'KEYS'} | {(n['ANGEL'], n['KEYS'])}
    check(set(ways) == want | {(b, a) for a, b in want} and len(fort['ways']) == 12, 'a way in and out of each; to the key room only through Silo Three')
    grid, t = fort['grid'], fort['tiles']
    door = lambda k: grid[ways[0, n[k]]['from'][2] * 64 + ways[0, n[k]]['from'][1]]
    check(door('ANGEL') == t['SILO_DOOR'] and door('CREW') == t['VENT'] and t['SILO_DOOR'] >= BB and t['VENT'] >= BB, "Silo Three's door and the vent are shut")
    check(all(door(k) == t['DOORWAY'] for k in ('CHAPEL', 'STORES', 'HOUSE')), 'the chapel, the stores and the white room stand open')
    porch = ways[0, n['HOUSE']]['from'][1:]
    check([c for c in ((porch[0] + dx, porch[1] + dy) for dx, dy in SIDES) if grid[c[1] * 64 + c[0]] < BB] == [(15, 18)], 'the one step before the white room is the porch')


FINDS = {'PLEDGE': (None, 'CHAPEL'), 'STARS': (None, None), 'BOOTS': ('ROOK', None), 'RATIONS': ('MAREN', 'STORES'), 'PAGE': ('VESNA', 'HOUSE'),
         'LOG': (None, 'CREW'), 'PANEL': ('DIALS', 'KEYS')}
SPOTS = [('VESNA', 'person', ['g'], ['PLEDGE'], 'GATEOPEN'), ('ROOK', 'beside', ['VENT', 'VENT_OPEN'], ['BOOTS'], None),
         ('ANY', 'beside', ['SILO_DOOR', 'SILO_OPEN'], ['STARS'], None), ('DIALS', 'person', ['q'], [], 'FREED')]
PLAIN = {'WALL', 'ROOF', 'ROOF_EDGE', 'CONCRETE', 'DARK'}       # nothing to say about these, as in Cinderhill


def what_to_find(fort):
    names = {v: k for k, v in fort['tiles'].items()}
    keys = [None, *(r['key'] for r in fort['rooms'])]
    got = {f['word']: (f['by'], keys[f['room']]) for f in fort['finds']}
    check(got == FINDS, f'seven finds, each by the right one in the right place: {got}')
    got = [(s['member'], s['how'], s['what'], s['needs'], s['set']) for s in fort['spots']]
    check(got == SPOTS, f'four skill spots: {got}')
    solid = {names[c] for c in fort['grid'] if c >= BB} - PLAIN
    told = {t for k in fort['kinds'] for t in k['tiles']}
    check(solid <= told, f'U has an answer at everything there is to see ({", ".join(sorted(solid - told)) or "nothing missing"})')


ALL_WORDS = re.compile(r"\b(cinderhill|voss|corwin|brandt|hesper|tamsin|odalys|jory|pip|keepers?|dimmers?|reactor|he|she|him|his|her|hers|himself|herself|he's|she's)\b", re.I)


def answer_text(who, topic):
    return who['topics'][topic]['say_text']


def all_round(fort):
    """A find is made from every cell beside the thing it belongs to: whatever gives the same remark, in one piece."""
    grid, t = fort['grid'], fort['tiles']
    for f in fort['finds']:
        base = 48 + 18 * (f['room'] - 1) if f['room'] else 0
        here = f['x'], f['y'] + base
        name = next(n for n, c in t.items() if c == grid[here[1] * 64 + here[0]])
        alike = {t[n] for k in fort['kinds'] if name in k['tiles'] for n in k['tiles']} or {t[name]}
        thing, todo = {here}, [here]
        while todo:
            x, y = todo.pop()
            for c in [(x + dx, y + dy) for dx, dy in SIDES]:
                if c not in thing and grid[c[1] * 64 + c[0]] in alike:
                    thing.add(c)
                    todo.append(c)
        beside = {(x + dx, y + dy) for x, y in thing for dx, dy in SIDES if grid[(y + dy) * 64 + x + dx] < BB}
        misses = sorted((x, y - base) for x, y in beside if abs(x - here[0]) + abs(y - here[1]) > 1)
        check(beside and not misses, f"{f['word']} is found from every side of the {name.lower()}: {misses or 'yes'}")


def afterwards(fort):
    """The base itself, once Dials has cut the cable."""
    t, end = fort['tiles'], fort['scenes'][-1]
    grid = make_place.scene_grid(fort, end, bytearray(fort['grid']))
    check(t['PANEL'] not in grid, 'the panel is dark after the ending')
    late = [h['say'] for h in fort['hears'] if 'flag ENDED' not in h['after'] and not set(h['until']) & {'flag CALLED', 'flag ENDED'}
            and h['say'] != 'rain in the grass. the lid is dry.']
    check(not late, f'nothing from before the ending is overheard after it {late}')
    says = [x for f in fort['finds'] for x in (f['say'], f['again'])] + [ln for k in [*fort['kinds'], *fort['looks']] for ln in k['lines'].values()] + [fort['arrive']]
    old = [x for x in says if re.search('still connected|lamp out|guns|keep looking|somebody should count', x)]
    check(not old, f'nor seen: {old}')


def the_people(fort):
    who = fort['people']
    check({c: w['name'] for c, w in who.items()} == {'g': 'GRANT', 'p': 'PENN', 'l': 'LIBBY', 'm': 'MERCY', 'q': 'QUILL', 'h': 'HALE'}, 'six people to talk to')

    def topic(c, name):
        return who[c]['topics'][name]
    for c, name, needs, sets in (('p', 'FOOD', ['RATIONS'], None), ('p', 'OIL', ['RATIONS'], None), ('l', 'RHYME', ['PAGE', 'LOG'], None), ('m', 'PAGE', ['PAGE'], None),
                                 ('m', 'LOG', ['LOG'], 'CALLED'), ('q', 'PANEL', ['PANEL'], None), ('h', 'BOOTS', ['BOOTS'], 'WATCHED')):
        t = topic(c, name)
        check(t['needs'] == needs and t['set'] == sets, f"{who[c]['name']} on {name}: once the squad has {' or '.join(needs)}{f', and it sets {sets}' if sets else ''}")
    check(topic('h', 'SILO after BOOTS')['set'] == 'WATCHED', 'asking Hale about the silos will do, too')
    kid = Talk('l', place='fortunion')
    check(kid.ask('RHYME') == topic('l', 'RHYME')['else'] and kid.holding_back(), 'Libby keeps the end of the rhyme back')
    check('let them be' in topic('l', 'RHYME')['say_text'], '... which is: let them be')
    for word, by in (('RHYME', [('LIBBY', 'RHYME')]), ('OIL', [('PENN', 'FOOD'), ('PENN', 'OIL')])):      # (the ceremony counts on these)
        got = [(w['name'], n) for w in who.values() for n, t in w['topics'].items() if word in t['reveals'] or t['aside'] and word in t['aside']['reveals']]
        check([g for g in got if 'ENDED' not in g[1]] == by, f'{word} is only learned from {got}')
    for c, w in who.items():
        asides = {t['aside']['member'] for t in w['topics'].values() if t['aside']}
        check(len(asides) >= 1, f"{w['name']}: asides by {', '.join(sorted(map(str, asides)))}")
    # after the ending: every answer either has a version for it, or is on this list, read through and still true then
    fine = {'g': 'NAME BOOTS MERCY PENN LIBBY', 'p': 'NAME JOB SILO BOOTS GRANT MERCY LIBBY SCRIPTURE CHANT UNION PLEDGE',
            'l': 'NAME GRANT PENN PLEDGE UNION FOOD BOOTS', 'm': 'NAME JOB ANGEL GRANT PENN PLEDGE', 'q': 'NAME MANUALS CHANT MERCY GRANT LIBBY UNION'}
    for c, names in fine.items():
        def answer(word):                                   # the first version that applies, with every word and flag there is
            return next(t for t in who[c]['topics'].values() if word in t['keys'])
        old = {w for t in who[c]['topics'].values() for w in t['keys'] if answer(w)['after'] != ['flag ENDED']}
        # (Grant's HOUSE from the gathering on holds afterwards, too)
        old = {w for w in old if answer(w)['keys'][0] not in names.split() and answer(w)['after'] != ['flag CALLED']}
        check(not old, f"{who[c]['name']} after the ending: out of date on {sorted(old) or 'nothing'}")
    # every word that is taught gets an answer from somebody
    asked = [k for w in [*who.values(), fort['face']] for t in w['topics'].values() for k in t['keys']]
    lost = [w for w in fort['keywords'] if w and w != 'CINDERHILL' and not any(make_dialogue.matches(w, k) for k in asked)]
    check(not lost, f'words nobody has an answer to: {lost or "none"}')
    # Hale sends Grant off once
    hale = who['h']['topics'].values()
    orders = {k: [t['after'] for t in hale if k in t['keys']][0] for k in ('BOOTS', 'SILO')}
    check(set(map(tuple, orders.values())) == {('flag WATCHED',)}, f'Hale gives Grant the order only once: {orders}')
    hints = ' '.join(' '.join(d['hint']['lines']) if isinstance(d['hint'], dict) else ' '.join(d['hint']) for d in fort['face']['denials'])
    check('did we find' not in hints and 'Dials saw' not in hints, f"Vesna doesn't claim finds nobody has made: {hints}")
    check([t['after'] for t in who['g']['topics'].values() if 'PORCH' in t['keys']] == [['flag CALLED'], []] and 'standing' not in answer_text(who['g'], 'HOUSE'), 'Grant never claims to be on the porch: it may be empty by then')
    files = [NL / 'places' / 'fortunion.txt', *sorted((NL / 'dialogue' / 'fortunion').glob('*.txt'))]
    wrong = [f'{f.name}: {ln.strip()}' for f in files for ln in f.read_text().splitlines() if ALL_WORDS.search(ln.split(';')[0])]
    check(not wrong, f'nobody says he or she, or anything about Cinderhill: {wrong or "right"}')
    town = [f'{f.name}: {ln.strip()}' for f in [NL / 'places' / 'cinderhill.txt', *(NL / 'dialogue' / 'cinderhill').glob('*.txt')] for ln in f.read_text().splitlines()
            if re.search(r'fort union|silo|hale\b|quill|mercy\b|angel', ln, re.I)]
    check(not town, f'and nobody in Cinderhill about the base: {town or "right"}')


def the_ceremony(fort):
    t, scenes = fort['tiles'], fort['scenes']
    check([s['after'] for s in scenes] == ['flag WATCHED', 'flag CALLED', 'flag ENDED'], 'three scenes, the later ones after the earlier')
    porch = (15, 18)
    for s in scenes:
        there = {w['letter']: w['at'] for w in s['people']}
        check('g' in there and there['g'] != porch, f"{s['after']}: Grant has left the porch ({there.get('g')})")
        q = [w for w in s['people'] if w['letter'] == 'q']
        if s['after'] == 'flag ENDED':
            check([w['after'] for w in q] == [[]], 'flag ENDED: nobody is left in the cage')
        else:
            check(all(w['after'] == ['flag FREED'] for w in q), f"{s['after']}: Quill is only out of the cage if the lock was opened")
        at = {**{w['letter']: (w['x'], w['y']) for w in fort['map']['people']}, **there}
        grid = make_place.scene_grid(fort, s, bytearray(fort['grid']))
        seen, todo = {(32, 43)}, deque([(32, 43)])
        while todo:
            x, y = todo.popleft()
            if y >= fort['map']['exits'][0]['rect'][1]:         # out by the main gate
                continue
            for dx, dy in SIDES:
                c = x + dx, y + dy
                if c not in seen and (grid[c[1] * 64 + c[0]] < BB or grid[c[1] * 64 + c[0]] == t['GATE']) and c not in at.values():
                    seen.add(c)
                    todo.append(c)
        check((15, 17) in seen and all(any((x + dx, y + dy) in seen for dx, dy in SIDES) for x, y in at.values()), f"{s['after']}: the white room and everybody are in reach")
    face = fort['face']
    check((face['after'], face['until'], [d['by'] for d in face['denials']]) == ('CALLED', 'ENDED', [['PAGE'], ['LOG', 'BOOTS'], ['PANEL']]), 'three denials, and what each falls to')
    rows = [ln for x in fort['ending']['text'] for ln in x['lines']]
    check(len(rows) <= 17 and [x['after'] for x in fort['ending']['text']] == [[], ['RHYME'], ['RATIONS'], ['flag FREED'], []], f'the ending: {len(rows)} rows with everything')


def main():
    town, fort = make_place.load('cinderhill'), make_place.load('fortunion')
    check(fort['title'] == 'FORT UNION', 'its title')
    the_way(town, fort)
    the_base(fort)
    the_rooms(fort)
    what_to_find(fort)
    all_round(fort)
    afterwards(fort)
    the_people(fort)
    the_ceremony(fort)


if __name__ == '__main__':
    main()
