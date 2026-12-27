"""The test harness itself: which VICE it picks, and that tests can run side by side."""
import os
import subprocess
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import vice  # noqa: E402

TESTS = Path(__file__).resolve().parent


def pick(home, path='', env=None):
    """vice.find_tool('x64sc') in a fresh interpreter with this HOME, PATH and $X64SC."""
    e = {'HOME': str(home), 'PATH': path, **({'X64SC': env} if env else {})}
    r = subprocess.run([sys.executable, '-c', 'import sys; sys.path.insert(0, sys.argv[1]); import vice_paths; '
                        'print(vice_paths.find_tool("x64sc"))', str(TESTS.parent / 'tools')],
                       env=e, capture_output=True, text=True)
    return r.stdout.strip() or r.stderr


def main():
    home = vice.BUILD / 'home'
    exe = home / '.local/opt/vice-3.10-headless/bin/x64sc'
    exe.parent.mkdir(parents=True, exist_ok=True)
    exe.write_text('#!/bin/sh\n')
    exe.chmod(0o755)
    onpath = vice.BUILD / 'path'
    onpath.mkdir(exist_ok=True)
    (onpath / 'x64sc').write_text('#!/bin/sh\n')
    (onpath / 'x64sc').chmod(0o755)
    vice.check(pick(home, str(onpath)) == str(exe), 'the headless build in the home directory comes before the PATH')
    vice.check(pick(home, str(onpath), env='/my/x64sc') == '/my/x64sc', '$X64SC comes first')
    vice.check(pick(vice.BUILD / 'nobody', str(onpath)) == str(onpath / 'x64sc'), 'without it, the PATH')

    vice.check(vice.HEADLESS, f'this run uses a headless VICE ({vice.X64SC})')
    vice.check(vice.BUILD.name == 'test_harness' and vice.BUILD.parent.name == 'build',
               f'each test builds in its own folder ({vice.BUILD})')
    a, b = vice.free_port(), vice.free_port()
    vice.check(a != b, f'two runs get different monitor ports ({a}, {b})')

    r = subprocess.run([sys.executable, str(TESTS / 'run_all.py'), 'test_decode_keys'], capture_output=True, text=True,
                       env={**os.environ, 'X64SC': str(vice.GTK_FALLBACK)})
    if vice.GTK_FALLBACK.exists():
        vice.check(r.returncode != 0 and '--windows' in r.stdout + r.stderr,
                   'run_all refuses a VICE that opens windows')


if __name__ == '__main__':
    main()
