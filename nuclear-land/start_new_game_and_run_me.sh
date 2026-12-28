#!/bin/sh
# Start a new game of Nuclear Land on a new disk, in VICE. If your disk has a saved game on it, it is kept in saves/
# under a name with the date and time; ./run_me.sh saves/THAT-NAME.d64 plays it again.
# Anything on the command line is passed on to VICE.
exec "$(dirname "$0")/run_me.sh" --new "$@"
