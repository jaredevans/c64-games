"""Where VICE's programs are: $X64SC / $C1541 if set, else the headless build in the home directory
(README: Headless VICE on macOS), else the PATH, else the macOS VICE app."""
import os
import shutil
from pathlib import Path

HEADLESS_BIN = Path.home() / '.local/opt/vice-3.10-headless/bin'
APP_BIN = Path('/Applications/vice-arm64-gtk3-3.10/bin')


def find_tool(name):
    own = HEADLESS_BIN / name
    return (os.environ.get(name.upper()) or (str(own) if os.access(own, os.X_OK) else None)
            or shutil.which(name) or str(APP_BIN / name))
