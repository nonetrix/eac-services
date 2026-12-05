#!/usr/bin/env python3
"""Refresh the EasyAntiCheat_EOS_Setup pin in version.json.

    python3 scripts/update-source.py [--file PATH]

* version.json has "url" set -> download it, update sha256 when bytes change.
* otherwise -> hash PATH (default: vendor/eac/EasyAntiCheat_EOS_Setup).

A failure keeps the previous pin instead of writing an unverified one, so it is
safe to run from a schedule. Needs no Nix.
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
DEFAULT_LOCAL = ROOT / "vendor" / "eac" / "EasyAntiCheat_EOS_Setup"


def digest(data: bytes) -> str:
    """SRI, the form fetchurl and version.json use."""
    return "sha256-" + base64.b64encode(hashlib.sha256(data).digest()).decode()


def fetch(url: str) -> bytes:
    request = urllib.request.Request(url, headers={"User-Agent": "easyanticheat-eos-nix/1"})
    with urllib.request.urlopen(request, timeout=120) as response:
        return response.read()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--file", type=Path, default=DEFAULT_LOCAL, help="local helper to hash")
    args = parser.parse_args()

    try:
        pin = json.loads(VERSION_FILE.read_text())
    except (OSError, json.JSONDecodeError) as error:
        print(f"cannot read {VERSION_FILE}: {error}", file=sys.stderr)
        return 1

    previous = pin.get("sha256")

    if pin.get("url"):
        try:
            data = fetch(pin["url"])
        except Exception as error:  # network, 404, mirror rotation: keep the old pin
            print(f"skipping update, keeping pinned version: {error}")
            return 0
        origin = pin["url"]
    elif args.file.exists():
        data = args.file.read_bytes()
        origin = str(args.file)
    else:
        print(f"nothing to update: no url and no {args.file}")
        return 0

    current = digest(data)
    if current == previous:
        print(f"unchanged: {origin} {current}")
        return 0

    pin["sha256"] = current
    VERSION_FILE.write_text(json.dumps(pin, indent=2) + "\n")
    print(f"updated: {origin}\n  {previous} -> {current}")
    print('set "version" by hand if the helper reports a new one.')
    return 0


if __name__ == "__main__":
    sys.exit(main())
