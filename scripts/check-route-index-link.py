"""Require live Rust geometry exports in the actual app, without linker anchors."""
from pathlib import Path
import subprocess
import sys

binary = Path(sys.argv[1])
symbols = subprocess.check_output(["xcrun", "nm", "-gU", str(binary)], text=True)
exported = {line.split()[-1] for line in symbols.splitlines() if line.split()}
required = {"_ep_index_create", "_ep_index_nearest", "_ep_index_destroy"}
missing = required - exported
if missing:
    raise SystemExit("Missing live Rust route exports: " + ", ".join(sorted(missing)))
print(f"ROUTE_INDEX_APP_LINK exports={len(required)} executable_bytes={binary.stat().st_size} status=passed")
