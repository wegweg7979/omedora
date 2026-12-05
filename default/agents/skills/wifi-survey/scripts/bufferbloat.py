#!/usr/bin/env python3
"""Bufferbloat test: saturate the link from this host and watch latency collapse.

Latency is logged every second on this machine AND on a second Wi-Fi station (over
ssh), both with absolute epoch timestamps, while load phases run against the clock:

    0-15   idle
   15-37   download saturation (12 parallel streams)
   37-47   idle
   47-69   upload saturation (12 parallel streams)
   69-75   idle tail

Two views matter: this station's own (its queue includes our own traffic, so it is
pessimistic) and the second station's (another device's experience while someone else
saturates the link — the actual "streaming makes everything stutter" question).
Grades are Waveform-style on added p50: A <30 ms, B <60, C <200, D <500, F.

Read the LAN hop of the second station to attribute the load: if the router hop's tail
blows up while nothing crosses the WAN, it is airtime contention at the AP, which no
router-side AQM can fix.

Config via env: BB_SENSOR (ssh alias/host of the second station, default "mini"),
BB_ROUTER, BB_ISP (the ISP edge hop from `tracepath -n -m 8 1.1.1.1`), BB_INET.
Needs a local file to upload: create with
`dd if=/dev/zero of=blob.bin bs=1M count=200`.
"""
import concurrent.futures as cf
import os
import re
import subprocess
import threading
import time

ROUTER = os.environ.get("BB_ROUTER", "<lan-ip>")
ISP = os.environ.get("BB_ISP", "51.148.77.128")
INET = os.environ.get("BB_INET", "1.1.1.1")
SENSOR = os.environ.get("BB_SENSOR", "mini")
TARGETS = [("router", ROUTER), ("isp", ISP), ("inet", INET)]
BL0B = os.environ.get("BB_BLOB", "blob.bin")
DOWN = ["http://ipv4.download.thinkbroadband.com/100MB.zip",
        "https://cachefly.cachefly.net/100mb.test",
        "https://proof.ovh.net/files/100Mb.dat"]
UP = "https://speed.cloudflare.com/__up"
NSTREAM = 12
PHASES = [("idle", 0, 15), ("download", 15, 37), ("idle2", 37, 47),
          ("upload", 47, 69), ("tail", 69, 75)]
TOTAL = 75

local_rows = []
remote_out = {}
origin = None


def ping(host):
    p = subprocess.run(["ping", "-n", "-c", "1", "-W", "1", host],
                       capture_output=True, text=True)
    m = re.search(r"time=([\d.]+) ms", p.stdout)
    return float(m.group(1)) if m else None


def local_logger():
    while time.time() - origin < TOTAL + 3:
        cyc = time.time()
        for name, host in TARGETS:
            local_rows.append((cyc, name, ping(host)))
        time.sleep(max(0.05, 1.0 - (time.time() - cyc)))


def remote_logger():
    """Never let the remote half vanish silently: always record rc + row count."""
    try:
        here = os.path.dirname(os.path.abspath(__file__))
        p = subprocess.run(["ssh", "-o", "BatchMode=yes", "-o", "ConnectTimeout=8",
                            SENSOR, "python3 -", str(TOTAL)],
                           stdin=open(os.path.join(here, "bb_remote_logger.py")),
                           capture_output=True, text=True, timeout=TOTAL + 60)
        remote_out["csv"] = p.stdout
        remote_out["err"] = p.stderr.strip()
        remote_out["rc"] = p.returncode
    except Exception as e:
        remote_out["err"] = f"remote_logger raised: {e!r}"


def saturate(kind, seconds):
    """Run load threads for `seconds`; return (bytes, per-connection speeds)."""
    bytes_total = [0] * NSTREAM
    ends = time.time() + seconds

    def one(i):
        ua = ["-H", "User-Agent: Mozilla/5.0"]
        if kind == "down":
            url = DOWN[i % len(DOWN)]
            cmd = ["curl", "-s", "-o", "/dev/null", "--max-time", str(int(seconds) + 2),
                   "-r", "0-3000000000", "-w", "%{size_download}"] + ua + [url]
        else:
            cmd = ["curl", "-s", "-o", "/dev/null", "--max-time", str(int(seconds) + 2),
                   "-X", "POST", "--data-binary", f"@{BL0B}"] + ua + \
                  ["-H", "Content-Type: application/octet-stream",
                   "-w", "%{size_upload}", UP]
        p = subprocess.run(cmd, capture_output=True, text=True)
        try:
            bytes_total[i] = int(p.stdout.strip().split()[-1])
        except Exception:
            bytes_total[i] = 0

    with cf.ThreadPoolExecutor(max_workers=NSTREAM) as ex:
        futs = [ex.submit(one, i) for i in range(NSTREAM)]
        time.sleep(max(0.0, ends - time.time()))
        for f in futs:
            f.result()
    return sum(bytes_total), bytes_total


def stats(rows, target, a, b):
    v = sorted(r for t, tt, r in rows if tt == target and r is not None and a <= t < b)
    if not v:
        return None
    n = len(v)
    return n, v[0], v[n // 2], v[min(n - 1, int(n * .9))], v[-1]


def grade(delta):
    for limit, g in ((30, "A"), (60, "B"), (200, "C"), (500, "D")):
        if delta < limit:
            return g
    return "F"


def table(label, rows, base_epoch, skew=""):
    if not rows:
        print(f"\n=== {label} ==={skew}   NO DATA")
        return
    print(f"\n=== {label} ==={skew}")
    print(f"{'phase':10} {'target':7} {'n':>3} {'min':>7} {'p50':>8} {'p90':>8} {'max':>9}  added(p50)")
    base = {}
    for t in ("router", "isp", "inet"):
        s = stats(rows, t, base_epoch, base_epoch + 15)
        base[t] = s[2] if s else None
    for ph, a, b in PHASES:
        for t in ("router", "isp", "inet"):
            s = stats(rows, t, base_epoch + a, base_epoch + b)
            if not s:
                continue
            n, mn, p50, p90, mx = s
            add = (p50 - base[t]) if base[t] is not None else None
            extra = f"   grade {grade(add)}" if (ph != "idle" and t == "inet"
                                                 and add is not None) else ""
            print(f"{ph:10} {t:7} {n:3} {mn:7.1f} {p50:8.1f} {p90:8.1f} {mx:9.1f}  "
                  f"{('%+.1f' % add) if add is not None else '-':>9}{extra}")


if __name__ == "__main__":
    print(f"bufferbloat test: load from here; latency logged here and on {SENSOR}")
    origin = time.time()
    th_local = threading.Thread(target=local_logger, daemon=True)
    th_remote = threading.Thread(target=remote_logger, daemon=True)
    th_local.start()
    th_remote.start()

    phases_start = time.time()
    for name, a, b in PHASES:
        print(f"  phase {name:9} {b-a:3}s ...", flush=True)
        target_end = phases_start + b
        if name in ("download", "upload"):
            got, per = saturate("down" if name == "download" else "up",
                                max(0.0, target_end - time.time()))
            print(f"    {name}: {got/1e6:.0f} MB in {b-a}s = {got*8/(b-a)/1e6:.0f} Mbit/s total "
                  f"({', '.join(f'{x*8/(b-a)/1e6:.0f}' for x in per)})", flush=True)
        else:
            time.sleep(max(0.0, target_end - time.time()))

    th_local.join(timeout=10)
    th_remote.join(timeout=TOTAL + 60)

    remote_rows = []
    for line in (remote_out.get("csv") or "").splitlines():
        parts = line.split(",")
        if len(parts) == 3:
            try:
                remote_rows.append((float(parts[0]), parts[1],
                                    float(parts[2]) if parts[2] else None))
            except ValueError:
                pass

    table("this station (its queue includes our own load)", local_rows, phases_start)
    skew = ""
    if remote_rows:
        skew = (f"   [clock skew vs here: {remote_rows[0][0] - origin:+.2f} s;"
                f" {len(remote_rows)} rows]")
    table(f"{SENSOR} (a different station: 'everything stutters while someone streams')",
          remote_rows, phases_start, skew)
    if remote_out.get("err"):
        print("\n[remote stderr]", remote_out["err"][:300])
    print(f"\n[remote rc={remote_out.get('rc')} rows={len(remote_rows)}]")
