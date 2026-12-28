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
import solve_place  # noqa: E402
from talksim import Talk  # noqa: E402
from vice import check  # noqa: E402


BASE = 'person h\nname X\nrole Y\ngreet Hi.\ndeflect No.\nunknown What?\n'


def made_up(td, script):
    """A place called bad in td, on the test road's map, with one person and a find."""
    root = Path(td)
    shutil.copytree(NL / 'maps', root / 'maps')
    for f, text in (('places/bad.txt', 'title BAD\narrive hello.\nmap testroad\ncast h X colour 1 portrait hesper\n'
                     'known REACTOR VOSS\nperson h 30 18\nfind NAIL at 31 18\n  say a nail.\n'),
                    ('dialogue/shared.txt', 'NAME known\nJOB known\n'), ('dialogue/bad/h.txt', script)):
        (root / f).parent.mkdir(parents=True, exist_ok=True)
        (root / f).write_text(text)
    return root


def main():
    d = make_place.build('cinderhill')
    h = d['people']['h']
    check(all(len(line) <= 24 for p in d['people'].values() for line in make_dialogue.all_lines(p)),
          'every text line fits 24 columns')
    # the skill spots' words have ids after every answer's word, and no topic reveals them
    kw = d['keywords']
    last = ['TAPPED', 'TRACKS', 'LEDGER', 'DRUMS', *(f['word'] for f in d['finds'])]
    check(kw[-len(last):] == last, f'what the skill spots teach and the finds end the dictionary ({len(kw)} words)')
    check(not any(w in t['reveals'] for p in d['people'].values() for t in p['topics'].values()
                  for w in ('TRACKS', 'TAPPED')), 'no answer reveals TRACKS or TAPPED')

    # the ending (dialogue/cinderhill/ending.txt), wrapped to the ending screen's 36 columns: with every sentence it fits
    parts = d['ending']['text']
    lines = [ln for x in parts for ln in x['lines']]
    check(all(len(ln) <= make_dialogue.END_WIDTH for ln in lines) and 10 <= len(lines) <= make_dialogue.END_ROWS, f'the ending: {len(lines)} lines of at most {make_dialogue.END_WIDTH} columns')
    check([x['after'] for x in parts] == [[], ['flag READS'], ['CARTS'], ['BARRELS'], ['RUNOFF'], ['flag NIGHT'], []] and
          ' '.join(parts[0]['lines']).startswith('In front of the whole town,'), 'a sentence each for five who may speak up')

    def topic(who, name):
        return d['people'][who]['topics'][name]

    t = Talk('h', known=[*d['known_ids'], kw.index('GAUGE')])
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

    # answers and greetings that depend on what the squad knows: versions of a topic, the first that applies counts
    k = make_place.load('testroad')['people']['k']
    t = Talk('k', place='testroad')
    check(t.enter() == k['greets'][-1][1] == k['greet'], 'nothing known: the ordinary greeting')
    plain = t.ask('GOSSIP')
    check(not t.holding_back(), 'a version that does not apply yet is not "holding something back"')
    t.known.append(t.keywords.index('RIBBON'))
    check(t.enter() == k['greets'][0][1] != k['greet'], 'RIBBON known: another greeting')
    t.ask('ROAD')
    check(t.holding_back() and t.ask('GOSSIP') != plain and t.flags == {'TOLD'}, 'and another answer, which sets TOLD')
    check(t.ask('ROAD') == k['topics']['ROAD after flag TOLD']['say'] and not t.holding_back(),
          'TOLD changes ROAD: answered now, so nothing is held back')
    check(k['order'].index('GOSSIP after RIBBON') < k['order'].index('GOSSIP'), 'versions come first')
    for ok, body in (('a flag that the version itself waits for is set already', 'topic PUMP after flag WET\n  say A.\ntopic PUMP\n  set WET\n  say B.\n'),
                     ('a version with the same word', 'topic PUMP after NAIL\n  say The WELL.\ntopic PUMP\n  say A WELL.\n')):
        with tempfile.TemporaryDirectory() as td:
            made = make_place.load('bad', made_up(td, BASE + body))
            check('PUMP' in made['people']['h']['topics'], f'accepted: {ok}')

    # Corwin's story slips once the squad has seen the truth, and never sounds like a secret
    def ids(*words):
        return [d['keywords'].index(w) for w in words]
    versions = [t for t in d['people']['c']['topics'].values() if t['after'] and not t['after'][0].startswith('flag ')]
    for v in versions:
        lie = Talk('c').ask(v['keys'][0])
        changed = [Talk('c', known=ids(w)) for w in v['after']]
        check(all(c.ask(k) == v['say'] != lie and c.wants() == v['aside']['member'] for c in changed for k in v['keys']),
              f"the mayor on {v['keys'][0]}: another story after {' or '.join(v['after'])}, and {v['aside']['member']} notices")
    check([v['keys'][0] for v in versions] == ['TANKS', 'TRACKS', 'BARRELS', 'TAPPED', 'CARTS', 'VOSS', 'LEDGER'], 'seven of his lies slip')
    c = Talk('c')
    for t in c.p['topics'].values():
        for k in t['keys']:
            c.ask(k)
    check(not c.holding_back(), 'Corwin never shows "holding something back"')

    # errands: what one person says, told to another
    t = Talk('h')
    t.ask('CARTS')
    check(not t.flags, 'CARTS is only a word until Jory has told')
    t = Talk('h', known=ids('CARTS'))
    check("I'll read them" in ' '.join(t.ask('CARTS')) and t.flags == {'READS'}, 'told what Jory saw, Hesper will read out the numbers')
    check('Tamsin has a point.' in ' '.join(Talk('b', known=ids('RUNOFF')).ask('RUNOFF')) and
          'point' not in ' '.join(Talk('b').ask('RUNOFF')), 'told about the runoff, the Warden admits it')
    t = Talk('b', known=ids('TRACKS'))
    t.ask('VOSS')
    check(t.flags == {'NIGHT'}, 'the night at the gate counts later')
    up = lambda word: ' '.join(Talk('v', flags=('NAMED', 'COMING')).ask(word))
    check('come up' not in up('CORWIN').lower() and up('CORWIN') == up('MAYOR'), f"up in the town, Voss doesn't ask to be brought up ({up('CORWIN')})")
    check('every two hours' not in up('JOB').lower(), f"and isn't at the dials ({up('JOB')})")
    for letter, known, flags in (('c', ['LEDGER'], ()), ('h', ['GAUGE'], ()), ('b', [], ('INSIDE',)), ('t', ['RUNOFF'], ()),
                                 ('j', [], ('TREATED',)), ('o', ['BISCUIT'], ()), ('p', ['BOLT'], ())):
        check(Talk(letter, known=ids(*known), flags=flags).enter() != Talk(letter).enter() == d['people'][letter]['greet'],
              f"{d['people'][letter]['name']} greets the squad differently after {' '.join([*known, *flags])}")

    # the squad speaks up: an aside after an answer, Vesna's hint after a brush-off
    with tempfile.TemporaryDirectory() as td:
        root = made_up(td, BASE + 'topic PUMP\n  say It pumps.\n  aside ROOK Ask about the BUCKET, and count to ten first.\n'
                       'topic WELL\n  needs PUMP\n  say Deep.\n  else No.\n  hint Try the pump.\n'
                       'topic LAKE,POND\n  say Dry. The PUMP drank it.\n')
        bad = make_place.load('bad', root)
        kw = bad['keywords']
        aside = bad['people']['h']['topics']['PUMP']['aside']
        check(aside['member'] == 'ROOK' and aside['lines'][0] == 'Rook: Ask about the' and aside['reveals'] == ['BUCKET'],
              f'an aside starts with its speaker ({aside["lines"]})')
        t = Talk('h', p=bad)
        t.ask('WELL')
        check(t.wants() == 'VESNA' and t.press('ROOK') is None and t.wants() == 'VESNA', 'brushed off, Vesna has a hint, and waits')
        check(t.press('VESNA') == ['Vesna: Try the pump.'] and t.wants() is None and t.press('VESNA') is None, 'the hint comes once')
        t.ask('PUMP')
        check(t.wants() == 'ROOK' and kw.index('BUCKET') not in t.known, 'after the answer it is Rook')
        t.ask('LAKE')
        check(t.wants() is None and t.press('ROOK') is None, 'the next question ends that')
        t.ask('PUMP')
        check(t.press('ROOK') == aside['lines'] and kw.index('BUCKET') in t.known, "an aside's word joins the Known list")
        t.ask('WELL')
        check(t.wants() is None, 'an open topic has no hint')
        t = Talk('h', p=bad, sick=('ROOK',))
        t.ask('PUMP')
        check(t.wants() is None and t.press('ROOK') is None, "someone sick doesn't come forward")
        solved = solve_place.solve(['bad'], root)
        check(any('BUCKET' in s for s in solved), 'the solver learns from asides')

    base = BASE
    for why, word, body in (('PUMP and PUMPS (same first 4 letters)', 'collide', 'topic PUMP\n  say A.\ntopic PUMPS\n  say B.\n'),
                      ('a 25-letter word (no line fits 24 columns)', 'wider', 'topic PUMP\n  say ' + 'A' * 25 + '\n'),
                      ('an answer longer than the 15-line conversation area', 'lines', 'topic PUMP\n  say ' + 'word ' * 80 + '\n'),
                      ('33 topics (32 asked-bits per person)', '33 topics',
                       ''.join(f'topic K{chr(65 + i // 26)}{chr(65 + i % 26)}X\n  say A.\n' for i in range(33))),
                      ('an else without a need', 'else', 'topic PUMP\n  say A.\n  else B.\n'),
                      ('a need for a word nobody can learn', 'nobody can find', 'topic PUMP\n  needs BANANA\n  hint A.\n  say A.\n'),
                      ('a need for an unknown flag', 'nothing sets', 'topic PUMP\n  needs flag BANANA\n  hint A.\n  say A.\n'),
                      ('four words in one need', '1 to 3 words', 'topic PUMP\n  needs NAME JOB REACTOR VOSS\n  say A.\n'),
                      ('two topics with one key and no after', 'collide', 'topic PUMP\n  say A.\ntopic PUMP\n  say B.\n'),
                      ('a version behind the ordinary topic', 'collide', 'topic PUMP\n  say A.\ntopic PUMP after NAIL\n  say B.\n'),
                      ('three words after after', '1 to 2 words', 'topic PUMP after NAIL NAME JOB\n  say A.\n'),
                      ('a version for a flag nobody sets', 'nothing sets', 'topic PUMP after flag BANANA\n  say A.\n'),
                      ('a greeting for a word nobody can find', 'nobody can find', 'greeting after BANANA\n  say A.\ntopic PUMP\n  say A.\n'),
                      ('a greeting without a say', 'greeting', 'greeting after NAIL\ntopic PUMP\n  say A.\n'),
                      ('a version that hides a word', 'WELL', 'topic PUMP after NAIL\n  say A.\ntopic PUMP\n  say The WELL.\n'),
                      ('a version that hides a flag', 'WET', 'topic PUMP after NAIL\n  say A.\ntopic PUMP\n  set WET\n  say B.\n'),
                      ('a version that hides a word behind a need of its own', 'WELL', 'topic PUMP after NAIL\n  needs WELL\n  hint A.\n  say The WELL.\ntopic PUMP\n  say The WELL.\n'),
                      ('a leftover trust tier', 'tier', 'topic PUMP\n  tier WARY\n  say A.\n'),
                      ('a leftover starting trust', 'start', 'start WARY\ntopic PUMP\n  say A.\n'),
                      ('question, answer and aside of 16 lines', '16 lines', 'topic PUMP\n  say ' + 'eleven11111 ' * 24 + '\n  aside ROOK ' + 'a' * 24 + ' b\n'),
                      ('question, brush-off and hint of 16 lines', '16 lines', 'topic PUMP\n  needs NAME\n  say A.\n  else ' + 'eleven11111 ' * 24 + '\n  hint ' + 'a' * 24 + ' b\n'),
                      ('a locked topic without a hint', 'hint', 'topic PUMP\n  needs NAME\n  say A.\n'),
                      ('a hint without a need', 'hint', 'topic PUMP\n  say A.\n  hint B.\n'),
                      ('a hint for everything, and no need for everything', 'hint', 'hint B.\ntopic PUMP\n  say A.\n'),
                      ('a word in a hint', 'CAPITALS', 'topic PUMP\n  needs NAME\n  say A.\n  hint The PUMP, maybe.\n'),
                      ('an aside by a stranger', 'BROOK', 'topic PUMP\n  say A.\n  aside BROOK B.\n'),
                      ('two asides in one topic', 'aside', 'topic PUMP\n  say A.\n  aside ROOK B.\n  aside DIALS C.\n'),
                      ("a find's word in an aside", 'somewhere else', 'topic PUMP\n  say A.\n  aside ROOK A NAIL.\n')):
        with tempfile.TemporaryDirectory() as td:
            root = made_up(td, base + body)
            try:
                make_place.load('bad', root)
            except ValueError as e:
                check(word in str(e), f'rejected: {why} ({str(e)[-60:]})')
            else:
                check(False, f'rejected: {why}')


if __name__ == '__main__':
    main()
