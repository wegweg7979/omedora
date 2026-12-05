#!/usr/bin/env python3
"""Summarise a wifi_watch.py CSV: per-hop stats plus an episode count per hour.

Usage: watch_report.py [csv] [start HH:MM] [end HH:MM]

"Episode" = a minute where the router hop's p50 exceeded 10 ms or its max exceeded
150 ms. Each episode is tagged LAN/air versus ISP-side by comparing the router and
ISP-hop medians within that minute. Use it on both sides of a change, with
same-length windows, before claiming the change did anything.
"""
import csv
import sys

path = sys.argv[1] if len(sys.argv) > 1 else "wifi_watch.csv"
start = sys.argv[2] if len(sys.argv) > 2 else "00:00"
end = sys.argv[3] if len(sys.argv) > 3 else "23:59"

rows = [r for r in csv.reader(open(path)) if r and r[0][:2].isdigit() and start <= r[0][:5] <= end]
if not rows:
    print("no rows in window")
    raise SystemExit

num = lambda v: float(v) if v and v.replace(".", "", 1).isdigit() else None
print(f"{path}: {rows[0][0]} -> {rows[-1][0]}  ({len(rows)} samples, 1/s)")

for name, idx in (("router", 1), ("isp", 2), ("inet", 3)):
    v = sorted(x for r in rows if (x := num(r[idx])) is not None)
    n = len(v)
    if not n:
        continue
    pct = lambda p: v[min(n - 1, int(n * p))]
    print(f"  {name:6} p50={pct(.5):7.1f} p90={pct(.9):8.1f} p99={pct(.99):9.1f} "
          f"max={v[-1]:9.1f} lost={len(rows)-n}")

mins = {}
for r in rows:
    mins.setdefault(r[0][:5], []).append((num(r[1]), num(r[2])))
ep, heavy = [], 0
for k in sorted(mins):
    g = sorted(x for x, _ in mins[k] if x is not None)
    if not g:
        continue
    isp = sorted(y for _, y in mins[k] if y is not None)
    if len(g) >= 20 and g[len(g) // 2] > 10:
        heavy += 1
    if g[len(g) // 2] > 10 or g[-1] > 150:
        tag = "LAN/air" if isp and isp[len(isp) // 2] <= g[len(g) // 2] + 5 else "ISP-side"
        ep.append((k, g[len(g) // 2], g[-1], isp[len(isp) // 2] if isp else 0, tag))

hours = len(mins) / 60
print(f"bad minutes: {len(ep)} of {len(mins)} ({len(ep)/max(hours,.01):.1f} per hour); "
      f"sustained (median>10ms): {heavy}")
for k, rp, rm, ip, tag in ep:
    print(f"  {k}  router p50 {rp:6.1f} max {rm:8.1f} | isp p50 {ip:6.1f}  {tag}")
