"""The conversation rules in the game (talkrules.asm) agree with the rules model (tests/talksim.py): keyword
matching, answers that need a find (Brandt's VOSS without and with TRACKS) or a flag (Jory's fever),
what has been asked and held back, and the Known list. Review Focus 5: an overfull Known list shows
the newest keywords that fit on its two rows, whole words only, and leaves the next row alone."""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import talkview  # noqa: E402
import make_place  # noqa: E402
from talksim import Talk  # noqa: E402

WORDS = 'tanks name job tanks wat wate banana name corwin'.split()     # TYPESCRIPT 5


def known_layout(words):
    """Rows 19-20 (80 chars) for 'KNOWN: ' + words, wrapping whole words onto row 20; None if they
    don't fit."""
    cells = list('KNOWN: '.ljust(80))
    row, col = 0, 7
    for w in words:
        if col + len(w) > 40:
            if row:
                return None
            row, col = 1, 0
        cells[row * 40 + col:row * 40 + col + len(w)] = w
        col += len(w) + 1
    return ''.join(cells)


def bits(p, names):
    """A person's 4 bytes of asked/held bits for these topics."""
    v = sum(1 << p['order'].index(n) for n in names)
    return list(v.to_bytes(4, 'little'))


def run(who, letter, defines, words, known=(), flags=(), held=(), place='cinderhill'):
    """Ask 'words' in the game and in the model; everything the rules touch must agree."""
    prg = vice.build(defines, extra_places=() if place == 'cinderhill' else (place,))
    lab = vice.labels(prg)
    p = make_place.load(place)
    t, c = 9.0, [m['letter'] for m in p['cast']].index(letter)
    mode, kn, kids, conv, cn, asked, heldb, flagb = vice.memread(prg, lab['game_mode'], 1, wait_s=t, extra_reads=[
        (t, lab['known_n'], 1), (t, lab['known_ids'], 32), (t, lab['conv_text'], 15 * 24), (t, lab['conv_n'], 1),
        (t, lab['asked'], 32), (t, lab['held'], 32), (t, lab['loc_flags'], 8)])
    m = Talk(letter, flags=flags, place=place)
    m.known += [m.keywords.index(w) for w in known]
    m.held |= set(held)
    lines = list(m.enter())
    for w in words:
        lines += ['> ' + w.upper()] + m.ask(w)
    got = [talkview.text(conv[i * 24:i * 24 + 24]) for i in range(cn[0])]
    vice.check(mode[0] == 1 and got == lines[-15:], f'{who}: conversation matches the model ({got[-3:]})')
    vice.check(list(kids[:kn[0]]) == m.known, f'{who}: Known ids {list(kids[:kn[0]])} == model {m.known}')
    for name, mem, names in (('asked', asked, m.asked), ('held back', heldb, m.held)):
        want = [0] * 32
        want[c * 4:c * 4 + 4] = bits(m.p, names)
        vice.check(list(mem) == want, f'{who}: {name} {sorted(names)}, and nobody else touched')
    named = {f for i, f in enumerate(p['flags']) if flagb[i // 8] >> i % 8 & 1}
    vice.check(named == m.flags, f'{who}: flags {sorted(named)}')
    return m


def main():
    m = run('Hesper', 'h', {'AUTOWALK': 18, 'TYPESCRIPT': 5}, WORDS)
    vice.check(m.held == {'TANKS'}, 'without the GAUGE nothing about the TANKS')
    m = run('Hesper, everything found', 'h', {'AUTOWALK': 18, 'TYPESCRIPT': 5, 'KNOW_FINDS': 1}, WORDS,
            known=[f['word'] for f in make_place.load('cinderhill')['finds']])
    vice.check('TANKS' in m.asked and not m.held, 'with it they answer')
    brandt = 'voss gate job tamsin'.split()                             # TYPESCRIPT 14
    m = run('Brandt', 'b', {'AUTOWALK': 27, 'TYPESCRIPT': 14}, brandt)
    vice.check(m.held == {'VOSS'}, 'Brandt held back on VOSS')
    m = run('Brandt, TRACKS found after holding back', 'b', {'AUTOWALK': 27, 'TYPESCRIPT': 14, 'KNOW_TRACKS': 1}, brandt,
            known=['TRACKS'], held=['VOSS'])
    vice.check('VOSS' in m.asked and not m.held, 'TRACKS opened VOSS, nothing held back any more')
    m = run('Jory, untreated', 'j', {'AUTOWALK': 49, 'TYPESCRIPT': 11}, ['name'])
    vice.check(m.held == {'NAME'}, 'Jory only coughs')

    # answers and greetings that depend on what is known: the test road's keeper
    road = {'AUTOWALK': 60, 'START_PLACE': vice.EXTRA, 'TYPESCRIPT': 25}
    ask = ['road', 'gossip', 'road']
    m = run('the keeper', 'k', road, ask, place='testroad')
    vice.check(m.held == {'ROAD'} and not m.flags, 'no RIBBON: the ordinary answers, and one held back')
    ribbon = make_place.load('testroad')['keywords'].index('RIBBON')
    m = run('the keeper, RIBBON known', 'k', {**road, 'KNOW_ID': ribbon}, ask, known=['RIBBON'], place='testroad')
    vice.check(m.flags == {'TOLD'} and m.asked == {'GOSSIP after RIBBON', 'ROAD after flag TOLD'} and not m.held,
               'RIBBON: another greeting, another GOSSIP, which sets TOLD; that changes ROAD, and nothing is held back')

    # Review Focus 5: 30 known keywords (KNOWNTEST preloads them) - only the newest that fit show
    prg = vice.build({'AUTOWALK': 18, 'TYPESCRIPT': 6, 'KNOWNTEST': 1})
    lab = vice.labels(prg)
    rows, kn, kids = vice.memread(prg, 0xc400 + 19 * 40, 120, wait_s=8.0, extra_reads=[
        (8.0, lab['known_n'], 1), (8.0, lab['known_ids'], 32)])
    words = [make_place.load('cinderhill')['keywords'][i] for i in kids[:kn[0]]]
    s = next(s for s in range(len(words) + 1) if known_layout(words[s:]))
    want = vice.scr(known_layout(words[s:]))
    vice.check(kn[0] >= 20 and rows[:80] == want,
               f'Known rows hold the newest {len(words) - s} of {kn[0]}, whole words: {rows[:80]!r}')
    vice.check(rows[80:120].startswith(vice.scr('DIALS LEADS. ASK ABOUT:')), 'the row below is untouched')


if __name__ == '__main__':
    main()
