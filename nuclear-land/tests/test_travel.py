"""Exits lead from one location to another, and each remembers what the squad did there.

The trip (AUTOWALK 51; 50 stops on the road): open the gate, ask Brandt about GATE, find the TRACKS, treat
Jory, walk out through an exit added to Cinderhill for this test, ask the keeper of the test road about
TOLL (a word of the road's own) and TOWN (reveals CINDERHILL, a word all locations share), walk back.
HURT=1 starts the squad with 20, 21, 22 and 23 health, which has to survive every trip."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402

EXIT = {'cinderhill': ('exit 5 41 5 41 testroad 29 18',)}
WAIT = 16.0
TOWN, ROAD = make_place.load('cinderhill'), make_place.load('testroad')
NAMES = ['loc_place', 'leader_x', 'leader_y', 'cam_x', 'cam_y', 'vis_buf', 'game_mode', 'leader', 'known_n', 'cur_room',
         'talk_loaded', 'talk_disk_loads', 'place_loads']
BLOCKS = [('squad_hp', 4), ('known_ids', 64), ('met', 8), ('asked', 32), ('held', 32), ('loc_flags', 8), ('people_x', 14),
          ('map_data', 3072)]


def state(autowalk, extra=(), **defines):
    prg = vice.build({'AUTOWALK': autowalk, 'TYPESCRIPT': 15, 'HURT': 1, **defines}, extra_places=('testroad',), extra_meta=EXIT)
    lab = vice.labels(prg)
    got = vice.memread(prg, 0xc000, 0x800, wait_s=WAIT, extra=extra, extra_reads=[(WAIT, lab[n], 1) for n in NAMES] +
                       [(WAIT, lab[n], ln) for n, ln in BLOCKS])
    st = dict(zip([*NAMES, *(n for n, _ in BLOCKS)], [g[0] for g in got[1:1 + len(NAMES)]] + [list(g) for g in got[1 + len(NAMES):]]))
    st['screen'] = got[0][0x400 * st['vis_buf']:][:1000]
    st['known'] = st['known_ids'][:st['known_n']]
    return st


def view(st, map_):
    """The map window on the screen shows the map at the camera."""
    want = bytes(map_[(st['cam_y'] + r) * 64 + st['cam_x'] + c] for r in range(18) for c in range(40))
    return st['screen'][80:800] == want


def bits(p, letter, topics):
    c = [m['letter'] for m in p['cast']].index(letter)
    v = sum(1 << p['people'][letter]['order'].index(t) for t in topics)
    return [0] * (c * 4) + list(v.to_bytes(4, 'little')) + [0] * (32 - c * 4 - 4)


def met(p, letters):
    return [int(i < len(p['cast']) and p['cast'][i]['letter'] in letters) for i in range(8)]


def ids(p, words):
    return [p['keywords'].index(w) for w in words]


def on_the_road(st):
    check = vice.check
    check(st['loc_place'] == vice.EXTRA and (st['leader_x'], st['leader_y']) == (29, 18) and st['game_mode'] == 0, 'on the road, on the exit\'s arrival cell')
    check(st['screen'][:27] == vice.scr('TESTROAD - TEST MAP'.ljust(27)), f"status line {st['screen'][:27]!r}")
    check(view(st, ROAD['map']['data']) and st['map_data'] == list(ROAD['map']['data']), 'the road\'s map, in memory and on screen')
    check(st['known'] == ids(ROAD, ['NAME', 'JOB', 'SIGNPOST', 'TOLL', 'CINDERHILL']), f"the road's words only: {st['known']}")
    check(st['met'] == met(ROAD, 'k') and st['asked'] == bits(ROAD, 'k', ['TOLL', 'TOWN']) and not any(st['held'] + st['loc_flags']),
          'nothing done in Cinderhill shows here')
    check(st['people_x'][0] == 30 and st['people_x'][7] == 18, 'the keeper stands there')
    check(st['squad_hp'] == [20, 21, 22, 23] and st['leader'] == 2, f"health {st['squad_hp']} and leader as before")


def back_home(st, loads=3):
    check = vice.check
    t = TOWN['tiles']
    check(st['loc_place'] == 0 and (st['leader_x'], st['leader_y']) == (6, 41) and st['game_mode'] == 0, 'back in Cinderhill')
    m = bytearray(TOWN['map']['data'])
    for x, y, code in TOWN['spots'][0]['cells']:
        m[y * 64 + x] = code
    check(st['map_data'] == list(m) and m[13 * 64 + 32] == t['ROAD_LANE_V'], 'the gate still stands open')
    check(view(st, m), 'the screen shows the map')
    heard = [h for h in TOWN['hears'] if h['flag'] is not None and st['loc_flags'][h['flag'] // 8] >> h['flag'] % 8 & 1]
    check([h['say'] for h in heard] == ['"biscuit! here, dog! two nights now."', 'somebody is coughing in the end shack.',
                                        '"the warden\'s worried about the back."'], 'what was overheard on the way still counts as heard')
    done = sum(1 << h['flag'] for h in heard) + sum(1 << (len(TOWN['flags']) + i) for i in (0, 3, 4)) | sum(1 << TOWN['flags'].index(f) for f in ('INSIDE', 'TREATED'))
    check(st['loc_flags'] == list(done.to_bytes(8, 'little')), f"gate, INSIDE, TREATED and tracks are done {st['loc_flags']}")
    check(st['asked'] == bits(TOWN, 'b', ['GATE']) and st['met'] == met(TOWN, 'b') and not any(st['held']), 'Brandt was asked about GATE')
    gate = TOWN['people']['b']['topics']['GATE']['reveals']
    words = list(dict.fromkeys(['NAME', 'JOB', 'REACTOR', 'VOSS', *gate, 'TRACKS', 'CINDERHILL']))
    check(st['known'] == ids(TOWN, words), f"Known: what was found here, and the shared word {[TOWN['keywords'][i] for i in st['known']]}")
    check(st['squad_hp'] == [20, 21, 22, 23] and st['leader'] == 2, f"health {st['squad_hp']} and leader as before")
    check(st['place_loads'] == loads, f"{st['place_loads']} times a place was loaded")


def main():
    vice.check([e['place'] for e in TOWN['map']['exits']] == ['fortunion'], "the game's own exit leads to Fort Union (tests/test_fortunion_way.py)")
    with ThreadPoolExecutor(4) as pool:
        road, home, reu, failed = [j.result() for j in (
            pool.submit(state, 50), pool.submit(state, 51), pool.submit(state, 52, ['-reu', '-reusize', '512']),
            pool.submit(state, 51, LOADFAIL_FIRST=2, LOADFAIL=3))]
    on_the_road(road)
    back_home(home)
    # the road can't be read twice (and a key is pressed each time): nothing is lost
    back_home(failed, loads=5)
    # the face in the talk buffer (or the REU) is the road keeper's (cast 3), not Jory's (cast 3 too)
    vice.check(reu['loc_place'] == 0 and reu['game_mode'] == 1 and reu['talk_disk_loads'] == 3 and
               reu['met'] == met(TOWN, 'bj'), f"with an REU: after the trip Jory's own file is read ({reu['talk_disk_loads']} reads)")


if __name__ == '__main__':
    main()
