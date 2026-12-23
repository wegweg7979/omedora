#!/usr/bin/env python3
"""Report what an mpv-backed media player is really doing.

Every player here that plays YouTube audio drives mpv over its JSON IPC socket (the
path given to `--input-ipc-server`), so the ENGINE is the authority on whether anything
is playing: a GUI can advertise a title while the stream never starts, and a screenshot
taken mid-resolve shows `0:00 / 0:00` and a raw `watch?v=...` title. Use this before
believing a window, and before sending the user a screenshot.

Usage:
    mpv-ipc-probe.py                        # auto-find a *mpv*.sock in XDG_RUNTIME_DIR
    mpv-ipc-probe.py --socket /run/user/1000/huruwave-mpv.sock
    mpv-ipc-probe.py --volume 25            # drop the volume first (live session courtesy)
    mpv-ipc-probe.py --settle 90 --min-position 3

Exit status 0 only when audio is flowing (position advanced AND audio-out-params set),
1 otherwise -- so a shell `if` can gate on it.

Stop the player when the check is done, if you started it for the test.
"""
from __future__ import annotations

import argparse
import json
import os
import socket
import sys
import time

PROPERTIES = ("media-title", "duration", "pause", "time-pos", "volume", "audio-out-params")


def candidate_sockets() -> list[str]:
    runtime = os.environ.get("XDG_RUNTIME_DIR") or f"/run/user/{os.getuid()}"
    try:
        entries = sorted(os.listdir(runtime))
    except OSError:
        return []
    return [os.path.join(runtime, e) for e in entries if e.endswith(".sock") and "mpv" in e]


class Mpv:
    def __init__(self, path: str, timeout: float = 5.0) -> None:
        self.path = path
        self.timeout = timeout

    def budget(self, *command: str):
        """One command round-trip; returns its data (or the error string)."""
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as sock:
            sock.settimeout(self.timeout)
            sock.connect(self.path)
            sock.sendall(json.dumps({"command": list(command), "request_id": 1}).encode() + b"\n")
            buf = b""
            while True:
                buf += sock.recv(65536)
                *lines, buf = buf.split(b"\n")
                for line in lines:
                    if not line.strip():
                        continue
                    message = json.loads(line)
                    if message.get("request_id") == 1:
                        return message.get("data", message.get("error"))

    def state(self) -> dict:
        out = {}
        for prop in PROPERTIES:
            try:
                out[prop] = self.budget("get_property", prop)
            except Exception as exc:  # noqa: BLE001 - a probe reports, it never crashes
                out[prop] = f"<{type(exc).__name__}: {exc}>"
        params = out.get("audio-out-params")
        if isinstance(params, dict):
            out["audio-out-params"] = {k: params.get(k) for k in ("samplerate", "channel-count", "format")}
        return out


def main() -> int:
    parser = argparse.ArgumentParser(description="Prove an mpv-backed player is playing.")
    parser.add_argument("--socket", help="mpv IPC socket; default: first *mpv*.sock in XDG_RUNTIME_DIR")
    parser.add_argument("--volume", type=int, help="set the volume first (0-130) before probing")
    parser.add_argument("--settle", type=float, default=90.0, help="seconds to wait for playback (default 90)")
    parser.add_argument("--min-position", type=float, default=3.0, help="position that counts as playing (default 3)")
    args = parser.parse_args()

    path = args.socket
    if not path:
        found = candidate_sockets()
        if not found:
            print("no mpv socket found in XDG_RUNTIME_DIR; pass --socket", file=sys.stderr)
            return 1
        path = found[0]
        print(f"using {path}" + (f" (also present: {', '.join(found[1:])})" if len(found) > 1 else ""))
    if not os.path.exists(path):
        print(f"socket does not exist: {path}", file=sys.stderr)
        return 1

    mpv = Mpv(path)
    if args.volume is not None:
        print(f"volume -> {args.volume}")
        mpv.budget("set_property", "volume", args.volume)

    deadline = time.time() + args.settle
    state: dict = {}
    while True:
        try:
            state = mpv.state()
        except Exception as exc:  # noqa: BLE001
            print(f"cannot talk to mpv: {type(exc).__name__}: {exc}", file=sys.stderr)
            return 1
        position = state.get("time-pos")
        if isinstance(position, (int, float)) and position >= args.min_position:
            break
        if time.time() >= deadline:
            break
        time.sleep(2)

    for key, value in state.items():
        print(f"  {key:18} {value}")

    first = state.get("time-pos")
    time.sleep(4)
    state2 = mpv.state()
    second = state2.get("time-pos")
    advanced = (
        isinstance(first, (int, float)) and isinstance(second, (int, float)) and second > first
    )
    audio = isinstance(state2.get("audio-out-params"), dict) and bool(
        state2["audio-out-params"].get("samplerate")
    )
    print(f"\nposition {first} -> {second} (advanced: {advanced}); audio output: {audio}")
    if advanced and audio:
        print("verdict: audio is flowing")
        return 0
    print("verdict: NOT playing (window titles are not evidence)")
    return 1


if __name__ == "__main__":
    sys.exit(main())
