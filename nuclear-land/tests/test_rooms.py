"""Rooms (room.asm): one screen each, in the 18 rows below the town's map, reached and left by ways.

A step onto a way's cell takes the squad to the cell it leads to: the camera is pinned there, the screen on
show is the room, the leader sprite stands on the leader's cell, the status line names the room and there is
no radiation. In a room the squad walks with the camera still (the sprite glides), T next to Voss opens his
conversation (a figure on the map, not a townsperson sprite), and leaving it puts the squad back where it
was. After a way nobody walks on until the direction key is released, so holding it never leads back."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from types import SimpleNamespace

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

    in_rooms()


def text(msg):
    return ''.join(chr(c + 96) if 1 <= c <= 26 else chr(c) for c in msg).rstrip()


def told(label, n, autowalk, key='SHED', at=(19, 9), p=ROAD, extra_meta=None, **defines):
    """Starts beside something in room 'key' (None: in the town) and stops each of the first n times the game
    gets to this label. For every stop: the message, its lit word, the status line, the map, where the squad is
    and the words it knows."""
    if p is ROAD:
        defines['START_PLACE'] = 1
    prg = vice.build({'AUTOWALK': autowalk, 'START_ROOM': room(p, key) if key else 0, 'START_X': at[0], 'START_Y': at[1],
                      **defines}, extra_places=('testroad',) if p is ROAD else (), extra_meta=extra_meta)
    lab = vice.labels(prg)
    hits, _ = vice.break_reads(prg, lab[label], n, [(lab[name], size) for name, size in (
        ('msg_buf', 40), ('msg_mark_from', 1), ('msg_mark_n', 1), ('vis_buf', 1), ('cur_room', 1), ('leader_x', 1), ('leader_y', 1),
        ('known_n', 1), ('known_ids', 64), ('map_data', 66 * 64))] + [(0xc000, 27), (0xc400, 27)], timeout=50)
    out = []
    for msg, m0, mn, vis, cur, x, y, kn, ids, mp, *scr in hits:
        t = text(msg)
        out.append(SimpleNamespace(msg=t, lit=t[m0[0]:m0[0] + mn[0]], room=cur[0], at=(x[0], y[0] - (48 if cur[0] else 0)), map=mp,
                                   known=[p['keywords'][w] for w in ids[:kn[0]]], status=scr[vis[0]]))
    return out


def said(hits):
    return [h.msg for h in hits]


def in_rooms():
    """Finds, looks, skill spots and sounds in rooms: the shed and the loft of the test road."""
    check, tiles = vice.check, ROAD['tiles']
    toll = {'KNOW_ID': ROAD['keywords'].index('TOLLGATE')}
    trip = {'testroad': ('exit 31 40 31 40 cinderhill 6 41',), 'cinderhill': ('exit 5 41 5 41 testroad 31 39',)}
    valve = (48 + 8) * 64 + 19
    with ThreadPoolExecutor(8) as pool:
        shut, loft, *leads = [pool.submit(*a, **k) for a, k in [
            ((told, 'use_done', 6, 64), {}), ((told, 'use_done', 1, 64, 'LOFT'), toll),
            *(((told, 'use_done', 3, 65 + m), toll) for m in range(4))]]
        walks, still, away = (pool.submit(told, 'step_done', 5, 69), pool.submit(told, 'step_done', 4, 70, **toll),
                              pool.submit(told, 'step_done', 32, 71, extra_meta=trip, **toll))
        shut, loft, leads, walks, still, away = shut.result(), loft.result(), [x.result() for x in leads], walks.result(), still.result(), away.result()
    round_ = ["the wheel won't turn.", 'vesna: just the lantern hook.', "vesna: somebody's initials on this one.", "vesna: a barrel. it's empty."]
    check(said(shut) == ['vesna: a lantern, still full.', *round_, round_[0]], f'without the word: {said(shut)}')
    check(shut[-1].map[valve] == tiles['VALVE'], '... and the wheel stays as it is')
    check(said(loft) == ['vesna: nothing to see here.'], f"the loft has none of the shed's things: {said(loft)}")
    for who, hits in zip(make_place.MEMBERS, leads):
        check(said(hits) == ['the wheel turns. something stops.', f'{who.lower()}: a lantern, still full.', 'the wheel has been turned.'] and
              hits[-1].map[valve] == tiles['PUMP'], f'{who.lower()} can turn it: {said(hits)}')
    drip, near = 'drip. drip.', 'drip! right behind that wall.'
    check(said(walks) == [drip, 'vesna: nothing to see here.', near, drip, 'vesna: nothing to see here.'],
          f'a sound on entering its zone, none while walking in it: {said(walks)}')
    check(set(said(still)) == {'the wheel turns. something stops.'}, f'no more sounds once it is turned: {said(still)}')

    lines = said(away)
    i = lines.index('the squad climbs into the loft.')
    check(lines[i + 1] == 'the loft creaks.', 'through a way: its own message first, the sound at the next step')
    check(away[i + 5].map[valve] == tiles['CART'] and away[i + 5].at == (19, 9), 'the loft has its own thing where the wheel is')
    i = lines.index('the squad climbs back to the shed.')
    check(away[i].map[valve] == tiles['PUMP'], 'back in the shed the wheel is still turned')
    check('wind in the shed roof.' in lines and 'the squad arrives in cinderhill.' in lines, 'a sound outdoors, and off to Cinderhill')
    check(away[-1].room == room(ROAD, 'SHED') and away[-1].map[valve] == tiles['PUMP'] and
          lines[-1] == 'the squad steps into the shed.', f'after a trip to Cinderhill, too: {lines[-1]}')


if __name__ == '__main__':
    main()
