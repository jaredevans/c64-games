"""No location on the disk has a dead end (tools/solve_place.py): from what the squad knows on arriving, every
topic can be answered, every skill spot used, everybody reached and the good ending got. And the solver
notices when that isn't so: four broken copies of Cinderhill, each blamed on the right thing."""
import shutil
import sys
import tempfile
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import make_place  # noqa: E402
import solve_place  # noqa: E402


def check(cond, msg):
    print(('ok: ' if cond else 'FAIL: ') + msg)
    if not cond:
        sys.exit(1)


def broken(why, culprits, *changes):
    """Cinderhill with these (file, old, new) changes can't be solved, and the solver names the culprits."""
    with tempfile.TemporaryDirectory() as td:
        root = Path(td)
        for d in ('places', 'maps', 'dialogue'):
            shutil.copytree(NL / d, root / d)
        for f, old, new in changes:
            text = (root / f).read_text()
            assert old in text, (why, old)
            (root / f).write_text(text.replace(old, new))
        try:
            solve_place.solve('cinderhill', root)
        except solve_place.Unsolvable as e:
            check(all(c in str(e) for c in culprits), f'{why}: {e}')
        else:
            check(False, f'{why}: noticed')


def main():
    for name in make_place.place_list():
        steps = solve_place.solve(name)
        check(len(steps) > 0, f'{name}: solved in {len(steps)} finds')
    steps = solve_place.solve('cinderhill')
    text = '\n'.join(steps)
    for want in ('-> CARTS', '-> BARRELS', '-> TRACKS', '-> TAPPED', 'VOSS: CORWIN', 'the good ending'):
        check(want in text, f'cinderhill: {next(s for s in steps if want in s) if want in text else want}')
    order = [next(i for i, s in enumerate(steps) if w in s) for w in ('VESNA', 'HATCH_OPEN', 'VOSS: NAME')]
    check(order == sorted(order), 'the gate comes before the hatch, and the hatch before Voss')

    place, pip = 'places/cinderhill.txt', 'dialogue/cinderhill/pip.txt'
    broken('TRACKS needs what only the answer it opens reveals', ['ROOK on RUTS_H', 'BRANDT: VOSS'],
           (place, 'use ROOK on RUTS_H RUTS_V', 'use ROOK on RUTS_H RUTS_V needs CIRCLE'),
           ('dialogue/cinderhill/brandt.txt', 'topic VOSS\n', 'topic VOSS\n'),
           ('dialogue/cinderhill/brandt.txt', 'needs TRACKS\n  say ', 'needs TRACKS\n  say CIRCLE. '))
    broken("nobody treats Jory", ['TREATED', 'JORY'],
           (place, "use MAREN person j once\n  set TREATED\n  say maren treats jory's fever.\n", ''))
    broken('nobody says HATCH', ['HATCH'], (pip, 'HATCH', 'hatch'))
    broken('the gate stays shut', ['DIALS beside HATCH', 'VOSS'],
           (place, '  open GATE\n', ''))


if __name__ == '__main__':
    main()
