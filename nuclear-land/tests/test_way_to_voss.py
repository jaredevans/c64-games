"""The way to Voss: the cellar under the hatch looks empty; behind its pipes is a grate, which Rook can shift;
behind that are the old tunnels, where the banging gets louder; and at their end a bolted door, which opens to
whoever knows the knock. (tests/test_ending.py and test_restart.py walk all of it, from the town.)"""
import sys
from concurrent.futures import ThreadPoolExecutor
from itertools import groupby
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402
from test_rooms import TOWN, check_view, room, run, said, told  # noqa: E402

check, T, N = vice.check, TOWN['tiles'], {k: room(TOWN, k) for k in ('CELLAR', 'TUNNELS', 'CORE')}
DOOR = (35, 13)                 # beside the bolted door, (36,13)
KNOCK = {'KNOW_ID': TOWN['keywords'].index('KNOCK')}
FAR, NEAR, HERE = 'a dull clang, somewhere far off.', 'clang. clang. closer now.', 'clang! it comes from behind that door.'


def tile(hit, x, y):
    return hit.map[(48 + y) * 64 + x]


def main():
    has_voss = [r['key'] for r in TOWN['rooms'] if T['VOSS_BODY'] in r['data']]
    check(has_voss == ['CORE'], f"Voss is in one room only: {' '.join(has_voss)}")
    with ThreadPoolExecutor(8) as pool:
        steps, uses = (pool.submit(told, label, n, 76, 'CELLAR', (19, 5), TOWN) for label, n in (('step_done', 61), ('use_done', 4)))
        knocks = [pool.submit(told, 'use_done', 2, 65 + m, 'TUNNELS', DOOR, TOWN, **KNOCK) for m in range(4)]
        quiet = pool.submit(told, 'step_done', 5, 77, 'TUNNELS', DOOR, TOWN, **KNOCK)
        voss = pool.submit(run, 38, TYPESCRIPT=12, START_ROOM=N['CORE'], START_X=11, START_Y=11)
        steps, uses, knocks, quiet, voss = steps.result(), uses.result(), [k.result() for k in knocks], quiet.result(), voss.result()

    check(said(uses)[:2] == ['dials: pipes go in. so could we. rook?', 'rook shifts a grate behind the pipes.'] and
          tile(uses[0], 19, 4) == T['GRATE'] and tile(uses[1], 19, 4) == T['TUNNEL'], f'the grate: {said(uses)[:2]}')
    first = steps[0]
    check((first.room, first.at, first.msg) == (N['TUNNELS'], (3, 9), 'the squad crawls in behind the pipes.'), f'in at {first.at}: {first.msg}')
    heard = [m for m, _ in groupby(said(steps)[1:])]
    check(heard == [FAR, NEAR, HERE] and steps[1].msg == FAR and steps[-1].at == DOOR, f'through the tunnels to {steps[-1].at}: {heard}')
    check(said(uses)[2:] == ['something moves inside. then silence.', "dials: barred inside. i can't force it."] and
          tile(uses[-1], 36, 13) == T['BOLTED'], f'the door without the knock: {said(uses)[2:]}')
    for who, hits in zip(make_place.MEMBERS, knocks):
        check(said(hits) == ['two knocks, then three. bolts slide.', 'the door stands open.'] and tile(hits[-1], 36, 13) == T['UNBOLTED'],
              f'{who.lower()} knocks: {said(hits)}')
    check([(h.room, h.at) for h in quiet[2:4]] == [(N['CORE'], (11, 11)), (N['TUNNELS'], DOOR)], 'through the door and back')
    check(said(quiet) == ['two knocks, then three. bolts slide.'] * 2 + ['the squad steps through the door.'] +
          ['the squad goes back into the tunnels.'] * 2, f'the banging has stopped: {said(quiet)}')

    check(voss['at'] == (21, 9) and voss['cam'] == (0, 48), f"walking in a room moves the sprite, not the camera: at {voss['at']}")
    check(voss['met'][7] == 1 and voss['talk_person'] == 7 and voss['game_mode'] == 0,
          f"talked to Voss and left (met {list(voss['met'])}, mode {voss['game_mode']})")
    check_view(voss, TOWN, 'back from Voss')
    check(voss['scr'][:27] == vice.scr('CINDERHILL - UNDER THE DOME'), f"status line: {voss['scr'][:27]!r}")
    check(voss['msg'] == vice.scr('YOU LEAVE VOSS.'.ljust(40)), f"message: {voss['msg']!r}")


if __name__ == '__main__':
    main()
