"""The files on the game disk and the disk image itself (tools/build_game.py puts them together).

  "NUCLEAR LAND"            the program
  "PLACE <n>"               a location (tools/make_place.py), loaded to LOC_BASE by place.asm
  "TALK <n><cast letter>"   one person there: portrait (tools/make_portrait.py), eye sprites, and
                            everything they say (tools/make_dialogue.py), loaded to TALK_BUF by disk.asm
  "FACE <n>"                the same for the one who is confronted there, from then on instead of their own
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
