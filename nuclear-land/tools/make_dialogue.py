"""dialogue/*.txt -> who says what in the talking screen: gen/dialogue.inc (part of the program: the
keywords, constants and endings) and gen/talk_cinderhill_<letter>.asm, one per person (their dialogue
block at DLG_BLOCK, which tools/make_disk.py puts in their talk file on the disk).

Script format (';' starts a comment):
  person h                     cast letter (h b t j o p c, v = Voss)
  name HESPER
  role WATER-KEEPER
  greet <text>                 shown on entering
  deflect <text>               default answer to a topic whose need isn't met
  unknown <text>               answer to a word the person has no topic for
  needs flag TREATED           optional: the need of every topic that names none itself
  topic WATER[,ALIAS...]       then indented lines:
    needs WORD [WORD [WORD]]     optional: a find that opens the topic, any one of them is enough
    needs flag NAME              ... or a flag (FLAGS)
    say <text>                   the answer (several say lines join into one paragraph)
    else <text>                  optional: said instead of 'deflect' until the need is met
CAPITALISED words (3+ letters) in 'say' text join the Known list when that answer is given.
All text is word-wrapped to 24 columns. Matching (asm and tests/talksim.py): a typed word hits a
keyword if equal, or if both have 4+ letters and the first 4 agree; one person's keywords may not
collide under that rule."""
import re
import sys
import textwrap
from pathlib import Path

import genfile

NL = Path(__file__).resolve().parent.parent
FLAGS = ['TREATED']                     # what the squad has done (loc_flags): Maren treated Jory
MAX_NEEDS = 3
NEED_FLAG = 0x40                        # needs codes: a word id, NEED_FLAG + a flag, or NEED_NONE
NEED_NONE = 0xff
CAST = 'hbtjopcv'                       # cast index order (make_map CAST, then Voss)
INITIAL_KNOWN = ['NAME', 'JOB', 'REACTOR', 'VOSS']
SKILL_KNOWN = ['TRACKS', 'TAPPED']      # found by the squad's skills (squad.asm), not in any answer
WIDTH = 24
MAX_LINES = 15          # the conversation area: an answer plus its question line must fit
MAX_TOPICS = 32         # talkrules.asm keeps 32 asked-bits per person
PLACE = 'cinderhill'
_HW = (NL / 'hw.inc').read_text()
DLG_BLOCK = int(re.search(r'^DLG_BLOCK\s*= \$(\w+)', _HW, re.M)[1], 16)
DLG_MAX = 0xc000 - DLG_BLOCK
CAPS = re.compile(r"\b[A-Z]{3,}\b")
END_WIDTH = 36          # the ending screen (squad.asm the_end): text from column 2
END_TOP = 3             # first text row
END_ROWS = 17           # rows END_TOP.. for the text; then a blank row, the proof count, THE END


def wrap(text):
    return textwrap.wrap(' '.join(text.split()), WIDTH, break_long_words=False) or ['']


def key(word):
    w = word.upper()
    return (w[:4], len(w)) if len(w) >= 4 else (w, len(w))


def matches(typed, keyword):
    t, k = typed.upper(), keyword.upper()
    return t == k or (len(t) >= 4 and len(k) >= 4 and t[:4] == k[:4])


def parse_needs(path, text):
    """'WORD [WORD [WORD]]' or 'flag NAME' -> ['WORD', ...] or ['flag NAME']."""
    words = text.upper().split()
    if words[:1] == ['FLAG']:
        if len(words) != 2 or words[1] not in FLAGS:
            raise ValueError(f'{path}: needs {text}: the flags are {", ".join(FLAGS)}')
        return [f'flag {words[1]}']
    if not 1 <= len(words) <= MAX_NEEDS:
        raise ValueError(f'{path}: needs {text}: 1 to {MAX_NEEDS} words')
    return words


def need_code(need, keywords):
    """One need -> its byte (talkrules.asm need_met)."""
    return NEED_FLAG + FLAGS.index(need[5:]) if need.startswith('flag ') else keywords.index(need)


def parse(path):
    p = {'topics': {}, 'order': [], 'needs': []}
    cur = None
    for raw in path.read_text().splitlines():
        line = raw.split(';', 1)[0].rstrip()
        if not line.strip():
            continue
        word, _, rest = line.strip().partition(' ')
        rest = rest.strip()
        indented = line[0].isspace()
        if indented:
            if cur is None:
                raise ValueError(f'{path}: indented line outside a topic: {raw!r}')
            if word == 'needs':
                cur['needs'] = parse_needs(path, rest)
            elif word == 'say':
                cur['say_text'] = (cur.get('say_text', '') + ' ' + rest).strip()
            elif word == 'else':
                cur['else_text'] = rest
            else:
                raise ValueError(f'{path}: unknown topic line {raw!r}')
            continue
        cur = None
        if word == 'person':
            p['letter'] = rest
        elif word in ('name', 'role'):
            p[word] = rest
        elif word == 'needs':
            if p['order']:
                raise ValueError(f'{path}: a need for everything goes before the first topic: {raw!r}')
            p['needs'] = parse_needs(path, rest)
        elif word in ('greet', 'deflect', 'unknown'):
            p[word] = wrap(rest)
        elif word == 'topic':
            words = [w.strip().upper() for w in rest.split(',')]
            cur = {'keys': words}
            p['topics'][words[0]] = cur
            p['order'].append(words[0])
        else:
            raise ValueError(f'{path}: unknown line {raw!r}')
    for name, t in p['topics'].items():
        if 'say_text' not in t:
            raise ValueError(f'{path}: topic {name} has no say')
        t.setdefault('needs', p['needs'])
        if 'else_text' in t and not t['needs']:
            raise ValueError(f'{path}: topic {name} has an else but needs nothing')
        t['say'] = wrap(t['say_text'])
        t['else'] = wrap(t['else_text']) if 'else_text' in t else p['deflect']
        t['reveals'] = list(dict.fromkeys(CAPS.findall(t['say_text'])))
    if len(p['topics']) > MAX_TOPICS:
        raise ValueError(f'{path}: {len(p["topics"])} topics, at most {MAX_TOPICS} (one asked-bit each)')
    for line in all_lines(p):
        if len(line) > WIDTH:
            raise ValueError(f'{path}: {line!r} is wider than {WIDTH} columns')
    for name, t in p['topics'].items():
        for kind in ('say', 'else'):
            if len(t[kind]) > MAX_LINES - 1:
                raise ValueError(f'{path}: topic {name} {kind} is {len(t[kind])} lines; at most '
                                 f'{MAX_LINES - 1} fit under the question in the conversation area')
    for kind in ('greet', 'deflect', 'unknown'):
        if len(p[kind]) > MAX_LINES - 1:
            raise ValueError(f'{path}: {kind} is {len(p[kind])} lines, at most {MAX_LINES - 1}')
    keys = [(k, name) for name, t in p['topics'].items() for k in t['keys']]
    for i, (a, _) in enumerate(keys):
        for b, _ in keys[i + 1:]:
            if matches(a, b) or matches(b, a):
                raise ValueError(f'{path}: keywords {a} and {b} collide (same first 4 letters)')
    return p


def all_lines(p):
    yield from p['greet'] + p['deflect'] + p['unknown'] + [p['name'], p['role']]
    for t in p['topics'].values():
        yield from t['say'] + t['else']


def parse_all(src=None):
    src = Path(src or NL / 'dialogue')
    people = {}
    for f in sorted(src.glob('*.txt')):
        if f.name == 'ending.txt':          # not a person (parse_ending)
            continue
        p = parse(f)
        people[p['letter']] = p
    keywords = list(INITIAL_KNOWN)
    for p in people.values():
        for name in p['order']:
            for w in p['topics'][name]['reveals']:
                if w not in keywords:
                    keywords.append(w)
    for w in SKILL_KNOWN:
        assert w not in keywords, f'{w} is a skill-spot word: no answer may reveal it'
        keywords.append(w)
    for p in people.values():
        for name, t in p['topics'].items():
            for n in t['needs']:
                if not n.startswith('flag ') and n not in keywords:
                    raise ValueError(f"{p['name']}: topic {name} needs {n}, a word nobody can find")
    return people, keywords


def parse_ending(path):
    """dialogue/ending.txt -> {'good': [lines], 'open': [lines]}, paragraphs apart by a blank line."""
    out, cur, para = {}, None, []

    def flush():
        if para:
            if out[cur]:
                out[cur].append('')
            out[cur].extend(textwrap.wrap(' '.join(para), END_WIDTH, break_long_words=False))
            para.clear()
    for raw in path.read_text().splitlines():
        line = raw.strip()
        if line.startswith(';'):            # (';' only starts a comment at the start of a line)
            continue
        if line.startswith('ending '):
            flush()
            cur = line.split()[1]
            out[cur] = []
        elif not line:
            flush()
        else:
            if cur is None:
                raise ValueError(f'{path}: text before an "ending" line')
            para.append(line)
    flush()
    for k, ls in out.items():
        if len(ls) > END_ROWS:
            raise ValueError(f'{path}: ending {k} is {len(ls)} lines, at most {END_ROWS}')
    return out


def upper_scr(text):
    """Text -> screen codes of the walking charset (the ROM's upper-case set: letters 1-26)."""
    out = []
    for c in text.upper():
        if 'A' <= c <= 'Z':
            out.append(ord(c) - 64)
        elif ' ' <= c <= '?':
            out.append(ord(c))
        else:
            raise ValueError(f'character {c!r} has no screen code')
    return out


def mixed(text):
    """Text -> screen codes of the C64 upper/lower-case set (a-z 1-26, A-Z 65-90)."""
    out = []
    for c in text:
        if 'a' <= c <= 'z':
            out.append(ord(c) - 96)
        elif 'A' <= c <= 'Z' or ' ' <= c <= '?':
            out.append(ord(c))
        else:
            raise ValueError(f'character {c!r} has no screen code')
    return out


def upper_codes(word):
    return [ord(c) - 64 for c in word.upper()]


def data_size(asm):
    """Bytes the !byte and !word lines of a block assemble to."""
    n = 0
    for ln in asm:
        for word, each in (('!byte ', 1), ('!word ', 2)):
            if word in ln:
                n += each * (ln.split(word, 1)[1].count(',') + 1)
    return n


def dialogue_block(c, p, keywords):
    """One person's dialogue as assembly lines; it starts with the header the DLG_ offsets describe."""
    a = []

    def lines(label, ls):
        a.append(label)
        for ln in ls:
            a.append('        !byte ' + ', '.join(str(x) for x in mixed(ln) + [0]))
        a.append('        !byte 0')
    pre = f'dlg_{c}'
    keys = [(k, i) for i, name in enumerate(p['order']) for k in p['topics'][name]['keys']]
    a += [pre, f'        !word {pre}_name, {pre}_role',
          f'        !byte {len(keys)}, {len(p["order"])}',
          f'        !word {pre}_greet, {pre}_deflect, {pre}_unknown, {pre}_keys, {pre}_topics',
          f'{pre}_name   !byte ' + ', '.join(str(x) for x in mixed(p['name']) + [0]),
          f'{pre}_role   !byte ' + ', '.join(str(x) for x in mixed(p['role']) + [0])]
    lines(f'{pre}_greet', p['greet'])
    lines(f'{pre}_deflect', p['deflect'])
    lines(f'{pre}_unknown', p['unknown'])
    a.append(f'{pre}_keys')
    for k, i in keys:
        k4, n = key(k)
        codes = upper_codes(k4)
        a.append('        !byte ' + ', '.join(str(x) for x in codes + [0] * (4 - len(codes)) + [n, i]))
    a.append(f'{pre}_topics')
    for i, name in enumerate(p['order']):
        t = p['topics'][name]
        els = f'{pre}_t{i}_else' if t['else'] is not p['deflect'] else f'{pre}_deflect'
        codes = [need_code(n, keywords) for n in t['needs']]
        a.append('        !byte ' + ', '.join(str(c) for c in codes + [NEED_NONE] * (MAX_NEEDS - len(codes))))
        a.append(f'        !word {pre}_t{i}_say, {els}, {pre}_t{i}_rev')
    for i, name in enumerate(p['order']):
        t = p['topics'][name]
        lines(f'{pre}_t{i}_say', t['say'])
        if t['else'] is not p['deflect']:
            lines(f'{pre}_t{i}_else', t['else'])
        a.append(f'{pre}_t{i}_rev !byte ' + ', '.join(str(keywords.index(w)) for w in t['reveals'] + []) +
                 (', $ff' if t['reveals'] else '$ff'))
    return a


def build(src=None, out=None):
    people, keywords = parse_all(src)
    out = Path(out or NL / 'gen' / 'dialogue.inc')
    a = ['; generated by tools/make_dialogue.py from dialogue/*.txt - do not edit',
         f'KW_N = {len(keywords)}', 'KW_LEN = 12',
         'DLG_NAME = 0', 'DLG_ROLE = 2', 'DLG_NKEYS = 4', 'DLG_NTOPICS = 5', 'DLG_GREET = 6',
         'DLG_DEFLECT = 8', 'DLG_UNKNOWN = 10', 'DLG_KEYS = 12', 'DLG_TOPICS = 14', 'KEY_SIZE = 6',
         'TOPIC_NEED = 0', f'TOPIC_NEEDS = {MAX_NEEDS}', 'TOPIC_SAY = 3', 'TOPIC_ELSE = 5', 'TOPIC_REVEAL = 7',
         'TOPIC_SIZE = 9', f'NEED_FLAG = {NEED_FLAG}', f'NEED_NONE = {NEED_NONE}']
    a += [f'FLAG_{f} = {i}' for i, f in enumerate(FLAGS)]
    a += [f'KW_{w} = {i}' for i, w in enumerate(keywords)]
    a += [f'TOPIC_{c.upper()}_{name} = {i}' for c, p in people.items() for i, name in enumerate(p['order'])]
    a.append('kw_text')
    for w in keywords:
        codes = upper_codes(w)[:12]
        a.append('        !byte ' + ', '.join(str(c) for c in codes + [0] * (12 - len(codes))))
    a.append('has_talk !byte ' + ', '.join('1' if c in people else '0' for c in CAST) + '    ; by cast index')
    sizes = {}
    for c, p in people.items():
        block = dialogue_block(c, p, keywords)
        sizes[c] = data_size(block)
        if sizes[c] > DLG_MAX:
            raise ValueError(f"{p['name']} (person {c}): {sizes[c]} bytes of dialogue, at most {DLG_MAX}")
        genfile.write(out.parent / f'talk_{PLACE}_{c}.asm', '\n'.join(
            ['; generated by tools/make_dialogue.py - do not edit', f'* = ${DLG_BLOCK:04x}'] + block) + '\n')
    ending = {}
    end_src = Path(src or NL / 'dialogue') / 'ending.txt'
    if end_src.exists():
        ending = parse_ending(end_src)
        a.append(f'END_TOP = {END_TOP}')
        for k, ls in ending.items():         # 0-terminated rows, $ff after the last
            a.append(f'end_{k}')
            for ln in ls:
                a.append('        !byte ' + ', '.join(str(c) for c in upper_scr(ln) + [0]))
            a.append('        !byte $ff')
    genfile.write(out, '\n'.join(a) + '\n')
    return {'people': people, 'keywords': keywords, 'ending': ending, 'sizes': sizes}


if __name__ == '__main__':
    r = build()
    print(f'{len(r["people"])} people, {len(r["keywords"])} keywords')
