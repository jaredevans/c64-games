"""No location on the disk has a dead end (tools/solve_place.py): from what the squad knows on arriving, every
topic can be answered, every skill spot used, everybody reached and the ending reached. And the solver
notices when that isn't so: broken copies, each blamed on the right thing. Locations are
played together, since a word all of them share can be found in one and needed in another."""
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


def copy(td, changes):
    """The data files in a folder of their own, with these (file, old, new) changes."""
    root = Path(td)
    for d in ('places', 'maps', 'dialogue'):
        shutil.copytree(NL / d, root / d)
    for f, old, new in changes:
        text = (root / f).read_text()
        assert old in text, (f, old)
        (root / f).write_text(text.replace(old, new))
    return root


def broken(why, culprits, *changes, names=('cinderhill',), solve=solve_place.solve):
    """With these changes the locations can't be solved, and the solver names the culprits."""
    with tempfile.TemporaryDirectory() as td:
        root = copy(td, changes)
        try:
            solve(names, root)
        except solve_place.Unsolvable as e:
            check(all(c in str(e) for c in culprits), f'{why}: {e}')
        else:
            check(False, f'{why}: noticed')


def over():
    """What is overheard about the town's troubles is over with the ending, even if the squad never got to the bottom of it."""
    town = make_place.load('cinderhill')
    stays = {'BOLT', 'BISCUIT', 'flag TREATED', 'HATCH', 'LEDGER'}    # still so after it, or always known by then
    always = 'the road goes on west, out of town.'
    late = [h['say'] for h in town['hears'] if h['room'] == 0 and h['say'] != always and 'flag ENDED' not in h['after']
            and not set(h['until']) & {'flag COMING', 'flag ENDED', *stays}]
    def greeting(*known):
        return next(' '.join(lines) for after, lines in town['people']['p']['greets'] if set(after) <= set(known))
    check(greeting('BOLT') != greeting('BOLT', 'HATCH'), f"Pip sees the bolt only until the secret is told: {greeting('BOLT', 'HATCH')}")
    check(not late, f'nothing from before the ending is overheard after it {late}')


def main():
    over()
    steps = solve_place.solve()
    check(len(steps) > 0, f"{' '.join(make_place.place_list())}: solved in {len(steps)} finds")
    steps = solve_place.solve(['cinderhill'])
    text = '\n'.join(steps)
    for want in ('-> CARTS', '-> BARRELS', '-> TRACKS', '-> TAPPED', 'VOSS: CORWIN', 'VOSS: COME -> flag COMING', 'the confrontation -> flag ENDED', 'the ending'):
        check(want in text, f'cinderhill: {next(s for s in steps if want in s) if want in text else want}')
    check('DIALS find GAUGE -> GAUGE' in steps, 'finds are among them')
    order = [next(i for i, s in enumerate(steps) if w in s) for w in ('VESNA', 'HATCH_OPEN', 'VOSS: NAME')]
    check(order == sorted(order), 'the gate comes before the hatch, and the hatch before Voss')

    place, pip = 'places/cinderhill.txt', 'dialogue/cinderhill/pip.txt'
    broken('TRACKS needs what only the answer it opens reveals', ['ROOK beside RUTS_H', 'BRANDT: RUTS'],
           (place, 'use ROOK beside RUTS_H RUTS_V', 'use ROOK beside RUTS_H RUTS_V needs CIRCLE'),
           ('dialogue/cinderhill/brandt.txt', 'topic GATE\n', 'topic RUTS\n  needs TRACKS\n  hint Look.\n  say CIRCLE.\ntopic GATE\n'))
    broken("nobody treats Jory", ['TREATED', 'JORY'],
           (place, "use MAREN person j once\n  set TREATED\n  say maren treats jory's fever.\n", ''), (place, ' until flag TREATED once', ''), (place, '27 42 after flag TREATED', '27 42'))
    broken('nobody says HATCH', ['HATCH'], (pip, 'HATCH', 'hatch'))
    broken('the gate stays shut', ['DIALS beside HATCH', 'VOSS'],
           (place, '  open GATE\n', ''))

    broken("nobody finds the note in Voss's house", ['KNOCK'], (place, 'find KNOCK', 'look'), (place, ' by VESNA\n  say a note: knock two, then three.\n  again', '\n  ALL'))
    broken('the note is behind the door it opens', ['ANY beside BOLTED', 'needs KNOCK', 'VOSS (nobody'], (place, 'find KNOCK in HOUSE at 15 4', 'find KNOCK in CORE at 25 8'))
    broken('nobody can shift the grate', ['VOSS (nobody'], (place, '  become TUNNEL\n', ''), (place, 'way CELLAR 19 4 to TUNNELS 3 9\n  say the squad crawls in behind the pipes.\n', ''))
    broken('no stairs up from the cellar', ['CELLAR 9 4', 'no way back'],
           (place, 'way CELLAR 8 4 to 35 4\n  say the squad climbs back up into the yard.\n', ''))

    # scenes: everybody and everything has to be in reach in each of them
    scene = 'scene after flag READS\n  say x\n  %s\nuse ROOK beside RUTS_H'
    broken('a scene that walls Odalys in', ['scene after flag READS', 'ODALYS'],
           (place, 'use ROOK beside RUTS_H', scene % '\n  '.join(f'tile {x} {y} BARREL' for x, y in ((54, 16), (56, 16), (55, 15), (55, 17)))))
    broken('a scene that shuts the yard', ['VOSS (nobody can get there)'],
           (place, 'use ROOK beside RUTS_H', scene % 'tile 31 12 BARREL\n  tile 32 12 BARREL\n  tile 33 12 BARREL'))

    # fetching Voss at the first chance, with almost nothing found
    everything = solve_place.solve(['cinderhill'])
    check(everything[-1].endswith('the ending'), 'the story can be finished')
    early = solve_place.solve(['cinderhill'], early='COMING')
    up = next(i for i, s in enumerate(early) if s.endswith('flag COMING'))
    lost = {s.split(' -> ')[0] for s in everything} - {s.split(' -> ')[0] for s in early}
    check(lost and all(s.startswith('MAYOR CORWIN: ') for s in lost), f'fetching Voss first ({up + 1} steps) only costs {len(lost)} answers of the mayor himself' +
          ''.join(f'; {s}' for s in lost if not s.startswith('MAYOR CORWIN: ')))
    check(early[-1].endswith('the ending') and up < 15, 'and the story can still be finished, with everybody who can speak up')

    check(any('COMING' in s for s in solve_place.solve_all(['cinderhill'])), 'the command line tries both')
    # a word only the mayor's ordinary talk has: fine if he is asked first, a dead end for a squad in a hurry
    smith = (('dialogue/cinderhill/corwin.txt', 'say Dear Hesper.', 'say Ask the SMITH.'), ('dialogue/cinderhill/confront.txt', '  by LEDGER\n', '  by SMITH\n'))
    with tempfile.TemporaryDirectory() as td:
        check(solve_place.solve(['cinderhill'], copy(td, smith))[-1].endswith('the ending'), 'a denial that falls to something the mayor says himself: solved, if he is asked first')
    broken('but not by the command line', ['denial 3 (needs SMITH)', 'straight for flag COMING'], *smith, solve=solve_place.solve_all)

    # a confrontation: every denial can be answered
    steps = solve_place.solve(['testroad'])
    text = 'KEEPER: the confrontation -> flag GONE'
    check(text in steps and steps.index(text) > steps.index('KEEPER: ROAD'), 'the keeper is confronted after everything he has to say')
    broken('a denial nobody can answer', ['the confrontation: denial 2 (needs NAIL)'], 
           ('places/testroad.txt', 'find NAIL at 31 18 by MAREN', 'find NAIL in LOFT at 19 8'),
           ('places/testroad.txt', 'way SHED 23 11 to LOFT 22 11\n  say the squad climbs into the loft.\n', ''), names=('testroad',))

    # a step onto a doorway goes straight through: nobody can do anything from there
    secret = (place, 'find BOLT', 'find SECRET in TUNNELS at 2 8\n  say a secret.\nfind BOLT')
    tunnels = 'XXxxxxxfxxxxxxfffffffxxxxxxxxxxxxfxxxxXX\n'
    broken('a find that only a doorway touches', ['nobody can stand on or beside 2 8'], secret)
    broken('the floor beside it is walled in', ['find SECRET', 'nobody can get there'], secret,
           ('maps/cinderhill-tunnels.txt', tunnels, tunnels.replace('XXx', 'XXf', 1)))

    text = (NL / place).read_text()
    bolt = text[text.index('find BOLT'):text.index('find BISCUIT')]
    broken('nobody can find the bolt', ['BOLT'], (place, bolt, ''))
    broken('the bolt is where nobody gets', ['find BOLT', 'PIP: GHOST'], (place, 'find BOLT at 15 6', 'find BOLT at 35 5'),
           (place, '  open GATE\n', ''))

    # Fort Union, on its own and on the way through both
    base = 'places/fortunion.txt'
    steps = solve_place.solve(['fortunion'])
    for want in ('-> PLEDGE', '-> LOG', '-> PAGE', '-> PANEL', '-> flag CALLED', 'HALE: the confrontation -> flag ENDED', 'the ending'):
        check(want in '\n'.join(steps), f"fortunion: {next((s for s in steps if want in s), want)}")
    quick = solve_place.solve(['fortunion'], early='CALLED')
    check(quick[-1].endswith('the ending') and not any('WATCHED' in s for s in quick), 'calling everybody first: the page can still be found, without Hale sending Grant away')
    text = (NL / base).read_text()
    stars = text[text.index('find STARS'):text.index('find BOOTS')]
    broken('nobody counts the stars', ['needs STARS'], (base, stars, ''), ('dialogue/fortunion/grant.txt', ' after STARS', ' after PLEDGE'), ('dialogue/fortunion/quill.txt', ' after STARS', ' after PLEDGE'), names=('fortunion',))
    broken('Grant never leaves the porch', ['find PAGE', 'nobody can get there'], (base, '  person g 33 9\n', ''), (base, '  person g 36 25\n', ''), (base, '  person g 38 19\n', ''), names=('fortunion',))
    broken('Grant is back on the porch when everybody is called', ['find PAGE', 'straight for flag CALLED'], (base, '  person g 36 25\n', ''), (base, '  person g 38 19\n', ''), names=('fortunion',), solve=solve_place.solve_all)
    broken('nothing leads down to the crew', ['LOG'], (base, '  become VENT_OPEN\n', ''), (base, text[text.index('way 54 6 to CREW'):text.index('way CREW 9 3')], ''), names=('fortunion',))

    # two locations: Pip's ROAD needs CINDERHILL, a shared word that only the keeper of the test road says
    both = ('cinderhill', 'testroad')
    there = (place, 'known REACTOR VOSS\n', 'known REACTOR VOSS\nexit 31 24 31 24 testroad 29 18\n')
    road = (pip, 'topic GHOST\n', 'topic ROAD\n  needs CINDERHILL\n  hint Look.\n  say You came by the road, then.\ntopic GHOST\n')
    with tempfile.TemporaryDirectory() as td:
        steps = solve_place.solve(both, copy(td, (there, road)))
        said, used = 'testroad: KEEPER: TOWN -> CINDERHILL', 'cinderhill: PIP: ROAD'
        check(said in steps and used in steps[steps.index(said):], 'a shared word found on the road opens a topic in Cinderhill')
    broken('without the road nobody says CINDERHILL', ['PIP: ROAD (needs CINDERHILL)'], road)
    broken('nothing leads to the road', ['testroad (nobody can get there)'], names=both)
    broken('a find that only an exit touches', ['nobody can stand on or beside 2 1'],
           (place, 'known REACTOR VOSS\n', 'known REACTOR VOSS\nexit 2 2 2 2 testroad 29 18\n'),
           (place, 'find BOLT', 'find SECRET at 2 1\n  say a secret.\nfind BOLT'), names=both)
    broken('no way back from the road', ['testroad 29 18', 'no way back'], there,
           ('places/testroad.txt', 'exit 25 19 25 19 cinderhill 6 41\n', ''), names=both)


if __name__ == '__main__':
    main()
