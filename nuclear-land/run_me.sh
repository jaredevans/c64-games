#!/bin/sh
# Build Nuclear Land and start your saved game disk, saves/nland.d64, in VICE, with loading from disk almost
# instant. If the game has changed since you saved, the disk is updated and the save stays on it.
#   ./run_me.sh                     your saved game disk (a new one if there is none yet)
#   ./run_me.sh saves/OTHER.d64     another one
# start_new_game_and_run_me.sh starts a new disk. Anything else on the command line is passed on to VICE.
# Uses $X64SC if set, else x64sc on the PATH, else the VICE install the tests use.
set -e
DISK=
case "${1:-}" in
    --new) DISK=--new; shift;;
    *.d64) case "$1" in /*) DISK="$1";; *) DISK="$PWD/$1";; esac; shift;;
esac
cd "$(dirname "$0")"

X64SC="${X64SC:-$(command -v x64sc || true)}"
X64SC="${X64SC:-/Applications/vice-arm64-gtk3-3.10/bin/x64sc}"
[ -x "$X64SC" ] || { echo "x64sc not found: install VICE or set X64SC=/path/to/x64sc" >&2; exit 1; }
command -v acme >/dev/null || { echo "acme not found: install the ACME assembler" >&2; exit 1; }

HELP="$("$X64SC" -help 2>&1 || true)"
has() { case "$HELP" in *"$1"*) true;; *) false;; esac; }

# fast loading: without true drive emulation VICE hands files straight to the C64 (VICE before 3.8 names
# the second switch -virtualdev8)
if has -trapdevice8; then TRAP=-trapdevice8; else TRAP=-virtualdev8; fi
set -- +drive8truedrive "$TRAP" "$@"
# keep these settings out of the user's own VICE configuration
if has +saveres; then set -- +saveres "$@"; fi

DISK="$(python3 tools/play_disk.py ${DISK:+"$DISK"})"       # builds the game first

# PAL (the game is PAL-only); an absolute path, because the macOS wrapper starts VICE elsewhere
exec "$X64SC" -pal "$@" -autostart "$DISK"
