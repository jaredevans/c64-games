"""With an REU, a talk file read from disk is kept there (disk.asm talk_load), so only the first visit
to each person reads the disk. Hesper, then Brandt, then Hesper again: with an REU the disk is read
twice and the third visit's portrait (fetched by DMA) is pixel-exact; without one, three reads. The same for
somebody who is confronted: that file is one of its own (FACE, slot 8)."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
sys.path.insert(0, str(Path(__file__).resolve().parent.parent / 'tools'))
import vice  # noqa: E402
import make_place  # noqa: E402
import make_portrait  # noqa: E402
from c64render import nearest_index, set_palette  # noqa: E402

REU = ['-reu', '-reusize', '512']
AT = 5_009_500 + 2200 * vice.CYCLES_PER_FRAME     # the third talk is open


def main():
    set_palette(vice.palette())
    prg = vice.build({'AUTOWALK': 28, 'TYPESCRIPT': 10})
    crowd = vice.build({'AUTOWALK': 85, 'TYPESCRIPT': 37, 'SET_FLAGS': 1 << make_place.load('cinderhill')['flags'].index('COMING'),
                        'START_ROOM': 0, 'START_X': 31, 'START_Y': 41})

    def reads(prg, extra, *names):
        lab = vice.labels(prg)
        return vice.memread(prg, lab[names[0]], 1, wait_s=14.0, extra=extra, extra_reads=[(14.0, lab[n], 1) for n in names[1:]])
    with ThreadPoolExecutor(4) as pool:
        plain, there = ([pool.submit(reads, p, extra, *names) for extra in (REU, ())] for p, names in (
            (prg, ('reu_present', 'talk_disk_loads', 'talk_cached', 'talk_person', 'game_mode')),
            (crowd, ('game_mode', 'talk_person', 'conf_mode', 'talk_disk_loads', 'face_cached'))))
    for job, reu in zip(plain, (True, False)):
        what = 'REU' if reu else 'no REU'
        present, loads, cached, person, mode = job.result()
        vice.check(mode[0] == 1 and person[0] == 0, f'{what}: third talk is with Hesper (mode {mode[0]}, cast {person[0]})')
        vice.check(present[0] == (1 if reu else 0), f'{what}: reu_present = {present[0]}')
        vice.check(loads[0] == (2 if reu else 3), f'{what}: {loads[0]} talk files read from disk')
        vice.check(cached[0] == (0b11 if reu else 0), f'{what}: cached files {cached[0]:#010b}')
    for job, what, want in zip(there, ('REU', 'no REU'), ([1, 6, 1, 2, 1], [1, 6, 1, 3, 0])):
        got = [r[0] for r in job.result()]
        vice.check(got == want, f'{what}: the mayor confronted, Voss, the mayor again: {got[3]} files read from disk')
    want = make_portrait.render((vice.NL / 'gen' / 'portrait_hesper.bin').read_bytes())
    for (x, y), c in make_portrait.render_eyes((vice.NL / 'gen' / 'eyes_hesper.bin').read_bytes()).items():
        want[y][x] = c
    shot = vice.screenshot(prg, AT, extra=REU)
    shot.save(vice.BUILD / 'portrait_reu.png')
    x0, y0 = vice.screen_box(shot)
    got = [[nearest_index(shot.getpixel((x0 + x, y0 + y))) for x in range(128)] for y in range(152)]
    vice.check(got == want, "REU: Hesper's portrait and eye sprites fetched back pixel-exact")


if __name__ == '__main__':
    main()
