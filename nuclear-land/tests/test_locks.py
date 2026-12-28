"""What the squad finds opens what people in Cinderhill hide: exactly these topics are locked, each by the find
that belongs to it, and no answer gives a clue away before its find is made. Everybody makes two of the squad
speak up."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from talksim import Talk, data  # noqa: E402
from vice import check  # noqa: E402

LOCKS = {('h', 'TANKS'): ['GAUGE'], ('h', 'GAUGE'): ['GAUGE'], ('b', 'VOSS'): ['TRACKS', 'LOGBOOK'],
         ('t', 'VOSS'): ['RUNOFF', 'LOGBOOK'], ('t', 'LIGHTS'): ['RUNOFF', 'LOGBOOK'],
         **{('o', t): ['STAMP', 'BISCUIT', 'DRUMS'] for t in ('WATER', 'BARRELS', 'COOLANT')},
         ('o', 'STAMP'): ['STAMP'], ('o', 'BISCUIT'): ['BISCUIT'],
         **{('p', t): ['BOLT'] for t in ('GHOST', 'HATCH', 'BOLT')},
         ('b', 'LOGBOOK'): ['LOGBOOK'], ('t', 'LOGBOOK'): ['LOGBOOK'], ('h', 'LEDGER'): ['LEDGER'], ('v', 'COME'): ['flag NAMED']}
OPENS = {'GAUGE': [], 'RUNOFF': ['LIGHTS'], 'STAMP': ['BARRELS'], 'BISCUIT': ['BARRELS'], 'DRUMS': ['BARRELS'],
         'LOGBOOK': ['LIGHTS'], 'LEDGER': [], 'KNOCK': [], 'BOLT': ['HATCH'], 'TREATED': ['CARTS']}
CLUES = ['HATCH', 'BARRELS', 'LIGHTS', 'CARTS']


def everything(found=(), flags=()):
    """All the words the squad can get by asking everyone in town everything, and letting everyone speak"""
    d = data()
    known = [*d['known_ids'], *map(d['keywords'].index, found)]
    while True:
        before = len(known)
        for letter in 'hbtjopc':
            t = Talk(letter, known, flags)
            for topic in t.p['order']:
                t.ask(topic.split()[0])
                if t.wants():
                    t.press(t.wants())
            known = t.known
        if len(known) == before:
            return {d['keywords'][i] for i in known}


def main():
    people = data()['people']
    got = {(c, n): t['needs'] for c, p in people.items() for n, t in p['topics'].items() if t['needs']}
    jory = {k: v for k, v in got.items() if k[0] == 'j'}
    check(jory == {('j', n): ['flag TREATED'] for n in people['j']['topics']}, 'Jory says nothing before the treatment')
    rest = {k: v for k, v in got.items() if k[0] != 'j'}
    check(rest == LOCKS, f'the locks: {", ".join(f"{p} {t}" for p, t in LOCKS)}' + (f', not {rest}' if rest != LOCKS else ''))
    first = everything()
    check(not first & set(CLUES), f'nothing found: talk alone gives none of {" ".join(CLUES)}')
    for what, opens in OPENS.items():
        now = everything([what] if what != 'TREATED' else [], ('TREATED',) if what == 'TREATED' else ())
        check([w for w in CLUES if w in now] == opens, f'{what}: {" ".join(opens) or "no clue word of its own"}')
    for letter, p in people.items():
        asides = [t['aside']['member'] for t in p['topics'].values() if t['aside'] and not t['after']]
        check(len(asides) == 2 and len(set(asides)) == 2, f'{p["name"]}: {" and ".join(asides)} speak up, whatever is known')


if __name__ == '__main__':
    main()
