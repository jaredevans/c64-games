"""Task 2: fine scroll moves only the map band; status (row 0) and HUD (rows 21-24) never move. And the line
where the map's 38 columns turn into the HUD's 40 (raster 218) looks the same in every frame: switching too
close to the right border's compare point made its last 9 pixels flicker."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402

STATUS, HUD, MAP = (0, 1), (21, 25), (2, 20)


def main():
    ref = vice.screenshot(vice.build({'TESTMAP': 1}), 5_000_000)
    prg = vice.build({'TESTMAP': 1, 'FORCE_FINE': 1})
    base = 5_000_000
    # 8 shots spread over 64 frames, at odd frame offsets so fine_x/fine_y differ between shots
    shots = [vice.screenshot(prg, base + k * 9 * vice.CYCLES_PER_FRAME) for k in range(8)]
    st = [vice.band_pixels(s, STATUS) for s in shots]
    hud = [vice.band_pixels(s, HUD) for s in shots]
    maps = {vice.band_pixels(s, MAP) for s in shots}
    vice.check(all(x == st[0] for x in st), 'status row identical in all 8 shots')
    vice.check(all(x == hud[0] for x in hud), 'HUD rows identical in all 8 shots')
    vice.check(len(maps) >= 2, f'map band moves ({len(maps)} distinct of 8)')
    vice.check(st[0] == vice.band_pixels(ref, STATUS), 'status row matches the static build')
    vice.check(hud[0] == vice.band_pixels(ref, HUD), 'HUD rows match the static build')
    for k in (0, 3):
        shots[k].save(vice.BUILD / f'fixed_strips_{k}.png')

    game = vice.build()

    def seam(k):
        shot = vice.screenshot(game, 5_009_500 + k * vice.CYCLES_PER_FRAME)
        x0, y0 = vice.screen_box(shot)
        return shot.crop((x0, y0 + 218 - 51, x0 + 320, y0 + 219 - 51)).tobytes()
    with ThreadPoolExecutor(4) as pool:
        lines = list(pool.map(seam, range(24)))
    vice.check(set(lines[0]) == {255} or min(lines[0]) > 200, 'the line between map and HUD is white')
    vice.check(len(set(lines)) == 1, f'the line between map and HUD is the same in 24 frames ({len(set(lines))} kinds)')


if __name__ == '__main__':
    main()
