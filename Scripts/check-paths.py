"""Reject embedded local user paths before packaging the signed app."""
import sys
from pathlib import Path

for name in ("Ace Ripple", "outpace"):
    binary = (Path(sys.argv[1]) / name).read_bytes()
    if b"/Users/" in binary or bytes(Path.home()) + b"/" in binary:
        sys.exit(f"{name} contains a local user path")
