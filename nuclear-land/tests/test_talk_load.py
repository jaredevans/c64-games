"""One file per person holds the portrait, the eyes and everything they say (disk.asm talk_load).
Without the right file there is nothing to say, so a load that fails (no disk) or brings the wrong
file (BADTALK=n spoils the first n loads) puts the squad back in the town, exactly where it was, with
a message, and T works again afterwards. Keys pressed during the load (LOADKEYS=1 puts X, RETURN,
RETURN in the keyboard buffer just before it ends) are dropped. No person's block may outgrow its
buffer: the tool says so at build time."""
import sys
import tempfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_dialogue  # noqa: E402
import make_disk  # noqa: E402
import talkview  # noqa: E402
from talksim import Talk  # noqa: E402

AT = 5_009_500 + 700 * vice.CYCLES_PER_FRAME     # well after T
MSG = 0xc000 + 22 * 40
T = 8.0


def band(shot):
    x0, y0 = vice.screen_box(shot)
    return shot.crop((x0, y0 + 24, x0 + 320, y0 + 160)).tobytes()


def main():
    # no disk, and a file that isn't this person's
    walked = vice.build({'AUTOWALK': 21})                               # the same walk without the T
    town = band(vice.screenshot(walked, AT))
    cell = vice.memread(walked, vice.labels(walked)['leader_x'], 2, wait_s=T)
    for what, defines, disk in (('no disk', {}, False), ('wrong file', {'BADTALK': 1}, True)):
        prg = vice.build({'AUTOWALK': 18, **defines})
        lab = vice.labels(prg)
        mode, at, msg, met = vice.memread(prg, lab['game_mode'], 1, wait_s=T, disk=disk, extra_reads=[
            (T, lab['leader_x'], 2), (T, MSG, 40), (T, lab['met'], 8)])
        vice.check(mode[0] == 0 and at == cell, f'{what}: back in the town on the same cell (mode {mode[0]}, {list(at)})')
        vice.check(msg == vice.scr("THE DISK CAN'T BE READ. TRY AGAIN.".ljust(40)), f'{what}: {msg!r}')
        vice.check(not any(met), f'{what}: nobody counts as met')
        shot = vice.screenshot(prg, AT, disk=disk)
        shot.save(vice.BUILD / f'{what.replace(" ", "_")}.png')
        vice.check(band(shot) == town, f'{what}: the town looks as if T was never pressed')

    # one bad load, then T again
    prg = vice.build({'AUTOWALK': 22, 'BADTALK': 1})
    lab = vice.labels(prg)
    mode, loads, n, conv = vice.memread(prg, lab['game_mode'], 1, wait_s=T, extra_reads=[
        (T, lab['talk_disk_loads'], 1), (T, lab['conv_n'], 1), (T, lab['conv_text'], 15 * 24)])
    greet = Talk('h').enter()
    got = [talkview.text(conv[i * 24:i * 24 + 24]) for i in range(n[0])]
    vice.check(mode[0] == 1 and loads[0] == 2 and got == greet, f'T again reads the disk again and Hesper talks ({got})')

    # keys during the load
    prg = vice.build({'AUTOWALK': 18, 'LOADKEYS': 1})
    lab = vice.labels(prg)
    mode, typed, n, conv = vice.memread(prg, lab['game_mode'], 1, wait_s=T, extra_reads=[
        (T, lab['input_len'], 1), (T, lab['conv_n'], 1), (T, lab['conv_text'], 15 * 24)])
    got = [talkview.text(conv[i * 24:i * 24 + 24]) for i in range(n[0])]
    vice.check(mode[0] == 1 and typed[0] == 0 and got == greet, f'keys pressed while loading are dropped ({got})')

    # the files: every block fits, and the tool's own count is the assembled size
    sizes = make_dialogue.build()['sizes']
    for letter, _ in make_disk.FACES:
        data = make_disk.talk_file(letter)
        block = len(data) - 2 - make_disk.PORTRAIT_BYTES - make_disk.MAX_EYES - 3
        vice.check(block == sizes[letter] and block + 3 <= 0x123f, f'{letter}: {block} bytes of dialogue')
    with tempfile.TemporaryDirectory() as td:
        (Path(td) / 'long.txt').write_text('person h\nname X\nrole Y\ngreet Hi.\ndeflect No.\nunknown What?\n' +
                                           ''.join(f'topic K{chr(65 + i)}X\n  say {"word " * 50}\n' for i in range(26)))
        try:
            make_dialogue.build(Path(td), Path(td) / 'out.inc')
            vice.check(False, 'too much dialogue for the buffer rejected')
        except ValueError as e:
            vice.check('long.txt' in str(e) or ' h' in str(e), f'too much dialogue for the buffer rejected ({e})')


if __name__ == '__main__':
    main()
