#!/usr/bin/env python3
"""Refresh the Easy Anti-Cheat service pin in version.json.

    python3 scripts/update-source.py [--file PATH]

Downloads version.json's url (or hashes PATH with --file) and rewrites sha256
when the bytes change. A failure keeps the previous pin instead of writing an
unverified one, so it is safe to run from a schedule.
"""

import argparse
import base64
import hashlib
import json
import sys
import urllib.request
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
VERSION_FILE = ROOT / "version.json"

# Epic ships a ~3.8 MB ELF. Anything else is an error page or a truncated
# download, and pinning it would break every build.
MIN_SIZE = 1_000_000
MAX_SIZE = 20_000_000


def digest(data: bytes) -> str:
    """SRI, the form fetchurl and version.json use."""
    return "sha256-" + base64.b64encode(hashlib.sha256(data).digest()).decode()


def fetch(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": "easyanticheat-eos-nix/1"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


def reject(data: bytes) -> str:
    """Why these bytes are not the service, or an empty string if they are."""
    if data[:4] != b"\x7fELF":
        return "not an ELF file (the endpoint probably served an error page)"
    if not MIN_SIZE < len(data) < MAX_SIZE:
        return f"unexpected size {len(data)} bytes"
    return ""


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--file", type=Path, help="hash this local copy instead of downloading")
    args = parser.parse_args()

    try:
        pin = json.loads(VERSION_FILE.read_text())
    except (OSError, json.JSONDecodeError) as error:
        print(f"cannot read {VERSION_FILE}: {error}", file=sys.stderr)
        return 1

    previous = pin.get("sha256")

    if args.file is not None:
        if not args.file.exists():
            print(f"no such file: {args.file}", file=sys.stderr)
            return 1
        data = args.file.read_bytes()
        origin = str(args.file)
    elif pin.get("url"):
        try:
            data = fetch(pin["url"])
        except Exception as error:  # network, 404, mirror rotation: keep the old pin
            print(f"skipping update, keeping pinned version: {error}")
            return 0
        origin = pin["url"]
    else:
        print("nothing to update: version.json has no url and no --file was given")
        return 0

    problem = reject(data)
    if problem:
        print(f"refusing to pin {origin}: {problem}", file=sys.stderr)
        return 1

    current = digest(data)
    if current == previous:
        print(f"unchanged: {origin} {current}")
        return 0

    pin["sha256"] = current
    VERSION_FILE.write_text(json.dumps(pin, indent=2) + "\n")
    print(f"updated: {origin}\n  {previous} -> {current}")
    print('set "version" by hand if the service reports a new one.')
    return 0


if __name__ == "__main__":
    sys.exit(main())
