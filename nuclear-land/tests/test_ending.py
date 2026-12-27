"""Milestone 5: the ending. Once Voss has answered CORWIN, leaving his conversation ends the game:
a text screen with the good ending if two or more of the proofs (CARTS, BARRELS, TRACKS,
TAPPED, DRUMS) are on the Known list, the open ending with fewer, how many the squad found, THE END, and
that RETURN plays again (tests/test_restart.py). Leaving Voss without having asked about Corwin doesn't end it.

PROOFS=n seeds the first n proofs into Known (a test hook, like KNOW_HATCH); AUTOWALK 40 walks
all the way from the town (KNOCK known), and Dials finds the tap on it, so 1 seeded + TAPPED = 2 counts the real skill."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_dialogue  # noqa: E402
import make_place  # noqa: E402

WAIT = 12.0


ENDING = make_place.load('cinderhill')['ending']
CORE = {'START_ROOM': [r['key'] for r in make_place.load('cinderhill')['rooms']].index('CORE') + 1, 'START_X': 11, 'START_Y': 11}


def screen(kind, found):
    """The ending screen as screen codes, laid out as squad.asm the_end draws it."""
    rows = [' ' * 40] * 25
    lines = ENDING['texts'][kind]
    r = make_dialogue.END_TOP
    for ln in lines:
        rows[r] = ('  ' + ln).ljust(40)
        r += 1
    rows[r + 1] = f'  The squad found {found} of the {len(ENDING["proofs"])} proofs.'.ljust(40)
    rows[22] = 'THE END.'.center(40)
    rows[24] = 'PRESS RETURN TO PLAY AGAIN.'.center(40)
    return b''.join(vice.scr(row) for row in rows)


def run(defines):
    prg = vice.build(defines)
    lab = vice.labels(prg)
    got = vice.reads_once_started(prg, [(WAIT, lab['game_over'], 1), (WAIT, 0xc000, 1000)])
    return prg, got[0][0], got[1]


def main():
    for proofs, kind in ((1, 'open'), (2, 'good')):
        prg, over, scr = run({'AUTOWALK': 38, 'TYPESCRIPT': 13, 'PROOFS': proofs, **CORE})
        want = screen(kind, proofs)
        bad = [r for r in range(25) if scr[r * 40:r * 40 + 40] != want[r * 40:r * 40 + 40]]
        vice.check(over == 1 and not bad, f'{proofs} proof(s): the {kind} ending (bad rows {bad})')
    shot = vice.screenshot(prg, 5_009_500 + 1600 * vice.CYCLES_PER_FRAME)
    shot.save(vice.BUILD / 'ending.png')
    vice.check(vice.has_ink(shot, (make_dialogue.END_TOP, make_dialogue.END_TOP + 1)) and vice.has_ink(shot, (22, 23)),
               'the ending is on screen')

    prg, over, scr = run({'AUTOWALK': 40, 'TYPESCRIPT': 13, 'PROOFS': 1, 'KNOW_HATCH': 1, 'KNOW_ID': make_place.load('cinderhill')['keywords'].index('KNOCK')})
    want = screen('good', 2)
    vice.check(over == 1 and scr == want, 'TAPPED found at the valve counts: 1 seeded + 1 found = the good ending')

    prg, over, _ = run({'AUTOWALK': 38, 'TYPESCRIPT': 12, 'PROOFS': 4, **CORE})
    vice.check(over == 0, 'leaving Voss without asking about Corwin: no ending')


if __name__ == '__main__':
    main()
