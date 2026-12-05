#!/usr/bin/env python3
"""Remote latency logger for the bufferbloat test (piped to the sensor host over ssh).

Used by scripts/bufferbloat.py:

    ssh <sensor> python3 - <DURATION> < scripts/bb_remote_logger.py

Logs one line per second: epoch_seconds,target,rtt_ms  (blank rtt = timeout).
Absolute timestamps on both ends mean the two logs need no offset alignment — both
boxes are normally NTP-synced, and the caller prints the measured skew.
"""
import os
import re
import subprocess
import sys
import time

DURATION = int(sys.argv[1]) if len(sys.argv) > 1 else 80
ROUTER = os.environ.get("BB_ROUTER", "<lan-ip>")
# ISP edge hop: `tracepath -n -m 8 1.1.1.1` names it as hop 2.
ISP = os.environ.get("BB_ISP", "51.148.77.128")
INET = os.environ.get("BB_INET", "1.1.1.1")
TARGETS = [("router", ROUTER), ("isp", ISP), ("inet", INET)]

t0 = time.time()
print("epoch,target,rtt_ms", flush=True)
while time.time() - t0 < DURATION:
    cyc = time.time()
    for name, host in TARGETS:
        p = subprocess.run(["ping", "-n", "-c", "1", "-W", "1", host],
                           capture_output=True, text=True)
        m = re.search(r"time=([\d.]+) ms", p.stdout)
        print(f"{cyc:.2f},{name},{m.group(1) if m else ''}", flush=True)
    # pace it: without this sleep the loop fires ~100 probes/second and the probe
    # itself becomes the load being measured
    time.sleep(max(0.05, 1.0 - (time.time() - cyc)))
