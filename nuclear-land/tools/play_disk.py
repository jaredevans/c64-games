"""The disk the player plays from and saves on: saves/nland.d64.

  python3 tools/play_disk.py              build the game; the saved game disk, brought up to date
  python3 tools/play_disk.py DISK.d64     the same with another one, such as an older disk in saves/
  python3 tools/play_disk.py --new        build the game; a new disk without a save

Prints the disk's path. run_me.sh and start_new_game_and_run_me.sh start what this prints. build/ is for builds
and tests, which write its disks anew every time, so nobody should save there."""
import os
import shutil
import subprocess
import sys
import time
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import make_disk  # noqa: E402

SAVES = NL / 'saves'
SAVE_FILES = 'savegame', 'save new'


def _saves(disk):
    return [(n, data) for n, data in make_disk.read_d64(disk) if n in SAVE_FILES]


def _worth_keeping(disk):
    """True if there is a save on this disk, or it can't be read."""
    try:
        return bool(_saves(disk))
    except ValueError:
        return True


def _in_use(disk):
    """True if a program, such as an emulator, has this file open. None if there is no telling."""
    if not shutil.which('lsof'):
        return None
    return bool(subprocess.run(['lsof', '-t', '--', str(disk)], capture_output=True, text=True).stdout.strip())


def _replace(disk, built, saves):
    """disk becomes a copy of the disk just built, with these save files, in one step."""
    disk.parent.mkdir(parents=True, exist_ok=True)
    tmp = disk.with_name(f'.{disk.stem}.{os.getpid()}.d64')
    try:
        shutil.copyfile(built, tmp)
        if saves:
            make_disk.add_files(tmp, saves)
        os.replace(tmp, disk)
    finally:
        tmp.unlink(missing_ok=True)


def _set_aside(disk):
    """Keep this disk under a name with the date and time."""
    stem = disk.stem + time.strftime('-%Y-%m-%d-%H%M')
    to, n = disk.with_name(f'{stem}.d64'), 1
    while to.exists():
        n += 1
        to = disk.with_name(f'{stem}-{n}.d64')
    os.rename(disk, to)
    return to


def prepare(built, saves=SAVES, new=False, disk=None):
    """The disk to play from, holding the game as on the disk 'built'. Returns its path."""
    path = Path(disk) if disk else Path(saves) / 'nland.d64'
    if disk and (path.suffix.lower() != '.d64' or not path.exists()):
        raise ValueError(f'{path}: there is no such disk')
    if disk and not any(name == 'nuclear land' for name, _ in make_disk.read_d64(path)):
        raise ValueError(f"{path}: Nuclear Land isn't on this disk")
    if new and path.exists() and (_worth_keeping(path) or _in_use(path) is not False):
        print(f'your last disk is now {_set_aside(path)}', file=sys.stderr)
    if new or not path.exists():
        _replace(path, built, [])
        return path
    game = [f for f in make_disk.read_d64(path) if f[0] not in SAVE_FILES]
    if sorted(game) != sorted(make_disk.read_d64(built)):
        used, saves_there = _in_use(path), _saves(path)
        if used:
            raise ValueError(f'{path} is still in use, and there is a newer version of the game to put on it: close the emulator first')
        if used is None:        # an emulator may still save on the old one: keep it
            print(f'the disk with the older version of the game is now {_set_aside(path)}', file=sys.stderr)
        _replace(path, built, saves_there)
    return path


if __name__ == '__main__':
    import build_game
    args = sys.argv[1:]
    try:
        print(prepare(build_game.build().with_suffix('.d64'), new='--new' in args, disk=next((a for a in args if a != '--new'), None)).resolve())
    except ValueError as err:
        sys.exit(str(err))
