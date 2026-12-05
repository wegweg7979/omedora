#!/usr/bin/env python3
"""Simultaneous latency comparison across hosts and targets.

Usage:
  net_compare.py [--host HOST ...] [--target TARGET ...] [--count N] [--interval S]

Default hosts: this machine plus the ssh aliases 'mini', 'laptop' (unreachable
hosts are skipped, not fatal). Default targets: the default gateway, the ISP's
first hop (auto from a tracepath-style probe is not assumed - pass it), and
8.8.8.8. Read-only: ping and `iw` only, no scanning (scans would contaminate the
very measurement this produces).
"""
import argparse
import concurrent.futures as cf
import re
import subprocess

DEFAULT_TARGETS = ["<lan-ip>", "8.8.8.8"]
DEFAULT_HOSTS = ["local", "mini", "laptop"]


def gateway():
    try:
        out = subprocess.run(["ip", "route"], capture_output=True, text=True).stdout
        m = re.search(r"^default via (\S+)", out, re.M)
        return m.group(1) if m else None
    except Exception:
        return None


def ping_block(targets, count, interval):
    """One shell command pinging every target, delimited by @@target@@."""
    return ";".join(f'echo "@@{t}@@"; ping -n -c {count} -i {interval} -W 2 {t} 2>&1'
                    for t in targets)


def run_on(host, shell_cmd, timeout=240):
    cmd = shell_cmd if host == "local" else ["ssh", "-o", "BatchMode=yes",
                                             "-o", "ConnectTimeout=8", host, shell_cmd]
    try:
        p = subprocess.run(cmd, capture_output=True, text=True, timeout=timeout)
        if p.returncode != 0 and not p.stdout:
            return host, ""
        return host, p.stdout
    except Exception:
        return host, ""


def section(text, target):
    m = re.search(rf"@@{re.escape(target)}@@\n(.*?)(?=@@|\Z)", text, re.S)
    return m.group(1) if m else ""


def show(label, text):
    t = sorted(float(x) for x in re.findall(r"time=([\d.]+) ms", text))
    if not t:
        print(f"  {label:34} no replies")
        return
    n = len(t)
    pct = lambda p: t[min(n - 1, int(n * p))]
    loss = re.search(r"([\d.]+)% packet loss", text)
    print(f"  {label:34} n={n:3} min={t[0]:7.1f} p50={pct(.5):8.1f} "
          f"p90={pct(.9):9.1f} max={t[-1]:9.1f} loss={loss.group(1) if loss else '?'}%")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--host", action="append", default=None)
    ap.add_argument("--target", action="append", default=None)
    ap.add_argument("--count", type=int, default=100)
    ap.add_argument("--interval", type=float, default=0.2)
    a = ap.parse_args()
    targets = a.target or DEFAULT_TARGETS
    gw = gateway()
    if gw and gw not in targets:
        targets = [gw] + targets
    hosts = a.host or DEFAULT_HOSTS

    # link state per host: signal is driver-dependent (Broadcom wl reports none)
    print("### links")
    for h in hosts:
        _, out = run_on(h, "iw dev $(nmcli -t -f DEVICE,TYPE dev | awk -F: '"
                          "$2==\"wifi\"{print $1;exit}') link 2>&1 | head -8"
                          if h != "local" else "iw dev $(nmcli -t -f DEVICE,TYPE dev | awk -F: '"
                          "$2==\"wifi\"{print $1;exit}') link 2>&1 | head -8")
        flat = " | ".join(l.strip() for l in out.splitlines() if l.strip())
        print(f"  {h:12} {flat[:150] or '(no data - driver gives none, use the router client list)'}")

    print("\n### latency (all hosts, simultaneous)")
    with cf.ThreadPoolExecutor() as ex:
        futs = {h: ex.submit(run_on, h, ping_block(targets, a.count, a.interval))
                for h in hosts}
        for h, f in futs.items():
            _, out = f.result()
            if not out:
                print(f"  -- {h}: unreachable / no output")
                continue
            for t in targets:
                show(f"{h} -> {t}", section(out, t))


if __name__ == "__main__":
    main()
