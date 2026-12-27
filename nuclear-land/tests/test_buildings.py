"""The buildings of Cinderhill that can be entered: the way in, what is in there and what it opens.

Storehouse: only Rook, once the squad knows the cart tracks, finds the loose board; in there Maren can tell
what the drums are."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402
from test_rooms import TOWN, check_view, room, run, said, told  # noqa: E402

check, T, WORD = vice.check, TOWN['tiles'], TOWN['keywords'].index


def cell(hit, x, y):
    """The tile at a cell of the town, or of the room the squad is in."""
    return hit.map[(y + (48 if hit.room else 0)) * 64 + x]


def storehouse(pool):
    board = {'START_ROOM': 0, 'START_X': 43, 'START_Y': 41}
    tracks = {'KNOW_ID': WORD('TRACKS')}
    without, stays, opens, walk, inside, maren, vesna = [j.result() for j in (
        pool.submit(told, 'use_done', 2, 72, None, (43, 41), TOWN), pool.submit(run, 72, **board),
        pool.submit(told, 'use_done', 2, 72, None, (43, 41), TOWN, **tracks), pool.submit(told, 'step_done', 3, 72, None, (43, 41), TOWN, **tracks),
        pool.submit(run, 72, **board, **tracks),
        pool.submit(told, 'use_done', 3, 73, 'STOREHOUSE', (21, 4), TOWN), pool.submit(told, 'use_done', 1, 64, 'STOREHOUSE', (21, 4), TOWN))]
    check(said(without) == ['rook: wheels stopped here. whose?'] * 2, f'the board without the tracks: {said(without)}')
    check(stays['at'] == (43, 41) and stays['ways_taken'] == 0 and stays['map'][40 * 64 + 43] == T['PLANK'], '... and it stays shut')
    check(said(opens) == ['rook pulls a loose board. a way in.', 'the loose board hangs open.'] and cell(opens[-1], 43, 40) == T['GAP'],
          f'with them: {said(opens)}')
    into, out, again = walk
    n = room(TOWN, 'STOREHOUSE')
    check((into.room, into.at, into.msg) == (n, (28, 12), 'the squad squeezes into the storehouse.'), f'in: {into.at}, {into.msg}')
    check(into.status == vice.scr('CINDERHILL - STOREHOUSE'.ljust(27)), 'the status line says where')
    check((out.room, out.at, out.msg) == (0, (43, 41), 'the squad squeezes back outside.') and cell(out, 43, 40) == T['GAP'], f'out: {out.at}, still open')
    check((again.room, again.at) == (n, (28, 12)), 'and in again')
    check_view(inside, TOWN, 'the storehouse')
    check(said(maren) == ["maren: warm drums. it's reactor water."] + ["still warm. this week's water."] * 2 and maren[0].lit == 'drums' and
          maren[-1].known.count('DRUMS') == 1, f'Maren at three drums: {said(maren)}, lit: {maren[0].lit}')
    check(said(vesna) == ["vesna: the town hall's mark. maren?"] and 'DRUMS' not in vesna[0].known, f'Vesna there: {said(vesna)}')


def main():
    with ThreadPoolExecutor(7) as pool:
        storehouse(pool)


if __name__ == '__main__':
    main()
