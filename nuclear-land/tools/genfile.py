"""Write generated files: only when the content changed, and in one step, so a test that regenerates
gen/ never disturbs another test that is assembling it."""
import os
import threading
from pathlib import Path


def write(path, data):
    path = Path(path)
    data = data.encode() if isinstance(data, str) else bytes(data)
    if path.exists() and path.read_bytes() == data:
        return
    tmp = path.with_name(f'.{path.name}.{os.getpid()}.{threading.get_ident()}')
    tmp.write_bytes(data)
    os.replace(tmp, path)
