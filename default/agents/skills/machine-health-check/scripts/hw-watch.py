#!/usr/bin/env python3
"""workstation (Minisforum NAB9) hardware-health watch.

Samples package/core temps, fan RPM, PROCHOT/throttle counters, Super-IO rails,
RAPL power and new kernel hardware errors once per tick; appends a CSV row and
prints ALERT lines on stdout ONLY when something crosses a threshold (empty
stdout => nothing is delivered).

NOISE DISCIPLINE — all five rules were earned from the first 8 days of data
(1,913 ticks / 46 delivered messages, of which ZERO were real findings):

  1. AER must be an ERROR. "pcieport 0000:00:06.0: AER: enabled with IRQ 120" is
     a boot-time info line; matching a bare `AER:` produced one false alert per
     boot. The pattern now demands a severity word after it.
  2. A RAIL is judged by its LIFETIME spread, not by the rolling baseline. A
     channel that has swung >15% since the watcher started is a floating,
     unconnected Super-IO input (in0 swings ~70%, in11 ~26%): logged, never
     alerted. The real 3.3V channel holds a 1.4% band, so a real sag still
     fires. The rolling baseline now only sizes the deviation.
  3. THROTTLING UNDER LOAD IS THE DESIGN. A 35W-capped i9-12900HK in this
     chassis sits at 70-87C under load with the fan at ~3k. Core-thermal
     throttling alerts only when load < 2 — i.e. when it cannot be explained by
     work being done.
  4. PROCHOT IS NOT INTRINSICALLY A VRM FAULT. MSR_PACKAGE_THERM_STATUS asserts
     for thermal OR power/current limiting and cannot tell them apart. If RAPL
     is at/above ~90% of PL1, the honest reading is power-limit clamping (the
     user's deliberate 35W cap) and nothing is reported; only PROCHOT at
     well-below-cap wattage is a board/VRM tell.
  5. ANYTHING TRANSIENT NEEDS TWO CONSECUTIVE TICKS. Every one of those 46
     messages arrived as an alert+clear pair ~6 minutes apart. Safety-critical
     classes (over-temp, NVMe alarm, fan stall) still fire immediately.

Unprivileged and read-only: no sudo, no writes outside ~/.hermes/state/hw-watch/.

Run:     python3 ~/.hermes/scripts/hw-watch.py
Replay:  python3 ~/.hermes/scripts/hw-watch.py --replay   # history through the rules
Test:    HW_WATCH_FORCE_ALERT=1 python3 ~/.hermes/scripts/hw-watch.py
"""

from __future__ import annotations

import argparse
import json
import os
import re
import subprocess
import sys
import time
from datetime import datetime, timezone
from pathlib import Path

STATE = Path.home() / ".hermes/state/hw-watch"
CSV = STATE / "hw.csv"
ALERTS = STATE / "alerts.json"
LOG = STATE / "hw-watch.log"

REALERT_MIN = 60.0         # re-print a still-active alert after this many minutes
BASELINE_N = 96            # ticks of history used as the rolling baseline (~8h)
RAIL_JUMP_PCT = 8.0        # % deviation from the rolling baseline, rails > 0.5 V
RAIL_JUMP_PCT_SMALL = 20.0
RAIL_LIFETIME_SPREAD_PCT = 15.0   # above this over the whole history: not a rail
PKG_ALERT_C = 92.0
CORE_ALERT_C = 96.0
SSD_ALERT_C = 70.0
IDLE_LOAD = 2.0
PKG_IDLE_C = 80.0
PL_NEAR_CAP = 0.90         # RAPL at/above this fraction of PL1 == power-clamped

# A clean shutdown on this host always leaves systemd's teardown as the final
# journal lines; an abrupt cut leaves whatever routine message was in flight.
CLEAN_END = re.compile(r"Unmounting|Unmounted|Stopping|Stopped|Reached target|Deactivated|"
                       r"systemd-shutdown|Shutting down|System is|Finalizing")
ONCE_KEYS = ("unclean_boot:",)      # a past event: never re-printed
IMMEDIATE_KEYS = ("pkg_temp", "core_temp", "ssd_temp", "ssd_alarm", "fan_stall",
                  "unclean_boot:")  # safety-critical: no persistence needed

# rule 1: an AER line only matters when it names a severity
HW_PATTERN = (r"machine check|MCE|hardware error|"
              r"AER:?\s*(?:Uncorrected|Corrected|Fatal|Non-?Fatal|error|failed)"
              r"|PCIe Bus Error|I/O error|nvme.*(error|reset|timeout)|thermal.*critical|"
              r"Core temperature above threshold|Package temperature above threshold")


def read(path, cast=float, default=None):
    try:
        with open(path) as fh:
            return cast(fh.read().strip())
    except Exception:
        return default


def hwmon_by_name(name):
    for d in sorted(Path("/sys/class/hwmon").glob("hwmon*")):
        if read(d / "name", str) == name:
            return d
    return None


def pkg_thermal_zone():
    for d in sorted(Path("/sys/class/thermal").glob("thermal_zone*")):
        if "x86_pkg_temp" in (read(d / "type", str) or ""):
            return d
    return None


def rapl_watts(interval=0.25):
    p = Path("/sys/class/powercap/intel-rapl/intel-rapl:0/energy_uj")
    a = read(p)
    if a is None:
        return None
    time.sleep(interval)
    b = read(p)
    if b is None or b < a:
        return None
    return round((b - a) / (interval * 1_000_000), 1)


def journal_hw_errors(since_min=6):
    try:
        out = subprocess.run(["journalctl", "-k", "--since", f"-{since_min}min", "--no-pager"],
                             capture_output=True, text=True, timeout=30).stdout
    except Exception:
        return []
    hits = [ln.split(" ", 4)[-1][:160] for ln in out.splitlines()
            if re.search(HW_PATTERN, ln, re.I)]
    return hits[:8]


def previous_boot(prev_index=1):
    """(unclean?, last_line, timestamp) for a previous boot on this host."""
    try:
        out = subprocess.run(
            ["journalctl", "-b", f"-{prev_index}", "-n", "4", "-o", "short-iso", "--no-pager"],
            capture_output=True, text=True, timeout=30).stdout.strip().splitlines()
    except Exception as e:
        return None, f"could not read the previous boot: {e}", ""
    if not out:
        return None, "no previous boot in the journal", ""
    last = out[-1]
    stamp = last.split(" ", 1)[0] if " " in last else ""
    return (not CLEAN_END.search(last)), last[:170], stamp


def boot_id():
    return read("/proc/sys/kernel/random/boot_id", str, "") or "unknown"


def csv_history():
    if not CSV.exists():
        return []
    with open(CSV) as fh:
        lines = [ln for ln in fh.read().splitlines() if ln.strip()]
    if len(lines) < 2:
        return []
    hdr = lines[0].split(",")
    hist = []
    for ln in lines[1:]:
        parts = ln.split(",")
        if len(parts) == len(hdr):
            hist.append(dict(zip(hdr, parts)))
    return hist


def _f(x):
    try:
        return float(x)
    except (TypeError, ValueError):
        return None


def _i(x):
    try:
        return int(float(x))
    except (TypeError, ValueError):
        return 0


# --------------------------------------------------------------------------
# The decision logic. Shared verbatim by the live run and --replay, so what the
# replay shows is what the watcher actually does.
# --------------------------------------------------------------------------
def classify(row, hist, prev):
    """-> (found, noisy); found is a list of (stable_key, message)."""
    found: list[tuple[str, str]] = []
    noisy: list[str] = []

    pkg_c = _f(row.get("pkg_c"))
    core_max = _f(row.get("core_max_c"))
    ssd_c = _f(row.get("ssd_c"))
    ssd_alarm = _i(row.get("ssd_alarm"))
    load1 = _f(row.get("load1"))
    watts = _f(row.get("rapl_w"))
    pl1 = _f(row.get("pl1_w"))
    fan2 = _i(row.get("fan_fan2"))
    thr_pkg = _i(row.get("thr_pkg"))
    thr_core = _i(row.get("thr_core"))

    if pkg_c is not None and pkg_c >= PKG_ALERT_C:
        found.append(("pkg_temp", f"package {pkg_c}C >= {PKG_ALERT_C}C"))
    if core_max is not None and core_max >= CORE_ALERT_C:
        found.append(("core_temp", f"hottest core {core_max}C >= {CORE_ALERT_C}C"))
    if ssd_c is not None and ssd_c >= SSD_ALERT_C:
        found.append(("ssd_temp", f"NVMe composite {ssd_c}C >= {SSD_ALERT_C}C"))
    if ssd_alarm:
        found.append(("ssd_alarm", "NVMe temperature alarm asserted"))

    if prev is not None:
        # the CPU power cap changing is worth knowing about (you set it deliberately)
        prev_pl1 = _f(prev.get("pl1_w")) or 0.0
        if prev_pl1 and pl1 and abs(pl1 - prev_pl1) / prev_pl1 > 0.10:
            found.append(("pl_change",
                          f"CPU long-term power limit changed: {prev_pl1:.0f}W -> {pl1:.0f}W "
                          f"(was this you, or the EC/firmware clamping?)"))

        d_core = thr_core - _i(prev.get("thr_core"))
        d_pkg = thr_pkg - _i(prev.get("thr_pkg"))
        # rule 3: throttling while the machine is idle is the only interesting case
        if d_core > 0 and (load1 is None or load1 < IDLE_LOAD):
            found.append(("thr_core",
                          f"{d_core} core-thermal-throttle event(s) with the system idle "
                          f"(load {load1}, pkg {pkg_c}C)"))
        # rule 4: attribute PROCHOT honestly before calling it a board fault
        if d_pkg > 0 and (load1 is None or load1 < IDLE_LOAD) and (pkg_c or 0) < PKG_IDLE_C:
            if pl1 and watts and watts >= pl1 * PL_NEAR_CAP:
                pass          # power-limit clamping at the user's own cap
            else:
                found.append(("thr_pkg_idle",
                              f"{d_pkg} package PROCHOT event(s) at {watts}W with pkg {pkg_c}C "
                              f"- below the {pl1:.0f}W cap, so likely board/VRM-side"))
        if fan2 == 0 and (pkg_c or 0) > 65:
            found.append(("fan_stall", f"fan2 stalled at 0 RPM with package at {pkg_c}C"))

    # rule 2: rails — lifetime stability first, rolling baseline sizes the deviation
    for k, raw in row.items():
        if not k.startswith("railv_"):
            continue
        v = _f(raw)
        if v is None:
            continue
        life = [x for x in (_f(r.get(k)) for r in hist) if x is not None]
        if len(life) < 30:
            continue
        mean_l = sum(life) / len(life)
        if mean_l <= 0.05:
            continue
        spread_l = (max(life) - min(life)) / mean_l * 100
        if spread_l >= RAIL_LIFETIME_SPREAD_PCT:
            noisy.append(f"{k[6:]} (swings {spread_l:.0f}% since start)")
            continue
        vals = [x for x in (_f(r.get(k)) for r in hist[-BASELINE_N:]) if x is not None]
        if len(vals) < 6:
            continue
        mean = sum(vals) / len(vals)
        lim = RAIL_JUMP_PCT if mean > 0.5 else RAIL_JUMP_PCT_SMALL
        if abs(v - mean) / mean * 100 >= lim:
            found.append((f"rail_{k}",
                          f"{k[6:]} {v:.3f}V is {abs(v - mean) / mean * 100:.0f}% off its "
                          f"baseline ({mean:.3f}V) - rail drift"))

    return found, noisy


def dedupe(found, state, now, prev_keys):
    """Rules 5 + once-keys + hourly re-print. -> (out_lines, cleared, state)."""
    seen = state.setdefault("seen", {})
    printed = state.setdefault("printed", {})
    out, cleared = [], []
    keys_now = [k for k, _ in found]
    for k, msg in found:
        if k not in IMMEDIATE_KEYS and k not in prev_keys:
            continue                      # rule 5: needs two consecutive ticks
        if k.startswith(ONCE_KEYS) or k not in seen or \
                (now - printed.get(k, 0)) > REALERT_MIN * 60:
            out.append(msg)
            printed[k] = now + 10 ** 9 if k.startswith(ONCE_KEYS) else now
        seen[k] = now
    for k in list(seen):
        if k not in keys_now:
            seen.pop(k, None)
            printed.pop(k, None)
            cleared.append(k.replace("rail_", "").replace("_", " "))
    state["prev_keys"] = keys_now
    return out, cleared, state


# --------------------------------------------------------------------------
def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("--replay", action="store_true",
                    help="re-run the whole CSV history through the current rules")
    args = ap.parse_args()
    if args.replay:
        return replay()

    STATE.mkdir(parents=True, exist_ok=True)
    now = datetime.now(timezone.utc).astimezone()
    ts = now.isoformat(timespec="seconds")

    coretemp, nct, nvme, tz = (hwmon_by_name("coretemp"), hwmon_by_name("nct6798"),
                               hwmon_by_name("nvme"), pkg_thermal_zone())
    pkg_c = round(read(tz / "temp", default=0.0) / 1000, 1) if tz else None

    cores = []
    if coretemp:
        for f in sorted(coretemp.glob("temp*_input")):
            lab = read(f.with_name(f.name.replace("_input", "_label")), str) or ""
            v = read(f)
            if v is not None and not lab.lower().startswith("package"):
                cores.append(v / 1000)
    core_max = round(max(cores), 1) if cores else None

    fans, rails = {}, {}
    if nct:
        for f in sorted(nct.glob("fan*_input")):
            v = read(f)
            if v is not None:
                fans["fan_" + f.name.replace("_input", "")] = int(v)
        for f in sorted(nct.glob("in*_input")):
            v = read(f)
            if v is not None:
                # Nuvoton channels report MILLIVOLTS (3344 for a 3.3V rail), so
                # normalise — otherwise the thresholds and printed units are wrong.
                rails["railv_" + f.name.replace("_input", "")] = round(
                    v / 1000.0 if v > 100 else v, 4)

    ssd_c = round(read(nvme / "temp1_input", default=0.0) / 1000, 1) if nvme else None
    thr_pkg = int(read("/sys/devices/system/cpu/cpu0/thermal_throttle/package_throttle_count",
                       default=0) or 0)
    thr_core = int(read("/sys/devices/system/cpu/cpu0/thermal_throttle/core_throttle_count",
                        default=0) or 0)
    try:
        load1 = float(read("/proc/loadavg", str, "0").split()[0])
    except Exception:
        load1 = None
    freq = read("/sys/devices/system/cpu/cpu0/cpufreq/scaling_cur_freq", int)
    pl1_uw = read("/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_0_power_limit_uw", int)
    pl2_uw = read("/sys/class/powercap/intel-rapl/intel-rapl:0/constraint_1_power_limit_uw", int)

    row = {"ts": ts, "pkg_c": pkg_c, "core_max_c": core_max, "ssd_c": ssd_c,
           "ssd_alarm": int(read(nvme / "temp1_alarm", default=0) or 0) if nvme else 0,
           "thr_pkg": thr_pkg, "thr_core": thr_core, "load1": load1,
           "freq_mhz": (freq // 1000 if freq else None), "rapl_w": rapl_watts(),
           "pl1_w": (round(pl1_uw / 1e6, 1) if pl1_uw else None),
           "pl2_w": (round(pl2_uw / 1e6, 1) if pl2_uw else None),
           "pstate_max_pct": read("/sys/devices/system/cpu/intel_pstate/max_perf_pct", int),
           "tainted": read("/proc/sys/kernel/tainted", int, 0)}
    row.update(fans)
    row.update(rails)

    hist = csv_history()
    found, noisy = classify(row, hist, hist[-1] if hist else None)

    for msg in journal_hw_errors():
        found.append((f"journal_{msg[:60]}", "kernel: " + msg))
    unclean, last_line, stamp = previous_boot()
    if unclean:
        found.append((f"unclean_boot:{boot_id()}",
                      f"previous boot ended with NO shutdown sequence ({stamp}): "
                      f"{last_line!r} — hard power cut or hardware fault, not a clean reboot"))
    if os.environ.get("HW_WATCH_FORCE_ALERT"):
        found.append(("test", "TEST ALERT (forced) - delivery path check"))

    # persist the sample (rotate if the schema changed)
    header = list(row.keys())
    if CSV.exists() and _header(CSV) != header:
        try:
            CSV.rename(CSV.with_suffix(".csv.old"))
        except Exception:
            pass
    if not CSV.exists():
        with open(CSV, "w") as fh:
            fh.write(",".join(header) + "\n")
    with open(CSV, "a") as fh:
        fh.write(",".join("" if row[k] is None else str(row[k]) for k in header) + "\n")

    state = {"seen": {}, "printed": {}, "prev_keys": []}
    if ALERTS.exists():
        try:
            state.update(json.loads(ALERTS.read_text()))
        except Exception:
            pass
    prev_keys = state.pop("prev_keys", []) or []
    out_lines, cleared, state = dedupe(found, state, time.time(), prev_keys)
    ALERTS.write_text(json.dumps(state, indent=1))

    with open(LOG, "a") as fh:
        fh.write(f"{ts} pkg={pkg_c} core_max={core_max} ssd={ssd_c} thr_pkg={thr_pkg} "
                 f"thr_core={thr_core} load={load1} w={row['rapl_w']} rails={len(rails)} "
                 f"found={len(found)} printed={len(out_lines)} noisy={'|'.join(noisy)}\n")

    if out_lines or cleared:
        print(f"HARDWARE WATCH - workstation (NAB9) - {now.strftime('%a %d %b %H:%M')}")
        for m in out_lines:
            print(f"  ! {m}")
        if cleared:
            print("  ok now: " + ", ".join(cleared))
        if noisy:
            print("  not alerting on (floating/unnamed channel, logged only): "
                  + ", ".join(noisy))
        print(f"  state: pkg {pkg_c}C, hottest core {core_max}C, SSD {ssd_c}C, "
              f"fan {fans.get('fan_fan2', '?')} RPM, load {load1}, {row['rapl_w']}W, "
              f"throttle pkg/core {thr_pkg}/{thr_core} (CSV: {CSV})")
    return 0


def replay() -> int:
    """Run every historical CSV row through the live rules and report what fires."""
    rows = csv_history()
    if len(rows) < 40:
        print("not enough history to replay")
        return 2
    state = {"seen": {}, "printed": {}, "prev_keys": []}
    fired: dict[str, list[str]] = {}
    total_lines = 0
    prev_keys: list[str] = []
    for i, r in enumerate(rows):
        found, _noisy = classify(r, rows[:i], rows[i - 1] if i else None)
        out, _cleared, state = dedupe(found, state, i * 300.0, prev_keys)
        prev_keys = state["prev_keys"]
        for line in out:
            key = next((k for k, m in found if m == line), line[:20])
            fired.setdefault("rail" if key.startswith("rail_") else key.split("_")[0],
                             []).append(r["ts"][:19])
            total_lines += 1
    print(f"REPLAY over {len(rows)} ticks ({rows[0]['ts'][:16]} -> {rows[-1]['ts'][:16]})")
    print(f"messages the current rules would send: {total_lines}\n")
    if not fired:
        print("  none — nothing crosses a threshold that survives the noise rules")
        return 0
    for cls, stamps in sorted(fired.items(), key=lambda kv: -len(kv[1])):
        print(f"  {cls:<14} {len(stamps):>3} message(s)   first {stamps[0]}  last {stamps[-1]}")
    return 0


def _header(path):
    try:
        with open(path) as fh:
            return fh.readline().strip().split(",")
    except Exception:
        return []


if __name__ == "__main__":
    sys.exit(main())
