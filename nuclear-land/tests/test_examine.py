"""U looks around (examine.asm). New things first: a skill spot, then a find that is the leader's; its word
joins the Known list and lights up in the message line. Then Maren treats a hurt squad if she is rested. After
that every press has the next thing to say about what is around, round and round, so nothing hides anything:
used spots, finds for somebody else, finds made, looks, kinds of tiles, and Maren's treatment last.

One run per script: a breakpoint at use_done reads the message after every press."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402
from test_rooms import said, told  # noqa: E402

ROAD, TOWN = make_place.load('testroad'), make_place.load('cinderhill')
LGREY, YELLOW = 15, 7


def presses(n, autowalk, place, **defines):
    """What the squad says at each of n presses of U: (message, the lit word, known words, health, heals)."""
    if place is ROAD:
        defines['START_PLACE'] = vice.EXTRA
    prg = vice.build({'AUTOWALK': autowalk, **defines}, extra_places=('testroad',))
    lab = vice.labels(prg)
    hits, _ = vice.break_reads(prg, lab['use_done'], n, [
        (lab['msg_buf'], 40), (lab['msg_mark_from'], 1), (lab['msg_mark_n'], 1), (lab['known_n'], 1),
        (lab['known_ids'], 64), (lab['squad_hp'], 4), (lab['heals_done'], 1), (0xd800 + 22 * 40, 40)])
    out = []
    for i, (msg, at, size, kn, ids, hp, heals, _) in enumerate(hits):
        text = ''.join(chr(c + 96) if 1 <= c <= 26 else chr(c) for c in msg)
        lit = text[at[0]:at[0] + size[0]]
        out.append((text.rstrip(), lit, [place['keywords'][w] for w in ids[:kn[0]]], list(hp), heals[0]))
        if i + 1 < n:           # the row as it was drawn, seen at the next press
            want = [YELLOW if at[0] <= x < at[0] + size[0] else LGREY for x in range(40)]
            got = [c & 15 for c in hits[i + 1][7]]
            if i + 1 not in LEADS.get(autowalk, ()):    # (after another message the row is grey again)
                vice.check(got == want, f'script {autowalk}, press {i + 1}: {lit or "nothing"} lit on screen')
    return out


LEADS = {57: (3, 5), 58: (1,)}  # another member took the lead before these presses


def expect(name, got, want):
    for i, (g, w) in enumerate(zip(got, want, strict=True), 1):
        vice.check(g[:2] == w, f'{name}, press {i}: {g[0]!r}, lit: {g[1]!r}' + ('' if g[:2] == w else f', want {w}'))


def main():
    with ThreadPoolExecutor(4) as pool:
        vesna, pump, maren, rested = [j.result() for j in (
            pool.submit(presses, 13, 56, ROAD), pool.submit(presses, 7, 57, TOWN),
            pool.submit(presses, 11, 58, ROAD, HURT=2), pool.submit(presses, 4, 59, ROAD, HURT=2))]

    first = 'just the old tollgate.'
    expect('Vesna', vesna, [
        ('vesna finds an old tollgate.', 'tollgate'), ('vesna finds a coin under it.', ''),
        ('vesna: a red ribbon, tied to the post.', 'ribbon'),
        (first, ''), ('vesna finds a coin under it.', ''), ('looks like one for maren.', ''),
        ('vesna: a post without a ribbon.', ''), ('vesna: test road. drive slowly.', ''),
        ("vesna: a barrel. it's empty.", ''), ('vesna: a sign.', ''),
        (first, ''), ('vesna finds a coin under it.', ''),
        (first, '')])                                   # (after a step away and back)
    known = vesna[-1][2]
    vice.check(known.count('TOLLGATE') == 1 and known.count('RIBBON') == 1 and 'NAIL' not in known, f'known: {" ".join(known)}')

    expect('the pump', pump, [
        ('looks like one for dials.', ''), ('rook: a path worn by many feet.', ''), ('looks like one for dials.', ''),
        ('dials: chalk on the gauge. going down.', 'gauge'), ('dials: same marks. still going down.', ''),
        ('rook: same marks. still going down.', ''), ('rook: a path worn by many feet.', '')])
    vice.check('GAUGE' not in pump[2][2] and pump[3][2].count('GAUGE') == 1 and pump[-1][2].count('GAUGE') == 1,
               "GAUGE is Dials's to find, and known once")

    expect('a hurt squad, Maren resting', maren, [
        ('rook: nothing to see here.', ''), ('maren treats the squad.', ''),
        ('maren: a nail, bent but good.', 'nail'), ('maren: a red ribbon, tied to the post.', 'ribbon'),
        ('maren: a nail, bent but good.', ''), ('maren: a post without a ribbon.', ''),
        ('maren: test road. drive slowly.', ''), ("maren: a barrel. it's empty.", ''),
        ("maren: i can't read that.", ''), ('maren needs to rest first.', ''), ('maren: a nail, bent but good.', '')])
    vice.check(maren[0][3] == [4] * 4 and all(m[3] == [16] * 4 and m[4] == 1 for m in maren[1:]), 'treated once, still hurt')

    expect('a hurt squad, Maren rested', rested, [
        ('maren: a nail, bent but good.', 'nail'), ('maren: a red ribbon, tied to the post.', 'ribbon'),
        ('maren treats the squad.', ''), ('maren: a nail, bent but good.', '')])


    # the hatch: what is heard in the yard and said about it leads to the kid in Market Row, until Pip has told
    hatch, bolt = ({'KNOW_ID': TOWN['keywords'].index(w)} for w in ('HATCH', 'BOLT'))
    with ThreadPoolExecutor(6) as pool:
        steps, use, quiet, opened, shout, silent = [j.result() for j in (
            pool.submit(told, 'step_done', 5, 79, None, (36, 8), TOWN), pool.submit(told, 'use_done', 1, 79, None, (36, 8), TOWN),
            pool.submit(told, 'step_done', 5, 79, None, (36, 8), TOWN, **hatch), pool.submit(told, 'use_done', 1, 79, None, (36, 8), TOWN, **hatch),
            pool.submit(told, 'step_done', 1, 80, None, (21, 20), TOWN), pool.submit(told, 'step_done', 1, 80, None, (21, 20), TOWN, **bolt))]
    vice.check(said(steps) == ['a dull bang, from behind the dome.'] + ['bang! under that hatch, in the weeds.'] * 4 and steps[-1].at == (35, 4),
               f'from the yard to the hatch: {said(steps)}')
    vice.check(said(use) == ['dials: a kid tried a stick. which kid?'], f'Dials at the hatch: {said(use)}')
    vice.check(not any('bang' in m for m in said(quiet)) and said(opened) == ['dials forces the hatch. stairs go down.'],
               f'with HATCH known it is quiet: {said(quiet)[-1]}, {said(opened)}')
    vice.check(said(shout) == ['a kid shouts: "where\'s my lucky bolt?"'] and 'bolt' not in said(silent)[0], f'in Market Row: {said(shout)}')
    kinds = {t: k['lines'] for k in TOWN['kinds'] for t in k['tiles']}
    vice.check(kinds['HATCH'] == {'VESNA': "a kid's work. ask in market row.", 'DIALS': "stick marks. some kid's, i'd say.",
                                  'MAREN': "a way down. dials could open it.", 'ROOK': "small boots in the weeds. a kid's."} and
               next(k for t, k in kinds.items() if t.startswith('DOME'))['ROOK'] == 'no way in. try round the back.', 'and what they say there')


if __name__ == '__main__':
    main()
