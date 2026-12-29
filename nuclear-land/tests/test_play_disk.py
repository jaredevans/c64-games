"""The disks the player saves on (tools/play_disk.py), and the two scripts that start them: run_me.sh goes on with the
saved game disk, brought up to date without losing the save; start_new_game_and_run_me.sh makes a new one and
keeps the old one if there is a save on it."""
import os
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import make_disk  # noqa: E402
import play_disk  # noqa: E402


def check(cond, msg):
    print(('ok: ' if cond else 'FAIL: ') + msg)
    if not cond:
        sys.exit(1)


def disk(path, text, *more):
    """A disk with a small 'game' and these files on it"""
    prg = path.with_suffix('.prg')
    prg.write_bytes(b'\1\x08' + text)
    return make_disk.write_d64(path, prg, [('place 0', b'\0\0' + bytes(range(256)) * 5), *more])


def names(path):
    return [n for n, _ in make_disk.read_d64(path)]


def main():
    with tempfile.TemporaryDirectory() as td:
        td = Path(td)
        saves = td / 'saves'
        save = ('savegame', b'\0\0' + bytes(range(255, 0, -1)) * 6)
        first, second = disk(td / 'one.d64', b'first'), disk(td / 'two.d64', b'second')

        got = dict(make_disk.read_d64(first))
        check(got == {'nuclear land': b'\1\x08first', 'place 0': b'\0\0' + bytes(range(256)) * 5}, f'files are read back from a disk ({list(got)})')

        d = play_disk.prepare(first, saves)
        check(d == saves / 'nland.d64' and names(d) == ['nuclear land', 'place 0'], 'no saved game disk yet: a new one')
        make_disk.add_files(d, [save])
        old = d.read_bytes()
        check(play_disk.prepare(first, saves) == d and d.read_bytes() == old, 'the same game: the disk is left as it is')
        play_disk.prepare(second, saves)
        got = dict(make_disk.read_d64(d))
        check(got['nuclear land'] == b'\1\x08second' and got['savegame'] == save[1], 'the game has changed: it is updated, and the save is still there')
        check(make_disk.read_d64(d)[0][0] == 'nuclear land', 'the program is still the first file')

        d2 = play_disk.prepare(second, saves, new=True)
        others = sorted(set(saves.glob('*.d64')) - {d})
        check(d2 == d and names(d) == ['nuclear land', 'place 0'], 'a new game: a disk without a save')
        check(len(others) == 1 and dict(make_disk.read_d64(others[0]))['savegame'] == save[1], f'the old disk is kept: {others[0].name}')
        play_disk.prepare(second, saves, new=True)
        check(len(list(saves.glob('*.d64'))) == 2, "a disk without a save isn't kept")
        make_disk.add_files(d, [('save new', save[1])])
        play_disk.prepare(first, saves, new=True)
        check(len(list(saves.glob('*.d64'))) == 3, 'one with a save that was not quite finished is, even twice in one minute')

        play_disk.prepare(first, saves, disk=others[0])
        got = dict(make_disk.read_d64(others[0]))
        check(got['nuclear land'] == b'\1\x08first' and got['savegame'] == save[1], 'an older disk can be named: updated the same way')
        for bad in (td / 'none.d64', td / 'one.prg'):
            try:
                play_disk.prepare(first, saves, disk=bad)
            except ValueError as e:
                check(bad.name in str(e), f'refused: {e}')
            else:
                check(False, f'refused: {bad.name}')
        (td / 'text.d64').write_text('not a disk')
        try:
            play_disk.prepare(first, saves, disk=td / 'text.d64')
        except ValueError as e:
            check((td / 'text.d64').read_text() == 'not a disk', f'and left alone: {e}')

        other = td / 'other.d64'        # another program's disk
        (td / 'other.prg').write_bytes(b'\1\x08other')
        make_disk.write_d64(other, td / 'other.prg', [])
        make_disk.add_files(other, [('my letter', b'\0\0dear')])
        subprocess.run([make_disk.C1541, '-attach', str(other), '-delete', 'nuclear land'], capture_output=True, check=True)
        before = other.read_bytes()
        try:
            play_disk.prepare(first, saves, disk=other)
        except ValueError as e:
            check(other.read_bytes() == before, f"a disk without this game is left alone: {e}")
        else:
            check(False, f"a disk without this game is left alone ({names(other)})")

        which, shutil.which = shutil.which, lambda name: None       # nothing to tell whether an emulator has it open
        try:
            make_disk.add_files(d, [save])
            for what, new in ('an update', False), ('a new game', True):
                kept, inode = set(saves.glob('*.d64')), d.stat().st_ino
                play_disk.prepare(second, saves, new=new)
                more = set(saves.glob('*.d64')) - kept
                check([f.stat().st_ino for f in more] == [inode], f'no lsof: {what} keeps the disk that was there ({[f.name for f in more]})')
                check(('savegame' in names(d)) == (not new), 'and the disk to play from is right')
                if not new:
                    subprocess.run([make_disk.C1541, '-attach', str(d), '-delete', 'savegame'], capture_output=True, check=True)
        finally:
            shutil.which = which
        play_disk.prepare(first, saves, new=True)

        with open(d, 'rb'):             # an emulator has it open
            before = d.read_bytes()
            try:
                play_disk.prepare(second, saves)
            except ValueError as e:
                check(d.read_bytes() == before, f'a disk in use is not replaced: {e}')
            else:
                check(shutil.which('lsof') is None, 'a disk in use is not replaced')

            n = len(list(saves.glob('*.d64')))
            play_disk.prepare(second, saves, new=True)
            check(len(list(saves.glob('*.d64'))) == n + 1, 'but moved aside for a new game, where the emulator goes on using it')

        # the scripts, with something in place of the emulator that says what it was started with
        copy = td / 'game'
        shutil.copytree(NL, copy, ignore=shutil.ignore_patterns('build', 'saves', '__pycache__'))
        fake = td / 'x64sc'
        fake.write_text('#!/bin/sh\n[ "$1" = -help ] && { echo "-trapdevice8 +saveres"; exit; }\necho "$@"\n')
        fake.chmod(0o755)

        def run(script, *args, ok=True):
            r = subprocess.run([str(copy / script), *args], env={**os.environ, 'X64SC': str(fake)}, cwd=td, capture_output=True, text=True)
            check((r.returncode == 0) == ok, f"{script} {' '.join(Path(a).name for a in args)}: {(r.stdout if ok else r.stderr).strip()[-150:] or r.stderr[-300:]}")
            return r.stdout.split()
        mine = copy / 'saves' / 'nland.d64'
        got = run('run_me.sh', '-fullscreen')
        check(got[-2:] == ['-autostart', str(mine.resolve())] and '-fullscreen' in got and '-trapdevice8' in got, 'starts the saved game disk, fast, with my own switch')
        make_disk.add_files(mine, [save])
        run('run_me.sh')
        check('savegame' in names(mine), 'a second time: the save is still there')
        got = run('start_new_game_and_run_me.sh')
        check(got[-1] == str(mine.resolve()) and 'savegame' not in names(mine), 'the other script starts a disk without a save')
        kept = next(f for f in mine.parent.glob('*.d64') if f != mine)
        got = run('run_me.sh', str(kept.relative_to(td)))
        check(got[-1] == str(kept.resolve()) and 'savegame' in names(kept), 'and the older disk by its name')
        run('run_me.sh', 'nothing.d64', ok=False)


if __name__ == '__main__':
    main()
