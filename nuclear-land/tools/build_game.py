"""Build the whole game: python3 tools/build_game.py -> build/nland.prg and build/nland.d64.

Converts the maps, places and dialogue, assembles the program, every location and everyone's talk file,
and writes them to the game disk. The disk holds what places/list.txt names, in that order."""
import binascii
import functools
import subprocess
import sys
from pathlib import Path

NL = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(NL / 'tools'))
import make_disk  # noqa: E402
import make_place  # noqa: E402


@functools.lru_cache(maxsize=None)
def _files(name, number, numbers, gen, extra_meta):
    """One location (make_place.build()) and its files [(disk name, bytes)]."""
    p = make_place.build(name, gen=gen, extra_meta=extra_meta)
    return p, [(f'place {number}', make_disk.place_file(p, number, dict(numbers)))] + \
        [(f'talk {number}{c}', make_disk.talk_file(p, c, number)) for c in p['people']] + \
        ([(f'face {number}', make_disk.talk_file(p, p['face']['letter'], number, face=True))] if p['face'] else [])


def stamp(p, shared):
    """A number for how this location (make_place.load()) numbers its words, flags, people, topics, spots and rooms: a save
    (save.asm) keeps those numbers, so it fits only while this stays the same. What anybody says doesn't matter."""
    what = (p['name'], list(shared), p['keywords'], p['flags'], [r['key'] for r in p['rooms']],
            [(s['member'], s['how'], s['what'], s['set'], s['learn'], s['open']) for s in p['spots']], [h['rect'] for h in p['hears'] if h['once']],
            [c['letter'] for c in p['cast']], [(c, who['order']) for c, who in p['people'].items()], p['face'] and [d['by'] for d in p['face']['denials']])
    return binascii.crc_hqx(repr(what).encode(), 0)


def build(defines=None, out=None, extra_places=(), extra_meta=None, include=None):
    """Assemble the program with -D defines to 'out' (default build/nland.prg) and write its disk next to
    it. For tests: extra_places follow the listed ones; extra_meta {place: [map lines]} adds to a map.
    include: a folder with files the program asks for (tests/play.py). Returns the PRG path."""
    out = Path(out or NL / 'build' / 'nland.prg')
    out.parent.mkdir(parents=True, exist_ok=True)
    names = make_place.place_list() + list(extra_places)
    numbers = tuple((n, i) for i, n in enumerate(names))
    places, files = [], []
    for i, name in enumerate(names):
        more = tuple((extra_meta or {}).get(name, ()))
        p, own = _files(name, i, numbers, out.parent / 'gen' if more else NL / 'gen', more)
        places.append(p)
        files += own
    make_place.check_exits(places)
    make_place.write_shared()
    shared = make_place.shared_words()[1]
    stamps = {f'STAMP{i}': stamp(p, shared) for i, p in enumerate(places)}
    labels = out.parent / (out.stem.replace('nland', 'labels') + '.txt')
    r = subprocess.run(['acme', '-f', 'cbm', '-l', str(labels), '-o', str(out), *(['-I', str(include)] if include else []),
                        *(f'-D{k}={v}' for k, v in {**stamps, **(defines or {})}.items()), str(NL / 'main.asm')],
                       cwd=NL, capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(f'acme failed:\n{r.stdout}{r.stderr}')
    make_disk.write_d64(out.with_suffix('.d64'), out, files)
    return out


if __name__ == '__main__':
    print(build().with_suffix('.d64'))
