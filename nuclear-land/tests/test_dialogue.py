"""Dialogue scripts -> gen/dialogue.inc, and the Python rules model (talksim) the asm is tested
against. Rules: a topic without a need answers at once; one with 'needs' answers when any of its words
is on the Known list (or its flag is set) and is brushed off until then; a brushed-off topic keeps the
person "holding something back" until it is asked again and answered; CAPITALISED words in answers
join the Known list. Matching: equal, or both >= 4 letters and the first 4 agree."""
import shutil
import sys
import tempfile
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
sys.path.insert(0, str(Path(__file__).resolve().parent))
import make_dialogue  # noqa: E402
import make_place  # noqa: E402
from talksim import Talk  # noqa: E402
from vice import check  # noqa: E402


def main():
    d = make_place.build('cinderhill')
    h = d['people']['h']
    check(all(len(line) <= 24 for p in d['people'].values() for line in make_dialogue.all_lines(p)),
          'every text line fits 24 columns')
    # the skill spots' words have ids after every answer's word, and no topic reveals them
    kw = d['keywords']
    check(kw[-2:] == ['TAPPED', 'TRACKS'], f'TAPPED and TRACKS end the dictionary ({len(kw)} words)')
    check(not any(w in t['reveals'] for p in d['people'].values() for t in p['topics'].values()
                  for w in ('TRACKS', 'TAPPED')), 'no answer reveals TRACKS or TAPPED')

    # the two ending texts (dialogue/cinderhill/ending.txt), wrapped to the ending screen's 36 columns,
    # each fitting its rows
    end = d['ending']['texts']
    for k, ls in end.items():
        check(all(len(ln) <= make_dialogue.END_WIDTH for ln in ls) and 3 <= len(ls) <= make_dialogue.END_ROWS
              and '' in ls, f'ending {k}: {len(ls)} lines of at most {make_dialogue.END_WIDTH} columns, paragraphs apart')
    check(' '.join(end['good'][:2]) == 'The squad brings Abel Voss up out of the dark.', 'good ending starts as written')

    def topic(who, name):
        return d['people'][who]['topics'][name]

    t = Talk('h')
    known0 = list(t.known)
    ans = t.ask('TANKS')
    check(ans == h['topics']['TANKS']['say'] and kw.index('CORWIN') in t.known and kw.index('CARAVAN') in t.known
          and t.known[:len(known0)] == known0, 'TANKS answers, Known gains CORWIN and CARAVAN')
    check(t.ask('wate') == t.ask('WATER'), 'WATE matches WATER')
    asked = set(t.asked)
    check(t.ask('WAT') == h['unknown'] and t.ask('BANANA') == h['unknown'] and t.asked == asked,
          'WAT and BANANA: unknown, nothing changes')

    b = Talk('b')
    check(b.ask('VOSS') == topic('b', 'VOSS')['else'] and b.holding_back() and 'VOSS' not in b.asked,
          'Brandt holds back on VOSS')
    check(b.ask('GATE') == topic('b', 'GATE')['say'], 'free topics answer at once')
    b.known.append(kw.index('TRACKS'))
    check(b.holding_back(), 'still holding back until asked again')
    check(b.ask('VOSS') == topic('b', 'VOSS')['say'] and not b.holding_back() and 'VOSS' in b.asked,
          'TRACKS opens VOSS')
    j = Talk('j')
    check(j.ask('CARTS') == j.p['deflect'] and kw.index('CARTS') not in j.known, 'Jory is locked by the fever')
    j = Talk('j', flags=('TREATED',))
    check(j.ask('CARTS') == topic('j', 'CARTS')['say'], 'treated, Jory talks')
    locked = sorted((c, n) for c, p in d['people'].items() if c != 'j' for n, t in p['topics'].items() if t['needs'])
    check(locked == [('b', 'VOSS')], f'nothing else is locked yet ({locked})')

    base = 'person h\nname X\nrole Y\ngreet Hi.\ndeflect No.\nunknown What?\n'
    for why, body in (('PUMP and PUMPS (same first 4 letters)', 'topic PUMP\n  say A.\ntopic PUMPS\n  say B.\n'),
                      ('a 25-letter word (no line fits 24 columns)', 'topic PUMP\n  say ' + 'A' * 25 + '\n'),
                      ('an answer longer than the 15-line conversation area', 'topic PUMP\n  say ' + 'word ' * 80 + '\n'),
                      ('33 topics (32 asked-bits per person)',
                       ''.join(f'topic K{chr(65 + i // 26)}{chr(65 + i % 26)}X\n  say A.\n' for i in range(33))),
                      ('an else without a need', 'topic PUMP\n  say A.\n  else B.\n'),
                      ('a need for a word nobody can learn', 'topic PUMP\n  needs BANANA\n  say A.\n'),
                      ('a need for an unknown flag', 'topic PUMP\n  needs flag BANANA\n  say A.\n'),
                      ('four words in one need', 'topic PUMP\n  needs NAME JOB REACTOR VOSS\n  say A.\n'),
                      ('a leftover trust tier', 'topic PUMP\n  tier WARY\n  say A.\n'),
                      ('a leftover starting trust', 'start WARY\ntopic PUMP\n  say A.\n')):
        with tempfile.TemporaryDirectory() as td:
            root = Path(td)
            shutil.copytree(NL / 'maps', root / 'maps')
            for f, text in (('places/bad.txt', 'title BAD\narrive hello.\nmap testmap\ncast h X colour 1 portrait hesper\n'
                             'known REACTOR VOSS\n'),
                            ('dialogue/shared.txt', 'NAME known\nJOB known\n'), ('dialogue/bad/h.txt', base + body)):
                (root / f).parent.mkdir(parents=True, exist_ok=True)
                (root / f).write_text(text)
            try:
                make_place.load('bad', root)
                check(False, f'rejected: {why}')
            except ValueError as e:
                check(True, f'rejected: {why} ({str(e)[-60:]})')


if __name__ == '__main__':
    main()
