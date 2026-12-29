"""Scenes (scene.asm): once a flag is set, people stand somewhere else and the map changes, in the town and in
its rooms. A scene begins when the conversation that set its flag is left, and its line says so.

On the test road: when the keeper has told something, a barrel stands in the road and one in the shed, and a
keeper who has been paid moves, at once if that comes later. All of it is still so after the shed and after a
trip to Cinderhill.

In Cinderhill: Voss comes up, the town gathers around the mayor, and goes home after the ending."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from types import SimpleNamespace

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402
import solve_place  # noqa: E402
from test_rooms import ROAD, TOWN, room, text  # noqa: E402

check, T = vice.check, ROAD['tiles']
HOME, MOVED = (30, 18), (27, 17)
BARREL, IN_SHED = (33, 18), (22, 48 + 10)
TRIP = {'cinderhill': ('exit 5 41 5 41 testroad 29 18',)}


def stops(label, n, autowalk, extra_places=('testroad',), extra_meta=TRIP, **defines):
    """The first n times the game gets to this label: message, place, room, squad, map, everybody's cell and
    pixels off it, and who stands still."""
    prg = vice.build({'AUTOWALK': autowalk, **defines}, extra_places=extra_places, extra_meta=extra_meta)
    lab = vice.labels(prg)
    hits, _ = vice.break_reads(prg, lab[label], n, [(lab[a], size) for a, size in (
        ('msg_buf', 40), ('loc_place', 1), ('cur_room', 1), ('leader_x', 1), ('leader_y', 1), ('map_data', 66 * 64),
        ('people_x', 7), ('people_y', 7), ('people_ox', 7), ('people_oy', 7), ('people_still', 7), ('scene_now', 1))], timeout=60)
    return [SimpleNamespace(msg=text(m), place=pl[0], room=r[0], at=(x[0], y[0]), map=mp, who=list(zip(px, py)),
                            off=list(zip(ox, oy)), still=list(st), scene=sc[0])
            for m, pl, r, x, y, mp, px, py, ox, oy, st, sc in hits]


def tile(hit, at):
    return hit.map[at[1] * 64 + at[0]]


def road():
    told = {'START_PLACE': vice.EXTRA, 'TYPESCRIPT': 26, 'KNOW_ID': ROAD['keywords'].index('RIBBON')}
    before = ROAD['grid'][BARREL[1] * 64 + BARREL[0]]
    with ThreadPoolExecutor(5) as pool:
        leave, uses, quiet, paid, trip = [j.result() for j in (
            pool.submit(stops, 'town_on', 1, 81, **told), pool.submit(stops, 'use_done', 2, 81, **told),
            pool.submit(stops, 'town_on', 1, 81, START_PLACE=vice.EXTRA, TYPESCRIPT=26),
            pool.submit(stops, 'town_on', 1, 82, MIDSTEP=1, **told), pool.submit(stops, 'step_done', 52, 82, **told))]
    h = quiet[0]
    check(h.msg == 'you leave keeper.' and h.scene == 255 and tile(h, BARREL) == before and h.who[0] == HOME, f'nothing told, no scene: {h.msg}')
    h = leave[0]
    check(h.msg == 'the keeper blocks the road.' and tile(h, BARREL) == T['BARREL'], f'the scene begins on leaving: {h.msg}')
    check(h.who[0] == HOME and h.at == (30, 19), 'the keeper is not paid yet and stays')
    check([(u.who[0], u.still[0]) for u in uses] == [(HOME, 0), (MOVED, 1)] and uses[-1].msg == 'vesna finds a coin under it.',
          f'paid now: over there at once, and the line about the coin stays: {uses[-1].msg}')
    h = paid[0]
    check(h.who[0] == MOVED and h.off[0] == (0, 0) and h.still[0] == 1, f'paid before: moved on leaving, on a whole cell, {h.off[0]}')

    out, shed, back, town, home = trip[0], trip[23], trip[24], trip[49], trip[50]
    check(out.who[0] == HOME and out.scene == 255, 'before the conversation all is as the map says')
    n = room(ROAD, 'SHED')
    check(shed.room == n and tile(shed, IN_SHED) == T['BARREL'], 'a barrel in the shed, too')
    check(back.room == 0 and tile(back, BARREL) == T['BARREL'] and back.who[0] == MOVED, 'out again: the barrel and the keeper are where they were')
    check(town.place == 0 and town.scene == 255 and town.who[0] != MOVED, "Cinderhill has scenes of its own, and none now")
    check(home.place == vice.EXTRA and home.at == (29, 18) and tile(home, BARREL) == T['BARREL'] and home.who[0] == MOVED and home.still[0] == 1,
          f'back from Cinderhill: still so ({home.who[0]})')


HOMES = {w['letter']: (w['x'], w['y']) for w in TOWN['map']['people']}
CROWD = {'h': (28, 43), 'b': (35, 42), 't': (34, 44), 'o': (25, 44), 'p': (29, 42), 'c': (31, 40)}
JORY = (27, 42)
VOSS_HOME, VOSS_THERE = [(22, 48 + 8), (22, 48 + 9)], [(34, 40), (34, 41)]


def flags(*names):
    return sum(1 << TOWN['flags'].index(f) for f in names)


def where(hit):
    return dict(zip([w['letter'] for w in TOWN['map']['people']], hit.who))


def cinderhill():
    V = [TOWN['tiles']['VOSS_HEAD'], TOWN['tiles']['VOSS_BODY']]
    core = {'START_ROOM': room(TOWN, 'CORE'), 'START_X': 11, 'START_Y': 11}

    def start(at, **k):
        return {'START_ROOM': 0, 'START_X': at[0], 'START_Y': at[1], **k}

    def at(hit, cells):
        return [tile(hit, c) for c in cells]

    def talks(cell):
        prg = vice.build({'AUTOWALK': 84, 'SET_FLAGS': flags('COMING'), **start(cell)})
        lab = vice.labels(prg)
        return [r[0] for r in vice.reads_once_started(prg, [(3.0, lab[a], 1) for a in ('game_mode', 'talk_person', 'conf_mode')])]
    beside = [(30, 40), (31, 41), (32, 40)]
    with ThreadPoolExecutor(6) as pool:
        quiet, comes = (pool.submit(stops, 'town_on', 1, 38, (), None, TYPESCRIPT=t, **core) for t in (13, 36))
        crowd, treated, over = (pool.submit(stops, 'boot_done', 1, 84, (), None, SET_FLAGS=flags(*f), **start((31, 41))) for f in (
            ('COMING',), ('COMING', 'TREATED'), ('COMING', 'TREATED', 'ENDED')))
        below = pool.submit(stops, 'boot_done', 1, 38, (), None, SET_FLAGS=flags('COMING', 'ENDED'), **core)
        joins = pool.submit(stops, 'use_done', 1, 86, (), None, SET_FLAGS=flags('COMING'), **start((5, 39)))
        mayor = [pool.submit(talks, c) for c in beside]
        quiet, comes, crowd, treated, over, below, joins = (j.result()[0] for j in (quiet, comes, crowd, treated, over, below, joins))
        mayor = [m.result() for m in mayor]
    check(quiet.msg == 'you leave voss.' and at(quiet, VOSS_HOME) == V, f'Voss has named the mayor, and that alone ends nothing: {quiet.msg}')
    check(comes.msg == 'voss comes with you.' and at(comes, VOSS_HOME) == [TOWN['tiles']['FLOOR']] * 2 and comes.room == room(TOWN, 'CORE'),
          f'COME: he is gone from under the dome: {comes.msg}')
    check(where(crowd) == {**CROWD, 'j': HOMES['j']} and at(crowd, VOSS_THERE) == V, f'the town is gathered, Jory is too sick: {where(crowd)}')
    check(where(treated) == {**CROWD, 'j': JORY} and at(treated, VOSS_THERE) == V, 'Jory is there, too, once the fever is treated')
    check(where(joins) == where(treated) and joins.msg == "maren treats jory's fever.", f'treated after that: there at once: {joins.msg}')
    check(where(over) == {**HOMES, 'b': (32, 40)} and not set(V) & set(at(over, VOSS_THERE)), 'after the ending everybody but Brandt is at home')
    check(at(below, VOSS_HOME) == V, 'and Voss is back under the dome')
    check(mayor == [[1, 6, 1]] * 3, f'T beside the mayor confronts him from {beside}: {mayor}')
    near = {(x + dx, y + dy) for x, y in VOSS_THERE for dx, dy in ((0, 1), (0, -1), (1, 0), (-1, 0))}
    check(not near & set(beside), 'nowhere beside both him and Voss')

    w = solve_place._Place(TOWN, set())
    for f in ('COMING', 'TREATED'):
        w.flags.add(f)
    w.stage(w.scene())
    seen = solve_place._reach({'cinderhill': w}, 'cinderhill', tuple(TOWN['map']['start']))[0]['cinderhill']
    check({(30, 39), (43, 41), (51, 43)} <= seen and solve_place._beside({(42, 42)}, seen), 'the town hall, the storehouse, the greenhouse and the cart are in reach through the crowd')


def main():
    road()
    cinderhill()


if __name__ == '__main__':
    main()
