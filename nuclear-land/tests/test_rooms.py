"""Rooms (room.asm): one screen each, in the 18 rows below the town's map, reached and left by ways.

A step onto a way's cell takes the squad to the cell it leads to: the camera is pinned there, the screen on
show is the room, the leader sprite stands on the leader's cell, the status line names the room and there is
no radiation. In a room the squad walks with the camera still (the sprite glides), T next to Voss opens his
conversation (a figure on the map, not a townsperson sprite), and leaving it puts the squad back where it
was. After a way nobody walks on until the direction key is released, so holding it never leads back."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402

WAIT = 8.0
TOWN, ROAD = make_place.load('cinderhill'), make_place.load('testroad')
YARD = {'START_ROOM': 0, 'START_X': 35, 'START_Y': 4, 'KNOW_HATCH': 1}     # beside the hatch


def room(p, key):
    """A room's number, from 1."""
    return [r['key'] for r in p['rooms']].index(key) + 1


def way(p, frm, to):
    """The way between these two (0: the town): ((x, y) it starts on, (x, y) it leads to, message)."""
    w = next(w for w in p['ways'] if (w['from'][0], w['to'][0]) == (frm, to))
    return w['from'][1:], w['to'][1:], w['say']


def run(autowalk, p=TOWN, **defines):
    prg = vice.build({'AUTOWALK': autowalk, **defines}, extra_places=() if p is TOWN else ('testroad',))
    lab = vice.labels(prg)
    names = ['leader_x', 'leader_y', 'cam_x', 'cam_y', 'vis_buf', 'game_mode', 'cur_room', 'talk_person', 'ways_taken']
    got = vice.reads_once_started(prg, [(WAIT, lab[n], 1) for n in names] + [
        (WAIT, lab['squad_hp'], 4), (WAIT, lab['met'], 8), (WAIT, 0xc000, 0x800), (WAIT, 0xd000, 17), (WAIT, lab['map_data'], 66 * 64)])
    st = {n: g[0] for n, g in zip(names, got)}
    st.update(zip(('hp', 'met', 'scr', 'vic', 'map'), got[len(names):]))
    st['scr'] = st['scr'][0x400 * st['vis_buf']:][:1000]
    st['msg'] = st['scr'][22 * 40:23 * 40]
    st['at'] = (st['leader_x'], st['leader_y'] - (48 if st['cur_room'] else 0))
    st['cam'] = (st['cam_x'], st['cam_y'])
    return st


def check_view(st, p, where):
    """The screen, the map in memory and the leader sprite agree, and in a room it is that room."""
    cx, cy = st['cam']
    want = bytes(st['map'][(cy + r) * 64 + cx + c] for r in range(18) for c in range(40))
    vice.check(st['scr'][2 * 40:20 * 40] == want, f'{where}: the screen on show is the map at camera {st["cam"]}')
    if st['cur_room']:
        vice.check(st['map'][48 * 64:] == p['rooms'][st['cur_room'] - 1]['data'], f'{where}: the room is unpacked as drawn')
    sx = 24 + (st['leader_x'] - cx) * 8 + 4
    sy = 50 + (2 + st['leader_y'] - cy) * 8 - 8 + 4
    x = st['vic'][0] + 256 * (st['vic'][16] & 1)
    vice.check((x, st['vic'][1]) == (sx, sy), f"{where}: leader sprite on the leader's cell ({x},{st['vic'][1]} == {sx},{sy})")


def main():
    base = room(TOWN, 'BASEMENT')
    hatch, down, descend = way(TOWN, 0, base)
    stairs, up, climb = way(TOWN, base, 0)
    with ThreadPoolExecutor(5) as pool:
        there, voss, back, held, shed = [j.result() for j in (
            pool.submit(run, 37, KNOW_HATCH=1), pool.submit(run, 38, KNOW_HATCH=1, TYPESCRIPT=12), pool.submit(run, 39, KNOW_HATCH=1),
            pool.submit(run, 62, **YARD), pool.submit(run, 63, ROAD, START_PLACE=1, START_ROOM=0, START_X=29, START_Y=40))]
    check = vice.check

    st = there
    check(st['at'] == down and st['cur_room'] == base and st['cam'] == (0, 48), f"down the hatch: at {st['at']} == {down}, camera pinned at {st['cam']}")
    check_view(st, TOWN, 'basement')
    check(st['scr'][:27] == vice.scr('CINDERHILL - BASEMENT'.ljust(27)), f"status line: {st['scr'][:27]!r}")
    check(st['scr'][32:40] == bytes([TOWN['tiles']['METER_OFF']] * 8) and list(st['hp']) == [32] * 4, 'no radiation in there, nobody hurt')
    check(st['msg'] == vice.scr(descend.upper().ljust(40)), f"message: {st['msg']!r}")

    st = voss                       # to Voss (15 right, 3 down: the camera stays), T, ask NAME, leave
    check(st['cam'] == (0, 48) and st['at'] == (down[0] + 15, down[1] + 3), f"walking in a room moves the sprite, not the camera: at {st['at']}")
    check(st['met'][7] == 1 and st['talk_person'] == 7 and st['game_mode'] == 0, f"talked to Voss and left (met {list(st['met'])}, mode {st['game_mode']})")
    check_view(st, TOWN, 'back from Voss')
    check(st['msg'] == vice.scr('YOU LEAVE VOSS.'.ljust(40)), f"message: {st['msg']!r}")

    st = back
    check(st['at'] == up and st['cur_room'] == 0 and st['cam'] == (up[0] - 19, 0), f"up the stairs: at {st['at']} == {up}, camera {st['cam']}")
    check_view(st, TOWN, 'back in the yard')
    check(st['scr'][:27] == vice.scr('CINDERHILL - REACTOR YARD'.ljust(27)), f"status line: {st['scr'][:27]!r}")
    check(st['msg'] == vice.scr(climb.upper().ljust(40)), f"message: {st['msg']!r}")

    # Left is held for 200 frames: onto the hatch, down, and there the stairs are up and to the left
    st = held
    check(st['ways_taken'] == 1 and st['cur_room'] == base and st['at'] == (down[0], down[1] + 1),
          f"Left held at the hatch: one way ({st['ways_taken']}), and Down walks on to {st['at']}")

    st = shed
    n = room(ROAD, 'SHED')
    door, inside, _ = way(ROAD, 0, n)
    check(st['ways_taken'] == 1 and st['cur_room'] == n and st['at'] == inside, f"Down held through the shed door: one way, at {st['at']} == {inside}")
    check_view(st, ROAD, 'shed')


if __name__ == '__main__':
    main()
