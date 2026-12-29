"""Fort Union played in the real game (tests/play.py): out of Cinderhill by the west road, and back; the whole story, with
everything found and with as little as it takes; the gathering called before Hale has been asked about the boots; and leaving in the
middle of the confrontation."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402
import make_place  # noqa: E402
from play import Trip  # noqa: E402

check = vice.check
TOWN, FORT = make_place.load('cinderhill'), make_place.load('fortunion')
WHERE = [('loc_place', 1), ('leader_x', 1), ('leader_y', 1), ('cur_room', 1), ('known_n', 1), ('known_ids', 64), ('msg_buf', 40), ('game_mode', 1), ('loc_flags', 8)]


def text(b):
    return ''.join(chr(c + 96) if 1 <= c <= 26 else chr(c) for c in b).strip()


def at(m):
    return m['loc_place'][0], m['cur_room'][0], m['leader_x'][0], m['leader_y'][0]


def known(m, p):
    return [p['keywords'][i] for i in m['known_ids'][:m['known_n'][0]]]


def out(name):
    t = Trip('cinderhill', name=name)
    t.go(15, 7).use()                               # the bolt in the old car
    t.go(2, 22).step('left').now_at('fortunion', None, 32, 43)
    return t


def there():
    m = out('there').run(WHERE)
    check(at(m) == (1, 0, 32, 43) and text(m['msg_buf']) == FORT['arrive'].upper().lower(), f"west out of Cinderhill: {at(m)}, {text(m['msg_buf'])!r}")
    check('BOLT' not in known(m, FORT), f'what was found in Cinderhill is of no use here: {known(m, FORT)}')


def back():
    t = out('back')
    t.go(32, 44).step('down').now_at('cinderhill', None, 3, 22)
    m = t.run(WHERE)
    check(at(m) == (0, 0, 3, 22) and 'BOLT' in known(m, TOWN), f'and back, with what was found there: {at(m)}, {known(m, TOWN)}')



def signs():
    """In Cinderhill, walking towards the western edge, the squad sees that there is somewhere to go."""
    m = Trip('cinderhill', at=(10, 22), name='signs').go(6, 22).run(WHERE)
    check(at(m) == (0, 0, 6, 22) and text(m['msg_buf']) == 'the road goes on west, out of town.', f"near the edge of town: {text(m['msg_buf'])!r}")

def flags(m):
    return {f for i, f in enumerate(FORT['flags']) if m['loc_flags'][i // 8] >> i % 8 & 1}


# the base, bit by bit. Each starts and ends out of doors

def pledge(t):
    t.go(51, 27).step('up').now_at('fortunion', 'CHAPEL', 19, 13)
    t.go(19, 3).use().go(19, 13).step('down').now_at('fortunion', None, 51, 27)


def gate(t):
    t.go(15, 19).lead('VESNA').use()
    for x in (40, 41, 42):
        t.change(x, 17, 'ROAD')


def log(t):
    t.go(34, 9).lead('ROOK').use().go(54, 7).use().change(54, 6, 'VENT_OPEN')
    t.step('up').now_at('fortunion', 'CREW', 10, 3)
    t.go(28, 9).use().go(10, 3).step('left').now_at('fortunion', None, 54, 7)


def panel(t):
    t.go(32, 24).use().go(12, 9).use().change(12, 8, 'SILO_OPEN')
    t.step('up').now_at('fortunion', 'ANGEL', 6, 7)
    t.go(32, 11).step('right').now_at('fortunion', 'KEYS', 12, 8)
    t.go(17, 5).lead('DIALS').use().go(12, 8).step('left').now_at('fortunion', 'ANGEL', 32, 11)
    t.go(6, 7).step('left').now_at('fortunion', None, 12, 9)


def watched(t):
    t.go(32, 28).talk('BOOTS').move('g', 33, 9)


def page(t):
    t.go(15, 18).step('up').now_at('fortunion', 'HOUSE', 19, 11)
    t.go(18, 8).lead('VESNA').use().go(19, 11).step('down').now_at('fortunion', None, 15, 19)


def called(t, freed=False):
    t.go(53, 29).talk('LOG')
    s = FORT['scenes'][1]
    for w in s['people']:
        if w['letter'] != 'q' or freed:
            t.move(w['letter'], *w['at'])
    for x in s['tiles']:
        t.change(x['x'], x['y'], x['tile'])


def extras(t):
    t.go(47, 39).step('up').now_at('fortunion', 'STORES', 19, 11)
    t.go(12, 6).lead('MAREN').use().go(19, 11).step('down').now_at('fortunion', None, 47, 39)
    t.go(49, 40).talk('FOOD', 'OIL').go(16, 30).lead('DIALS').use().go(28, 29).talk('RHYME')


def story(t):
    for part in (pledge, gate, log, extras, panel, watched, page):
        part(t)
    called(t, freed=True)
    return t.go(32, 24).talk('PAGE', 'LOG', 'PANEL', returns=2)


def whole(name='home'):
    return story(Trip('fortunion', at=(32, 43), name=name, END_KEY=13))


def ending():
    m = whole('ending').run([*WHERE, ('vis_buf', 1), ('leader', 1)])
    check(flags(m) >= {'GATEOPEN', 'FREED', 'WATCHED', 'CALLED', 'ENDED'} and at(m) == (1, 0, 32, 29), f'from the gate to the ending, and the squad stays: {sorted(flags(m))}, {at(m)}')
    have = known(m, FORT)
    check({'PLEDGE', 'STARS', 'BOOTS', 'RATIONS', 'PAGE', 'LOG', 'PANEL', 'RHYME', 'OIL'} <= set(have), f'all seven finds, the rhyme and the oil: {" ".join(have)}')
    check(text(m['msg_buf']) == FORT['scenes'][2]['say'], text(m['msg_buf']))


def home():
    """After the ending: out by the main gate, and Cinderhill is as it was."""
    t = whole()
    for w in FORT['scenes'][2]['people']:
        t.move(w['letter'], *w['at'])
    t.now_at('fortunion', None, 32, 29)
    t.grids['fortunion'] = make_place.scene_grid(FORT, FORT['scenes'][2], bytearray(FORT['grid']))
    m = t.go(32, 44).step('down').now_at('cinderhill', None, 3, 22) or t.run(WHERE)
    check(at(m) == (0, 0, 3, 22) and not flags(m) and known(m, TOWN) == ['NAME', 'JOB', 'REACTOR', 'VOSS'], f'after the ending to Cinderhill, where nothing has happened yet: {at(m)}, {known(m, TOWN)}')


def anew():
    """Cinderhill, the bolt, the base, its ending and there F1: a new game in Cinderhill, with nothing found."""
    t = out('anew')
    t.defines['END_KEY'] = 133
    story(t)
    prg = t.build()
    lab = vice.labels(prg)
    hits = vice.break_reads(prg, lab['boot_done'], 2, [(lab[n], size) for n, size in [*WHERE, ('state_cur', lab['STATE_END'] - lab['state_cur'])]], timeout=100)[0]
    first, second = ({n: b for (n, _), b in zip([*WHERE, ('state', 0)], h)} for h in hits)
    x, y = TOWN['map']['start']
    check(at(second) == at(first) == (0, 0, x, y) and known(second, TOWN) == ['NAME', 'JOB', 'REACTOR', 'VOSS'], f"F1 at the base's ending: a new game in Cinderhill, {known(second, TOWN)}")
    check(second['state'] == first['state'], 'and nothing is left of either place')


def quick():
    """As little as it takes, and the gathering before anybody asks about boots: the porch is empty all the same."""
    t = Trip('fortunion', at=(32, 43), name='quick', END_KEY=13)
    pledge(t), gate(t), log(t), called(t)
    t.go(32, 24).talk('PAGE', 'LOG')                        # nothing to show yet
    page(t), panel(t)
    t.go(32, 24).talk('PAGE', 'LOG', 'PANEL', returns=2)
    m = t.run(WHERE)
    check(flags(m) == {'GATEOPEN', 'CALLED', 'ENDED'}, f'the gathering first, then the page and the panel: {sorted(flags(m))}')


def away():
    """The first denial has fallen; the squad goes to Cinderhill and comes back."""
    t = Trip('fortunion', at=(32, 43), name='away')
    pledge(t), gate(t), log(t), called(t), page(t)
    t.go(32, 24).talk('PAGE').go(32, 44).step('down').now_at('cinderhill', None, 3, 22)
    t.go(2, 22).step('left').now_at('fortunion', None, 32, 43)
    m = t.go(32, 24).talk('LOG').run(WHERE)
    check(at(m) == (1, 0, 32, 24) and flags(m) == {'GATEOPEN', 'CALLED'}, f'half way through, to Cinderhill and back: {sorted(flags(m))}')
    done = FORT['face']['done']
    fell = [bool(m['loc_flags'][(done + i) // 8] >> (done + i) % 8 & 1) for i in range(4)]
    check(fell == [True, True, True, False], f'the second denial falls next, the first is not asked again: {fell}')


def main():
    with ThreadPoolExecutor(6) as pool:
        for j in [pool.submit(f) for f in (there, back, signs, ending, home, anew, quick, away)]:
            j.result()


if __name__ == '__main__':
    main()
