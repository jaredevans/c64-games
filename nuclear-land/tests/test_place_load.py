"""The town is a file on the disk (place.asm place_load). The game starts by loading place 0. Without the
disk it says so and waits for a key, as often as it takes: a location can't be skipped. LOADFAIL=n makes
the first n loads fail and presses a key each time."""
import sys
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402

F = vice.CYCLES_PER_FRAME
WAITS = (5.0, 10.0, 20.0)
MAP = (vice.NL / 'gen/cinderhill.bin').read_bytes()


def rows(text):
    return [bytes(text[r * 40:r * 40 + 40]) for r in range(25)]


def town(prg):
    lab = vice.labels(prg)
    vice.check(lab['PROG_END'] <= 0x5800, f"the program ends at ${lab['PROG_END']:04x}, below the location")
    mp, place, at = vice.reads_once_started(prg, [(0, lab['map_data'], 3072), (0, lab['loc_place'], 1), (0, lab['leader_x'], 2)])
    vice.check(mp == MAP and place[0] == 0 and list(at) == [32, 24], 'Cinderhill is loaded and the squad stands at its start')


def no_disk(prg):
    for wait in WAITS:          # (it takes a second; on a busy machine it can take many)
        scr, frames = vice.memread(prg, 0xc400, 1000, wait_s=wait, disk=False, extra_reads=[(wait, vice.labels(prg)['frame_count'], 2)])
        r = rows(scr)
        said = vice.scr("THE DISK CAN'T BE READ.".center(40)) in r and vice.scr('PRESS A KEY TO TRY AGAIN.'.center(40)) in r
        if said:
            break
    vice.check(said, 'no disk: the game says so')
    vice.check(not any(frames), 'and waits')
    shot = vice.screenshot(prg, 5_009_500 + 300 * F, disk=False)
    shot.save(vice.BUILD / 'no_disk.png')
    vice.check(vice.has_ink(shot, (11, 14)), 'on screen, too')


def load_fails(prg):
    lab = vice.labels(prg)
    frames, tries, mp = vice.memread(prg, lab['frame_count'], 2, wait_s=8.0, extra_reads=[
        (8.0, lab['place_loads'], 1), (8.0, lab['map_data'], 3072)])
    vice.check(any(frames) and tries[0] == 3 and mp == MAP,
               f'two failed loads, a key each time, then the game starts ({tries[0]} tries)')


def real_1541(prg):
    with ThreadPoolExecutor(3) as pool:
        jobs = [pool.submit(vice.clock_at, prg, at, truedrive=t) for at, t in
                (('boot_done', False), ('boot_done', True), ('start', True))]
        fast, slow, start = (j.result() for j in jobs)
    vice.check(slow is not None and slow > fast, 'real 1541: the game starts')
    with ThreadPoolExecutor(2) as pool:
        a, b = pool.map(lambda t: vice.screenshot(prg, 5_009_500, truedrive=t), (False, True))
    x0, y0 = vice.screen_box(a)
    box = (x0, y0, x0 + 320, y0 + 200)
    vice.check(a.crop(box).tobytes() == b.crop(box).tobytes(), 'real 1541: the same picture as with an instant load')
    print(f'   (a stock 1541: the town is on screen {(slow - start) / 985248:.1f} s after the program starts)')


def main():
    prg, failing = vice.build(), vice.build({'LOADFAIL': 2})
    with ThreadPoolExecutor(4) as pool:
        for job in [pool.submit(f, p) for f, p in ((town, prg), (no_disk, prg), (load_fails, failing), (real_1541, prg))]:
            job.result()


if __name__ == '__main__':
    main()
