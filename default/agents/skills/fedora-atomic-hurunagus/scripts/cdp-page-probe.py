#!/usr/bin/env python3
"""Look inside a page running in an embedded engine, over the DevTools protocol.

Why this exists: when a web page misbehaves inside QtWebEngine/Chromium (a modal
that never resolves, a form that never appears, a widget that stays 0x0), the cause
is almost never the CSS you can see - it is a failed resource or a thrown exception.
This reads the engine's own frame tree and console instead of guessing.

Run it INSIDE the namespace of the browser process, e.g.
  podman exec <ctr> python3 /probe/cdp-page-probe.py 9222 --errors --click "Sign In"
It needs `websocket-client` (`dnf install -y python3-websocket-client`).

Usage:
  cdp-page-probe.py 9222                     frame tree: size/text/inputs per frame
  cdp-page-probe.py 9222 --errors            enable Runtime+Log, reload, then print
                                             the exceptions/log entries (deduped)
  cdp-page-probe.py 9222 --errors --click X  ... and click the first button matching X
  cdp-page-probe.py 9222 --url idmsa         only frames whose URL contains this
  cdp-page-probe.py 9222 --cookies URL       what cookies the engine WOULD send there
  cdp-page-probe.py 9222 --play              click Play, then watch the media element
                                             and the licence traffic

Needs `websocket-client`. On the host that is a scratch venv
(`python3 -m venv <scratch>/wsenv && <venv>/bin/pip install websocket-client`); in a
container it is `dnf install -y python3-websocket-client`. Run it wherever the port
lives — with `podman run --network=host` that is the host, and `podman exec` without
`-i` is why a heredoc-fed probe can print nothing at all.

Learned the hard way:
  * The DevTools port exists only once a view has been instantiated - no WebEngineView,
    no Chromium process, no port (a probe then reports "no page target"). Only ONE
    process can hold it: a second app instance logs `bind() failed: Address already in
    use` + `Cannot start http server for devtools` and the probe reads "no page target"
    while the app is running fine — check `pgrep -ax <app>` before blaming the surface.
  * Subframes are NOT separate /json targets. Walk Page.getFrameTree.
  * Attach to a frame with Page.createIsolatedWorld(frameId=...) -> executionContextId.
    Collecting Runtime.executionContextCreated events after Runtime.enable loses them
    (they race the enable response) and the probe silently inspects nothing.
  * offsetParent === null also means "position: fixed", so it is NOT a visibility test;
    read getBoundingClientRect() instead. A 0x0 box on an iframe whose height attribute
    says 100% means the PARENT never sized it.
  * `--cookies` is the only way to see a BORROWED session: HttpOnly cookies never appear
    in document.cookie, so the app's own page cannot prove them.
  * `--play` is the only honest proof of a DRM player. A window title, a spinner or a
    green build proves nothing; an `<audio>` whose currentTime ADVANCES between two
    reads, plus the licence calls on the wire (Apple: `widevineCert`,
    `acquireWebPlaybackLicense`, and an `mzaf_` asset), is the real thing.
"""

import argparse
import json
import re
import sys
import time
import urllib.request

try:
    import websocket
except ImportError:  # pragma: no cover
    sys.exit("needs websocket-client: dnf install -y python3-websocket-client")


class CDP:
    def __init__(self, ws_url):
        self.ws = websocket.create_connection(ws_url, timeout=30)
        self._id = 0

    def call(self, method, params=None, timeout=20):
        self._id += 1
        mid = self._id
        self.ws.send(json.dumps({"id": mid, "method": method, "params": params or {}}))
        end = time.time() + timeout
        while time.time() < end:
            msg = json.loads(self.ws.recv())
            if msg.get("id") == mid:
                return msg.get("result", {})
        return {}

    def drain(self, seconds):
        """Collect events for a while -> (exceptions, log entries)."""
        exceptions, logs = [], []
        self.ws.settimeout(1.5)
        end = time.time() + seconds
        while time.time() < end:
            try:
                msg = json.loads(self.ws.recv())
            except Exception:
                continue
            method = msg.get("method")
            if method == "Runtime.exceptionThrown":
                details = msg["params"]["exceptionDetails"]
                text = (details.get("exception") or {}).get("description") or details.get("text") or ""
                exceptions.append((text.replace("\n", " ")[:240], (details.get("url") or "")[:80]))
            elif method == "Log.entryAdded":
                entry = msg["params"]["entry"]
                text = "[%s/%s] %s" % (entry.get("source"), entry.get("level"), entry.get("text"))
                if entry.get("url"):
                    text += "  @%s" % entry["url"][:80]
                logs.append((text[:240], ""))
        return exceptions, logs


    def drain_net(self, seconds):
        """Collect Network.requestWillBeSent URLs for a while (needs Network.enable).

        Separate from drain() so the licence traffic of a DRM player can be read without
        changing what the existing callers get back.
        """
        urls = []
        self.ws.settimeout(1.5)
        end = time.time() + seconds
        while time.time() < end:
            try:
                msg = json.loads(self.ws.recv())
            except Exception:
                continue
            if msg.get("method") == "Network.requestWillBeSent":
                urls.append(msg["params"]["request"]["url"])
        return urls


INSPECT = r"""
(() => {
  const box = el => { const b = el.getBoundingClientRect();
    return {w: Math.round(b.width), h: Math.round(b.height), x: Math.round(b.x), y: Math.round(b.y)}; };
  return JSON.stringify({
    ready: document.readyState,
    text: (document.body ? document.body.innerText : '').replace(/\s+/g, ' ').slice(0, 200),
    inputs: [...document.querySelectorAll('input')].map(i => Object.assign({type: i.type}, box(i))),
    iframes: [...document.querySelectorAll('iframe')].map(f => Object.assign(
        {src: (f.src || '').slice(0, 66), display: getComputedStyle(f).display}, box(f))),
    buttons: [...document.querySelectorAll('button,[role=button]')]
        .map(b => (b.innerText || '').trim()).filter(Boolean).slice(0, 8)
  });
})()
"""


def frame_tree(cdp):
    frames = []

    def walk(node, depth=0):
        frame = node.get("frame", {})
        frames.append((frame.get("id"), frame.get("url", ""), depth))
        for child in node.get("childFrames", []):
            walk(child, depth + 1)

    walk(cdp.call("Page.getFrameTree").get("frameTree", {}))
    return frames


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("port")
    parser.add_argument("--errors", action="store_true",
                        help="enable Runtime+Log, reload the page first, print what fires")
    parser.add_argument("--click", metavar="TEXT",
                        help="click the first button/link whose text matches this")
    parser.add_argument("--url", action="append", default=[],
                        help="target a page whose URL contains this (repeatable)")
    parser.add_argument("--wait", type=float, default=8.0, help="seconds to collect per step")
    parser.add_argument("--cookies", metavar="URL", nargs="?", const="",
                        help="print the cookies the engine would send to URL (default: the page's own "
                             "URL). Network.getCookies, so HttpOnly cookies show up - the only way to "
                             "prove a borrowed/injected session is really in the profile")
    parser.add_argument("--play", action="store_true",
                        help="click Play and watch the media element + licence traffic - the honest "
                             "proof that a DRM player is really playing")
    args = parser.parse_args()

    targets = json.load(urllib.request.urlopen("http://127.0.0.1:%s/json" % args.port, timeout=10))
    pages = [t for t in targets if t.get("type") == "page"
             and all(u in t.get("url", "") for u in args.url)]
    if not pages:
        sys.exit("no page target - the engine has probably not instantiated a view yet "
                 "(the DevTools port appears only once a WebEngineView exists)")

    cdp = CDP(pages[0]["webSocketDebuggerUrl"])
    cdp.call("Page.enable")
    cdp.call("Runtime.enable")

    collected = ([], [])
    if args.errors:
        cdp.call("Log.enable")
        cdp.call("Page.reload", {"ignoreCache": True})
        exceptions, logs = cdp.drain(args.wait)
        collected = (exceptions, logs)

    if args.click:
        pattern = re.escape(args.click)
        result = cdp.call("Runtime.evaluate", {"returnByValue": True, "expression":
            "(() => { const b = [...document.querySelectorAll('button,a,[role=button]')]"
            ".find(e => /%s/i.test(e.innerText || ''));"
            " if (!b) return 'no match'; b.click();"
            " return 'clicked: ' + (b.innerText || '').trim(); })()" % pattern})
        print("click:", (result.get("result") or {}).get("value"))
        exceptions, logs = cdp.drain(args.wait)
        collected = (collected[0] + exceptions, collected[1] + logs)

    if args.cookies is not None:
        url = args.cookies if args.cookies.startswith("http") else pages[0]["url"]
        cookies = cdp.call("Network.getCookies", {"urls": [url]}).get("cookies") or []
        print("=== cookies the engine would send to %s (%d) ===" % (url[:70], len(cookies)))
        for c in sorted(cookies, key=lambda c: (c.get("domain", ""), c.get("name", ""))):
            flags = (" secure" if c.get("secure") else "") + (" httpOnly" if c.get("httpOnly") else "")
            print("    %-22s %-34s%s" % (c.get("domain", ""), c.get("name", ""), flags))

    if args.play:
        cdp.call("Network.enable")
        cdp.call("Runtime.evaluate", {"returnByValue": True, "expression":
            "(() => { const b = [...document.querySelectorAll('button,[role=button]')]"
            ".find(e => /^(play|preview)$/i.test((e.innerText || '').trim()));"
            " if (!b) return 'no play button'; b.click();"
            " return 'clicked: ' + b.innerText.trim(); })()"})
        # An ADVANCING currentTime is the proof; a pause button, a title or a spinner is not.
        read = ("(() => { const a = document.querySelector('audio,video');"
                " return a ? JSON.stringify({t: +a.currentTime.toFixed(2), paused: a.paused,"
                " ready: a.readyState, blob: a.src.indexOf('blob:') === 0})"
                " : 'no media element'; })()")

        def media():
            return (cdp.call("Runtime.evaluate", {"expression": read, "returnByValue": True}
                             ).get("result") or {}).get("value")

        time.sleep(args.wait)
        first = media()
        urls = cdp.drain_net(args.wait)
        second = media()
        print("=== playback ===")
        print("  media now:        %s" % first)
        print("  media %ss later:   %s" % (args.wait, second))
        hits = [u for u in urls
                if any(k in u.lower() for k in
                       ("license", "licence", "widevine", "webplayback", "mzaf", "manifest"))]
        print("  licence/stream requests:")
        for u in hits[:8] or ["    (none seen - the stream may not be DRM, or it never started)"]:
            print("    " + u[:118])

    exceptions, logs = collected
    if exceptions or logs:
        seen = set()
        print("=== exceptions / log entries (deduped) ===")
        for text, where in exceptions:
            line = "EXC  " + text + ("  @" + where if where else "")
            if line not in seen:
                seen.add(line)
                print(" *", line)
        for text, _ in logs:
            if text not in seen:
                seen.add(text)
                print(" *", text)

    print("\n=== frame tree ===")
    for frame_id, url, depth in frame_tree(cdp):
        print("  " * depth + url[:100])
        context = cdp.call("Page.createIsolatedWorld", {"frameId": frame_id,
                                                       "worldName": "hvprobe",
                                                       "grantUniveralAccess": True}
                           ).get("executionContextId")
        value = cdp.call("Runtime.evaluate", {"expression": INSPECT, "contextId": context,
                                              "returnByValue": True}
                         ).get("result", {}).get("value")
        if not value:
            continue
        info = json.loads(value)
        pad = "  " * (depth + 1)
        print("%sready=%s  inputs=%s" % (pad, info["ready"], info["inputs"]))
        for frame in info["iframes"]:
            print("%siframe %s" % (pad, frame))
        if info["buttons"]:
            print("%sbuttons=%s" % (pad, info["buttons"]))
        if info["text"]:
            print("%stext: %s" % (pad, info["text"][:160]))


if __name__ == "__main__":
    main()
