# Wi-Fi performance triage — recipes, caveats, and what a router shows without a login

Companion to the latency-triage section in SKILL.md. Load this when the user says
the Wi-Fi is slow / unreliable rather than when you are building a scan view.

## Symptom → measurement

| complaint | measure | what settles it |
|---|---|---|
| "slow", calls stutter, pages crawl | RTT distribution to the router, then one hop past | shape, not average: no loss + line-rate throughput + tens-of-ms p50 with tails to ~1 s = queueing/airtime contention |
| "fine near the router, bad upstairs/in the far room" | same probe from every machine he has, plus rate and spatial streams | per-host map; a 2x2 card at −48 dBm and a 1x1 card at −62 dBm are not comparable |
| "drops out" | loss + reassociations | `journalctl -u NetworkManager` for reconnects/roams; DFS channels can be vacated on radar detection |
| "speed test looks fine but it feels awful" | jitter while idle vs while loading | router hop vs WAN hop; a clean ISP hop with a dirty router hop is the air, not the ISP |

## Probe recipes

- Baseline: `ping -n -c 40 -i 0.1 <gateway>` — healthy is min ≈1 ms, p50 1–3 ms,
  max <10 ms, mdev <1 ms. Then the distribution with a gap between probes
  (`scripts/net_compare.py`), because a continuous ping keeps the client awake and
  hides both power-save and queueing.
- Hops: `tracepath -n -m 8 1.1.1.1` names the BRAS/BNG (hop 2); probe router,
  BRAS and 8.8.8.8 in the same run (`scripts/wifi_watch.py`).
- Per-client rate asymmetry: at the weak client, `iw dev <if> link` and compare
  `tx bitrate` (client→AP) with `rx bitrate` (AP→client), plus the HE-MCS/NSS on
  each side; repeat 3–5 times ~8 s apart. AP→client pinned at HE-MCS 1–5 while
  client→AP holds HE-MCS 8–9, wobbling between samples, is a marginal receiver at
  that client — its antenna, its chassis or what sits beside it. Fix that end;
  the AP's position is not the lever.
- LAN air throughput between two Wi-Fi clients: a two-step TCP test is enough
  (receiver accepts, peer streams for ~10 s, divide bytes by wall time). Give the
  accepted socket a timeout and confirm the peer's sender exited — an orphaned
  sender saturates the air and turns the *other* host's latency into hundreds of
  ms, which is how a measurement gets attributed to the wrong cause.
- Reading the log: healthy p50 is 1–3 ms. Flag minutes whose worst RTT > 40 ms.
  Loss and jitter are different findings — a run can show 0 % loss and still be
  unusable for calls.

## Per-driver / per-host caveats

- Intel `iwlwifi` (AX210, AX101 …): `iw dev <if> link` is complete, `station dump`
  works unprivileged, `iw dev <if> get power_save` is the authoritative PS state —
  the module parameter `power_save=N` is a default, not the live setting.
- Broadcom `wl` (BCM4360, the laptop): nl80211 carries almost nothing. `iw link`
  prints only the header lines, `station dump` is empty, `/proc/net/wireless` has
  no row for the interface, and `get power_save` prints a value that is not
  evidence. Read that client's band, rate and signal from the router's client
  list, or say plainly that it is unreadable from that host.
- Compare like with like: `iw phy <phy> info` → `Configured Antennas: TX 0x2 RX
  0x2` vs `0x1`, and `HE-NSS` in the rate string, before blaming placement.
- NetworkManager randomises the MAC **while scanning** (`set-hw-addr …
  (scanning)` in the log) and restores the connection's MAC afterwards — those log
  lines are not roams or ghost clients. The connection's own MAC is not the
  hardware one either: Fedora's `22-wifi-mac-addr.conf` sets
  `wifi.cloned-mac-address=stable-ssid`, a derived address that is stable per
  (host, SSID) but **different for each radio**, so every interface presents its
  own MAC and switching radios switches the DHCP lease.
  `802-11-wireless.cloned-mac-address permanent` in the profile overrides the
  global default.
- **USB Wi-Fi that never comes up** (Realtek `rtw88_8822bu`, RTL8812BU /
  Archer T3U): the log shows `Firmware version …` *then* `read/write register …
  failed with -71 / -110`, a `USB disconnect`, a re-enumeration and `failed to
  download firmware` — firmware is present, the transport is the failure, and the
  driver's own USB-mode switch is the step that trips. Check what it negotiated
  (`lsusb -t`: `480M` = USB 2.0 even on a blue port; compare against the box's
  USB 3.x root hubs) and try `options rtw88_usb switch_usb_mode=N`. The device
  still appears in `lsusb` with the module bound while **no netdev exists at
  all** — check `iw dev` for a second phy before calling it connected.
- **A profile pin blocks another radio:** `nmcli con up <name> ifname <other>
  wifi dev>` fails with *"device … not compatible with connection … The interface
  names of the device and the connection didn't match"* when
  `connection.interface-name` is set (common on a box pinned to its internal
  card) — clear it, in a local session, or hand the command to the user.
- **Two radios, one location, no association needed:** scan with each
  (`nmcli -f SSID,CHAN,SIGNAL dev wifi list ifname <dev>`) and compare `Strength`
  for the same BSSID. A 2×2 USB stick read the serving AP at 77 where the 1×1
  internal card read 59 (≈9 dB) at the same desk — enough to predict which
  receiver will stop crawling at HE-MCS 1–5.

## Client-side settings worth touching

- Power save: `nmcli con mod <name> 802-11-wireless.powersave 2` disables,
  `3` enables (`0` = NM default). It does **not** apply to the live device:
  `nmcli dev reapply` refuses it ("Can't reapply changes to
  '802-11-wireless.powersave'"), so the connection must be cycled
  (`nmcli con down/up <name>`, ~5 s offline). Verify with `iw dev <if>
  get power_save`, and revert to the previous value when the test is over.
  A mains-powered desktop gains nothing from it, so leaving it disabled is
  defensible — but do not present it as the cause without the reversal test.
  Over ssh the `con mod` fails with *Insufficient privileges*: polkit wants
  `subject.local` (wheel **and** a local session) for
  `settings.modify.system`. Verify the live state with `iw` and hand the user the
  one-liner to run locally rather than retrying.
- If it must stay wireless, check whether the machine has an Ethernet port with
  nothing plugged in (`nmcli dev status` shows `ethernet … unavailable`) before
  proposing anything clever.

## Router side, without the admin session

- Shape first: `ip route`, `ip neigh`, and a ping sweep of the whole /24 read
  back immediately (entries drop to FAILED/STALE within seconds) to count
  clients — a corner AP serving 20+ devices is the context in which airtime
  contention is the default explanation. A host absent from ARP *and* unreachable
  by ssh is either suspended or out of range; the router's client list tells
  those apart.
- Identify the vendor from the gateway MAC OUI (a lookup service such as
  `api.macvendors.com/<oui>`) and the model from the router's TLS certificate
  (`openssl s_client -connect <gw>:443 | openssl x509 -noout -subject` → e.g.
  `tplinkwifi.net`) plus the web paths (`/webpages/…` = TP-Link's newer SPA).
- UPnP/IGD discovery (M-SEARCH to `239.255.255.250:1900`) can return the model
  and live WAN byte counters in one shot; manufacturers often ship it disabled,
  so try once and move on rather than depending on it.
- Router health probe with no login: `curl -sk -o /dev/null -w '%{time_connect}
  %{time_starttransfer}' https://<gw>/webpages/index.html` — single-digit ms
  connect with ~50 ms TTFB means the CPU is not the bottleneck.
- Not obtainable without the admin session, so ask the user: per-client band and
  rate, per-device traffic during a bad spell, uptime, firmware version, Smart
  Connect / band steering, TX power, channel mode. The client list *during* an
  episode is what separates "something is saturating the air" from "the AP is
  sick".

## Physical questions worth asking (his eyes beat the forensics)

Where the AP actually sits and what surrounds it; where each weak device sits;
anything between them; whether a stationary machine is within cable reach of the
router. −62 dBm at 5 m is an obstruction or antenna finding, never a distance
finding.

## Ranking AP positions and reading throughput numbers

- Re-run the same snapshot for each candidate AP position, with the watcher
  running across the whole sequence, and read the **weakest** client as the
  indicator: three positions moved the client in the AP's room −49 → −55 → −46 dBm
  (3–5 samples each, ~40 s apart) while the far client stayed −61/−62/−63 dBm.
  Sample before ranking — a single reading swings several dB on its own.
- WAN throughput: one CDN throttles per connection. The same URL gave 18 MB/s and
  39 MB/s minutes apart, and four parallel streams split into three at ~1.8 MB/s
  plus one at 8.7 MB/s. A low single-stream figure is not the line, and two
  sources agreeing is not proof either; use it to find the ceiling, not the
  cause.

## Fix ranking that held up

1. Wire any stationary machine within cable reach — removes the worst client from
   the air permanently.
2. A mesh node (EasyMesh/OneMesh pairs with the vendor's own router) toward the far
   corner, with a wired backhaul where possible; otherwise reposition the AP
   centrally, elevated, out of cabinets.
3. 2.4 GHz onto the least-busy of 1/6/11 by ear (the air view's "cleanest" line);
   keep 5 GHz narrow — range is the missing resource, not peak rate.
4. Router hygiene: uptime/reboot, firmware, any per-device QoS or airtime-fairness
   throttle, stale clients.
5. Re-measure with the same probe after each change, and leave the watcher running
   across it — an unverified fix is a guess.

## Measuring whether a change helped — episodes per hour

Start the watcher as a **detached user unit**, not as a session-scoped background job:
a job launched from the agent's shell does not run while the session is idle (one
"3-hour" run left a 59-minute hole and its process had only started an hour late,
silently invalidating the before/after window).

```
export XDG_RUNTIME_DIR=/run/user/1000 DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus
systemd-run --user --unit=wifi-watch --collect \
  --working-directory=<dir> --setenv=MON_SECONDS=21600 \
  /usr/bin/python3 <dir>/wifi_watch.py
systemctl --user status wifi-watch        # active (running)
wc -l <dir>/wifi_watch.csv                # must grow by ~1/second
systemctl --user stop wifi-watch          # how the user stops it
```

Leave it running across the change, then reduce both windows
with `scripts/watch_report.py <csv> HH:MM HH:MM`: p50/p90/p99/max per hop, **bad
minutes** (router-hop p50 > 10 ms or max > 150 ms) counted per hour, and a
LAN/air-vs-ISP tag per episode. Baseline here was 13 bad minutes in 97 min =
**8.0 per hour**, p99 89 ms, max 750 ms.

- Compare equal-length windows and state plainly that different hours of the day are
  not a controlled experiment: 1–2 per hour is a real effect, zero during normal
  household use is conclusive, and one quiet window proves nothing.
- Check for missing minutes before comparing: a gap in the CSV is a gap in the
  evidence. Verify row counts grow (~1/second) after starting a watcher, and
  re-baseline after a reboot rather than assuming continuity.
- Escalate router-side shaping in steps instead of crediting the first guess:
  **per-device priority rules → all devices equal → QoS/HomeShield off entirely.**
  On a consumer router the classification engine itself can be the cost (CPU-bound
  burst latency under load), and that looks identical to priority rules starving the
  other devices — only the last rung separates the two. Treat QoS-off as a *diagnostic*
  rung, not a goal: where the AQM is load-bearing (bufferbloat test shows added medians
  of single-digit to ~25 ms), disabling it makes things worse. A priority rule that
  starves every other device is the far more common fault, and it looks exactly like
  this.
- A change the user makes between windows is a natural experiment worth running, but
  timestamp the boundary before comparing, and never attribute episodes on both sides
  of it to the change.

## Bufferbloat: the WAN queue, or the air?

The loaded-latency question ("the speed test is fine but calls stutter") is settled by
saturating the link from ONE station while logging RTT from TWO: the saturator and a
different station. `scripts/bufferbloat.py` drives it off the wall clock — idle →
download saturation → idle → upload saturation → tail — with
`scripts/bb_remote_logger.py` piped to the second host over ssh. It costs the house
~75 s of heavy load, so say so before running it.

- **Only the second station answers the complaint.** The saturator's own RTT carries
  its own queue and airtime share, so it is an upper bound, not the household's
  experience. Expect the two views to differ by 2× and more.
- **Log absolute epoch timestamps at both ends** and print the measured clock skew.
  NTP-synced boxes agree well inside a second; mixing a relative remote log with
  absolute local phase boundaries puts every remote row outside every window and the
tables simply come out empty, with no error.
- **A remote half can vanish silently.** A thread `join` timeout shorter than the
  remote run, or a swallowed exception, yields an empty table and no clue: wrap the
  remote call in try/except and always print its return code and row count.
- **Read the LAN hop to attribute the load.** If the second station's *router* hop tail
  explodes (p90 of hundreds of ms, max approaching a second) while nothing crosses the
  WAN, the contention is airtime at the AP — no router-side AQM can fix that. WAN
  bufferbloat instead shows as added latency on the far hop with a clean router hop.
- **Grade median and tail separately, and say both.** Added p50 of single-digit to
  ~25 ms is an A: the AQM is working. A p90 near 500 ms with a ~900 ms max still breaks
  calls. "A on the median, C on the tail" is the honest summary, and the two halves have
  different owners: the median is the router's queue, the tail is who owns the air.
- **Fixes that reach the tail:** wire the heavy device (removes its airtime share), or
  cap it with a **bandwidth limit** rather than a priority — a priority rule hands the
  heavy device *more* airtime, the wrong direction when everything else is stuttering.
- **Load generation:** as in the throughput note above, one connection to a CDN is
  throttled (~38 Mbit/s observed), so use about a dozen parallel streams and *report
  the achieved aggregate* — a test that never fills the line says nothing about
  bufferbloat. Upload: POST a local multi-hundred-MB file repeatedly to
  `https://speed.cloudflare.com/__up` **with a browser User-Agent**. Download: several
  parallel range requests to a big-file host, and check the total — one endpoint may
  answer 403 while the next works fine.
- State what the test does not model: 250 Mbit/s of parallel downloads is roughly 10×
  a 4K stream, both ends were wireless, so the numbers include the sensor's own link.

## Radio and address pinning — the commands

All of this is the user's to run (see the hand-off note in SKILL.md). Primary
radio, with an address that stops moving:

```
sudo nmcli con mod <name> connection.interface-name <dev>      # choose the radio
sudo nmcli con mod <name> 802-11-wireless.cloned-mac-address permanent
#   'permanent' takes effect only on the NEXT activation, so it moves the address once
#   more and the ssh alias / DHCP reservation break again. To freeze the address as it
#   is today, pin the literal MAC in use. They are different values:
#     cat /sys/class/net/<dev>/address   # the cloned MAC carrying the current lease
#     ethtool -P <dev>                   # the hardware MAC
sudo nmcli con mod <name> ipv4.route-metric 100
sudo nmcli con mod <name> ipv6.route-metric 100
```

Fallback on the other radio, cloned so the stored passphrase comes with it:

```
sudo nmcli con clone <name> <name>-fallback
sudo nmcli con mod <name>-fallback connection.interface-name <other-dev>
sudo nmcli con mod <name>-fallback connection.autoconnect-priority 50
sudo nmcli con mod <name>-fallback ipv4.route-metric 600
sudo nmcli con mod <name>-fallback ipv6.route-metric 600
```

- Read `802-11-wireless-security.psk-flags` first: `0 (none)` means the secret
  lives in the profile file, so a root `clone` carries it across. If the clone
  still asks for secrets, `sudo nmcli --ask con up <clone>` types it once — out of
  the hand-off file and out of shell history.
- Both profiles are active at once (each device activates its own) and the metric
  picks which carries traffic. The higher-metric one is a hot standby if the
  primary drops or fails to initialise — worth having when the better radio is the
  one whose driver init is flaky.
- Revert: `connection.interface-name ""`, `nmcli con delete <clone>`,
  `cloned-mac-address ""`.
- After the swap, re-read the whole picture — `nmcli -t -f DEVICE,STATE,CONNECTION
  dev status`, `ip -4 -br addr`, `ip route`. Two default routes is ECMP, not an
  error; while both are up, pin the path you measure with `ping -I <src-ip>` or
  `curl --interface <ip>`.
- Then prove the swap did what you claimed: on the new radio re-read
  `iw dev <if> link` (signal, MCS, NSS), `station dump` (retries), the RTT
  distribution and a pinned download. The point of a radio swap is the receive
  side, so compare MCS/NSS as well as dBm — a 2×2 stick moved a client from
  HE-MCS 1–5 at −62 dBm to VHT-MCS 6 at −53 dBm with 0 tx retries, and cut its
  router RTT from 275 ms peaks of 2.9 s to p50 2.0 ms.
