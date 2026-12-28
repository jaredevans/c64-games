"""What people say: reads one person's script and turns it into their dialogue block, the part of their
talk file that tools/make_disk.py puts after the portrait. tools/make_place.py calls this for everyone
in a location and hands out the word ids. dialogue/README.md explains the scripts for writers.

Script format (';' starts a comment):
  person h                     cast letter (places/<name>.txt)
  name HESPER
  role WATER-KEEPER
  greet <text>                 shown on entering
  greeting after WORD          ... instead, once the squad knows WORD (after WORD WORD: one of them;
    say <text>                   after flag NAME: a flag is set). The first greeting that applies counts
  deflect <text>               default answer to a topic whose need isn't met
  unknown <text>               answer to a word the person has no topic for
  needs flag TREATED           optional: the need of every topic that names none itself
  topic WATER[,ALIAS...]       then indented lines:
  topic WATER after WORD       another version of a topic, with an 'after' as above: it comes before the
                               ordinary one, and the first that applies counts
    set NAME                     optional: the answer sets a flag
    needs WORD [WORD [WORD]]     optional: a find that opens the topic, any one of them is enough
    needs flag NAME              ... ... or a flag that a skill spot sets
    say <text>                   the answer (several say lines join into one paragraph)
    else <text>                  optional: said instead of 'deflect' until the need is met
    hint <text>                  with a need: what Vesna can say after that (key 1). A 'hint' before the
                                 first topic goes with the need there
    aside MEMBER <text>          optional: what VESNA, DIALS, MAREN or ROOK can add to the answer (their key)
CAPITALISED words (3+ letters) in 'say' text join the Known list when that answer is given, those in an
aside when it is spoken. A hint teaches nothing.
All text is word-wrapped to 24 columns. Matching (asm and tests/talksim.py): a typed word hits a
keyword if equal, or if both have 4+ letters and the first 4 agree; one person's keywords may not
collide under that rule, unless all but the last of those topics have an 'after'."""
import re
import textwrap
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
MEMBERS = ['VESNA', 'DIALS', 'MAREN', 'ROOK']
MAX_NEEDS = 3
MAX_AFTER = 2
KW_LEN = 12
NEED_FLAG = 0x40                        # needs codes: a word id, NEED_FLAG + a flag, or NEED_NONE
NEED_NONE = 0xff
WIDTH = 24
MAX_LINES = 15          # the conversation area: an answer plus its question line must fit
MAX_TOPICS = 32         # talkrules.asm keeps 32 asked-bits per person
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


def parse_needs(where, text, most=MAX_NEEDS):
    """'WORD [WORD [WORD]]' or 'flag NAME' -> ['WORD', ...] or ['flag NAME']."""
    words = text.upper().split()
    if words[:1] == ['FLAG'] and len(words) == 2:
        return [f'flag {words[1]}']
    if words[:1] == ['FLAG'] or not 1 <= len(words) <= most:
        raise ValueError(f'{where}: needs {text}: 1 to {most} words, or flag NAME')
    return words


def need_code(need, keywords, flags):
    """One need -> its byte (talkrules.asm need_met)."""
    return NEED_FLAG + flags.index(need[5:]) if need.startswith('flag ') else keywords.index(need)


def extra(member, text):
    """What a squad member adds to a conversation, as it is printed: with their name in front."""
    return {'member': member, 'lines': wrap(f'{member.capitalize()}: {text}'), 'reveals': list(dict.fromkeys(CAPS.findall(text)))}


def parse(path):
    p = {'topics': {}, 'order': [], 'needs': [], 'hint': None, 'greets': []}
    cur = greeting = None
    for raw in path.read_text().splitlines():
        line = raw.split(';', 1)[0].rstrip()
        if not line.strip():
            continue
        word, _, rest = line.strip().partition(' ')
        rest = rest.strip()
        indented = line[0].isspace()
        if indented and greeting is not None:
            if word != 'say':
                raise ValueError(f'{path}: a greeting has only a say: {raw!r}')
            greeting[1] += ' ' + rest
            continue
        if indented:
            if cur is None:
                raise ValueError(f'{path}: indented line outside a topic: {raw!r}')
            if word == 'needs':
                cur['needs'] = parse_needs(path, rest)
            elif word == 'say':
                cur['say_text'] = (cur.get('say_text', '') + ' ' + rest).strip()
            elif word == 'else':
                cur['else_text'] = rest
            elif word == 'set' and re.fullmatch('[A-Z]+', rest):
                cur['set'] = rest
            elif word == 'hint':
                cur['hint'] = extra('VESNA', rest)
            elif word == 'aside':
                who, _, text = rest.partition(' ')
                if who not in MEMBERS or not text or 'aside' in cur:
                    raise ValueError(f'{path}: one aside per topic, by {", ".join(MEMBERS)}: {raw!r}')
                cur['aside'] = extra(who, text)
            else:
                raise ValueError(f'{path}: unknown topic line {raw!r}')
            continue
        cur = greeting = None
        if word == 'person':
            p['letter'] = rest
        elif word in ('name', 'role'):
            p[word] = rest
        elif word == 'needs':
            if p['order']:
                raise ValueError(f'{path}: a need for everything goes before the first topic: {raw!r}')
            p['needs'] = parse_needs(path, rest)
        elif word == 'hint' and not p['order']:
            p['hint'] = extra('VESNA', rest)
        elif word in ('greet', 'deflect', 'unknown'):
            p[word] = wrap(rest)
        elif word == 'greeting' and rest.startswith('after '):
            greeting = [parse_needs(f'{path}: {raw.strip()}', rest[6:], MAX_AFTER), '']
            p['greets'].append(greeting)
        elif word == 'topic':
            words, _, after = rest.partition(' after ')
            words = [w.strip().upper() for w in words.split(',')]
            cur = {'keys': words, 'after': parse_needs(f'{path}: {raw.strip()}', after, MAX_AFTER) if after else [], 'set': None}
            name = ' after '.join([words[0], *([' '.join(cur['after'])] if after else [])])
            if name in p['topics']:
                raise ValueError(f'{path}: two topics {name}: their keywords collide')
            p['topics'][name] = cur
            p['order'].append(name)
        else:
            raise ValueError(f'{path}: unknown line {raw!r}')
    for name, t in p['topics'].items():
        if 'say_text' not in t:
            raise ValueError(f'{path}: topic {name} has no say')
        if 'needs' not in t:
            t['needs'] = p['needs']
            t.setdefault('hint', p['hint'])
        t.setdefault('hint', None)
        t.setdefault('aside', None)
        if bool(t['needs']) != bool(t['hint']):
            raise ValueError(f'{path}: topic {name}: a hint goes with a need, and a need with a hint')
        if t['hint'] and t['hint']['reveals']:
            raise ValueError(f'{path}: topic {name}: no words in CAPITALS in a hint, it teaches nothing')
        if 'else_text' in t and not t['needs']:
            raise ValueError(f'{path}: topic {name} has an else but needs nothing')
        t['say'] = wrap(t['say_text'])
        t['else'] = wrap(t['else_text']) if 'else_text' in t else p['deflect']
        t['reveals'] = list(dict.fromkeys(CAPS.findall(t['say_text'])))
    if not all(text for _, text in p['greets']):
        raise ValueError(f'{path}: a greeting without a say')
    p['greets'] = [(after, wrap(text)) for after, text in p['greets']] + [([], p['greet'])]
    if p['hint'] and not p['needs']:
        raise ValueError(f'{path}: a hint before the first topic goes with a need there')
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
        for kind, more in (('say', t['aside']), ('else', t['hint'])):
            n = 1 + len(t[kind]) + len(more['lines'] if more else [])
            if n > MAX_LINES:
                raise ValueError(f'{path}: topic {name}: the question, {kind} and what the squad adds are {n} lines, '
                                 f'at most {MAX_LINES} fit')
    for kind, ls in (*(('greet', ls) for _, ls in p['greets']), ('deflect', p['deflect']), ('unknown', p['unknown'])):
        if len(ls) > MAX_LINES - 1:
            raise ValueError(f'{path}: {kind} is {len(ls)} lines, at most {MAX_LINES - 1}')
    keys = [(k, name) for name, t in p['topics'].items() for k in t['keys']]
    for i, (a, first) in enumerate(keys):
        for b, name in keys[i + 1:]:
            if (matches(a, b) or matches(b, a)) and (first == name or not p['topics'][first]['after']):
                raise ValueError(f'{path}: keywords {a} and {b} collide (same first 4 letters)')
    return p


def all_lines(p):
    yield from p['deflect'] + p['unknown'] + [p['name'], p['role']]
    for _, ls in p['greets']:
        yield from ls
    for t in p['topics'].values():
        yield from t['say'] + t['else']
        for more in (t['aside'], t['hint']):
            yield from more['lines'] if more else []


def parse_ending(path):
    """An ending.txt -> {'good': [lines], 'open': [lines]}, paragraphs apart by a blank line."""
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


def block(c, p, keywords, flags):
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
          f'        !word {pre}_greets, {pre}_deflect, {pre}_unknown, {pre}_keys, {pre}_topics, 0',
          f'{pre}_name   !byte ' + ', '.join(str(x) for x in mixed(p['name']) + [0]),
          f'{pre}_role   !byte ' + ', '.join(str(x) for x in mixed(p['role']) + [0])]
    def after(needs):
        return [need_code(n, keywords, flags) for n in needs] + [NEED_NONE] * (MAX_AFTER - len(needs))
    a.append(f'{pre}_greets')
    for i, (needs, _) in enumerate(p['greets']):
        a += [f'        !byte {", ".join(map(str, after(needs)))}', f'        !word {pre}_greet{i}']
    for i, (_, ls) in enumerate(p['greets']):
        lines(f'{pre}_greet{i}', ls)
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
        codes = [need_code(n, keywords, flags) for n in t['needs']]
        a.append('        !byte ' + ', '.join(str(c) for c in codes + [NEED_NONE] * (MAX_NEEDS - len(codes))))
        more = [f'{pre}_t{i}_{k}' if t[k] else '0' for k in ('aside', 'hint')]
        a.append(f'        !word {pre}_t{i}_say, {els}, {pre}_t{i}_rev, {", ".join(more)}')
        a.append('        !byte ' + ', '.join(map(str, [*after(t['after']), flags.index(t['set']) if t['set'] else NEED_NONE])))
    for i, name in enumerate(p['order']):
        t = p['topics'][name]
        lines(f'{pre}_t{i}_say', t['say'])
        if t['else'] is not p['deflect']:
            lines(f'{pre}_t{i}_else', t['else'])
        a.append(f'{pre}_t{i}_rev !byte ' + ', '.join(str(keywords.index(w)) for w in t['reveals'] + []) +
                 (', $ff' if t['reveals'] else '$ff'))
        for k in ('aside', 'hint'):         # who, the lines, the words it teaches
            if t[k]:
                lines(f"{pre}_t{i}_{k} !byte {MEMBERS.index(t[k]['member'])}", t[k]['lines'])
                a.append('        !byte ' + ', '.join([str(keywords.index(w)) for w in t[k]['reveals']] + ['$ff']))
    return a


def block_file(asm):
    """A block as a file of its own, assembled where the talk file puts it."""
    return '\n'.join(['; generated by tools/make_place.py - do not edit', f'* = ${DLG_BLOCK:04x}', *asm]) + '\n'


def word_codes(word):
    """A keyword as the Known list shows it: KW_LEN screen codes, padded with 0."""
    codes = upper_codes(word)[:KW_LEN]
    return codes + [0] * (KW_LEN - len(codes))


def constants():
    """The layout of a block and its tables, for the engine."""
    return [f'KW_LEN = {KW_LEN}', 'DLG_NAME = 0', 'DLG_ROLE = 2', 'DLG_NKEYS = 4', 'DLG_NTOPICS = 5', 'DLG_GREET = 6',
            'DLG_DEFLECT = 8', 'DLG_UNKNOWN = 10', 'DLG_KEYS = 12', 'DLG_TOPICS = 14', 'DLG_FACE = 16', 'KEY_SIZE = 6',
            'TOPIC_NEED = 0', f'TOPIC_NEEDS = {MAX_NEEDS}', 'TOPIC_SAY = 3', 'TOPIC_ELSE = 5', 'TOPIC_REVEAL = 7',
            'TOPIC_ASIDE = 9', 'TOPIC_HINT = 11', 'TOPIC_AFTER = 13',
            'TOPIC_SET = 15', 'TOPIC_SIZE = 16', 'GREET_SIZE = 4', f'NEED_FLAG = {NEED_FLAG}', f'NEED_NONE = {NEED_NONE}', f'END_TOP = {END_TOP}']
