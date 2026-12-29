"""S saves the game to its disk (save.asm), and the game started from that disk offers to go on: RETURN, or F1 for a
new game. One run saves (AUTOWALK 87 to 89), then another starts from the disk it leaves (START_KEY: the key pressed at
the question). The strong check: everything in memory is the same as when the game was saved, except what
test_restart.py also lets differ, what only counts, and where the townspeople have walked."""
import itertools
import os
import re
import sys
import tempfile
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import build_game  # noqa: E402
import make_disk  # noqa: E402
import make_place  # noqa: E402
from test_confront import know  # noqa: E402
from test_restart import ALLOWED, owner  # noqa: E402

TOWN = make_place.load('cinderhill')
RETURN, F1 = 13, 133
F = vice.CYCLES_PER_FRAME
DIFFER = ALLOWED | {
    'script_ptr', 'script_left', 'frame_count', 'frame_ready', 'steps_done', 'actions_done', 'bumps', 'act_prev', 'act_pending', 'ways_taken',
    'msg_buf', 'msg_len', 'save_asked', 'save_only_new', 'dk_code', 'dk_fail', 'dk_cmd', 'dk_why',
    'pe_x', 'pe_y', 'rd_x', 'people_x', 'people_y', 'people_fx', 'people_fy', 'people_dir', 'people_left', 'people_wait',
    'member_name_lo', 'member_name_hi', 'ask_texts'}       # (addresses: the two builds have different test hooks)
VARS = set(re.findall(r'^(\w+)\s+!(?:byte|word|fill)', '\n'.join(f.read_text() for f in sorted(vice.NL.glob('*.asm'))), re.M)) | \
    set(re.findall(r'^(\w+)\s*=\s*\$[0-4][0-9a-f]\b', (vice.NL / 'hw.inc').read_text(), re.M))


def room(key):
    return [r['key'] for r in TOWN['rooms']].index(key) + 1


def flags(*names):
    return sum(1 << TOWN['flags'].index(f) for f in names)


def files(prg):
    return dict(make_disk.read_d64(Path(prg).with_suffix('.d64')))


def regions(lab):
    return [(0x02, 0x4e), (0x0801, lab['PROG_END'] - 0x0801), (lab['state_cur'], lab['STATE_END'] - lab['state_cur']),
            (lab['LOC_BASE'], lab['LOC_END'] - lab['LOC_BASE']), (lab['map_data'], (48 + 18) * 64)]


def save(**defines):
    """Build, run to the end of the (last) save, and say what was in memory and is on the disk then."""
    hits = 2 if defines.get('AUTOWALK') == 89 else 1
    prg = vice.build(defines, **EXTRA.get(defines['AUTOWALK'], {}))
    lab = vice.labels(prg)
    got, after = vice.break_reads(prg, lab['save_done'], hits, regions(lab), after=[(5.0, lab['leader_x'], 2), (5.0, lab['game_mode'], 1), (5.0, lab['msg_buf'], 40)])
    return prg, lab, got[-1], after, files(prg)


EXTRA = {88: {'extra_places': ('testroad',), 'extra_meta': {'cinderhill': ('exit 31 24 31 24 testroad 29 18',)}}}


DISKS = itertools.count(1)


def go_on(on_disk, key=RETURN, at='boot_done', walk=0, truedrive=False, **more):
    """Start the game from a disk with these save files, press key at the question; the memory at 'at'."""
    # (a build of its own for every disk: nothing uses the number)
    prg = vice.build({'START_KEY': key, 'DISK_NO': next(DISKS), **more}, **EXTRA.get(walk, {}))
    make_disk.add_files(prg.with_suffix('.d64'), [f for f in on_disk.items() if f[0] in ('savegame', 'save new')])
    lab = vice.labels(prg)
    return prg, lab, vice.break_reads(prg, lab[at], 1, [*regions(lab), (0xc400, 1000)])[0][0]


def asking(data):
    """A build whose disk has this save, waiting at the question"""
    prg = vice.build({'DISK_NO': 107})
    make_disk.add_files(prg.with_suffix('.d64'), [('savegame', data)])
    return prg


def value(lab, mem, name, n=1):
    a = lab[name]
    for (base, size), data in zip(regions(lab), mem):
        if base <= a < base + size:
            return list(data[a - base:a - base + n])
    raise KeyError(name)


def same(what, saved, went_on):
    """Everything the game knows is as it was when it was saved. (The two builds differ in their test hooks, so the
    program is compared variable by variable.)"""
    (_, la, a, *_), (_, lb, b) = saved, went_on
    bad = []
    names = sorted((v, n) for n, v in la.items() if n[:1].islower() and '.' not in n and v < la['PROG_END'])
    for (addr, n), (end, _) in zip(names, [*names[1:], (la['PROG_END'], '')]):
        if n in lb and n in VARS and n not in DIFFER and addr < end:
            size = min(end - addr, 64)
            if value(la, a, n, size) != value(lb, b, n, size):
                bad.append(n)
    place = files(saved[0])[f"place {value(la, a, 'loc_place')[0]}"]          # (behind the file is what the memory held at power-on)
    for i in (2, 3, 4):
        base = regions(la)[i][0]
        for off, (x, y) in enumerate(zip(a[i][:len(place) - 2] if i == 3 else a[i], b[i])):
            n = owner(la, base + off)
            if x != y and n not in DIFFER and not n.startswith('sv_') and n not in bad:
                bad.append(n)
    vice.check(not bad, f"{what}: goes on exactly where it was saved ({', '.join(bad) or 'no differences'})")


def checksum(data):
    """A save file (with its load address) with its sum put right"""
    a = b = 0
    for x in data[7:]:
        a = (a + x) & 255
        b = (b + a) & 255
    return data[:5] + bytes([a, b]) + data[7:]


def text(mem):
    s = mem[-1]
    return ' / '.join(t for r in range(25) if (t := ''.join(chr(c + 96) if 1 <= c <= 26 else chr(c) for c in s[r * 40:r * 40 + 40]).strip()))


def swap(q):
    """Swap two skill spots that only differ in what they are about."""
    same = lambda s: (s['member'], s['set'], s['learn'], s['open'])
    i, j = next((i, j) for j, b in enumerate(q['spots']) for i, a in enumerate(q['spots'][:j]) if same(a) == same(b))
    q['spots'][i], q['spots'][j] = q['spots'][j], q['spots'][i]


def stamps():
    p = make_place.load('cinderhill')
    before = build_game.stamp(p, make_place.shared_words()[1])
    p['people']['h']['topics']['NAME']['lines'] = ['Something else.']
    p['title'] = 'ELSEWHERE'
    vice.check(build_game.stamp(p, make_place.shared_words()[1]) == before, "other wording doesn't change a location's stamp")
    for what, change in (('another word', lambda q: q['keywords'].insert(20, 'NEW')), ('another flag', lambda q: q['flags'].insert(0, 'NEW')),
                         ('another topic', lambda q: q['people']['h']['order'].insert(3, 'NEW')), ('another room', lambda q: q['rooms'].insert(0, {'key': 'NEW'})),
                         ('a skill spot less', lambda q: q['spots'].pop(0)), ('somebody else, who says nothing', lambda q: q['cast'].insert(0, {'letter': 'z'})),
                         ('the denials in another order', lambda q: q['face']['denials'].reverse()), ('two spots of one member in another order', swap)):
        q = make_place.load('cinderhill')
        change(q)
        vice.check(build_game.stamp(q, make_place.shared_words()[1]) != before, f'{what} does')


def main():
    stamps()
    core = {'START_ROOM': room('CORE'), 'START_X': 11, 'START_Y': 12, 'SET_FLAGS': flags('INSIDE', 'OPENED', 'NAMED'), 'HURT': 1, **know(TOWN, 'KNOCK', 'TAPPED')}
    crowd = {'START_ROOM': 0, 'START_X': 29, 'START_Y': 41, 'SET_FLAGS': flags('INSIDE', 'OPENED', 'NAMED', 'COMING'), **know(TOWN, 'KNOCK', 'LEDGER')}
    with ThreadPoolExecutor(5) as pool:
        a, b, c, d = pool.map(lambda k: save(**k), ({'AUTOWALK': 87, **core}, {'AUTOWALK': 88}, {'AUTOWALK': 87, **crowd}, {'AUTOWALK': 89}))
        for what, s in (('under the dome', a), ('on the test road', b), ('with the town gathered', c), ('twice', d)):
            vice.check('savegame' in s[4] and 'save new' not in s[4], f'saved {what}: SAVEGAME is on the disk ({len(s[4]["savegame"])} bytes)')
        vice.check(a[3][2] == vice.scr('GAME SAVED.'.ljust(40)), 'the message says so')
        vice.check(a[3][1][0] == 0 and list(a[3][0]) == [12, 12 + 48], f'and the squad walks on ({list(a[3][0])})')
        sv = a[4]['savegame']
        vice.check(checksum(sv) == sv, 'its checksum is right')

        flip = sv[:300] + bytes([sv[300] ^ 1]) + sv[301:]
        at = 2 + a[1]['sv_stamps'] - a[1]['sv_magic']
        old = checksum(sv[:at] + bytes([sv[at] ^ 1]) + sv[at + 1:])
        other = checksum(sv[:at + 6] + bytes([sv[at + 6] ^ 1]) + sv[at + 7:])
        xy = 2 + a[1]['sv_x'] - a[1]['sv_magic']
        wall = checksum(sv[:xy] + bytes([0, 48]) + sv[xy + 2:])
        jobs = {'a': (a[4],), 'b': (b[4], RETURN, 'boot_done', 88), 'c': (c[4],), 'd': (d[4],), 'new': (a[4], F1), 'none': ({},),
                'half': ({'save new': sv},), 'both': ({'savegame': flip, 'save new': sv},), 'other': ({'savegame': other},), 'wall': ({'savegame': wall},),
                'ask': (a[4], RETURN, 'save_key'), 'flip': ({'savegame': flip}, F1, 'save_key'), 'old': ({'savegame': old}, F1, 'save_key'),
                'flip2': ({'savegame': flip}, F1), 'old2': ({'savegame': old}, F1)}
        futures = {}
        for k, v in jobs.items():
            futures[k] = pool.submit(go_on, *v)
        got = {k: f.result() for k, f in futures.items()}
    same('under the dome', a, got['a'])
    same('on the test road, with Cinderhill behind it', b, got['b'])
    same('with the town gathered', c, got['c'])
    same('the second save', d, got['d'])
    v = lambda k, name, n=1: value(got[k][1], got[k][2], name, n)
    vice.check(v('a', 'squad_hp', 4) == [20, 21, 22, 23] and v('a', 'leader') == [1] and v('a', 'cur_room') == [room('CORE')], 'health, leader and room')
    vice.check(v('b', 'loc_place') == [len(make_place.place_list())] and v('c', 'scene_now') == [0] and v('d', 'leader') == [2], 'place, scene, and the leader of the second save')
    vice.check(v('a', 'msg_buf', 17) == list(vice.scr('THE GAME GOES ON.')), 'the message on going on')
    ask = text(got['ask'][2])
    shot = vice.screenshot(asking(sv), 9_000_000, shift=False)
    shot.save(vice.BUILD / 'save_ask.png')
    x0, y0 = vice.screen_box(shot)
    ink = {y // 8 for y in range(200) for x in range(320) if shot.getpixel((x0 + x, y0 + y)) != (0, 0, 0)}
    vice.check(ink == {11, 13}, f'nothing else is on the screen (rows {sorted(ink)})')
    vice.check('a saved game' in ask and 'return: go on' in ask and 'f1: a new game' in ask, f'the question: {ask}')
    vice.check(v('new', 'leader_x', 2) == [32, 24] and v('new', 'cur_room') == [0] and v('new', 'leader') == [0] and v('new', 'known_n') == [4], 'F1: a new game')
    vice.check(files(got['new'][0])['savegame'] == sv, 'with the save still on the disk')
    vice.check(v('none', 'save_asked') == [0] and v('none', 'leader_x', 2) == [32, 24], 'no save on the disk: no question')
    for k, why in (('half', 'a save that only lacks its last step'), ('both', 'the new one, if the old one is damaged'), ('other', "a change in a place it hasn't been to")):
        vice.check(v(k, 'cur_room') == [room('CORE')] and v(k, 'leader_x', 2) == [11, 60], f'goes on: {why}')
    vice.check(v('wall', 'cur_room') == [0] and v('wall', 'leader_x', 2) == [32, 24], 'where nobody can stand any more: at the start of the place')
    for k, word in (('flip', "can't be read"), ('old', 'from an old version.')):
        t = text(got[k][2])
        vice.check(word in t and 'f1: a new game' in t and 'return' not in t, f'{t}')
        vice.check(v(k + '2', 'leader_x', 2) == [32, 24] and v(k + '2', 'known_n') == [4] and v(k + '2', 'cur_room') == [0], 'and F1 starts a new game, with nothing left of it')

    # it can't be saved: the message says why, and the save that was there is still there
    def fails(why, message, prepare=lambda d: None, **defines):
        prg = vice.build({'AUTOWALK': 87, **core, **defines})
        d64 = prg.with_suffix('.d64')
        make_disk.add_files(d64, [('savegame', sv)])
        prepare(d64)
        lab = vice.labels(prg)
        # (the question comes first: START_KEY 133)
        _, (msg, at) = vice.break_reads(prg, lab['save_done'], 1, [], after=[(5.0, lab['msg_buf'], 40), (5.0, lab['leader_x'], 2)])
        os.chmod(d64, 0o644)
        kept = files(prg)
        return why, message, msg, at, kept

    def failed(why, message, msg, at, kept):
        vice.check(msg.decode('latin-1') == vice.scr(message.upper().ljust(40)).decode('latin-1') and list(at) == [12, 60], f'{why}: {message}')
        vice.check(kept['savegame'] == sv and 'save new' not in kept, 'the old save is still there, and nothing half written')

    def fill(d64):
        free = 664 - sum((len(x) + 253) // 254 for _, x in make_disk.read_d64(d64))
        make_disk.add_files(d64, [('big', b'x' * ((free - 3) * 254 - 5))])
    with ThreadPoolExecutor(3) as pool:
        for r in [pool.submit(fails, *v, START_KEY=F1, DISK_NO=101 + i, **more) for i, (v, more) in enumerate((
                (('write protected', 'this disk is write protected.', lambda d: os.chmod(d, 0o444)), {}),
                (('no room', 'this disk is full.', fill), {}),
                (('no drive', "the game can't be saved. try again."), {'NODRIVE': 1})))]:
            failed(*r.result())

    # switched off at the worst moment of a save, when the new one is only just being written: a good one is on the disk, also
    # if the last save was cut short and its SAVE NEW is all there is
    def cut(n, on_disk, at):
        prg = vice.build({'AUTOWALK': 87, 'START_KEY': RETURN, 'DISK_NO': 110 + n})
        make_disk.add_files(prg.with_suffix('.d64'), list(on_disk.items()))
        vice.break_reads(prg, vice.labels(prg)[at], 1, [])
        return files(prg)
    states = ('only SAVEGAME', {'savegame': sv}), ('only SAVE NEW', {'save new': sv}), ('SAVE NEW and a damaged SAVEGAME', {'savegame': flip, 'save new': sv})
    with ThreadPoolExecutor(6) as pool:
        early = list(pool.map(lambda i: cut(i, states[i][1], 'save_write'), range(3)))
        late = list(pool.map(lambda i: cut(3 + i, states[i][1], 'save_done'), range(3)))
    for (what, _), e, l in zip(states, early, late):
        vice.check(sv in (e.get('savegame'), e.get('save new')), f'{what}, and switched off while saving: a good save is left ({[n for n in e if n.startswith("save")]})')
        vice.check('save new' not in l and checksum(l['savegame']) == l['savegame'], 'not switched off: the new SAVEGAME, and nothing else')

    # the last step, the new name, fails when the old save is gone already: the new one stays, and the next start finds it
    prg = vice.build({'AUTOWALK': 87, **core, 'RENAME_FAILS': 1, 'START_KEY': F1})
    make_disk.add_files(prg.with_suffix('.d64'), [('savegame', sv)])
    _, (msg,) = vice.break_reads(prg, vice.labels(prg)['save_done'], 1, [], after=[(5.0, vice.labels(prg)['msg_buf'], 40)])
    vice.check(files(prg).get('save new') == sv, 'the new save could not get its name: it is still there')
    vice.check(msg == vice.scr("THE GAME CAN'T BE SAVED. TRY AGAIN.".ljust(40)), 'and the message says to try again')
    vice.check(vice.memread(prg, vice.labels(prg)['save_only_new'], 1, wait_s=5.0) == b'\1', 'and the next save will name it first')

    # a real 1541 that hasn't got the file only says so for a moment, which the KERNAL's LOAD misses if the VIC has the
    # bus just then (about 40 cycles of every 504), and then it waits forever: 26 moments, 22 cycles apart
    def starts(delay):
        return vice.clock_at(vice.build({'START_DELAY': delay}), 'boot_done', truedrive=True) is not None
    with ThreadPoolExecutor(6) as pool:
        stuck = [d for d, ok in zip(range(1, 27), pool.map(starts, range(1, 27))) if not ok]
    vice.check(not stuck, f'an emulated 1541 without a save: the game starts, whenever it asks (stuck: {stuck})')

    # the real 1541, with its own processor and the serial bus: the disk an emulator leaves when it is closed
    prg = vice.build({'AUTOWALK': 87, **core, 'DISK_NO': 104})
    vice.screenshot(prg, 5_009_500 + 1200 * F, truedrive=True)
    real = files(prg)
    vice.check('savegame' in real and real['savegame'] == sv, 'an emulated 1541 writes the same save')
    prg = vice.build({'START_KEY': RETURN, 'DISK_NO': 105})
    make_disk.add_files(prg.with_suffix('.d64'), [('savegame', sv)])
    shot = vice.screenshot(prg, 5_009_500 + 60 * F, truedrive=True)
    shot.save(vice.BUILD / 'save_went_on.png')
    prg = vice.build({'START_KEY': RETURN, 'DISK_NO': 106})
    make_disk.add_files(prg.with_suffix('.d64'), [('savegame', sv)])
    quick = vice.screenshot(prg, 5_009_500 + 60 * F)
    x0, y0 = vice.screen_box(shot)
    box = (x0, y0 + 24, x0 + 320, y0 + 160)
    vice.check(shot.crop(box).tobytes() == quick.crop(box).tobytes(), 'and reads it')


if __name__ == '__main__':
    main()
