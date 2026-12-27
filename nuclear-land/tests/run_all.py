"""Run every tests/test_*.py, several at a time; exit non-zero if any fails.

Usage: python3 tests/run_all.py [-j N] [--windows] [test_name ...]
Refuses a VICE that opens a window per run, unless --windows says that's fine."""
import argparse
import json
import subprocess
import sys
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path

here = Path(__file__).resolve().parent
sys.path.insert(0, str(here))
import vice  # noqa: E402

ap = argparse.ArgumentParser()
ap.add_argument('-j', type=int, default=8, help='tests to run at a time')
ap.add_argument('--windows', action='store_true', help='allow a VICE that opens windows')
ap.add_argument('names', nargs='*')
a = ap.parse_args()
if not vice.HEADLESS and not a.windows:
    sys.exit(f'{vice.X64SC} opens a window for every test. Install the headless VICE (README, Tests) '
             'or run with --windows.')
vice.palette()                          # measured once, before the tests need it at the same time


def run(t):
    t0 = time.time()
    r = subprocess.run([sys.executable, str(t)], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True)
    return t.name, r.returncode, r.stdout, time.time() - t0


tests = [here / f'{n}.py' for n in a.names] or sorted(here.glob('test_*.py'))
took = vice.CACHE / 'test_times.json'      # the slowest first, going by the last run
secs_last = json.loads(took.read_text()) if took.exists() else {}
tests.sort(key=lambda t: -secs_last.get(t.name, 999))
failed = []
with ThreadPoolExecutor(a.j) as ex:
    for f in as_completed([ex.submit(run, t) for t in tests]):
        name, code, out, secs = f.result()
        print(f'== {name} ({secs:.0f} s)\n{out}', end='', flush=True)
        secs_last[name] = round(secs)
        if code != 0:
            failed.append(name)
took.write_text(json.dumps(secs_last))
print('FAILED: ' + ', '.join(sorted(failed)) if failed else 'ALL PASS')
sys.exit(1 if failed else 0)
