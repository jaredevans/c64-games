"""A squad that walks by itself: play whole trips through the real game and look at what comes of them.

    t = Trip('cinderhill')              from the start cell of the first place, or
    t = Trip('fortunion', at=(32, 43))  from this cell of a place
    t.go(3, 22)                         walks there, round walls, people and hot spots
    t.step('left')                      one step: onto a way or an exit; then t.now_at(...) says where that led
    t.lead('ROOK'); t.use()             the keys 1-4 and U
    t.talk('LOG', 'HALE')               T, these words, and out again (returns=2 after a confession)
    end = t.run([('leader_x', 2)])      builds it, plays it, and reads these variables when it is over

The routes are worked out on the maps as they are at first; t.change(x, y, 'TILE') says what has changed since.
Townspeople stay where they are (NOWANDER); t.move('g', x, y) says that a scene has moved one."""
import sys
from collections import deque
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import build_game  # noqa: E402
import make_place  # noqa: E402
import vice  # noqa: E402

GLIDE = 8
DIRS = {'up': (0, -1, 4, 0xfd), 'down': (0, 1, 4, 0xdf), 'left': (-1, 0, 4, 0xfb), 'right': (1, 0, 5, 0xfb)}
KEYS = {'VESNA': (7, 0xfe), 'DIALS': (7, 0xf7), 'MAREN': (1, 0xfe), 'ROOK': (1, 0xf7), 'T': (2, 0xbf), 'U': (3, 0xbf), 'S': (1, 0xdf)}


class Trip:
    def __init__(self, place='cinderhill', at=None, room=None, name='trip', **defines):
        self.name, self.defines, self.script, self.typed = name, dict(defines), [], []
        self.grids, self.people = {}, {}
        self.defines['START_PLACE'] = make_place.place_list().index(place)
        self.now_at(place, room, *(at or make_place.load(place)['map']['start']))
        if at:
            self.defines.update(START_ROOM=self.base // 18 - 2 + 1 if room else 0, START_X=at[0], START_Y=at[1])
            if room:
                self.defines['START_ROOM'] = self.keys.index(room) + 1

    def now_at(self, place, room, x, y):
        self.p, self.place = make_place.load(place), place
        self.keys = [r['key'] for r in self.p['rooms']]
        self.base = 48 + 18 * self.keys.index(room) if room else 0
        self.grids.setdefault(place, bytearray(self.p['grid']))
        self.people.setdefault(place, {w['letter']: (w['x'], w['y']) for w in self.p['map']['people']})
        self.at = x, y + self.base
        if self.script:
            self.rest()                     # (behind a way the squad waits until the key has been let go)

    def change(self, x, y, tile, room=None):
        self.grids[self.place][(y + (48 + 18 * self.keys.index(room) if room else 0)) * 64 + x] = self.p['tiles'][tile]

    def move(self, letter, x, y):
        self.people[self.place][letter] = x, y

    def _keys(self, frames, row=0, val=0xff):
        self.script.append(f"        !byte {frames}, {', '.join(str(val if r == row else 0xff) for r in range(8))}")

    def go(self, x, y):
        """Walk there, but never over a way, an exit or a hot spot."""
        goal, grid = (x, y + self.base), self.grids[self.place]
        bad = {tuple(h) for h in self.p['map']['hot']} | set(self.people[self.place].values())
        bad |= {(w['from'][1], w['from'][2] + (48 + 18 * (w['from'][0] - 1) if w['from'][0] else 0)) for w in self.p['ways']}
        for e in self.p['map']['exits']:
            x0, y0, x1, y1 = e['rect']
            bad |= {(i, j) for i in range(x0, x1 + 1) for j in range(y0, y1 + 1)}
        came, q = {self.at: None}, deque([self.at])
        while q and goal not in came:
            c = q.popleft()
            for d, (dx, dy, *_) in DIRS.items():
                n = c[0] + dx, c[1] + dy
                if n not in came and n not in bad and grid[n[1] * 64 + n[0]] < 0x80:
                    came[n] = c, d
                    q.append(n)
        assert goal in came, f'{self.place}: no way from {self.at} to {goal}'
        path, c = [], goal
        while came[c]:
            c, d = came[c]
            path.append(d)
        for d in reversed(path):
            self.step(d)
        self.at = goal
        return self

    def step(self, d):
        dx, dy, row, val = DIRS[d]
        last = self.script[-1].split('; ') if self.script else ['']
        if len(last) == 2 and last[1].split()[0] == d and int(last[1].split()[1]) < 30:      # the same way as before: hold on
            self.script.pop()
            n = int(last[1].split()[1]) + 1
        else:
            n = 1
        self._keys(n * GLIDE, row, val)
        self.script[-1] += f'; {d} {n}'
        self.at = self.at[0] + dx, self.at[1] + dy
        return self

    def rest(self, frames=6):
        self._keys(frames)
        return self

    def key(self, name):
        self.rest(10)
        self._keys(2, *KEYS[name])
        return self.rest(6)

    def lead(self, who):
        return self.key(who)

    def use(self, times=1):
        for _ in range(times):
            self.key('U')
        return self

    def talk(self, *words, returns=1):
        """T, these words, and RETURN on an empty line (more of them after a confession)"""
        self.typed += [*(f'"{w.lower()}", 13' for w in words), *['13'] * returns]
        return self.key('T')

    def build(self):
        d = vice.BUILD / f'{self.name}_script'
        d.mkdir(exist_ok=True)
        (d / 'trip_keys.asm').write_text('\n'.join([*self.script, '        !byte 60, 255, 255, 255, 255, 255, 255, 255, 255']) + '\n')
        assert sum(len(t.split('"')[1]) + 1 if '"' in t else 1 for t in self.typed) < 250, 'too much to type for one trip'
        (d / 'trip_words.asm').write_text(f"        !pet {', '.join(self.typed)}\n" if self.typed else '')
        prg = vice.BUILD / f'nland_{self.name}.prg'
        return build_game.build({'AUTOWALK': 200, 'TYPESCRIPT': 200, 'NOWANDER': 1, **self.defines}, prg, include=d)

    def run(self, reads, at='script_over'):
        """{name: bytes} of these (label, size) when the script is over (or at another label)."""
        prg = self.build()
        lab = vice.labels(prg)
        hit = vice.break_reads(prg, lab[at], 1, [(lab[n], size) for n, size in reads], timeout=100)[0][0]
        return {n: b for (n, _), b in zip(reads, hit)}
