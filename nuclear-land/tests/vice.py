"""Headless VICE helpers for Nuclear Land tests: build, screenshot, label lookup, memory reads."""
import contextlib
import fcntl
import os
import re
import socket
import struct
import subprocess
import sys
import tempfile
import threading
import time
from pathlib import Path

from PIL import Image

NL = Path(__file__).resolve().parent.parent          # nuclear-land/
REPO = NL.parent
CACHE = NL / 'build'
BUILD = CACHE / Path(sys.argv[0]).stem              # each test builds in its own folder, so tests can run side by side
BUILD.mkdir(parents=True, exist_ok=True)
sys.path.insert(0, str(NL / 'tools'))
import genfile  # noqa: E402
from vice_paths import APP_BIN, find_tool  # noqa: E402

X64SC = find_tool('x64sc')
GTK_FALLBACK = APP_BIN / 'x64sc'
CYCLES_PER_FRAME = 19656
# deterministic pixels: pepto palette, no CRT filter (nearest-colour matching in c64render)
# -default ignores the user's vicerc (theirs is NTSC); +saveres stops VICE writing these flags back into
# it on exit (their vicerc has SaveResourcesOnExit=1); +autostart-delay-random makes every run boot at
# the same emulated time (VICE randomises the autostart delay by default); -pal = the spec's machine
_HELP = subprocess.run([X64SC, '-help'], capture_output=True, text=True, errors='replace')
_HELP = _HELP.stdout + _HELP.stderr
# (a headless VICE build has no +saveres: it never saves resources on exit, so it isn't needed there)
HEADLESS = '+saveres' not in _HELP
VIDEO = ['-default', *([] if HEADLESS else ['+saveres']), '+autostart-delay-random', '-pal',
         '-VICIIextpal', '-VICIIpalette', 'pepto-pal.vpl', '-VICIIfilter', '0']


def free_port():
    """A TCP port nobody is using, for this run's VICE monitor."""
    with socket.socket() as s:
        s.bind(('127.0.0.1', 0))
        return s.getsockname()[1]


SLOTS = max(2, (os.cpu_count() or 4) * 2 // 3)


@contextlib.contextmanager
def slot():
    """Wait for one of the machine's SLOTS emulator places, and keep it meanwhile. Every test process of every checkout
    shares them: with more emulators than processors each gets so little done that a read after a fixed number
    of seconds comes too early. (File locks: a killed test gives its place back.)"""
    folder = Path(tempfile.gettempdir()) / f'nland-vice-{os.getuid()}'
    folder.mkdir(exist_ok=True)
    while True:
        for i in range(SLOTS):
            f = open(folder / str(i), 'w')
            try:
                fcntl.flock(f, fcntl.LOCK_EX | fcntl.LOCK_NB)
            except OSError:
                f.close()
                continue
            try:
                yield
            finally:
                f.close()
            return
        time.sleep(0.05)


def _cpu_seconds(proc):
    """The processor time that `proc` (the leader of its process group) and its children have had."""
    total = 0.0
    for line in subprocess.run(['ps', '-axo', 'pgid=,time='], capture_output=True, text=True).stdout.splitlines():
        group, used = line.split()
        if int(group) == proc.pid:
            secs = 0.0
            for part in used.replace('-', ':').split(':'):
                secs = secs * 60 + float(part)
            total += secs
    return total


def _let_run(proc, seconds, t0, cpu0=0.0):
    """Wait until `seconds` have passed since t0 and the emulator has had as much processor time since cpu0: on a
    busy machine seconds alone say little about how far the game is. Gives up after 20 times as long."""
    time.sleep(max(0, seconds - (time.time() - t0)))
    while proc.poll() is None and time.time() - t0 < 20 * seconds:
        missing = seconds - (_cpu_seconds(proc) - cpu0)
        if missing <= 0:
            break
        time.sleep(max(0.05, missing / 2))


def _tag(defines):
    return '_'.join(f'{k}{v}' for k, v in sorted(defines.items())) or 'normal'


def _listed():
    import make_place
    return len(make_place.place_list())


EXTRA = _listed()                        # the place number of the first of build()'s extra_places
_build_locks, _built = {}, {}


def build(defines=None, extra_places=(), extra_meta=None):
    """Build the game (tools/build_game.py) with optional -D defines, its disk next to it. TESTMAP=1 starts
    it on the empty test map, TEST_PEOPLE=1 on the one with three people (places/testpeople.txt): those
    follow the game's own locations on the disk, as extra_places do (extra_meta: tools/build_game.py). A test process builds each
    one once. Returns the PRG path; raises on failure."""
    import build_game
    import make_place
    defines = dict(defines or {})
    prg = BUILD / f'nland_{"_".join([_tag(defines), *extra_places])}.prg'
    extra = tuple(extra_places)
    if 'TEST_PEOPLE' in defines or 'TESTMAP' in defines:
        extra = ('testpeople' if 'TEST_PEOPLE' in defines else 'testmap',)
        defines['START_PLACE'] = EXTRA
    with _build_locks.setdefault(prg, threading.Lock()):     # (runs of one test at the same time can share a build)
        if _built.get(prg) != (extra, repr(extra_meta)):
            build_game.build(defines, prg, extra, extra_meta)
            _built[prg] = extra, repr(extra_meta)
    return prg


def new_drive_opts():
    """True if this VICE has the 3.8+ per-device options (-trapdevice8, -busdevice8). Older VICE
    (Ubuntu's 3.7.1, say) has -virtualdev8 and -iecdevice8 for the same switches."""
    return '-trapdevice8' in _HELP


def no_drive8_args():
    """No drive 8 at all."""
    return ['-drive8type', '0', '+busdevice8' if new_drive_opts() else '+iecdevice8']


def drive_args(prg, truedrive=False):
    """Attach `prg`'s game disk (built next to it by build()) as drive 8. By default the drive is
    VICE's KERNAL-level device, so loads are instant and test timing doesn't depend on them;
    truedrive=True emulates a real 1541, serial bus and load time included."""
    d64 = Path(prg).with_suffix('.d64')
    if not d64.exists():
        return []
    if truedrive:   # the 1541's own CPU and the serial bus; no KERNAL traps, also not during autostart
        drive = ['-drive8truedrive', '+trapdevice8', '+busdevice8', '+autostart-handle-tde'] \
            if new_drive_opts() else ['-drive8truedrive', '+virtualdev8', '+autostart-handle-tde']
    else:           # KERNAL traps: LOAD is served at once from the image
        drive = ['+drive8truedrive', '-trapdevice8', '-busdevice8'] \
            if new_drive_opts() else ['+drive8truedrive', '-virtualdev8']
    return [*drive, '-8', str(d64)]


def labels(prg):
    """Parse the ACME symbol list written next to `prg`. Returns {name: value}."""
    lab = Path(str(prg).replace('nland_', 'labels_').replace('.prg', '.txt'))
    out = {}
    for line in lab.read_text().splitlines():
        m = re.match(r'\s*([A-Za-z_][\w.]*)\s*=\s*\$?([0-9a-fA-F]+)', line)
        if m:
            name, val = m.group(1), m.group(2)
            out[name] = int(val, 16) if '$' in line.split('=')[1] else int(val, 16 if re.search('[a-fA-F]', val) else 10)
    return out


def clock_at(prg, label, truedrive=False, extra=()):
    """The CPU cycle at which `prg` first gets to `label` (None if it never does), counted from power-on."""
    addr = labels(prg)[label]
    with tempfile.TemporaryDirectory() as td:
        commands, log = Path(td) / 'commands.txt', Path(td) / 'log.txt'
        commands.write_text(f'break exec ${addr:04x}\ncommand 1 "quit"\n')
        with slot():
            subprocess.run([X64SC, *VIDEO, *drive_args(prg, truedrive), *extra, '-warp', '-limitcycles', '200000000',
                            '-autostartprgmode', '1', '-sounddev', 'dummy', '-moncommands', str(commands), '-monlog',
                            '-monlogname', str(log), '-autostart', str(prg)], cwd=td, capture_output=True, timeout=600)
        m = re.search(rf'^\.C:{addr:04x} .*\s(\d+)\s*$', log.read_text(errors='replace'), re.M)
        return int(m[1]) if m else None


START_FRAME = 158               # the frame the tests' screenshot times count on as the first of the game
_START, _start_locks = {}, {}


def start_shift(prg, truedrive=False, extra=()):
    """How many cycles (whole frames) later than START_FRAME this build's first frame is: the start loads a
    location from disk, and how long that takes depends on the location. Measured once per build."""
    key = (str(prg), truedrive, tuple(extra))
    with _start_locks.setdefault(key, threading.Lock()):     # (screenshots at the same time wait for the first one's)
        if key not in _START:
            shift = 0
            if Path(prg).name.startswith('nland') and 'boot_done' in labels(prg):
                c = clock_at(prg, 'boot_done', truedrive, extra)
                line = c % CYCLES_PER_FRAME // 63
                first = c // CYCLES_PER_FRAME + (line >= labels(prg)['IRQ_TOP_LINE'])
                shift = (first - START_FRAME) * CYCLES_PER_FRAME
            _START[key] = shift
    return _START[key]


def screenshot(prg, cycles, truedrive=False, disk=True, extra=(), shift=True):
    """Run `prg` headless for `cycles` CPU cycles and return the exit screenshot. `cycles` is moved by
    start_shift(), so the same number is the same moment of the game in every build; shift=False (and
    disk=False, where the game never starts) takes it as it is.

    -limitcycles stops mid-frame: rows the raster hasn't reached yet still show the previous frame.
    (5_000_000 stops ~117 lines into a frame.) To compare positions across frames, stop below the
    display, e.g. 5_009_500 + k * CYCLES_PER_FRAME."""
    if shift and disk:
        cycles += start_shift(prg, truedrive, extra)
    with tempfile.TemporaryDirectory() as td:
        png = os.path.join(td, 'shot.png')
        # VIDEO (with -default) must come first: -default resets every option given before it
        drive = drive_args(prg, truedrive) if disk else no_drive8_args()
        with slot():
            subprocess.run([X64SC, *VIDEO, *drive, *extra, '-warp', '-limitcycles', str(int(cycles)),
                            '-autostartprgmode', '1', '-sounddev', 'dummy', '-exitscreenshot', png,
                            '-autostart', str(prg)],
                           capture_output=True, timeout=600)
        if not os.path.exists(png):
            raise RuntimeError('VICE produced no screenshot')
        return Image.open(png).convert('RGB').copy()


def palette():
    """VICE's actual rendered RGB for colours 0..15 under VIDEO flags (measured once, cached)."""
    import hashlib
    import json
    # one cache per VICE: builds and versions render the palette differently (3.10 headless is brighter)
    key = hashlib.sha1((X64SC + _HELP).encode()).hexdigest()[:10]
    cache = CACHE / f'palette_{key}.json'
    if cache.exists():
        return [tuple(c) for c in json.loads(cache.read_text())]
    prg = BUILD / 'calib.prg'
    r = subprocess.run(['acme', '-f', 'cbm', '-o', str(prg), str(NL / 'tests' / 'calib.asm')],
                       capture_output=True, text=True)
    if r.returncode != 0:
        raise RuntimeError(r.stdout + r.stderr)
    shot = screenshot(prg, 5_000_000)
    x0, y0 = 32, 23                       # calib border is black, so use the known VICE origin
    pal = [shot.getpixel((x0 + i * 16 + 8, y0 + 20)) for i in range(16)]
    genfile.write(cache, json.dumps(pal))
    return pal


def screen_box(img):
    """Top-left (x0, y0) of the 320x200 display window. Default PAL x64sc screenshots are 384x272
    with the window at (32, 35); otherwise fall back to the first non-border pixel (unreliable if
    sprites are drawn in the border)."""
    if img.size == (384, 272):
        return 32, 35
    border = img.getpixel((0, 0))
    w, h = img.size
    px = img.load()
    x0 = min((x for y in range(h) for x in range(w) if px[x, y] != border), default=None)
    y0 = min((y for y in range(h) for x in range(w) if px[x, y] != border), default=None)
    if x0 is None:
        raise RuntimeError('screen is all border')
    return x0, y0


def _recv_exact(s, n):
    buf = b''
    while len(buf) < n:
        chunk = s.recv(n - len(buf))
        if not chunk:
            raise RuntimeError('monitor connection closed')
        buf += chunk
    return buf


@slot()
def memread(prg, addr, length, wait_s=4.0, warp=True, port=None, extra_reads=(), extra=(), disk=True):
    """Launch VICE with the binary monitor, let `prg` run `wait_s` seconds (_let_run), then read memory.

    Returns bytes for (addr, length); if `extra_reads` is a list of (wait_s, addr, length) the
    function returns a list of byte strings, one per read, taken at those later times."""
    port = port or free_port()
    args = [X64SC, *VIDEO, *(drive_args(prg) if disk else no_drive8_args()), *extra,
            '-autostartprgmode', '1', '-sounddev', 'dummy', '-binarymonitor',
            '-binarymonitoraddress', f'ip4://127.0.0.1:{port}', '-autostart', str(prg)]
    if warp:
        args.insert(1, '-warp')
    _port_free_or_die(port)
    # x64sc in bin/ is a wrapper script: run it in its own process group so kill reaps the emulator
    proc = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
                            start_new_session=True)
    try:
        t0 = time.time()
        reqid = [100]

        def connect():
            # connect just before reading: an idle connection opened during boot can be dropped
            for _ in range(100):
                try:
                    c = socket.create_connection(('127.0.0.1', port), timeout=1)
                    c.settimeout(8)
                    return c
                except OSError:
                    time.sleep(0.1)
            raise RuntimeError('could not connect to VICE binary monitor')

        def get(s, a, n):
            reqid[0] += 1
            body = struct.pack('<BHHBH', 0, a, a + n - 1, 0, 0)
            s.sendall(struct.pack('<BBIIB', 0x02, 0x02, len(body), reqid[0], 0x01) + body)
            while True:
                hdr = _recv_exact(s, 12)
                _stx, _api, blen, rtype, err, rid = struct.unpack('<BBIBBI', hdr)
                data = _recv_exact(s, blen)
                if rid == reqid[0] and rtype == 0x01:
                    if err:
                        raise RuntimeError(f'MemGet error {err}')
                    ln = struct.unpack('<H', data[:2])[0]
                    return data[2:2 + ln]

        def resume(s):
            reqid[0] += 1
            s.sendall(struct.pack('<BBIIB', 0x02, 0x02, 0, reqid[0], 0xaa))

        plan = [(wait_s, addr, length)] + list(extra_reads)
        results = []
        for (w, a, n) in plan:
            _let_run(proc, w, t0)
            for attempt in range(2):
                s = connect()
                try:
                    results.append(get(s, a, n))
                    resume(s)
                    break
                except (BrokenPipeError, ConnectionResetError, RuntimeError):
                    if attempt:
                        raise
                    time.sleep(0.3)
                finally:
                    s.close()
        return results[0] if not extra_reads else results
    finally:
        try:
            os.killpg(proc.pid, 9)
        except ProcessLookupError:
            pass
        proc.wait()
        for _ in range(50):             # wait until the emulator really released the port
            try:
                socket.create_connection(('127.0.0.1', port), timeout=0.2).close()
                time.sleep(0.1)
            except OSError:
                break


class _TooLate(Exception):
    """The program was in memory before the breakpoint was set, so it may have been past it already."""


def break_reads(prg, addr, hits, regions, after=(), port=None, timeout=120):
    """Run `prg` (warp, game disk attached) with an exec breakpoint at `addr`. Each of the first
    `hits` times the CPU gets there, read `regions` [(addr, length)] while it is stopped. After the
    last hit, resume and read `after` [(wait_s, addr, length)] at those times from then.
    Returns ([[bytes per region] per hit], [bytes per after-read]).
    On a busy machine the monitor may answer only when the game runs already: then it starts all over."""
    for _ in range(5):
        try:
            return _break_reads(prg, addr, hits, regions, after, port, timeout)
        except _TooLate:
            pass
    raise RuntimeError('the game was always faster than the breakpoint')


@slot()
def _break_reads(prg, addr, hits, regions, after, port, timeout):
    port = port or free_port()
    args = [X64SC, '-warp', *VIDEO, *drive_args(prg), '-autostartprgmode', '1', '-sounddev', 'dummy',
            '-binarymonitor', '-binarymonitoraddress', f'ip4://127.0.0.1:{port}', '-autostart', str(prg)]
    _port_free_or_die(port)
    proc = subprocess.Popen(args, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, start_new_session=True)
    reqid = [200]
    try:
        for _ in range(200):
            try:
                s = socket.create_connection(('127.0.0.1', port), timeout=1)
                break
            except OSError:
                time.sleep(0.05)
        else:
            raise RuntimeError('could not connect to VICE binary monitor')
        s.settimeout(timeout)

        def send(cmd, body=b''):
            reqid[0] += 1
            s.sendall(struct.pack('<BBIIB', 0x02, 0x02, len(body), reqid[0], cmd) + body)
            return reqid[0]

        def wait_for(rtype, rid=None):
            while True:
                _stx, _api, blen, t, err, r = struct.unpack('<BBIBBI', _recv_exact(s, 12))
                data = _recv_exact(s, blen)
                if t == rtype and (rid is None or r == rid):
                    if err:
                        raise RuntimeError(f'monitor error {err} for response {t:#x}')
                    return data

        def get(a, n):
            rid = send(0x01, struct.pack('<BHHBH', 0, a, a + n - 1, 0, 0))
            data = wait_for(0x01, rid)
            return data[2:2 + struct.unpack('<H', data[:2])[0]]

        rid = send(0x12, struct.pack('<HHBBBB', addr, addr, 1, 1, 4, 0))    # exec checkpoint, stops
        wait_for(0x11, rid)
        code = Path(prg).read_bytes()[2 + addr - 0x0801:][:3]
        if get(addr, len(code)) == code:
            raise _TooLate
        send(0xaa)                                                           # resume
        got = []
        for _ in range(hits):
            wait_for(0x62)                                                   # stopped at the checkpoint
            got.append([get(a, n) for a, n in regions])
            send(0xaa)
        later, t0, cpu0 = [], time.time(), _cpu_seconds(proc) if after else 0.0
        for w, a, n in after:
            _let_run(proc, w, t0, cpu0)
            later.append(get(a, n))
            send(0xaa)
        s.close()
        return got, later
    finally:
        try:
            os.killpg(proc.pid, 9)
        except ProcessLookupError:
            pass
        proc.wait()


def _port_free_or_die(port):
    try:
        socket.create_connection(('127.0.0.1', port), timeout=0.2).close()
    except OSError:
        return
    raise RuntimeError(f'port {port} already in use - a stray VICE is running (pkill -f Resources/bin/x64sc)')


# ---- comparison helpers shared by tests ----
def scr(text):
    """ASCII -> C64 screen codes (what ACME's !scr makes of the same text in lower case)."""
    return bytes(ord(c) - 64 if 'A' <= c <= 'Z' else ord(c) for c in text.upper())


def screen_rows(prg, row, n, wait_s, buf='A'):
    """Screen RAM rows [row, row+n) of SCREEN_A ($C000) or SCREEN_B ($C400), read via the monitor."""
    base = 0xc000 if buf == 'A' else 0xc400
    return memread(prg, base + row * 40, n * 40, wait_s=wait_s)


def band_mismatch(shot, expected_idx, cam_rows=(2, 20), cols=(1, 39), ignore_box=None, dx=0, dy=0,
                  y_window=(23, 160)):
    """Fraction of pixels in the map band whose nearest-palette index differs from expected.

    expected_idx: 2-D list [y][x] of colour indices for the 40x18 view (from c64render).
    ignore_box: (x, y, w, h) in display-window pixels to skip (the sprite).
    dx, dy: the map band's pixel shift on screen (fine_x, fine_y); the expected image is
    sampled at (sx-dx, sy-dy) and pixels shifted in from outside the view are skipped."""
    from c64render import nearest_index, set_palette
    set_palette(palette())
    x0, y0 = screen_box(shot)
    px = shot.load()
    bad = tot = 0
    for vy in range((cam_rows[1] - cam_rows[0]) * 8):
        sy = cam_rows[0] * 8 + vy
        if not (y_window[0] <= sy < y_window[1]):     # only the fixed visible map window
            continue
        for sx in range(cols[0] * 8, cols[1] * 8):
            if ignore_box and ignore_box[0] <= sx < ignore_box[0] + ignore_box[2] \
                    and ignore_box[1] <= sy < ignore_box[1] + ignore_box[3]:
                continue
            ex, ey = sx - dx, vy - dy
            if not (0 <= ex < len(expected_idx[0]) and 0 <= ey < len(expected_idx)):
                continue
            tot += 1
            if nearest_index(px[x0 + sx, y0 + sy]) != expected_idx[ey][ex]:
                bad += 1
    return bad / max(tot, 1)


def rest_shift(lab):
    """(dx, dy) of the map band at rest: XSCROLL px right, and map row 2 starts on raster 67+fine_y."""
    return lab['FINE_REST_X'], lab['FINE_REST_Y']


def band_pixels(shot, rows):
    """Raw RGB pixels of whole character rows [rows[0], rows[1]) of the display window."""
    x0, y0 = screen_box(shot)
    return shot.crop((x0, y0 + rows[0] * 8, x0 + 320, y0 + rows[1] * 8)).tobytes()


def has_ink(shot, rows):
    x0, y0 = screen_box(shot)
    crop = shot.crop((x0, y0 + rows[0] * 8, x0 + 320, y0 + rows[1] * 8))
    return any(p != (0, 0, 0) for p in crop.getdata())


def check(cond, msg):
    if not cond:
        print('FAIL:', msg)
        sys.exit(1)
    print('ok:', msg)


def reads_once_started(prg, reads):
    """[(seconds, addr, length)] -> [bytes]: read at these times after the game has started, however long that
    takes. (memread counts from launching VICE: on a busy machine a short wait ends before the game runs.)"""
    return break_reads(prg, labels(prg)['boot_done'], 1, [], after=reads)[1]
