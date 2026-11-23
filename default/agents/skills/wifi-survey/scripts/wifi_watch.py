#!/usr/bin/env python3
"""Hop-by-hop latency watcher for catching intermittent Wi-Fi/WAN stalls.

  WATCH_SECONDS=10800 ROUTER=<lan-ip> ISP=51.148.77.128 \
    python3 wifi_watch.py                 # append to $OUT (default wifi_watch.csv)
  python3 wifi_watch.py --analyze wifi_watch.csv

Probes router, ISP edge and a far internet host once a second so a later stall
can be attributed to a hop, and snapshots the live link every 15 s. Read-only:
ping, `iw dev <if> link`, `iw dev <if> station dump`. No scanning - a scan in the
same window contaminates every number it logs.

Get ISP (hop 2) from `tracepath -n -m 8 1.1.1.1` before starting. Run it in the
background and come back: the point is that the user reports a bad spell and the
file already contains the timestamped evidence.
"""
import csv
import os
import re
import subprocess
import sys
import time

ROUTER = os.environ.get("ROUTER", "<lan-ip>")
ISP = os.environ.get("ISP", "")
INET = os.environ.get("INET", "1.1.1.1")
IFACE = os.environ.get("IFACE", "")
OUT = os.environ.get("OUT", "wifi_watch.csv")
DURATION = int(os.environ.get("WATCH_SECONDS", str(3 * 3600)))
FIELDS = ["time", "router_ms", "isp_ms", "inet_ms", "signal_dbm",
          "tx_bitrate", "tx_retries", "tx_failed"]


def iface():
    if IFACE:
        return IFACE
    out = subprocess.run(["nmcli", "-t", "-f", "DEVICE,TYPE", "dev"],
                         capture_output=True, text=True).stdout
    for line in out.splitlines():
        dev, _, typ = line.partition(":")
        if typ == "wifi":
            return dev
    raise SystemExit("no wifi device")


def ping_rtt(host, timeout=1):
    if not host:
        return None
    p = subprocess.run(["ping", "-n", "-c", "1", "-W", str(timeout), host],
                       capture_output=True, text=True)
    m = re.search(r"time=([\d.]+) ms", p.stdout)
    return float(m.group(1)) if m else None


def link_state(dev):
    sig = bitrate = retries = failed = ""
    p = subprocess.run(["iw", "dev", dev, "link"], capture_output=True, text=True)
    if m := re.search(r"signal:\s+(-?\d+) dBm", p.stdout):
        sig = m.group(1)
    if m := re.search(r"tx bitrate:\s+([\d.]+ MBit/s)[^\n]*?(HE-MCS \d+)", p.stdout):
        bitrate = f"{m.group(1)} {m.group(2)}"
    p = subprocess.run(["iw", "dev", dev, "station", "dump"], capture_output=True, text=True)
    if m := re.search(r"tx retries:\s+(\d+)", p.stdout):
        retries = m.group(1)
    if m := re.search(r"tx failed:\s+(\d+)", p.stdout):
        failed = m.group(1)
    return sig, bitrate, retries, failed


def watch():
    dev = iface()
    new = not os.path.exists(OUT)
    with open(OUT, "a", newline="") as fh:
        w = csv.writer(fh)
        if new:
            w.writerow(FIELDS)
        t0 = time.time()
        last = -99
        state = ("", "", "", "")
        while time.time() - t0 < DURATION:
            cyc = time.time()
            vals = [ping_rtt(ROUTER, 1), ping_rtt(ISP, 1), ping_rtt(INET, 2)]
            if cyc - t0 - last >= 15:
                state = link_state(dev)
                last = cyc - t0
            w.writerow([time.strftime("%H:%M:%S")] +
                       ["" if v is None else v for v in vals] + list(state))
            fh.flush()
            time.sleep(max(0.1, 1.0 - (time.time() - cyc)))
    print("watch finished:", OUT)


def analyze(path):
    rows = [r for r in csv.reader(open(path)) if r and r[0][:2].isdigit()]
    if not rows:
        raise SystemExit("no data rows")
    print(f"{len(rows)} rows {rows[0][0]} -> {rows[-1][0]}")
    num = lambda v: float(v) if re.fullmatch(r"[\d.]+|\d", v or "") else None
    for i, label in ((1, "router"), (2, "isp"), (3, "inet")):
        v = sorted(x for r in rows if len(r) > i and (x := num(r[i])) is not None)
        if not v:
            continue
        n = len(v)
        pct = lambda p: v[min(n - 1, int(n * p))]
        lost = sum(1 for r in rows if len(r) > i and num(r[i]) is None)
        print(f"  {label:6} n={n:4} lost={lost:3} p50={pct(.5):8.1f} "
              f"p90={pct(.9):9.1f} p99={pct(.99):10.1f} max={v[-1]:10.1f}")
    print("  minutes whose worst router RTT > 40 ms:")
    buckets = {}
    for r in rows:
        buckets.setdefault(r[0][:5], []).append(num(r[1]) if len(r) > 1 else None)
    for k in sorted(buckets):
        v = sorted(x for x in buckets[k] if x is not None)
        if v and v[-1] > 40:
            print(f"    {k} n={len(v):3} p50={v[len(v)//2]:8.1f} max={v[-1]:9.1f}")


if __name__ == "__main__":
    if len(sys.argv) > 2 and sys.argv[1] == "--analyze":
        analyze(sys.argv[2])
    else:
        watch()
