#!/usr/bin/env python3
"""Stop processes by cmdline pattern, without ever matching the caller.

Why this exists: from an agent shell, `pkill -f <pattern>` is a foot-gun. The
shell tool wraps every command in `bash -c '<your command>'`, so the pattern is
part of that bash's OWN command line -- pkill then matches the shell and SIGTERMs
the very call that issued it. The symptom is a return of exit -15 with no output,
which reads like a timeout.

Here the pattern lives in this process's memory only, and the caller's pid plus
its ancestors are skipped, so killing a GUI app you just launched cannot kill the
session that launched it.

Usage:
  stop-by-cmdline.py <pattern> [<pattern> ...]        # report what would stop
  stop-by-cmdline.py --kill <pattern> [<pattern> ...] # actually signal them

The pattern is matched against the full command line, so a socket path or a
script name is a good pattern; keep it specific.
"""
from __future__ import annotations

import os
import signal
import sys


def ancestors(pid: int, hops: int = 8) -> set[int]:
    chain = {pid}
    current = pid
    for _ in range(hops):
        try:
            with open(f"/proc/{current}/stat") as fh:
                ppid = int(fh.read().split(") ", 1)[1].split()[1])
        except (OSError, IndexError, ValueError):
            break
        chain.add(ppid)
        if ppid <= 1:
            break
        current = ppid
    return chain


def matches(patterns: list[str]) -> list[tuple[int, str]]:
    protected = ancestors(os.getpid())
    found: list[tuple[int, str]] = []
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        target = int(entry)
        if target in protected:
            continue
        try:
            cmdline = (
                open(f"/proc/{target}/cmdline", "rb")
                .read()
                .replace(b"\0", b" ")
                .decode("utf-8", "replace")
                .strip()
            )
        except OSError:
            continue
        if not cmdline:
            continue
        if any(pattern in cmdline for pattern in patterns):
            found.append((target, cmdline[:120]))
    return found


def main() -> int:
    args = sys.argv[1:]
    do_kill = "--kill" in args
    patterns = [arg for arg in args if arg != "--kill"]
    if not patterns:
        return int(bool(sys.stderr.write("usage: stop-by-cmdline.py [--kill] <pattern> [...]\n")))

    found = matches(patterns)
    for target, cmdline in found:
        print(f"{'stopping' if do_kill else 'matched '} {target}: {cmdline}")
        if do_kill:
            try:
                os.kill(target, signal.SIGTERM)
            except OSError as exc:
                print(f"  could not signal {target}: {exc}", file=sys.stderr)
    if not found:
        print("no matches")
    if not do_kill:
        print("(dry run: pass --kill to signal them)")
    return 0


if __name__ == "__main__":
    sys.exit(main())
