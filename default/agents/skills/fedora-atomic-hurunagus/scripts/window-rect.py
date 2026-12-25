#!/usr/bin/env python3
"""Print a window's rect for `grim -g`, so crops are never hand-built.

Usage:
  window-rect.py <class-or-title-substring>            # first match: "x,y WxH"
  window-rect.py <class-or-title-substring> --all      # every match, one per line

Why this exists: `grim -g` takes "X,Y WxH", and building that string inside a
shell command from `hyprctl -j clients` is where two failures come from -- an
"invalid geometry" error after the string is mangled, and a crop that lands on
the WRONG window when a rebuild left a stale instance running (both windows match
the class, the shell silently takes one, and the measurement describes an idle
window while a playing one is on screen). Parsing `hyprctl -j` in a FILE is also
the house rule; inline python in a shell command dies on quoting.

A warning goes to stderr when more than one window matches, because that is the
state that invalidates a screenshot measurement -- stop the stale instance rather
than picking one.
"""
from __future__ import annotations

import json
import subprocess
import sys


def clients() -> list[dict]:
    try:
        raw = subprocess.run(
            ["hyprctl", "-j", "clients"], capture_output=True, text=True, timeout=10
        ).stdout
        return json.loads(raw)
    except (json.JSONDecodeError, subprocess.SubprocessError, OSError):
        return []


def main() -> int:
    args = sys.argv[1:]
    needles = [a for a in args if not a.startswith("--")]
    if not needles:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    needle = needles[0].lower()
    show_all = "--all" in args

    hits = []
    for client in clients():
        label = f'{client.get("class", "")} {client.get("title", "")}'.lower()
        if needle in label:
            x, y = client["at"]
            w, h = client["size"]
            hits.append((x, y, w, h, client.get("class", "")))

    if not hits:
        print(f"no window matching {needle!r}", file=sys.stderr)
        return 1

    for x, y, w, h, _cls in (hits if show_all else hits[:1]):
        print(f"{x},{y} {w}x{h}")

    if len(hits) > 1 and not show_all:
        print(
            f"warning: {len(hits)} windows match {needle!r}; printed the first. A stale "
            "instance from a rebuild matches too -- stop it (scripts/stop-by-cmdline.py) "
            "or pass --all, because measuring the wrong one is silent.",
            file=sys.stderr,
        )
    return 0


if __name__ == "__main__":
    sys.exit(main())
