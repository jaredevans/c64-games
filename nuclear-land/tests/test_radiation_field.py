"""Radiation is computed from the hot spots around a cell (status.asm rad_at), not stored: every cell of
both maps gives max(0, 8 - 2 * distance to the nearest hot spot), diagonals counting as one step, and
the rows below the town (the basement) give 0. RADTEST=1 calls rad_at for every cell at boot and
stores the results at $9000."""
import json
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402

W, H, BELOW = 64, 48, 18


def field(name):
    hot = json.loads((vice.NL / 'gen' / f'{name}.json').read_text())['hot']
    town = [max([0] + [8 - 2 * max(abs(x - hx), abs(y - hy)) for hx, hy in hot]) for y in range(H) for x in range(W)]
    return town + [0] * (W * BELOW)


def measured(defines):
    prg = vice.build({'RADTEST': 1, **defines})
    return list(vice.memread(prg, 0x9000, W * (H + BELOW), wait_s=5.0))


def main():
    maps = (('cinderhill', {}), ('testmap', {'TESTMAP': 1}))
    with ThreadPoolExecutor(2) as pool:
        got = list(pool.map(measured, [d for _, d in maps]))
    for (name, _), g in zip(maps, got):
        want = field(name)
        bad = [(i % W, i // W, g[i], want[i]) for i in range(len(want)) if g[i] != want[i]]
        vice.check(max(want) == 8 and not bad, f'{name}: every cell as the formula says (x, y, got, want: {bad[:4]})')


if __name__ == '__main__':
    main()
