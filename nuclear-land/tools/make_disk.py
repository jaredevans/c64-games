"""build/nland.prg + the cast's portraits, eyes and dialogue -> build/nland.d64, the game disk.

The disk holds the game ("NUCLEAR LAND") and one file per cast member, "TALK 0<cast letter>"
(h b t j o p c v): that person's portrait (tools/make_portrait.py), eye sprites, and everything they
say (gen/talk_cinderhill_<letter>.asm, tools/make_dialogue.py). The talking screen loads it on
entering (disk.asm talk_load). The 0 is the place: Cinderhill.

Usage: python3 tools/make_disk.py [game.prg [disk.d64]]"""
import subprocess
import sys
import tempfile
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
from vice_paths import find_tool  # noqa: E402

C1541 = find_tool('c1541')
# cast letter -> portrait name (tools/make_map.py CAST order, then Voss)
FACES = [('h', 'hesper'), ('b', 'Ilse-Brandt'), ('t', 'Tamsin-Reyes'), ('j', 'Jory-Platt'),
         ('o', 'Odalys-Finch'), ('p', 'Pip'), ('c', 'Silas-Corwin'), ('v', 'Abel-Voss')]
PORTRAIT_BYTES = 2736
MAX_EYES = 1 + 4 * 68


def talk_file(letter, place=0):
    """The bytes of one TALK file: a 2-byte load address (unused: the game loads to its buffer), the
    portrait, the eye sprites (padded), whose file it is, and that person's dialogue block."""
    name = dict(FACES)[letter]
    portrait = (NL / 'gen' / f'portrait_{name}.bin').read_bytes()
    eyes = (NL / 'gen' / f'eyes_{name}.bin').read_bytes()
    if len(portrait) != PORTRAIT_BYTES:
        raise ValueError(f'{name}: portrait is {len(portrait)} bytes, not {PORTRAIT_BYTES}')
    if len(eyes) > MAX_EYES:
        raise ValueError(f'{name}: eye sprites are {len(eyes)} bytes, at most {MAX_EYES}')
    with tempfile.TemporaryDirectory() as td:
        out = Path(td) / 'block.bin'
        src = NL / 'gen' / f'talk_cinderhill_{letter}.asm'
        r = subprocess.run(['acme', '-f', 'plain', '-o', str(out), str(src)], capture_output=True, text=True)
        if r.returncode != 0:
            raise RuntimeError(f'acme failed:\n{r.stdout}{r.stderr}')
        block = out.read_bytes()
    cast = [c for c, _ in FACES].index(letter)
    return b'\x00\x00' + portrait + eyes.ljust(MAX_EYES, b'\0') + bytes([ord('N'), place, cast]) + block


def build(prg=None, d64=None):
    prg = Path(prg or NL / 'build' / 'nland.prg')
    d64 = Path(d64 or prg.with_suffix('.d64'))
    with tempfile.TemporaryDirectory() as td:
        cmd = [C1541, '-format', 'nuclear land,nl', 'd64', str(d64), '-write', str(prg), 'nuclear land']
        for letter, _ in FACES:
            f = Path(td) / f'talk_{letter}.bin'
            f.write_bytes(talk_file(letter))
            cmd += ['-write', str(f), f'talk 0{letter}']
        d64.unlink(missing_ok=True)
        r = subprocess.run(cmd, capture_output=True)        # its output has PETSCII in it: bytes
        if r.returncode != 0 or not d64.exists():
            raise RuntimeError('c1541 failed:\n' + (r.stdout + r.stderr).decode('latin-1'))
    return d64


if __name__ == '__main__':
    print(build(*sys.argv[1:3]))
