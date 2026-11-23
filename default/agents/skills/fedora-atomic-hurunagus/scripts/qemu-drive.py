#!/usr/bin/env python3
"""Drive a headless QEMU over QMP: screenshot, send keys, click, quit.

    qemu-drive.py <qmp-socket> shot <out.ppm|out.png>
    qemu-drive.py <qmp-socket> key  [down|up|ret|tab|esc ...]
    qemu-drive.py <qmp-socket> chord ctrl alt f2
    qemu-drive.py <qmp-socket> type 'cat /proc/cmdline'
    qemu-drive.py <qmp-socket> click <px> <py> <width> <height>
    qemu-drive.py <qmp-socket> quit

Start the VM with `terminal(background=true)` and
`-qmp unix:/tmp/qmp-<tag>.sock,server,nowait`, then run this from later calls.
`-display none` is fine: screendump reads the framebuffer, so nothing appears on
the user's desktop.

QEMU 11 notes baked in: send-key takes `keys` only (`hold_time` is rejected), and
absolute pointer axes are 0..32767 rather than pixels, hence the scaling in
click().  `-device virtio-tablet-pci` is required for clicks (usb-tablet has no
usb bus on the default machine).  Screenshots are PPM; convert with
`ffmpeg -i shot.ppm shot.png` before handing the file to vision.
"""
import json
import socket
import sys
import time


class QMP:
    def __init__(self, path: str, timeout: float = 30.0):
        self.sock = socket.socket(socket.AF_UNIX)
        self.sock.settimeout(timeout)
        self.sock.connect(path)
        self.f = self.sock.makefile("rwb")
        self._read()               # greeting
        self.cmd("qmp_capabilities")

    def _read(self):
        while True:
            line = self.f.readline()
            if not line:
                raise RuntimeError("QMP connection closed")
            msg = json.loads(line)
            if "event" in msg:      # async events interleave with replies
                continue
            return msg

    def cmd(self, name, **args):
        self.f.write((json.dumps({"execute": name, "arguments": args}) + "\n").encode())
        self.f.flush()
        while True:
            msg = self._read()
            if "error" in msg:
                raise RuntimeError(f"{name}: {msg['error']}")
            return msg.get("return")

    def shot(self, path: str):
        # ABSOLUTE paths only: QEMU resolves this against its own cwd
        self.cmd("screendump", filename=path)

    def key(self, *names: str):
        for n in names:
            self.cmd("send-key", keys=[{"type": "qcode", "data": n}])
            time.sleep(0.3)

    def chord(self, *names: str):
        """Press several keys together, e.g. ctrl-alt-f2 for a guest VT."""
        self.cmd("send-key", keys=[{"type": "qcode", "data": n} for n in names])
        time.sleep(0.5)

    def click(self, px: int, py: int, width: int, height: int, button: str = "left"):
        """Click a pixel coordinate of a width x height guest screen."""
        ax = max(0, min(32767, round(px / width * 32767)))
        ay = max(0, min(32767, round(py / height * 32767)))
        self.cmd("input-send-event", events=[
            {"type": "abs", "data": {"axis": "x", "value": ax}},
            {"type": "abs", "data": {"axis": "y", "value": ay}},
            {"type": "btn", "data": {"down": True, "button": button}},
            {"type": "btn", "data": {"down": False, "button": button}},
        ])
        time.sleep(0.6)

    def quit(self):
        try:
            self.cmd("quit")
        except Exception:
            pass


CHARS = {
    " ": "spc", "-": "minus", ".": "dot", "/": "slash", "=": "equal",
    ":": "shift-semicolon", "_": "shift-minus",
}


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__)
        return 2
    sock, action = sys.argv[1], sys.argv[2]
    q = QMP(sock)
    if action == "shot":
        q.shot(sys.argv[3])
        print(f"screenshot -> {sys.argv[3]}")
    elif action == "key":
        q.key(*sys.argv[3:])
        print("sent: " + " ".join(sys.argv[3:]))
    elif action == "chord":
        q.chord(*sys.argv[3:])
        print("chord: " + "+".join(sys.argv[3:]))
    elif action == "click":
        q.click(int(sys.argv[3]), int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6]))
        print(f"clicked {sys.argv[3]},{sys.argv[4]}")
    elif action == "type":
        # Only lowercase, digits, spaces and CHARS map reliably; read the result
        # back from a screenshot rather than typing anything exotic.
        for ch in sys.argv[3]:
            q.key(CHARS.get(ch, ch if ch.isalnum() else "spc"))
        print(f"typed {len(sys.argv[3])} chars")
    elif action == "quit":
        q.quit()
        print("quit sent")
    else:
        print(__doc__)
        return 2
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
