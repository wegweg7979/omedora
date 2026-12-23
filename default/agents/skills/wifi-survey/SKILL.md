---
name: wifi-survey
description: Use when surveying Wi-Fi air or diagnosing slow Wi-Fi.
---

# Surveying the Wi-Fi air on Linux

How to read what is actually on the air: which access points exist, on which
channels, how strong — and how to build a tool that does it. The D-Bus and
shell recipes are in `references/nm-dbus-recipes.md`; a working implementation
is the airgraph project at `~/Work/airgraph` (`src/nmwifisource.*`,
`src/scanbackend.*`).

The other half of the job — the user saying the Wi-Fi is *slow* — is the
latency-triage section below: `references/performance-triage.md` (probe recipes,
per-driver caveats, what a router shows without a login), with runnable probes in
`scripts/net_compare.py` (multi-target, multi-host latency table) and
`scripts/wifi_watch.py` (hours-long hop-by-hop watcher — start it as a `systemd-run
--user` unit, since a session-scoped background job stops while the session is idle)
and `scripts/watch_report.py` (episode rate per hour from one of those logs) and
`scripts/bufferbloat.py` + `scripts/bb_remote_logger.py` (loaded latency: saturate from
one station while logging RTT from two).

## The two rules that shape everything

- **NetworkManager is the only unprivileged door.** `iw dev <iface> scan` and
  `iw dev <iface> survey dump` need `CAP_NET_ADMIN`; on a normal account they
  fail with *Operation not permitted*, and these hosts have no passwordless
  sudo. Get scan data over the system bus from `org.freedesktop.NetworkManager`.
  Use `iw` only for queries that need no privilege: `iw dev`, `iw phy <phy>
  info`, `iw reg get`.
- **Read-only, always.** Never call `ActivateConnection`/`Disconnect`, never
  `iw set`, never touch regulatory state. A survey tool reports the air; it does
  not join it. Say so in the README when the tool is for the user's own machine.

## Procedure

1. **Find the device.** `NetworkManager.GetDevices` → the one whose `DeviceType`
   is `2` (wifi); the interface name is the Device's `Interface` property.
2. **Ask for a scan.** `Device.Wireless.RequestScan({})` — returns in a couple
   of milliseconds and is *always* accepted (see coalescing below).
3. **Read the access points.** `GetAccessPoints()` → `ao`, falling back to the
   `AccessPoints` property; then `Properties.GetAll` per AP for `Ssid` (`ay`),
   `HwAddress`, `Frequency` (MHz), `MaxBitrate` (kbit/s), `Strength` (0–100),
   `Flags`/`WpaFlags`/`RsnFlags`, `LastSeen`.
4. **Render on signals, not on the return value.** Subscribe to
   `AccessPointAdded`/`AccessPointRemoved` on the device and `PropertiesChanged`
   on each AP path. A scan's results arrive 4.5–12 s after the request as a
   burst of property changes; nothing useful comes back synchronously, so a
   sleep-then-read design is both slow and wrong.
5. **Pace the scans yourself** — one `RequestScan` every ~10 s, plus a manual
   rescan. Nothing polices the rate for you.
6. **Read the band plan from the phy**, not from a hardcoded table:
   `iw phy <phy> info` reports Band 1 / 2 / 4 (2.4 / 5 / 6 GHz) with the
   frequency span this radio actually supports.

## Coalescing: acceptance is not a scan

NetworkManager accepts *every* `RequestScan` at any interval and silently drops
the ones it will not run — six requests 2 s apart were all accepted and only two
actually scanned. So "the call succeeded" means nothing about freshness.

The device's `LastScan` property is the only proof: read it before and after.
Its unit is undocumented and does not match the machine's uptime (observed
deltas of ~7 500–11 700 for events seconds apart), so treat the *delta* as the
signal and the value as opaque. Report data age from that delta; a tool that
claims fresh data on request success is lying.

## What the data does and does not contain

- `Strength` is 0–100, derived from dBm as `2 * (dBm + 100)`. Invert it for
  display and label it derived — it is quantised to 0.5 dB, fine for an axis,
odious as a measurement.
- **No channel width in scan data, ever.** Assume 20 MHz and say it is assumed — but that assumption is *only* needed for other APs: `iw dev <iface> info` (also unprivileged) reports the width and centre frequency of the link the machine is on right now (`channel 100 (5500 MHz), width: 40 MHz, center1: 5510 MHz`). Use it for the associated AP and mark the rest as assumed; a graph that draws your own 40 MHz link as 20 MHz is wrong about the one AP you can actually measure. Other APs' widths need `iw scan`, i.e. root.
- **No noise floor and no channel utilisation.** Both need `iw survey dump`,
  i.e. root (a `pkexec` helper is the way if it is ever needed) — unprivileged it
  returns nothing at all. By contrast `iw dev <iface> station dump` needs no
  privilege and *does* report the live link: `signal` / `signal avg`,
  `tx retries`, `tx failed`, `rx drop misc`, `inactive time`, `connected time`.
  Use it as the link-health half of any survey.
- **The airgraph table's per-AP "utilisation %" is a derived rating, not
  measured airtime**, and its dBm is scan-derived — on one run it read the
  serving AP at −64 dBm where `iw dev <iface> link` said −49. Quote its ranking
  ("cleanest of 1/6/11: channel 6"), not its numbers.
- `LastSeen` is a boot-time millisecond stamp, not an age.
- An AP in the list is one NetworkManager heard recently, not necessarily in the
  latest scan, and the set changes between runs (5–10 APs across consecutive
  scans on the same desk).
- The same SSID on several bands is normal: key everything by **BSSID**.
- Signal swings several dB while the machine sits still (−65.5 → −55.0 dBm
  inside 20 s), so any "over time" view needs a rolling window or smoothing.

## Diagnosing "the Wi-Fi is slow" — latency first

Signal strength and speed tests do not answer that complaint. Measure the RTT
*distribution* to the router itself, then one hop past it, and read the shape.

1. **Quiet baseline:** `ping -n -c 40 -i 0.1 <gateway>` plus `iw dev <if> link`.
   Healthy is min ≈1 ms, max <10 ms, mdev <1 ms — `station dump` for retries.
2. **Distribution:** probe in a loop with a gap between probes (per-probe
   process, ~5/s). `scripts/net_compare.py` runs several targets from several
   hosts at once; `scripts/wifi_watch.py` logs router/BRAS/internet every second
   for hours so a later episode has a timestamp.
3. **Read the shape, not the average:**
   - 0 % loss, a real download still reaching line rate, yet p50 in the tens of ms
     with tails to ~1 s → **queueing / airtime contention**, not signal and not
     interference: the frames are waiting behind someone else's.
   - loss with a collapsing rate → coverage/distance.
   - a flat ~50 ms median against a 100 ms beacon → client power save (*reversal
     rule* below before you blame it).
4. **Localise by hop:** `tracepath -n -m 8 1.1.1.1` names the ISP's BRAS/BNG as
   hop 2 — probe router, that hop and 8.8.8.8 in one run. Only the far hop bad →
   ISP; the router hop bad → the air or the client.
5. **Coverage map from the user's other machines** (mini, laptop, desktop —
   always-on, read-only ssh measurement points he expects you to use). Probe
   A→router, A→B and B→A. Two clients on one AP with wildly different latency
   means per-station rate, so the band is not uniformly "congested" and a wider
   channel will not help — then split AP-side from client-side with the **tx/rx
   asymmetry**: at the weak client, `tx bitrate` is what the AP hears and `rx
   bitrate` what the client hears. AP→client pinned at HE-MCS 1–5 while client→AP
   sits at HE-MCS 8–9, wobbling between samples, means that client's receiver or
   its surroundings are the deficit — moving the AP buys it nothing. Sample a
   client 3–5 times over ~40 s before ranking anything; one reading is noise.
6. **Get the physical layout before theorising:** which corner the AP and each
   device sit in, and what the router sits in (cabinet, floor, behind a TV).
   −62 dBm at 5 m is an obstruction/antenna finding; distance alone cannot make it.

Pitfalls that produce wrong conclusions:

- **Never scan while measuring.** `nmcli dev wifi rescan`, `nmcli dev wifi list`
  and any airgraph run pull the radio off-channel and stall the link for hundreds
  of ms with 0 % loss — indistinguishable from the queueing being hunted. Same
  for your own speed tests: know that no transfer you started is still running,
  and kill any blocked peer sender, before trusting a latency run.
- **A latency fix must be reversed before you claim it.** Re-apply the old
  setting, re-measure with the same method, then report. Episodes clear on their
  own and will make any change look like the cure.
- **Never widen the channel to fix "slow".** 80/160 MHz trades range for peak
  rate — wrong when the complaint is far rooms, and invisible next to a
  WAN-limited throughput number.
- **Rank AP positions with the weakest client.** Move the AP, re-run the same
  probe, and expect the far client to barely move: a move that gains 9 dB on the
  client beside the AP and 0 dB on the weak one proves the weak client is limited
  by its own end, so stop rearranging the house and fix that client instead.
- **One download source is not a line rate.** A single CDN throttles per
  connection, so cross-check a second source and a parallel set before saying
  Wi-Fi or the plan is the cap.
- **Loaded latency measured from the station doing the loading is not a
  bufferbloat measurement.** Its own queue and airtime share dominate, so it reads
  far worse than any other device's experience; log a *second* station during the
  load and read its **LAN hop** — a router-hop tail that blows up while nothing
  crosses the WAN is airtime contention, which no router-side AQM can fix. Grade
  the tail, not the median: calls and gaming fail on p90, not p50.

Report as a per-room/per-host table of measured numbers, fixes ranked by
cost/benefit, and the handful of things only the user can read out (router client
list with per-device band and rate, uptime, firmware, Smart Connect, TX power,
channel mode) — he acts on those himself.

### Which radio, which address — the fixes that stick

A slow *client* usually ends in NetworkManager profile surgery, and the profile
decides more than the driver does:

- **Pin the radio.** An unbound profile lets NetworkManager pick the device, and
  it takes the lowest ifindex at boot — the built-in card, not the USB adapter you
  just proved is better. `connection.interface-name=<dev>` makes the choice
  explicit. Expect activating that profile on a second device to *migrate* the
  activation off the first, not to run both.
- **Pin the address.** Fedora ships `wifi.cloned-mac-address=stable-ssid` in
  `/usr/lib/NetworkManager/conf.d/22-wifi-mac-addr.conf`, which derives a MAC
  **per radio**, so moving a profile between radios changes the MAC and therefore
  the DHCP lease: the host's ssh alias, any firewall rule and any router
  reservation silently point at the old address. `802-11-wireless.cloned-mac-address
  permanent` (or a router-side reservation) ends the churn — say so before the
  address moves out from under him.
- **Read both `conf.d` directories before assuming a host's defaults.**
  `/usr/lib/NetworkManager/conf.d/` is the distro's; `/etc/NetworkManager/conf.d/`
  may be the image's or an admin's. Two machines on the same image line disagreed
  about power save purely because one had `99-wifi-powersave.conf` and the other
  did not — a host's effective default is a reading, not an assumption.
- **A fallback profile is cheap insurance** when the better radio has flaky
  initialisation: `nmcli con clone` copies the stored passphrase, so the fallback
  costs no secret retyping. Primary `ipv4.route-metric 100`, fallback `600`; both
  come up and the metric picks the path. Commands and revert:
  `references/performance-triage.md`.

### When the fix needs root on a machine you are not sitting at

polkit grants NetworkManager's `settings.modify.system` only to a wheel user in a
**local** session, and these hosts have password-protected sudo — so from a remote
shell every profile change is the user's to run. Do not improvise around it, and do
not paste a wall of commands into chat: he asks for them as a **text file on the
target host**, in its home directory.

```
ssh <host> 'cat > ~/<topic>-fixes.txt' < local.txt
sha256sum <file>            # both ends, to prove it landed intact
```

Shape it as: current-state snapshot with the real values → numbered steps, one line
of *why* under each → an apply-and-verify block → a revert block → appendices for
known edge cases. No passwords in the file; use `nmcli --ask` for a passphrase.
Starter: `templates/privileged-fix-commands.txt`.

## Band and channel math — and test it

- band: `f >= 5925` → 6, `f >= 5150` → 5, else 2.
- channel: 6 GHz `(f - 5950) / 5`; 5 GHz `(f - 5000) / 5`; 2.4 GHz
  `(f - 2407) / 5` — **except 2484 MHz, which is channel 14** (the formula
  yields 15). Pin these in unit tests; the channel-14 case is the one that
  silently passes review.
- `iwlist` and `iwconfig` are not installed on Fedora: `nmcli`, `iw` and
  `rfkill` are.

## Graphing it: test the axis maths

Put the axis mapping, the bell, the congestion score and the channel choice in
pure functions and pin them in tests — and when a change is asked for as a
quality (*brighter*, *calmer*), pin the quality as well as the literal values
(brightness, hue sector), or a palette that keeps the numbers and loses the
quality still passes. Traps, all of which have bitten:

- **The dBm axis sign.** dBm grows upward, the plot's y grows downward, so
  `fraction = (dbm - floor) / (top - floor)` and `y = bottom - fraction * height`.
  Inverting that denominator draws the entire graph upside down, and it still
  *looks* like a plausible graph — the test is what catches it.
- **Channel 14.** See above; `(f - 2407) / 5` gives 15 for 2484 MHz.
- **Colour is composited, not chosen.** A vivid fill drawn translucent over a
  near-black plot does not arrive as the colour that was picked: `#ff9e2c` at
  ~30 % alpha over `#121216` reaches the screen as `#7d5120`, a brown — measured
  off the rendered PNG, not guessed — and four bells stacked on one 2.4 GHz
  channel muddle each other further. Keep solid data shapes near-opaque
  (≈0.75–0.85 alpha) so what is on the screen is the colour, and paint every
  outline after every fill so overlapping shapes still read as overlapping.
  Verify by counting the rendered pixels by hue bucket, never by eye and never
  by a vision model's colour naming — a muddy brown gets called orange.
- **Paint order decides what survives, once the fills are opaque.** Two APs on
  one channel share a footprint, so the shape painted last is the only one on
  the screen: paint the **tallest first** and let every shorter neighbour land
  on top of it. Tallest last buries each weaker AP on a crowded channel while
  the table still lists it, and nothing in the data looks wrong. Two APs in the
  *same* strength tier are pixel-identical under either order, so prove the
  order on a pair that spans two tiers.
- **Prove a render change against frozen data, not the live air.** Signal drifts
  several dB between two grabs, so a shot taken before a change cannot be
  compared with one taken after it. Flip the code back, rebuild, and take both
  shots from the same fabricated fixture, then count pixels per hue bucket
  inside one channel's column: the mix should track the dB spans either side of
  each AP's peak there, and a column that is all one colour means everything
  else in it is being painted over. Read the produced image's own tabs and
  summary line as well — a view that follows the associated network can render a
  band other than the one the command line asked for.

A linear frequency axis (MHz, not channel number) is the honest one: it makes
2.4 GHz's overlapping channels overlap and 5 GHz's gaps visible. Take the band's
channel list from `iw phy` so the axis matches the radio, and draw the assumed
width as a stated assumption, not as a measurement.

Render it offscreen with no display (`QT_QPA_PLATFORM=offscreen
./build/airgraph --band 2 --settle 8 --grab out.png`, which waits for a real scan)
and histogram the graph area's saturated pixels by hue bucket.

## 6 GHz

Capability and observation are two different facts, and both need reporting.
An Intel AX210 advertises Band 4 fully (59 channels, 5955–7115 MHz) and the
regulatory domain can allow 5925–6425, yet five scans in a domestic setting
found zero 6 GHz APs. Nothing distinguishes "no 6E router nearby" from "the scan
skipped the band", so make the 6 GHz view one that is *allowed to be empty* —
"no 6 GHz APs heard" next to the phy's capability, never an error. Many Band 4
channels are flagged `(no IR)`: passive-scan only, so they answer only if an AP
is there. The phy is often `self-managed` (`country DE` under a `GB` global),
meaning wpa_supplicant owns the regulatory state — never suggest `iw reg set`.
