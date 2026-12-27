"""The buildings of Cinderhill that can be entered: the way in, what is in there and what it opens.

Voss's house and the town hall stand open: a logbook for anyone, a note only Vesna makes sense of, and a desk
only Dials can open. Storehouse: only Rook, once the squad knows the cart tracks, finds the loose board; in there Maren can tell
what the drums are."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402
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


def doors(pool):
    """Voss's house and the town hall: in and out again."""
    for key, door, inside, name, enter, leave in (
            ('HOUSE', (16, 12), (19, 11), "VOSS'S HOUSE", "the squad steps into voss's house.", 'the squad steps back outside.'),
            ('HALL', (30, 40), (20, 12), 'TOWN HALL', 'the squad enters the town hall.', 'the squad steps back outside.')):
        walk = pool.submit(told, 'step_done', 2, 74, None, door, TOWN)
        view = pool.submit(run, 64, START_ROOM=room(TOWN, key), START_X=inside[0], START_Y=inside[1])
        into, out = walk.result()
        check((into.room, into.at, into.msg) == (room(TOWN, key), inside, enter), f'{key}: in at {into.at}, {into.msg}')
        check(into.status == vice.scr(f'CINDERHILL - {name}'.ljust(27)), f'{key}: the status line says where')
        check((out.room, out.at, out.msg) == (0, door, leave), f'{key}: out at {out.at}, {out.msg}')
        check_view(view.result(), TOWN, key)


def first_frames(pool):
    """Nothing but black between the old view and the new one (the unpacking ends on any raster line)."""
    for key, start, script, extra in (('HOUSE', (16, 12), 74, {}), ('HALL', (30, 40), 74, {}),
                                      ('STOREHOUSE', (43, 41), 72, {'KNOW_ID': WORD('TRACKS')})):
        prg = vice.build({'AUTOWALK': script, 'START_ROOM': 0, 'START_X': start[0], 'START_Y': start[1], **extra})
        frame = vice.clock_at(prg, 'travel') // vice.CYCLES_PER_FRAME
        shots = [s.crop((32, 35, 352, 235)) for s in pool.map(
            lambda k: vice.screenshot(prg, (frame + k) * vice.CYCLES_PER_FRAME + 16876, shift=False), (1, 2, 3, 4, 5))]
        kinds = ''.join('r' if s.tobytes() == shots[-1].tobytes() else 'b' if len(s.getcolors()) == 1 else '?' for s in shots)
        check('?' not in kinds and kinds.endswith('rr') and len(shots[-1].getcolors()) > 1, f'{key}: frame by frame, black or the room: {kinds}')


def house(pool):
    books = [pool.submit(told, 'use_done', 1, 65 + m, 'HOUSE', (16, 9), TOWN) for m in range(4)]
    rook, vesna = (pool.submit(told, 'use_done', 1, s, 'HOUSE', (15, 5), TOWN) for s in (68, 65))
    for who, hits in zip(make_place.MEMBERS, books):
        h = hits.result()[0]
        check((h.msg, h.lit) == (f"{who.lower()}: voss's logbook. coolant falling.", 'logbook') and 'LOGBOOK' in h.known, f'the table: {h.msg}')
    h = rook.result()[0]
    check(h.msg == 'looks like one for vesna.' and 'KNOCK' not in h.known, f'Rook at the note: {h.msg}')
    h = vesna.result()[0]
    check((h.msg, h.lit) == ('vesna: a note: knock two, then three.', 'knock') and 'KNOCK' in h.known, f'Vesna: {h.msg}')


def hall(pool):
    shut, desk = pool.submit(told, 'use_done', 1, 65, 'HALL', (20, 7), TOWN), pool.submit(told, 'use_done', 3, 75, 'HALL', (20, 7), TOWN)
    h = shut.result()[0]
    check(h.msg == "vesna: locked. what's a mayor hiding?" and cell(h, 20, 6) == T['DESK'], f'the desk: {h.msg}')
    got = desk.result()
    check(said(got) == ['dials: a ledger. forty barrels a week!', 'the desk drawer hangs open.', "vesna: corwin's own hand. every week."] and
          got[0].lit == 'ledger' and 'LEDGER' in got[0].known, f'Dials, twice, then Vesna: {said(got)}')
    check([cell(got[-1], x, 6) for x in (19, 20, 21)] == [T['DESK_OPEN']] * 3, 'the whole desk is open')


def main():
    with ThreadPoolExecutor(8) as pool:
        doors(pool)
        first_frames(pool)
        house(pool)
        hall(pool)
        storehouse(pool)


if __name__ == '__main__':
    main()
