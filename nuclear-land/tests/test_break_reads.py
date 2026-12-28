"""The test helper vice.break_reads on a machine so busy that the monitor answers late: it must not take a later
visit to the breakpoint for the first one."""
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402


def main():
    connect, calls = vice.socket.create_connection, []

    def late(*a, **k):
        calls.append(a)
        if len(calls) == 2:             # (the first one only asks whether the port is free)
            time.sleep(4)
        return connect(*a, **k)
    prg = vice.build({'AUTOWALK': 84, 'START_ROOM': 0, 'START_X': 31, 'START_Y': 41})
    lab = vice.labels(prg)
    vice.socket.create_connection = late
    try:
        hits, _ = vice.break_reads(prg, lab['boot_done'], 1, [(lab['leader_x'], 1)], timeout=12)
    except TimeoutError:
        hits = None
    vice.check(hits == [[bytes([31])]] and len(calls) > 2, f'connected late: started again, and the start-up was seen ({hits})')


if __name__ == '__main__':
    main()
