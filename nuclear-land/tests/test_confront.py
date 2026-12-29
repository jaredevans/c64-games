"""Confronting somebody in front of everybody (confront.asm, dialogue/<place>/confront.txt): they deny one thing
after another, and a denial falls to a word the squad has found out. The model is tests/talksim.py Face; the
test road's keeper has two denials, one for RIBBON, one for NAIL."""
import shutil
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402
import talkview  # noqa: E402
from c64render import nearest_index, set_palette  # noqa: E402
from talksim import Face, Other, data  # noqa: E402

check = vice.check
ROAD = data('testroad')
LGREY, YELLOW, LGREEN, CYAN, DGREY = 15, 7, 13, 3, 11
GO_ON, LEAVE = 'RETURN ON AN EMPTY LINE: GO ON', 'RETURN ON AN EMPTY LINE: LEAVE'
FINDS = [f['word'] for f in ROAD['finds']]
TRIP = {'cinderhill': ('exit 5 41 5 41 testroad 29 18',)}


def ids(*words, D=ROAD):
    return [D['keywords'].index(w) for w in words]


def model():
    """The rules, without the game."""
    face = ROAD['face']
    brush, unfound, again, silence = (face[k] for k in ('brush', 'unfound', 'again', 'silence'))
    f = Face(known=ids('NAIL'))
    start, crowd = f.enter(), f.crowd()
    check(start[-len(face['denials'][0]['say']):] == face['denials'][0]['say'] and crowd == 'nobody listens', 'it begins with the first denial')
    check(f.ask('NAIL') == brush and f.crowd() == crowd, 'the second answer too early: a brush-off, nothing lost')
    check(f.ask('RIBBON') == unfound and f.wants() == 'VESNA', 'right, but not found yet, and Vesna has a hint')
    f.known += ids('RIBBON')
    said = f.ask('RIBBON')
    check(f.crowd() != crowd and said[-1] == face['denials'][1]['say'][-1] and f.wants() is None, 'the first denial falls and the crowd moves')
    check('Nobody: And we paid for' not in said, 'who has nothing to add yet says nothing')
    g = Face(known=f.known, flags=f.flags)
    check(g.enter()[:len(again)] == again and g.crowd() == f.crowd(), 'left and came back: same denial, same crowd')
    check(g.enter_key() is None, 'RETURN leaves while a denial stands')
    check(g.ask('NAIL')[-len(silence):] == silence and g.due() and g.ask('NAIL') == silence, 'the last one falls: silence')
    check(g.enter_key()[-1] == face['confess'][-1]['lines'][-1] and 'GONE' in g.flags, 'RETURN brings the confession')
    check(g.ask('NAME') == silence and g.enter_key() is None, 'and the next RETURN leaves')
    h = Face(known=f.known, flags=g.flags)
    check(h.enter() == face['greets'][-1][1] and h.crowd() == '' and h.ask('NAIL') == face['unknown'] and
          h.ask('NAME') == face['topics']['NAME']['say'], 'afterwards it is an ordinary conversation')
    check(Face(known=ids('LANTERN'), flags={'face 0'}).ask('LANT')[-1] == face['denials'][1]['say'][-1], 'any of its words will do, four letters are enough')


def refused():
    """What the tool doesn't accept in a confront.txt."""
    def broken(why, word, *changes, file='confront.txt'):
        with tempfile.TemporaryDirectory() as td:
            for d in ('places', 'maps', 'dialogue'):
                shutil.copytree(vice.NL / d, Path(td) / d)
            f = Path(td) / 'dialogue' / 'testroad' / file
            text = f.read_text()
            for old, new in changes:
                assert text.count(old) == 1, (why, old)
                text = text.replace(old, new)
            f.write_text(text)
            try:
                make_place.load('testroad', Path(td))
            except ValueError as e:
                check(word in str(e), f'refused: {why} ({str(e).split("dialogue/")[-1]})')
            else:
                check(False, f'refused: {why}')
    broken('a word nobody can find', 'HAMMER', ('by NAIL', 'by HAMMER'))
    broken('four words for a denial', '1 to 3 words', ('by RIBBON LANTERN', 'by RIBBON LANTERN NAIL TOLL'))
    broken('a denial without a word', 'by', ('  by NAIL\n', ''))
    broken('a denial without a hint', 'hint', ('  hint There was something red by the sign.\n', ''))
    broken('no confession', 'confess', ('  confess NOBODY We drank from that pipe.\n  confess Yes. I turned the wheel, and I left it turned.\n', ''))
    broken('a speaker who is not in the cast', 'WALTER', ('reply NOBODY That', 'reply WALTER That'))
    broken('a word in capitals', 'NAIL', ('That is your nail', 'That is your NAIL'))
    broken('a crowd line of 25 letters', '24', ('nobody is with you', 'nobody at all is with you.'))
    broken('five denials', '1 to 4 denials', ('denial Then', ''.join('denial No.\n  by NAIL\n  hint Hm.\n  crowd x\n' for _ in range(3)) + 'denial Then'))
    broken('too much on one screen', '15', ('reply NOBODY I tied it', 'reply NOBODY ' + 'word ' * 60 + 'I tied it'))
    broken('a flag nobody sets', 'FOREVER', ('after flag OPENED', 'after flag FOREVER'))
    broken('a flag something else sets already', 'PAID', ('until flag GONE', 'until flag PAID'))
    broken('an answer that teaches a word', 'teach', ('Mind the nails.', 'Mind the NAILS.'))
    broken('an answer with a need', 'needs', ('  say Just the keeper.', '  needs NAIL\n  hint Hm.\n  say Just the keeper.'))
    broken('an aside that teaches the word', 'NAIL', ('Then drink more water.', 'Then drink more water. And a NAIL.'), file='keeper.txt')


def mask(flags, D=ROAD):
    """The model's flags as loc_flags has them."""
    return sum(1 << (D['face']['done'] + int(x[5:]) if x.startswith('face ') else D['flags'].index(x)) for x in flags)


def know(D, *words):
    """The build option for up to six more known words."""
    n = [*ids(*words, D=D), 0, 0, 0, 0, 0, 0]
    return {'KNOW_IDS': n[0] | n[1] << 8 | n[2] << 16, 'KNOW_IDS2': n[3] | n[4] << 8 | n[5] << 16}


def play(name, script, typed, walk=60, known=(), flags=('OPENED',), sick=(), again=False, then=(), place='testroad', after=None, **defines):
    """The keeper hears 'typed' ('' is RETURN on an empty line, 1 is Vesna) in the game and in the model: after
    every line the conversation, its colours and the flags agree. again: after that, the squad is back and T
    is pressed once more, and they hear 'then'. Returns the reads after the last line, (seconds, address, size) as
    after(labels) names them."""
    D = data(place)
    on_road = place == 'testroad'
    d = {'START_PLACE': vice.EXTRA * on_road, 'AUTOWALK': walk, 'SET_FLAGS': mask(flags, D), **defines}
    care = mask([*D['flags'], *(f'face {i}' for i in range(len(D['face']['denials']) + 1))], D)     # (not what has been overheard)
    if script:
        d['TYPESCRIPT'] = script
    prg = vice.build(d, extra_places=('testroad',) if on_road else (), extra_meta=TRIP if on_road else None)
    lab = vice.labels(prg)
    f = Face(known=D['known_ids'] + ids(*known, D=D), flags=flags, sick=sick, place=place)
    entries, want = [(ln, None) for ln in f.enter()], []

    def note():
        lines = [(ln, c or (CYAN if isinstance(ln, Other) else LGREY)) for ln, c in entries][-15:]
        want.append((lines, mask(f.flags, D), f.wants(), f.due()))
    note()
    for w in typed:
        if w == '1' and 'VESNA' in sick:
            continue                    # (only the bottom row says so)
        if w == '1':
            entries += [(ln, LGREEN) for ln in f.press('VESNA') or ()]
        elif w:
            entries += [(f'> {w.upper()}', YELLOW)] + [(ln, None) for ln in f.ask(w)]
        else:
            said = f.enter_key()
            if said is None:
                break
            entries += [(ln, None) for ln in said]
        note()
    if again:
        f = Face(known=f.known, flags=f.flags, sick=sick, place=place)
        entries = [(ln, None) for ln in f.enter()]
        note()
        for w in then:
            entries += [(f'> {w.upper()}', YELLOW)] + [(ln, None) for ln in f.ask(w)]
            note()
    hits, after = vice.break_reads(prg, lab['talk_thint'], len(want), [
        (lab['conv_text'], 15 * 24), (lab['conv_col'], 15), (lab['conv_n'], 1), (lab['loc_flags'], 8)],
        after=after(lab) if after else [(2.0, lab['game_mode'], 1), (2.0, 0xc400 + 23 * 40, 40), (2.0, lab['loc_flags'], 8), (2.0, 0xc000 + 22 * 40, 40)], timeout=60)
    for i, ((conv, cols, n, fl), (lines, m, _, _)) in enumerate(zip(hits, want)):
        got = [(talkview.text(conv[k * 24:k * 24 + 24]), cols[k]) for k in range(n[0])]
        back = len(want) - 1 - len(then)
        what = 'the opening' if not i else 'back again' if again and i == back else f"'{then[i - back - 1]}'" if again and i > back else f"'{typed[i - 1]}'"
        check(got == lines and int.from_bytes(fl, 'little') & care == m, f'{name}, {what}: {got[-1][0]!r}, flags {int.from_bytes(fl, "little"):#x}' +
              ('' if got == lines else f', want {lines}'))
    return after, want[-1], f, entries


def looks(name, script, typed, **k):
    """The panel of a conversation that goes on, exactly."""
    _, (lines, _, _, _), f, _ = play(name, script, typed, known=FINDS, KNOW_FINDS=1, **k)
    d = {'START_PLACE': vice.EXTRA, 'AUTOWALK': 60, 'SET_FLAGS': 1 << ROAD['flags'].index('OPENED'), 'KNOW_FINDS': 1, **({'TYPESCRIPT': script} if script else {})}
    prg = vice.build(d, extra_places=('testroad',), extra_meta=TRIP)
    font = vice.memread(prg, vice.labels(prg)['talk_font'], 1024, wait_s=6.0)
    shot = vice.screenshot(prg, 5_009_500 + 1000 * vice.CYCLES_PER_FRAME)
    shot.save(vice.BUILD / f'confront_{name.replace(" ", "_")}.png')
    want = talkview.render_panel(font, talkview.panel_rows(f.face['name'], f.face['role'], False, lines, crowd=f.crowd()))
    x0, y0 = vice.screen_box(shot)
    got = [[nearest_index(shot.getpixel((x0 + 128 + x, y0 + y))) for x in range(192)] for y in range(152)]
    bad = [y for y in range(152) if got[y] != want[y]]
    check(not bad, f'{name}: on screen, with "{f.crowd()}" under the name (bad rows {bad[:8]})')


def main():
    set_palette(vice.palette())
    model()
    refused()
    everything = ['nail', 'ribbon', 'banana', 'nail', 'toll', '', 'toll', '']
    with ThreadPoolExecutor(6) as pool:
        early = pool.submit(play, 'too early', 27, ['nail', 'ribbon', '1'], known=['NAIL'], KNOW_ID=ids('NAIL')[0])
        whole = pool.submit(play, 'all of it', 28, everything, known=FINDS, KNOW_FINDS=1)
        paid = pool.submit(play, 'with PAID', 31, ['ribbon'], known=FINDS, flags=('OPENED', 'PAID'), KNOW_FINDS=1)
        due = pool.submit(play, 'the last one', 32, ['ribbon', 'nail'], known=FINDS, KNOW_FINDS=1)
        trip = pool.submit(play, 'to Cinderhill and back', 29, ['ribbon', ''], walk=83, known=FINDS, again=True, KNOW_FINDS=1)
        sick = pool.submit(play, 'Vesna is sick', 27, ['nail', 'ribbon', '1'], known=['NAIL'], sick=('VESNA',), KNOW_ID=ids('NAIL')[0], HURT=4)
        later = pool.submit(play, 'afterwards', 30, ['name', 'nail', 'road'], known=FINDS, flags=('OPENED', 'GONE'), KNOW_FINDS=1)
        seen = [pool.submit(looks, *a) for a in (('opening', 0, []), ('one fallen', 31, ['ribbon']), ('confession', 33, ['ribbon', 'nail', '']))]
        bad = pool.submit(unreadable)
        (mode, row, _, _), *_ = early.result()
        check(mode[0] == 1 and row == vice.scr(LEAVE.ljust(40)), f"after Vesna's hint: {row!r}")
        (mode, _, fl, msg), *_ = whole.result()
        check(mode[0] == 0 and msg == vice.scr('YOU LEAVE KEEPER.'.ljust(40)) and int.from_bytes(fl, 'little') >> ROAD['flags'].index('GONE') & 1,
              'after the confession RETURN leaves, and the flag is set')
        paid.result()
        (_, row, _, _), *_ = due.result()
        check(row == vice.scr(GO_ON.ljust(40)), f'no denial left: {row!r}')
        trip.result()
        (_, row, _, _), *_ = sick.result()
        check(row == vice.scr('VESNA IS TOO SICK TO LEAD.'.ljust(40)), f'no hint from somebody sick: {row!r}')
        later.result()
        for s in seen:
            s.result()
        bad.result()


def unreadable():
    """The confrontation's file can't be read: back on the road with the usual message, and nothing has begun."""
    opened = 1 << ROAD['flags'].index('OPENED')
    prg = vice.build({'START_PLACE': vice.EXTRA, 'AUTOWALK': 60, 'SET_FLAGS': opened, 'NODRIVE': 1}, extra_places=('testroad',))
    lab = vice.labels(prg)
    mode, msg, fl, met = vice.memread(prg, lab['game_mode'], 1, wait_s=8.0, extra_reads=[
        (8.0, 0xc000 + 22 * 40, 40), (8.0, lab['loc_flags'], 8), (8.0, lab['met'], 8)])
    check(mode[0] == 0 and msg == vice.scr("THE DISK CAN'T BE READ. TRY AGAIN.".ljust(40)) and int.from_bytes(fl, 'little') == opened and not any(met),
          f'the file cannot be read: {msg!r}, flags {int.from_bytes(fl, "little"):#x}')


if __name__ == '__main__':
    main()
