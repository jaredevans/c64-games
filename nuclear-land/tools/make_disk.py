"""The files on the game disk and the disk image itself (tools/build_game.py puts them together).

  "NUCLEAR LAND"            the program
  "PLACE <n>"               a location (tools/make_place.py), loaded to LOC_BASE by place.asm
  "TALK <n><cast letter>"   one person there: portrait (tools/make_portrait.py), eye sprites, and
                            everything they say (tools/make_dialogue.py), loaded to TALK_BUF by disk.asm
  "FACE <n>"                the same for the one who is confronted there, from then on instead of their own
  "SAVEGAME"                the player's save (save.asm); "SAVE NEW" while it is being written
<n> is the place number. Each file starts with a 2-byte load address the game ignores."""
import subprocess
import sys
import tempfile
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
from vice_paths import find_tool  # noqa: E402

C1541 = find_tool('c1541')
PORTRAIT_BYTES = 2736
MAX_EYES = 1 + 4 * 68


def assemble(src, defines=()):
    """An assembly file -> its bytes."""
    with tempfile.TemporaryDirectory() as td:
        out = Path(td) / 'out.bin'
        r = subprocess.run(['acme', '-f', 'plain', '-o', str(out), *(f'-D{k}={v}' for k, v in defines), str(src)],
                           cwd=NL, capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError(f'acme failed:\n{r.stdout}{r.stderr}')
        return out.read_bytes()


def place_file(p, number, numbers):
    """PLACE <number>: p is make_place.build()'s result, numbers maps place names to place numbers."""
    defines = [('PLACE_NO', number)] + [(f'TO_{n}', i) for n, i in numbers.items()]
    return b'\0\0' + assemble(p['gen'] / f"place_{p['name']}.asm", defines)


TALK_MAGIC = ord('P')                   # disk.asm refuses a file that starts its dialogue with another letter


FACE_SLOT = 8                           # (disk.asm)


def talk_file(p, letter, number=0, face=False):
    """TALK <number><letter>, or FACE <number>"""
    cast = [c['letter'] for c in p['cast']].index(letter)
    name = p['cast'][cast]['portrait']
    portrait = (NL / 'gen' / f'portrait_{name}.bin').read_bytes()
    eyes = (NL / 'gen' / f'eyes_{name}.bin').read_bytes()
    if len(portrait) != PORTRAIT_BYTES:
        raise ValueError(f'{name}: portrait is {len(portrait)} bytes, not {PORTRAIT_BYTES}')
    if len(eyes) > MAX_EYES:
        raise ValueError(f'{name}: eye sprites are {len(eyes)} bytes, at most {MAX_EYES}')
    block = assemble(p['gen'] / (f"face_{p['name']}.asm" if face else f"talk_{p['name']}_{letter}.asm"))
    return b'\0\0' + portrait + eyes.ljust(MAX_EYES, b'\0') + bytes([TALK_MAGIC, number, FACE_SLOT if face else cast]) + block


def write_d64(d64, prg, files):
    """A new disk image with the program and files [(disk name, bytes)]."""
    d64 = Path(d64)
    with tempfile.TemporaryDirectory() as td:
        cmd = [C1541, '-format', 'nuclear land,nl', 'd64', str(d64), '-write', str(prg), 'nuclear land']
        for i, (name, data) in enumerate(files):
            f = Path(td) / f'{i}.bin'
            f.write_bytes(data)
            cmd += ['-write', str(f), name]
        d64.unlink(missing_ok=True)
        r = subprocess.run(cmd, capture_output=True)        # its output has PETSCII in it: bytes
        if r.returncode != 0 or not d64.exists():
            raise RuntimeError('c1541 failed:\n' + (r.stdout + r.stderr).decode('latin-1'))
    return d64


SECTORS = [21] * 17 + [19] * 7 + [18] * 6 + [17] * 5       # on tracks 1 to 35


def read_d64(d64):
    """The program files on a disk image, [(disk name, bytes with the load address)], in directory order."""
    data = Path(d64).read_bytes()
    if len(data) not in (174848, 175531):       # 35 tracks, without and with error bytes
        raise ValueError(f'{d64} is not a D64 disk image')

    def chain(track, sector):
        """The sectors of a file, each with its number of used bytes"""
        seen = set()
        while track:
            if (track, sector) in seen or track > 35 or sector >= SECTORS[track - 1]:
                raise ValueError(f'{d64}: a file on it is damaged')
            seen.add((track, sector))
            at = 256 * (sum(SECTORS[:track - 1]) + sector)
            block = data[at:at + 256]
            track, sector = block[0], block[1]
            yield block[2:] if track else block[2:sector + 1]
    out = []
    for block in chain(18, 1):
        for e in range(0, 256, 32):
            entry = block[e:e + 30]
            if entry[0] == 0x82:                # a finished PRG file
                name = entry[3:19].rstrip(b'\xa0').decode('latin-1').lower()
                out.append((name, b''.join(chain(entry[1], entry[2]))))
    return out


def add_files(d64, files):
    """Put these files [(disk name, bytes)] on an existing disk image."""
    with tempfile.TemporaryDirectory() as td:
        cmd = [C1541, '-attach', str(d64)]
        for i, (name, data) in enumerate(files):
            f = Path(td) / f'{i}.bin'
            f.write_bytes(data)
            cmd += ['-write', str(f), name]
        r = subprocess.run(cmd, capture_output=True)
    on_it = dict(read_d64(d64))
    if any(on_it.get(name) != data for name, data in files):
        raise RuntimeError('c1541 failed:\n' + (r.stdout + r.stderr).decode('latin-1'))
