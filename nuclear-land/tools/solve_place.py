"""Plays the locations on paper: can everything in them be found?

The squad starts where the first location's map says, knowing the words its place file says, and walks the
real maps: walls, people and hot spots are in the way, and so are gates and hatches until their skill spot
is used. Ways lead into rooms and out again, exits to the other locations, and shared words go along.
The squad uses every spot, makes every find and asks every topic it can, again and again until nothing new turns up;
only then it does what leads to a confrontation, since that costs the ordinary talk with whoever is confronted. (Nothing it does ever closes a way, and
every way and exit has to have a way back, so the order doesn't matter.) What is still shut then can
never be opened. At the end everybody and everything has to be in reach in every scene, too.

Usage: python3 tools/solve_place.py [name ...]     prints the finds in order; without names it plays all of
places/list.txt, with names only those, starting in the first"""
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


def _cell(at):
    """(room, x, y) -> the cell in the location's grid"""
    return at[1], make_place.rows_of(at[0]) + at[2]


class _Place:
    """One location as it is by now: the map with its changes, the words of its own and the flags."""

    def __init__(self, p, shared):
        m = p['map']
        self.p, self.name = p, p['name']
        self.base = bytearray(p['grid'])        # the town, then its rooms, 18 rows each: without the scene's changes
        self.ways = {_cell(w['from']): _cell(w['to']) for w in p['ways']}
        self.words = set(p['keywords'][make_place.SHARED_N:])
        self.known = {p['keywords'][i] for i in p['known_ids']} & self.words
        self.shared, self.flags = shared, set()
        self.spots, self.finds = list(p['spots']), list(p['finds'])
        self.topics = [(letter, t) for letter, who in p['people'].items() for t in who['order']]
        self.names = {c['letter']: c['name'] for c in p['cast']}
        self.hot = {tuple(h) for h in m['hot']}
        self.exits = {(x, y): (e['place'], tuple(e['to'])) for e in reversed(m['exits'])
                      for x in range(e['rect'][0], e['rect'][2] + 1) for y in range(e['rect'][1], e['rect'][3] + 1)}

        self.stage(None)

    def confronts(self, flag):
        """Setting this flag starts a confrontation."""
        return bool(self.p['face']) and flag == self.p['face']['after']

    def denials(self):
        """Those of the confrontation nothing known answers: (number, words)."""
        return [(i, d['by']) for i, d in enumerate(self.p['face']['denials'], 1) if not self.met(d['by'])]

    def scene(self):
        """The scene that is on by now."""
        return next((s for s in reversed(self.p['scenes']) if s['after'][5:] in self.flags), None)

    def stage(self, scene, everybody=None):
        """The map and the people as they are in this scene; those it waits for are there if it is their time, or
        as 'everybody' says."""
        self.on = scene
        self.grid = make_place.scene_grid(self.p, scene, self.base)
        self.at, self.standing = {}, set()
        placed = {w['letter']: w for w in scene['people']} if scene else {}
        for w in self.p['map']['people']:
            new = placed.get(w['letter'])
            if new and new['after'] and not (self.met(new['after']) if everybody is None else everybody):
                new = None
            self.at[w['letter']] = new['at'] if new else (w['x'], w['y'])
            if new or not w['box']:
                self.standing.add(self.at[w['letter']])

    def find(self, letter):
        """The cells where a cast member can be found."""
        c = next(c for c in self.p['cast'] if c['letter'] == letter)
        return _cells(self.p, self.grid, c['tiles']) if c['tiles'] else {self.at[letter]} if letter in self.at else set()

    def ahead(self, c):
        """The cells one step from cell c, before asking whether anything is in the way."""
        return [self.ways[c]] if c in self.ways else _sides(c)

    def stands(self, cells):
        """Those of these cells where the squad stops and can do something: a step onto a way or exit goes straight on."""
        return cells - self.ways.keys() - self.exits.keys()

    def where(self, c):
        """A cell as the place file has it: with its room."""
        room = make_place.room_at(c[1])
        return f"{self.p['rooms'][room - 1]['key']} {c[0]} {c[1] - make_place.rows_of(room)}" if room else f'{c[0]} {c[1]}'

    def free(self, c):
        i = c[1] * W + c[0]
        return 0 <= c[0] < W and 0 <= i < len(self.grid) and self.grid[i] < make_tiles.BLOCK_BASE \
            and c not in self.hot and c not in self.standing

    def met(self, needs):
        return not needs or any(n[5:] in self.flags if n.startswith('flag ') else n in self.known or n in self.shared
                                for n in needs)

    def learn(self, words):
        new = [w for w in words if w not in self.known and w not in self.shared]
        for w in new:
            (self.known if w in self.words else self.shared).add(w)
        return ''.join(f' -> {w}' for w in new)

    def label(self, s):
        what = self.names[s['what'][0]] if s['how'] == 'person' else ' '.join(s['what'])
        return f"{s['member']} {s['how']} {what}"


def _reach(world, place, cell):
    """Where the squad can get from this cell without crossing radiation: {place: cells}, and the cells it
    arrives on through ways and exits. Exits to locations that aren't being played lead nowhere."""
    seen, arrivals, todo = {n: set() for n in world}, set(), deque([(place, cell)])
    seen[place].add(cell)
    while todo:
        name, c = todo.popleft()
        w = world[name]
        if c in w.exits:
            to = w.exits[c]
            ahead = [to] if to[0] in world else []
            arrivals.update(ahead)
        else:
            ahead = [(name, n) for n in w.ahead(c) if w.free(n)]
            arrivals.update(ahead if c in w.ways else ())
        for name, n in ahead:
            if n not in seen[name]:
                seen[name].add(n)
                todo.append((name, n))
    return seen, arrivals


def _cells(p, grid, tiles):
    codes = [p['tiles'][t] for t in tiles]
    return {(i % W, i // W) for i, c in enumerate(grid) if c in codes}


def _beside(cells, seen):
    return any(n in seen for c in cells for n in _sides(c))


def _missing(world, start, name):
    """What is out of reach in a scene of this location: anybody who talks, and any find, spot or way that can be
    reached without the scene."""
    w, out = world[name], []
    p = w.p

    def things():
        seen = _reach(world, *start)[0][name]
        stops = w.stands(seen)
        yield from (('person', w.names[c]) for c in p['people'] if _beside(w.find(c), stops))
        yield from (('find', x['word']) for x in p['finds'] if {_cell((x['room'], x['x'], x['y']))} & stops or _beside({_cell((x['room'], x['x'], x['y']))}, stops))
        yield from (('spot', w.label(s)) for s in p['spots'] if s['how'] != 'person' and
                    (_cells(p, w.grid, s['what']) & stops if s['how'] == 'on' else _beside(_cells(p, w.grid, s['what']), stops)))
        yield from (('way', w.where(c)) for c in [*w.ways, *w.exits] if c in seen)
    w.stage(None)
    usual = {t for t in things() if t[0] != 'person'} | {('person', w.names[c]) for c in p['people']}
    for scene in p['scenes']:
        for everybody in (False, True):
            w.stage(scene, everybody)
            out += [f"{name}, scene {scene['after']}".replace('scene flag', 'scene after flag') + f': {what}'
                    for _, what in sorted(usual - set(things()))]
    w.stage(w.scene())
    return list(dict.fromkeys(out))


def _play(world, start, late=False, only=None, goal=None):
    """Does everything the squad can, again and again, and returns the steps (one line each), the same as actions,
    and what is in reach at the end. late: also what leads to a confrontation, from the beginning; only: just
    these actions; goal: stop once this flag is set (looking for ways back is left to the run without one)."""
    names, steps, done, progress, waiting = list(world), [], [], True, False
    pre = {n: f'{n}: ' if len(names) > 1 else '' for n in names}

    def may(*action):
        return only is None or action in only
    while progress:
        progress = False
        for w in world.values():
            w.stage(w.scene())
        reach, arrivals = _reach(world, *start)
        for name, cell in () if goal else sorted(arrivals, key=lambda a: (a[1] in world[a[0]].ways.values(), a)):
            if start[1] not in _reach(world, name, cell)[0][start[0]]:
                raise Unsolvable(f"{' '.join(names)}: {name} {world[name].where(cell)}, where "
                                 f"{'a way' if cell in world[name].ways.values() else 'an exit'} leads: there is no way back")
        for name, w in world.items():
            p, seen = w.p, w.stands(reach[name])
            for s in list(w.spots):
                if s['how'] == 'on':
                    here = bool(_cells(p, w.grid, s['what']) & seen)
                elif s['how'] == 'person':
                    here = _beside(w.find(s['what'][0]), seen)
                else:
                    here = _beside(_cells(p, w.grid, s['what']), seen)
                if here and w.met(s['needs']) and may(name, 'use', s['line']):
                    if w.confronts(s['set']) and not late:
                        waiting = True
                        continue
                    for x, y, code in s['cells']:
                        w.base[y * W + x] = w.grid[y * W + x] = code
                    if s['set']:
                        w.flags.add(s['set'])
                    steps.append(pre[name] + w.label(s) + w.learn([s['learn']] if s['learn'] else []) +
                                 (f" -> flag {s['set']}" if s['set'] else ''))
                    w.spots.remove(s)
                    done.append((name, 'use', s['line']))
                    progress = True
            for x in list(w.finds):
                cell = _cell((x['room'], x['x'], x['y']))
                if (cell in seen or _beside({cell}, seen)) and may(name, 'find', x['word']):
                    steps.append(f"{pre[name]}{x['by'] or 'anyone'} find {x['word']}" + w.learn([x['word']]))
                    w.finds.remove(x)
                    done.append((name, 'find', x['word']))
                    progress = True
            for letter, t in list(w.topics):
                topic = p['people'][letter]['topics'][t]
                if w.scene() is not w.on:       # a scene has begun: look around again first
                    break
                if p['face'] and letter == p['face']['letter'] and p['face']['after'] in w.flags:
                    continue                    # that is a confrontation by now
                if w.confronts(topic['set']) and not late:
                    waiting = True
                    continue
                if w.met(topic['needs']) and w.met(topic['after']) and _beside(w.find(letter), seen) and may(name, letter, t):
                    steps.append(f'{pre[name]}{w.names[letter]}: {t}' + w.learn(topic['reveals'] + (topic['aside'] or {'reveals': []})['reveals']) +
                                 (f" -> flag {topic['set']}" if topic['set'] else ''))
                    if topic['set']:
                        w.flags.add(topic['set'])
                    w.topics.remove((letter, t))
                    done.append((name, letter, t))
                    progress = True
            face = p['face']
            if face and only is None and face['after'] in w.flags and face['until'] not in w.flags and not w.denials() and _beside(w.find(face['letter']), seen):
                steps.append(f"{pre[name]}{w.names[face['letter']]}: the confrontation -> flag {face['until']}")
                w.flags.add(face['until'])
                progress = True
        if goal and any(goal in w.flags for w in world.values()):
            break
        if waiting and not progress and not late:
            progress = late = True
    return steps, done, reach



def _shortest(new, start, goal):
    """Only what has to be done for this flag to be set: every action that can be left out is."""
    def works(actions):
        world = new()
        _play(world, start, True, actions, goal)
        return any(goal in w.flags for w in world.values())
    actions = _play(new(), start, True, None, goal)[1]
    for a in reversed(actions):
        fewer = [x for x in actions if x != a]
        if works(fewer):
            actions = fewer
    return actions


def solve(names=None, root=NL, early=None):
    """Plays these locations together (without names: all in places/list.txt), starting in the first. Returns
    the finds in an order that works, one line each. Raises Unsolvable, naming everything that stays shut.
    early: the squad goes straight for this flag, and does the rest after that. (If it starts a confrontation, what
    the one confronted has to say before that is lost, and doesn't count.)"""
    names = list(names or make_place.place_list(root))
    try:                            # a need that nothing in the files can meet is found here
        places = [make_place.load(n, root) for n in names]
    except ValueError as e:
        raise Unsolvable(str(e)) from e

    def new():
        shared = set(make_place.shared_words(root)[1])
        return {p['name']: _Place(p, shared) for p in places}
    world, start, steps = new(), (names[0], tuple(places[0]['map']['start'])), []
    pre = {n: f'{n}: ' if len(names) > 1 else '' for n in names}
    if early:
        steps = _play(world, start, True, _shortest(new, start, early), early)[0]
        if not any(early in w.flags for w in world.values()):
            raise Unsolvable(f"{' '.join(names)}: flag {early} can never be set")
    more, _, reach = _play(world, start, bool(early))
    steps += more

    shut = []
    for name, w in world.items():
        p = w.p
        if not reach[name]:
            shut.append(f'{name} (nobody can get there)')
            continue
        shut += [f'{pre[name]}{w.label(s)} (line {s["line"]}{", needs " + " or ".join(s["needs"]) if s["needs"] else ""})'
                 for s in w.spots]
        shut += [f"{pre[name]}{x['by'] or 'anyone'} find {x['word']} (line {x['line']}, nobody can get there)" for x in w.finds]
        for letter, who in p['people'].items():
            left = [t for c, t in w.topics if c == letter]
            if early and p['face'] and letter == p['face']['letter']:
                left = []
            if left and not _beside(w.find(letter), w.stands(reach[name])):
                shut.append(f'{pre[name]}{w.names[letter]} (nobody can get there)')
            else:
                shut += [f"{pre[name]}{w.names[letter]}: {t} (needs {' or '.join(who['topics'][t]['needs'] or who['topics'][t]['after'])})" for t in left]
        if p['face'] and p['face']['until'] not in w.flags:
            shut += [f"{pre[name]}the confrontation: denial {i} (needs {' or '.join(by)})" for i, by in w.denials()] or [f'{pre[name]}the confrontation']
        elif p['ending']:
            steps.append(f'{pre[name]}the ending')
    if not shut:
        shut = [f'{x} (nobody can get there)' for name in world for x in _missing(world, start, name)]
    if shut:
        raise Unsolvable(f"{' '.join(names)}: can never be opened: {'; '.join(shut)}")
    return steps


def solve_all(names=None, root=NL):
    """solve(), and then once more for every confrontation, with a squad that goes straight for it. Returns the
    steps of the first, and a line for each of the others."""
    names = list(names or make_place.place_list(root))
    steps = solve(names, root)
    for flag in sorted({p['face']['after'] for p in (make_place.load(n, root) for n in names) if p['face']}):
        try:
            solve(names, root, early=flag)
        except Unsolvable as e:
            raise Unsolvable(f'going straight for flag {flag}: {e}') from e
        steps.append(f'(also solved going straight for flag {flag})')
    return steps


if __name__ == '__main__':
    print('\n'.join(solve_all(sys.argv[1:])))
