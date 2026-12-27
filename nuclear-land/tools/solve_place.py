"""Plays a location on paper: can everything in it be found?

The squad starts where the map says, knowing the words the place file says, and walks the real map: walls,
people and hot spots are in the way, and so are gates and hatches until their skill spot is used. It uses
every spot and asks every topic it can, again and again until nothing new turns up. (Nothing the squad does
ever closes a way, so the order doesn't matter.) What is still shut then can never be opened.

Usage: python3 tools/solve_place.py [name]     prints the finds in order; every listed place without a name"""
import sys
from collections import deque
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import make_place  # noqa: E402
import make_tiles  # noqa: E402
from make_map import W  # noqa: E402


class Unsolvable(ValueError):
    pass


def _sides(c):
    return [(c[0] + dx, c[1] + dy) for dx, dy in ((0, -1), (0, 1), (-1, 0), (1, 0))]


def _reach(p, grid):
    """Every cell the squad can stand on without crossing radiation."""
    m, t = p['map'], p['tiles']
    hot = {tuple(h) for h in m['hot']}
    standing = {(w['x'], w['y']) for w in m['people'] if not w['box']}
    exits = {(x, y) for e in m['exits'] for x in range(e['rect'][0], e['rect'][2] + 1)
             for y in range(e['rect'][1], e['rect'][3] + 1)}
    seen, todo = {tuple(m['start'])}, deque([tuple(m['start'])])
    while todo:
        c = todo.popleft()
        code = grid[c[1] * W + c[0]]
        if m['down'] and code == t['HATCH_OPEN']:
            ahead = [tuple(m['down'])]
        elif m['down'] and code == t['STAIRS_UP']:
            ahead = [tuple(m['up'])]
        elif c in exits:
            ahead = []
        else:
            ahead = _sides(c)
        for n in ahead:
            i = n[1] * W + n[0]
            if n not in seen and 0 <= n[0] < W and 0 <= i < len(grid) and grid[i] < make_tiles.BLOCK_BASE \
                    and n not in hot and n not in standing:
                seen.add(n)
                todo.append(n)
    return seen


def _cells(p, grid, tiles):
    codes = [p['tiles'][t] for t in tiles]
    return {(i % W, i // W) for i, c in enumerate(grid) if c in codes}


def _beside(cells, seen):
    return any(n in seen for c in cells for n in _sides(c))


def _where(p, grid, letter):
    """The cells where a cast member can be found."""
    c = next(c for c in p['cast'] if c['letter'] == letter)
    if c['tiles']:
        return _cells(p, grid, c['tiles'])
    return {(w['x'], w['y']) for w in p['map']['people'] if w['letter'] == letter}


def solve(name, root=NL):
    """The finds in an order that works, one line each. Raises Unsolvable, naming everything that stays shut."""
    try:
        p = make_place.load(name, root)
    except ValueError as e:         # a need that nothing in the files can meet is found there
        raise Unsolvable(str(e)) from e
    grid = bytearray(p['map']['data'] + p['map']['below'])
    known = {p['keywords'][i] for i in p['known_ids']}
    flags, steps = set(), []
    names = {c['letter']: c['name'] for c in p['cast']}
    spots = list(p['spots'])
    topics = [(letter, t) for letter, who in p['people'].items() for t in who['order']]

    def met(needs):
        return not needs or any(n[5:] in flags if n.startswith('flag ') else n in known for n in needs)

    def label(s):
        what = names[s['what'][0]] if s['how'] == 'person' else ' '.join(s['what'])
        return f"{s['member']} {s['how']} {what}"

    def learn(words):
        new = [w for w in words if w not in known]
        known.update(new)
        return ''.join(f' -> {w}' for w in new)

    progress = True
    while progress:
        progress = False
        seen = _reach(p, grid)
        for s in list(spots):
            if s['how'] == 'on':
                here = bool(_cells(p, grid, s['what']) & seen)
            else:
                here = _beside(_where(p, grid, s['what'][0]) if s['how'] == 'person' else _cells(p, grid, s['what']), seen)
            if here and met(s['needs']):
                for x, y, code in s['cells']:
                    grid[y * W + x] = code
                if s['set']:
                    flags.add(s['set'])
                steps.append(label(s) + learn([s['learn']] if s['learn'] else []) + (f" -> flag {s['set']}" if s['set'] else ''))
                spots.remove(s)
                progress = True
        for letter, t in list(topics):
            topic = p['people'][letter]['topics'][t]
            if met(topic['needs']) and _beside(_where(p, grid, letter), seen):
                steps.append(f'{names[letter]}: {t}' + learn(topic['reveals']))
                topics.remove((letter, t))
                progress = True

    shut = [f'{label(s)} (line {s["line"]}{", needs " + " or ".join(s["needs"]) if s["needs"] else ""})' for s in spots]
    for letter, who in p['people'].items():
        left = [t for c, t in topics if c == letter]
        if left and not _beside(_where(p, grid, letter), _reach(p, grid)):
            shut.append(f'{names[letter]} (nobody can get there)')
        else:
            shut += [f"{names[letter]}: {t} (needs {' or '.join(who['topics'][t]['needs'])})" for t in left]
    e = p['ending']
    if e:
        found = [w for w in e['proofs'] if w in known]
        if (e['who'], e['topic']) in topics or len(found) < e['need']:
            shut.append(f"the good ending ({len(found)} proofs found, {e['need']} needed)")
        else:
            steps.append(f"the good ending, with {' '.join(found)}")
    if shut:
        raise Unsolvable(f"{name}: can never be opened: {'; '.join(shut)}")
    return steps


if __name__ == '__main__':
    for nm in sys.argv[1:] or make_place.place_list():
        print(f'{nm}:')
        for step in solve(nm):
            print('  ' + step)
