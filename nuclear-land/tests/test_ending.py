"""The end of the story: the mayor has confessed in front of the whole town, and leaving him shows the ending, with
a sentence for everybody who could speak up. RETURN goes back to a changed Cinderhill, F1 starts a new game
(tests/test_restart.py). The whole confrontation is typed here, too, and compared with the model."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_dialogue  # noqa: E402
from talksim import Face, data  # noqa: E402
from test_confront import ids, know, mask, play  # noqa: E402
from test_scenes import HOMES, stops  # noqa: E402

check, D = vice.check, data()
MAYOR = {'START_ROOM': 0, 'START_X': 31, 'START_Y': 41}         # below him, the crowd around
TYPED = ['tapped', 'drums', 'ledger', '', '']                   # (TYPESCRIPT 34)
NEEDED = ('TAPPED', 'DRUMS', 'LEDGER')
FEW = {'known': NEEDED, 'flags': ('INSIDE', 'OPENED', 'NAMED', 'COMING')}
ALL = {'known': (*NEEDED, 'CARTS', 'BARRELS', 'RUNOFF'), 'flags': (*FEW['flags'], 'TREATED', 'READS', 'NIGHT')}
SENTENCES = ('Hesper reads out', 'Jory tells', 'Odalys puts', 'Tamsin shows', 'Brandt tells')
RETURN, F1 = 13, 133


def screen(f):
    """The ending screen as screen codes, laid out as squad.asm the_end draws it, for what the squad f knows."""
    text = []
    for part in D['ending']['text']:
        if f.applies(part['after']):
            for ln in part['lines']:
                if ln or text and text[-1]:             # (one blank row at a time)
                    text.append(ln)
    rows = [' ' * 40] * 25
    for r, ln in enumerate(text, make_dialogue.END_TOP):
        rows[r] = ('  ' + ln).ljust(40)
    rows[22] = 'THE END.'.center(40)
    rows[24] = ' RETURN: STAY HERE       F1: A NEW GAME '
    return b''.join(vice.scr(row) for row in rows), ' '.join(text)


def ending(name, who, **defines):
    """Confronts the mayor and leaves: what is on the screen then."""
    (over, scr), _, f, _ = play(name, 34, TYPED, walk=84, place='cinderhill', after=lambda lab: [
        (3.0, lab['game_over'], 1), (3.0, 0xc000, 1000)], **who, **know(D, *who['known']), **MAYOR, **defines)
    return over[0], scr, f


def borders():
    """The border's colour at the start and after the ending, back in the town."""
    prg = vice.build({'AUTOWALK': 84, 'TYPESCRIPT': 34, 'SET_FLAGS': mask(ALL['flags'], D), 'END_KEY': RETURN, **know(D, *ALL['known']), **MAYOR})
    lab = vice.labels(prg)
    return [vice.break_reads(prg, lab[at], 1, [(0xd020, 1)])[0][0][0][0] & 15 for at in ('boot_done', 'town_on')]


def main():
    with ThreadPoolExecutor(6) as pool:
        whole = pool.submit(ending, 'everybody', ALL)
        few = pool.submit(ending, 'nobody', FEW)
        held = pool.submit(ending, 'RETURN held down', FEW, END_HELD=1)
        stay = pool.submit(play, 'staying', 34, TYPED, walk=84, place='cinderhill', again=True, then=['name'], END_KEY=RETURN, **ALL, **know(D, *ALL['known']), **MAYOR)
        back = pool.submit(stops, 'town_on', 1, 84, (), None, TYPESCRIPT=34, SET_FLAGS=mask(ALL['flags'], D), END_KEY=RETURN, **know(D, *ALL['known']), **MAYOR)
        border = pool.submit(borders)
        for name, job, n in (('everybody who can speaks up', whole, 5), ('nobody else found out', few, 0)):
            over, scr, f = job.result()
            want, text = screen(f)
            bad = [r for r in range(25) if scr[r * 40:r * 40 + 40] != want[r * 40:r * 40 + 40]]
            check(over == 1 and not bad and sum(s in text for s in SENTENCES) == n, f'the ending, {name}: {n} of them (bad rows {bad})')
        over, scr, f = held.result()
        check(over == 1 and scr == screen(f)[0], 'RETURN still held down from the last conversation: the ending stays')
        stay.result()
        h = back.result()[0]
        check(h.msg == "the crowd goes home. it's quiet again." and h.at == (30, 43) and h.room == 0, f'RETURN: back in the town, at {h.at}: {h.msg}')
        homes = {**HOMES, 'b': (32, 40)}
        now = dict(zip([w['letter'] for w in D['map']['people']], h.who))
        check(now == homes, 'Brandt stands beside the mayor, everybody else went home' + ('' if now == homes else f': {now}'))
        check(D['tiles']['VOSS_BODY'] not in h.map, 'Voss is no longer in the town')
        first, later = border.result()
        check(first == later, f'the border has its colour again ({later}, {first} before)')

    prg = vice.build({'AUTOWALK': 84, 'TYPESCRIPT': 34, 'SET_FLAGS': mask(ALL['flags'], D), **know(D, *ALL['known']), **MAYOR})
    shot = vice.screenshot(prg, 5_009_500 + 2200 * vice.CYCLES_PER_FRAME)
    shot.save(vice.BUILD / 'ending.png')
    check(vice.has_ink(shot, (make_dialogue.END_TOP, make_dialogue.END_TOP + 1)) and vice.has_ink(shot, (22, 23)), 'the ending is on screen')


if __name__ == '__main__':
    main()
