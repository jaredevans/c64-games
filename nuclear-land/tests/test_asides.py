"""The squad speaks up in conversations (talkrules.asm talk_lead). 1-4 bring a member forward: they lead from
then on, and if it is them who wants to speak (the row at the bottom says so) they do. Asides follow
answers, Vesna's hints follow brush-offs. The model is tests/talksim.py; the test road's keeper has one of
everything."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402
import talkview  # noqa: E402
from talksim import Talk, data  # noqa: E402

MEMBERS = ['VESNA', 'DIALS', 'MAREN', 'ROOK']
LEAVE = 'RETURN ON AN EMPTY LINE: LEAVE'
LGREY, YELLOW, LGREEN, ORANGE = 15, 7, 13, 8
T = 9.0


def run(name, script, typed, defines=None, sick=()):
    """The keeper hears 'typed' (words; digits bring a member forward) in the game and in the model."""
    prg = vice.build({'AUTOWALK': 60, 'START_PLACE': vice.EXTRA, 'TYPESCRIPT': script, **(defines or {})}, extra_places=('testroad',))
    lab = vice.labels(prg)
    names = ('mode', 'conv', 'cols', 'n', 'known_n', 'known', 'leader', 'rows', 'sprites', 'typed', 'asked', 'hintcol')
    got = dict(zip(names, vice.memread(prg, lab['game_mode'], 1, wait_s=T, extra_reads=[
        (T, lab['conv_text'], 15 * 24), (T, lab['conv_col'], 15), (T, lab['conv_n'], 1), (T, lab['known_n'], 1),
        (T, lab['known_ids'], 64), (T, lab['leader'], 1), (T, 0xc400 + 21 * 40, 120), (T, 0xd027, 8),
        (T, lab['input_len'], 1), (T, lab['asked'], 32), (T, 0xd800 + 23 * 40, 1)])))
    m, leader = Talk('k', place='testroad', sick=sick), 'VESNA'
    lines = [(ln, LGREY) for ln in m.enter()]
    for w in typed:
        if w.isdigit():
            who = MEMBERS[int(w) - 1]
            leader = leader if who in sick else who
            lines += [(ln, LGREEN) for ln in m.press(who) or ()]
        else:
            lines += [(f'> {w.upper()}', YELLOW)] + [(ln, LGREY) for ln in m.ask(w)]
    said = [(talkview.text(got['conv'][i * 24:i * 24 + 24]), got['cols'][i]) for i in range(got['n'][0])]
    if got['mode'][0]:
        vice.check(said == lines[-15:], f'{name}: the conversation matches the model ({said[-2:]})')
    vice.check(list(got['known'][:got['known_n'][0]]) == m.known, f'{name}: Known {" ".join(m.keywords[i] for i in m.known)}')
    vice.check(MEMBERS[got['leader'][0]] == leader, f'{name}: {leader} leads')
    got.update(m=m, prg=prg, lines=lines)
    return got


def rows(name, got, leader, hint, colour):
    r = got['rows']
    vice.check(r[:40] == vice.scr(f'{leader} LEADS. ASK ABOUT:'.ljust(40)), f'{name}: row 21, {leader} leads')
    vice.check(r[80:] == vice.scr(hint.ljust(40)) and got['hintcol'][0] & 15 == colour, f'{name}: row 23, {hint} ({r[80:]!r})')


def main():
    jobs = {
        'after TOLL': (16, ['toll']), 'Dials, Rook, Rook': (17, ['toll', '2', '4', '4']), 'brushed off': (18, ['road']),
        "Vesna's hint": (19, ['road', '1']), 'in the middle of a word': (20, ['2', 'toll']),
        'a full page': (21, ['town'] * 6 + ['story', '2']), 'Maren is sick': (22, ['fever', '3'], {'HURT': 3}, ('MAREN',)),
        'back in town': (23, ['toll', '4']), 'too late': (24, ['toll', 'town', '4'])}
    with ThreadPoolExecutor(5) as pool:
        futures = {n: pool.submit(run, n, *a) for n, a in jobs.items()}
        got = {n: f.result() for n, f in futures.items()}
    dgrey = 11
    rows('after TOLL', got['after TOLL'], 'VESNA', 'ROOK WANTS TO SPEAK (4)', LGREEN)
    rows('Dials, Rook, Rook', got['Dials, Rook, Rook'], 'ROOK', LEAVE, dgrey)
    kw = data('testroad')['keywords']
    vice.check(kw.index('CRATE') in got['Dials, Rook, Rook']['m'].known, 'the aside taught CRATE')
    vice.check([c & 15 for c in got['after TOLL']['sprites']] == [c & 15 for c in got['Dials, Rook, Rook']['sprites']],
               "the keeper's eyes keep their colours")
    rows('brushed off', got['brushed off'], 'VESNA', 'VESNA WANTS TO SPEAK (1)', LGREEN)
    rows("Vesna's hint", got["Vesna's hint"], 'VESNA', LEAVE, dgrey)
    mid = got['in the middle of a word']
    rows('in the middle of a word', mid, 'DIALS', 'ROOK WANTS TO SPEAK (4)', LGREEN)
    vice.check(mid['typed'][0] == 0 and sum(b.bit_count() for b in mid['asked']) == 1, 'TOL, 2, L: TOLL asked, once')
    full = got['a full page']
    vice.check(len(full['m'].p['topics']['STORY']['say']) + len(full['m'].p['topics']['STORY']['aside']['lines']) == 14 and
               full['lines'][-15][0] == '> STORY', 'a full page: question, answer and aside, all on screen')
    rows('Maren is sick', got['Maren is sick'], 'VESNA', 'MAREN IS TOO SICK TO LEAD.', LGREEN)
    town = got['back in town']
    vice.check(town['mode'][0] == 0 and town['sprites'][0] & 15 == ORANGE, "back in town, the squad has Rook's colour")
    rows('too late', got['too late'], 'ROOK', LEAVE, dgrey)


if __name__ == '__main__':
    main()
