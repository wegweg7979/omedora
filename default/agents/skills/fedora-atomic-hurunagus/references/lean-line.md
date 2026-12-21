# The `:lean` line, and the hardware it has to serve

## Where it lives

`hurunagus-hyprland`: `Containerfile.lean` + `build_files/lean/build.sh` +
`build_files/lean/packages/{00-desktop,10-omarchy,20-apps,30-host}.txt`.
Publishes `ghcr.io/wegweg7979/hurunagus-hyprland:lean`; the flagship is untouched.
No resolver, no `EXCLUDED_PACKAGES`, no `dnf5 remove` trim block — every package is
named by the block that needs it. `install_weak_deps=False` image-wide (weak deps
were 705 MB of awscli/fluid-soundfont/nvidia-firmware on the measured build).
The kernel is the BASE's stock Fedora kernel — nothing is swapped — and full
preemption is a boot argument (`build_files/lean/kargs.d/40-preempt-full.toml`,
`kargs = ["preempt=full"]`), not a kernel to maintain: Fedora builds one kernel
with `CONFIG_PREEMPT_DYNAMIC=y` and `PREEMPT_LAZY` as its default model (see
`kernel-swap-and-omarchy-kernel.md`). The line used to `exec` the flagship's
`kernel|sign` phases; `lean/build.sh` now accepts `base|clean` only, and
`phase_base` rebuilds the initramfs because the base image builds one BEFORE the
payload's plymouth theme exists — dropping that block loses the splash silently.

Measured (throwaway `quay.io/fedora/fedora-bootc:45`, `rpm -qa` per block):
**1,454 packages / 5.79 GB built** (7.47 GB on disk) vs the flagship's
2,253 / 8.73 GB (13.6 GB on disk). The count grew from 1,447 when the boot-proven
service providers below were added and the `tuned`+`tuned-ppd` pair was swapped
for `power-profiles-daemon` — six packages net, and the size did not move. It grew
again to 1,455 with `rclone`, and then to **1,501** once the eleven commands the
Hyprland Lua config and the shell's QML actually invoke were named (parity sweep
below): that last +46 packages is feature weight, not bloat, and the line is not
"lean" until it is paid. The 1,470 / 6.47 GB in the ladder below is the
throwaway-container estimate, measured with weak deps ON — the built image is the
number that counts. Block deltas:
hyprland-no-session +260 (its X11/xcb/mesa closure; Hyprland is not in Fedora, so
an omedora-class COPR is unavoidable), sddm+greeter+Xwayland +105, 12 huru apps
+229, qemu/libvirt/virt-install +168, omedora +35, quickshell +26, flatpak +14,
cachyos kernel +13 → now the base's stock kernel plus `kernel-devel-matched`
+13. Verify names BEFORE committing a manifest line: `dnf -q list --available <names>` on
a live F45 host resolves them against the same repos in a second and prints the owning
repo — cheap enough to run every time, and it is what caught `bluez-plugins` (no such
package in F45; the plugins ship inside `bluez`, so the line would have failed the build
rather than shipped a bug). A container with all repos enabled (`RESOLVED=n/n`) is the
heavier version of the same check.

## What the bare base does NOT carry (name these explicitly)

`iwlwifi-mvm-firmware` · `iwlbluetooth-firmware` (**Bluetooth on every Intel box**
feeds from it: `/lib/firmware/intel/ibt-*`) · `git` · `which` · `igt-gpu-tools` (that is what ships `intel_gpu_top`; there is no
`intel-gpu-tools` package) ·
`mpv`/`ffmpeg` (negativo17 only) · `qt6-*-devel`/`vulkan-headers` · `libva-utils`
(`vainfo`) · `uwsm`/`hyprland-no-session`/`quickshell` (his omedora COPR carries a
newer quickshell than Fedora's 0.2.1) · and the D-Bus/daemon providers the boot
test proved: `power-profiles-daemon` (PowerProfiles — never `tuned-ppd`, see
below), `firewalld`, `avahi`, `lm_sensors`, `thermald`, `intel-lpmd`.

**The lean regressions all have this shape: `base-main` quietly supplies a PARTNER
package nobody named, the daemon it belongs to starts perfectly, and the feature is
missing.** The first workstation rebase onto `:lean` came up with no network and no
Bluetooth pairing, and every symptom named its own package in the journal:

- **`NetworkManager` alone is not networking.** `NetworkManager-wifi` is a separate
  package (it `Requires: (wpa_supplicant >= 1:1.1 or iwd)`, so one line brings the
  supplicant too). Without it NM starts, sees the radio and gives up:
  `manager: (wlp4s0): 'wifi' plugin not available; creating generic device`. Same
  pairing for `NetworkManager-bluetooth` (PAN/tethering).
- **`bluez` alone is the daemon plus `bluetoothctl`.** omarchy's own
  `default/systemd/user/bt-agent.service` execs `bt-agent`, which lives in
  `bluez-tools`: without it the unit fails to exec and restart-loops (24 times in the
  first minute) — adapter up, pairing UI dead. `bluez-obexd` is the phone
  file-transfer half. **There is no `bluez-plugins` package in F45** — the plugins ship
  inside `bluez` here; the flagship's `bluez-cups` is printing and stays out on purpose.
- **`dbus-monitor` ships in `dbus-tools`, not `dbus`.** `omarchy-system-sleep-monitor`
  execs it, and the shell's `Commons/InputMethodState.qml` watches it for the IME pill.
- **`wireless-regdb` ships `/lib/firmware/regulatory.db`.** Without it the boot logs
  `Direct firmware load for regulatory.db failed with error -2` and the stack stays on
  the world regulatory domain — which is what quietly costs 5 GHz / 6 GHz channels on
  the AX210/AX101 radios. It associates fine, so this one never presents as "wifi
  broken" and survives every boot test that only checks association.
- **`NetworkManager-config-connectivity-fedora` is what makes NM's connectivity check
  run at all.** 310 bytes, no deps, only
  `/usr/lib/NetworkManager/conf.d/20-connectivity-fedora.conf`. Without it
  `nmcli general status` reads CONNECTIVITY `unknown` instead of `full`, and omarchy's
  network panel branches on exactly that value (`Model.js`: `Portal → "portal"`,
  `Limited → "limited"`, `Full`, `None`), while `default/hypr/apps/captive-portal.lua`
  opens the floating sign-in window only when NM reports a portal — so it is the
  hotel/cafe Wi-Fi feature, not decoration. Its siblings `NetworkManager-adsl` and
  `NetworkManager-ppp` are safe to leave out: ADSL/PPPoA and PPPoE/DUN, neither used on
  any box in the fleet.

**Diagnosing a lean boot that came up broken is journal archaeology, not guessing.**
`journalctl --list-boots` finds the short boot, `journalctl -b -N --no-pager -o
short-precise > leanboot.log` dumps it, then grep the three shapes a package gap takes:
`exec: <cmd>: not found`, `Unable to locate executable '<path>'` /
`Failed at step EXEC spawning` (the unit could not even start, and repeats once per
restart), and the daemon's own refusal (`'wifi' plugin not available`). Then turn each
line into a one-line fix by asking the pulled image directly:
`podman run --rm --entrypoint /bin/bash $IMG -c 'command -v <cmd>; rpm -q <pkg>'`.
Do not touch the manifest before that grep: the box is running the config it will run
next time, so package gaps read exactly like config bugs.

**AirPlay / HomePod sinks are `pipewire-config-raop`, not `pipewire`.**The module
(`libpipewire-module-raop-discover`) ships in `pipewire-libs`, but only
`pipewire-config-raop` installs the symlink
`/usr/share/pipewire/pipewire.conf.d/50-raop.conf -> ../pipewire.conf.avail/50-raop.conf`
that loads it. Without that package the HomePods never appear as sinks —
`pactl list short sinks` shows no `raop_sink.*` at all — and discovery is mDNS, so
`avahi-daemon` must be running as well. This one was found on a booted box after the
user noticed the sinks were missing: **a `command -v` sweep cannot see a missing
STREAM OUTPUT**, so audio/video devices the fleet expects have to be checked with
`pactl`/`vainfo` on real hardware, not by package names.

**`avahi` without `nss-mdns` is half a resolver, and it reads as "the app is not
installed".** avahi-daemon publishes and answers mDNS; glibc still needs
`libnss_mdns4_minimal.so.2` before `<name>.local` may appear in the `hosts:` line, and
authselect only emits that token when the module is present. With avahi but not
nss-mdns, `getent ahostsv4 <peer>.local` returns NOTHING on that box while everything
else looks healthy (ping by IP, ssh, `systemctl is-active avahi-daemon` active) —
`fleetmsg` then reports every peer unreachable / "fleetmsg not installed", which is a
package gap wearing a missing-binary costume. The flagship's `omarchy-base.packages`
carries `nss-mdns` and the lean list carried only `avahi`, so the two lists had
silently diverged. Rule: for any package that only makes a FEATURE work, grep the
flagship list for its partner half, and prove the feature from its own data path on
a booted box rather than from `command -v`.

What it DOES carry, so do not list it as a cut saving: `curl`, `python3`, `tar`,
`gzip`, `unzip`, `atheros-firmware`, `brcmfmac-firmware`, `mt7xxx-firmware`,
`qcom-wwan-firmware`, `realtek-firmware`, `nvidia-gpu-firmware`, `cirrus-audio-firmware`,
`linux-firmware`. Firmware for absent hardware can only be dropped with an explicit
`dnf5 remove`, never by omitting a name.

## Fleet hardware (measured 2026-12-10 — per box, never generalised)

| box | CPU / iGPU | radio | what the image must carry |
|---|---|---|---|
| workstation | i9-12900HK / Iris Xe | Intel AX210 | iwlwifi-mvm-firmware |
| desktop | i5-4690K / HD 4600 (**Haswell**) | wired only | intel-vaapi-driver (i965) |
| laptop (.20) | MacBookPro11,1, i5-4278U / HD 5100 (**Haswell**) | Broadcom **BCM4360** | out-of-tree `wl`, layered on that host as `akmod-wl` + `rpmfusion-nonfree-release` — the standing layered-rpm exception; needs the image's `kernel-devel-matched` (stock Fedora kernel's headers) |
| mini (.81 dongle, .42 intel) | N100 / UHD | Intel **AX101 NGWi** CNVi + TP-Link Archer T3U (**Realtek RTL8812BU**, `rtw88_8822bu`) | iwlwifi-mvm-firmware |

Also measured, so nobody re-litigates it: the MacBook's camera has never worked
(`facetimehd` is out-of-tree, not in Fedora, and its firmware must be extracted
from macOS's `AppleCameraInterface` — cannot ship in an image); both of mini's
radios sit on the same AP/channel, which is the likely cause of the mDNS ambiguity
`fleetmsg` works around by pinning `.81`; no box has MediaTek or Atheros hardware.

## VA-API: two driver generations, not one

`libva-intel-media-driver` = **iHD**, Gen8+. `intel-vaapi-driver` = **i965**,
Gen4.5–9.5 (Haswell/Broadwell). The Fedora package is **not** `libva-intel-driver`
— that name is retired and resolves to nothing in F45, so a "fix" using it silently
leaves Haswell without decode. Verify with `rpm -qf /usr/lib64/dri/i965_drv_video.so`
and `vainfo` ("Intel i965 driver for Intel(R) Haswell"). Haswell hardware-decodes
**H.264 / MPEG2 / VC1 / JPEG only** — no VP9, no AV1, no HEVC — so YouTube on those
two boxes is software-decoded whatever the image ships.

## Decisions the user made

- `starship` **not wanted**; `herdr` and `lazygit` unused → all three out.
- **No `-devel` block**: he builds apps in containers (`distrobox`/`podman` are in
the image), so `qt6-*-devel`/`vulkan-headers`/`libstdc++-devel` (147 MB) are not
carried and `kernel-devel-matched` is kept *only* for the Mac's akmod (it
resolves to the same NEVRA as the base's `kernel-core`, so it never drags a
second kernel in).
- `hermes-desktop` (528 MB RPM, `/opt/Hermes One`, v0.7.7 from
`github.com/fathah/hermes-desktop`) is **not** in the lean line: the GUI in use is
built per-user from `~/.hermes/hermes-agent` (`Exec=/var/home/user/.local/bin/hermes
desktop --skip-build`), while the RPM's config dir `~/.config/hermes-desktop` has
not been written since 2026-11-02. It is a fallback, re-addable by URL in one line.
- `kde-connect` (70 pkgs / 186 MB) stays: paired iPhone + BT media keys.
- **No TigerVNC and no Xfce desktop for Hermes Agent Screen.** `hermes
  computer-use screen status` names the gap exactly (`packages missing → Xvnc,
  xfwm4, xfce4-panel, xfdesktop, xfsettingsd`); serving it would mean
  `tigervnc-x11-server` (**not** `tigervnc-server-minimal`, which ships no `Xvnc`)
  plus the Xfce core the screen renders — `xfce4-panel xfwm4 xfdesktop
  xfce4-settings xfce4-terminal xset dejavu-sans-fonts`, of which the rest of the
  documented Fedora row (`dbus-daemon xsetroot xdpyinfo xprop xorg-x11-xauth
  setxkbmap`) is already present — 26 packages / 68 MiB on a box that has GTK3.
  Declined: a whole second desktop on every box for one optional pane. Do not
  re-offer it as a manifest addition; if the screen is ever wanted it belongs to
  the one box that uses it, or to a sandbox terminal backend. This is only a
  manifest question at all because the pane's **Install on host** runs the package
  manager against a read-only `/usr` on a bootc box — the image is the only place
  a screen package can come from.

## Removing orphans: three traps, all hit for real

- `rpm -e --noscripts --nodeps=false <pkgs>` is **invalid** (`rpm: --nodeps=false:
option does not take an argument`) and a trailing `|| true` swallows it, so the
  "removal" removes nothing and the lint/size never change. Use plain
  `rpm -e --noscripts <pkgs>` with no flag at all.
- **dnf5 remove cannot express an orphan island**: asked to drop boto3 it pulled
  gtk4, flea and kde-connect into the transaction. rpm refuses on a real Requires,
  which is exactly the check wanted.
- **`rpm -q --whatrequires <pkg>` misses soname edges.** `wildmidi-libs` looks
  unrequired, but `gstreamer1-plugins-bad` needs `libWildMidi.so.2`, which wants
  `timidity++-patches`, which only the 186 MB `fluid-soundfont-lite-patches`
  provides — so that one stays. Always confirm with `rpm -e --test`, never with
  `--whatrequires` alone.
- Real removal that does work: `python3-boto3` + `python3-s3transfer` +
  `python3-botocore` (124 MB). They are in the **bare base** (Fedora cloud
  tooling), not weak deps, and only require each other.

## The build script must run with `-e`, and a package name is not a unit name

`set -ouex pipefail` (no `-e`) is a trap: a manifest entry that does not resolve
(`intel_lpmd` for the package `intel-lpmd`) makes dnf5 print `No match for argument`
and carry on, so the build is green and the thing is simply missing. Run
`set -euo pipefail` and let a typo go red. The same `-e` then catches the next
mistake in the same breath: **a package and its unit do not share a spelling** —
`intel-lpmd` ships `intel_lpmd.service` (underscore). `systemctl cat <name>` can
succeed for a name `systemctl enable` then refuses, so read the real unit out of
`rpm -qf /usr/lib/systemd/system/<unit>` on a box that already runs it.

## What `base-main` supplied and the lean manifest forgot (measured 2026-12-13)

A box rebased from `:latest` to `:lean` came up with no network, no Bluetooth and
a red Hyprland overlay. Every item was a package the *parent* had been providing
silently, so no manifest review could see it — use this table as the audit prompt
the next time a variant's package list is written:

| symptom | actually missing | evidence |
|---|---|---|
| no Wi-Fi at all (driver + firmware fine) | `NetworkManager-wifi` (`wpa_supplicant` comes in on its Requires) | `manager: (wlp4s0): 'wifi' plugin not available; creating generic device` |
| no BT pairing/menu while the daemon is healthy | `bluez-tools` — omarchy's `default/systemd/user/bt-agent.service` execs `/usr/bin/bt-agent` | unit fails to exec and restart-loops; `bluetoothd` and firmware are fine |
| `dbus-monitor: not found` spam, dead IME pill | `dbus-tools` | `omarchy-system-sleep-monitor` line 23 and the shell's InputMethodState |
| `Direct firmware load for regulatory.db failed`, 5/6 GHz limited | `wireless-regdb` | dmesg line; `iw reg get` shows world instead of the country |
| captive portals never detected | `NetworkManager-config-connectivity-fedora` | omarchy's network panel branches on NM's connectivity value (Portal/Limited) |
| **red Hyprland overlay: `unknown config key: plugin.<plugin>.<key>`** | `omarchy-hyprland-titlebars` (hyprbars) | `hyprctl plugin list` empty; omarchy loads `/usr/lib/omarchy-hyprland-titlebars/titlebars.so` |

Two structural lessons, not one-off omissions:

- **`hyprctl plugin list` is how a missing Hyprland plugin shows itself**, and an
  unguarded `hl.config({ plugin = { foo = … } })` in a user file turns every absent
  plugin into that red overlay. Ship the plugin rather than editing the user file —
  omarchy's own defaults guard with `if not hl.plugin.foo then`.
- **`podman-user-wait-network-online.service` fails after 90 s on lean and passes on
  the flagship** because `network-online.target` is PASSIVE and the flagship's
  `flatpak-system-install.service` is what Wants it, while lean disables that unit on
  purpose. Fix in the image: want the target from `multi-user.target` (no `After=`, so
  boot does not block) and enable `NetworkManager-wait-online`.

**A core per login from the SDDM greeter is aquamarine's teardown, not omarchy's.**
The greeter's Hyprland dumps a core at every successful authentication:
`#0 restateConnectors #1 CDRMAtomicImpl::commit #2 SDRMConnector::disconnect
#3 ~CDRMBackend #8 __cxa_finalize #13 exit`, `SIGSEGV SEGV_MAPERR` at `0x68`.
Released aquamarine 0.16.0's destructor calls `disconnect()` **and**
`conn.reset()` inside one loop, so the next disconnect's modeset walks a slot it
already nulled; upstream main disconnects all then clears (hyprwm/aquamarine#383,
#429, #430). Fix is a `Patch0` in `omedora/packaging/copr/aquamarine.spec` +
Release bump, not an omedora code change. Prove it on the box by
`journalctl -b 0 -k | grep -c segfault` → 0 and
`journalctl -b 0 | grep "Hyprland exited with code"` → `code 0`; the session log's
`session-c1.scope: Deactivated successfully` is the same evidence. **Do not grep
the full journal for the word "segfault" to check this** — the agent's own tool
command line gets journaled and matches itself, which reads as a live crash.

Rebase mechanics that cost a round: **`rpm-ostree rebase …:lean` answers `Old and new
refs are equal` whenever a `:lean` deployment already exists on the box** — an earlier
attempt's unbooted deployment counts. rpm-ostree compares ref STRINGS, never digests,
and `2026.3` has no `undeploy`, so rebase to the dated tag (`:lean-<date>-<sha>`) or
`:lean@sha256:<digest>` and un-pin to the floating tag once booted.

## The session test: what only a booted desktop shows

A preinstalled BIB disk with no accounts cannot be driven (root is locked, PAM
refuses an empty password), so bake one throwaway account with `--config` (working
file: `templates/bib-smoke-config.toml`). Then, from the host, drive the whole thing
with no extra tooling: `screendump /abs/path.ppm` over the QEMU monitor socket,
convert with ffmpeg (`-i shot.ppm shot.png`) — but wait a beat first, because
converting the instant the monitor returns reads a truncated PPM and ffmpeg dies
with `Error submitting packet to decoder: Invalid data found` — and send keystrokes
with `sendkey`
(`h`… one call per character, `ret`, chords as `shift-meta_l-b`). Serial console on
a pty (`-nographic` + `process_manage write`) is the way to read the journal and
`systemctl --user` from inside the logged-in session.

Proven this way, in order: SDDM greeter lists the user → password → Hyprland session
(bar with workspaces/clock/temperature/tray) → `hurureplay` payload replay + polkit
auth → `owed` wallpaper → `SUPER+RETURN` opens foot → `SUPER+SHIFT+B` opens
brave-origin. Bindings are Omarchy defaults: terminal is `SUPER+RETURN`, **browser
is `SUPER+SHIFT+B` or `SUPER+SHIFT+RETURN`, not `SUPER+B`** (ask the greeter-session
shell: `omarchy menu keybindings --print | grep -i browser`).

**The finding a container pass cannot make: a lean manifest must name the packages
whose D-BUS SERVICES the bar and units consume, not just the binaries they run.**
`ldd`, `systemctl cat` and `rpm -q` all passed, and the session then logged
`Could not launch service org.freedesktop.UPower.PowerProfiles … not activatable`
and the bar's power-profile widget was dead — neither Hyprland, omarchy nor the
payload pulls the provider. Same pass caught `firewalld` absent entirely, and
`avahi` (fleetmsg's mDNS) plus `lm_sensors` (the temperature pill) present only as
transitive deps. Rule: for every widget/unit in the design, ask which *service
name* it talks to and name the providing package explicitly; then boot the image
once before believing the manifest.

**Provider for `org.freedesktop.UPower.PowerProfiles` is `power-profiles-daemon`, not
`tuned-ppd`.** Both expose the name and `powerprofilesctl` (the payload's
`thord.powerprofile` README says either is fine), but `tuned-ppd` cannot start on a
freshly-baked disk: it writes `/var/log/tuned/tuned-ppd.log`, the directory is
created at boot as plain `var_log_t`, and SELinux denies `tuned_ppd_t` write on it —
`avc: denied { write } … tclass=dir permissive=0`, then
`Failed to start tuned-ppd.service`. On the flagship the dir already exists with
`tuned_log_t` (created by the base image), which is why the same service is fine
there and silently dead on a lean disk. `power-profiles-daemon` is the native
provider: no TuneD dependency, no log dir to mislabel. Nothing in the image or
payload calls `tuned-adm`.

Two more things the session showed and did not fix: `kdeconnectd`/`wireplumber` log
BlueZ + portal errors when there is no Bluetooth adapter (VM-only, not a defect), and
**flea ships its D-Bus service file under the wrong name** —
`com.thisisgm.flea.FileManager1.service` is not named after
`org.freedesktop.FileManager1`, so "show in folder" from other apps cannot activate
it. That is a spec fix in `wegweg7979/flea`, not an image change.

## A rebase on a lean image can lock the box out of every pull

`base-main` ships `/etc/containers/policy.json` (default `reject`, per-registry rules,
and an empty-prefix `docker` entry that accepts the rest). `fedora-bootc` ships none,
and ostree's `/etc` merge **deletes** a file the new deployment lacks — so the first
box rebased onto the lean line came up with no policy, and rpm-ostree refused to import
anything:

```
error: Preparing import: Fetching manifest: containers-policy.json specifies a
default of `insecureAcceptAnything`; refusing usage
```

One-way: no pulling means no fix by pulling, including its own next update. Three rules:

- Ship it as payload, byte-for-byte from the working image (`podman run --rm
  <flagship> cat /etc/containers/policy.json > system_files/etc/containers/policy.json`),
  and add it BEFORE any box rebases. Never hand-write it: a wrong rule locks every box
  out the same way.
- On an already-bitten box the old deployment is still on disk:
  `sudo install -Dm644 "$(ls /ostree/deploy/*/deploy/*/usr/etc/containers/policy.json | head -1)" /etc/containers/policy.json`.
- Read what the file actually enforces before claiming signature verification: on this
  fleet `ghcr.io/wegweg7979` is not listed, so our own pulls fall through to the
  empty-prefix `insecureAcceptAnything` entry — the image is signed and nothing checks
  it. Making that real means a `sigstoreSigned` rule plus the public key at
  `/etc/pki/containers/`, and it is not a change to make while a box is mid-rebase.

**Same mechanism, mild version: `:latest` ships `/etc/flatpak/remotes.d/flathub.flatpakrepo`
and `:lean` does not, so a rebase deletes it.** It qualifies exactly — image-owned (byte
identical to the deployment's `/usr/etc` copy) and unmodified — which is the condition
ostree removes a `/etc` file on. Harmless here only because the remote itself is
recorded in `/var/lib/flatpak/repo/config` (`[remote "flathub"]`), so installed flatpaks
keep updating; what is lost is flatpak's auto-add of the remote on a fresh install.
Restore with `sudo flatpak remote-add --if-not-exists --system flathub
https://dl.flathub.org/repo/flathub.flatpakrepo`, or ship the file in the lean payload
beside `policy.json`. **Before any variant rebase, enumerate the image-owned files the
new tree lacks** — `/usr/etc` is readable without root, so `diff -r /usr/etc /etc` over
the directories that matter answers it — and decide per file. That is the whole
policy.json lockout class, not a one-off.

**The `/etc` merge keeps a stale file just as readily as it deletes a missing one, so
a package fix can land and still not take effect.** Here `/etc/nsswitch.conf` is a
symlink to authselect's generated `/etc/authselect/nsswitch.conf`: if that file
predates the change, a rebase carries it forward, and `authselect current` can list
`with-mdns4` while the file it manages has no `mdns4_minimal` token — which is exactly
how a box keeps failing a lookup the new image supposedly fixed. Diagnose from the
EFFECTIVE file (`grep ^hosts /etc/nsswitch.conf`), not from the feature list and not
from the template under `/usr/share/authselect/`; regenerate on the box with
`sudo authselect apply-changes` (root there — an image cannot rewrite a `/etc` that
already exists on every host).

## Building a bootable disk and booting it

`bootc-image-builder` (cached at `quay.io/centos-bootc/bootc-image-builder:latest`)
needs **`--rootfs btrfs|ext4|xfs`**: no Fedora or ublue image configures a default
(`/usr/lib/bootc/install/` is empty in all of them), and without the flag it dies
with `cannot build manifest: … missing required info: DefaultRootFs`. The CLI has
a `build` subcommand and no `--local`. **BIB runs as root and reads ROOT's podman
storage — it no longer pulls.** So the image has to be loaded into root's store by
the USER's `podman save`: `podman save localhost/<img>:<tag> | sudo podman load`.
Putting `sudo` on the *save* side looks in root's storage instead, delivers an
empty stream, and BIB then answers `image not known` with a `Refreshing volume …
file exists` lock line from the earlier killed run. Config gotchas:
`[customizations.kernel] append` is a **string** (a list fails to decode), and
`groups = ["users"]` fails with `useradd: group 'users' does not exist` —
`fedora-bootc:45` has no `users` group at all (22 groups, `wheel` only).

A BIB-built disk has **no accounts and root is locked** (empty password refused by
PAM), so the session cannot be driven without a baked user. Working qemu recipe:
`-machine q35,accel=kvm -cpu host -m 4096`, OVMF_CODE.fd plus a *copied* vars
file, `-drive …disk.qcow2,if=virtio,format=qcow2,snapshot=on` (never write the
pristine image), `-vga virtio -display none`, `-nographic` for the serial console
and `-monitor unix:…,server,nowait` for `screendump` / `sendkey` (Ctrl-Alt-F2 to
reach a text VT). Stop it with `process_manage kill` on the background session —
`pkill -f` with the disk path matches your own wrapper shell and kills the turn
mid-command. Proven this way: UEFI boot, kernel `7.3.8-1.cachyos1`, `multi-user`
and `graphical.target` reached, `sddm` and `virtqemud` active, and the Hurunagus
SDDM theme rendering on Wayland (screendump → ppm → png → look at it). Not provable
in a VM: VA-API (no Intel GPU), the Mac's `akmod-wl`, multi-monitor.

## Publishing `:lean` without touching `:latest`

`.github/workflows/build-lean.yml` is **`workflow_dispatch` only** — no push, no
schedule — so nothing can publish `:lean` by accident while `:latest` keeps building
from the flagship Containerfile. Two mechanics make it small:

- The Justfile gained a seam instead of a duplicated build recipe: `build` now runs
  `podman build … --file "${CONTAINERFILE:-Containerfile}"`, and the lean workflow
  exports `CONTAINERFILE=Containerfile.lean`. Unset means flagship, so the existing
  pipeline is byte-for-byte unchanged and `just check` stays green.
- The workflow copies the flagship's non-negotiables rather than inventing new ones:
  the SB key travels only as a podman build **secret** (missing key = hard fail, never
  publish an unsigned kernel), and `cosign sign` runs on the pushed digest.
- **`sudo podman push` to GHCR answers 403** (`… Requesting bearer token: invalid
  status code from registry 403`) even though the login step succeeded: the credential
  lives in the runner user's environment (`REGISTRY_AUTH_FILE` / `XDG_RUNTIME_DIR`) and
  plain `sudo` drops it, so root's podman pushes anonymously. The flagship line is
  `sudo -E podman push` — copy the `-E` and leave a comment saying why.

`workflow_dispatch` needs the file on the DEFAULT branch, so it only becomes
runnable after a push to main — and that same push runs the flagship build. With one
workflow per push there is no way to publish only the lean line from a branch. Then
`gh workflow run build-lean.yml`, and `gh run view <id> --json
status,conclusion,jobs -q …` to see which step is live.

**Prove the artifact, not the run's colour.** The build lands in ~11-13 min, so watch
it out of band (`gh run watch <id> -R wegweg7979/hurunagus-hyprland --exit-status` in
a background terminal) and then check two things: `gh run view <id> --log | grep -i
'<package>'` must show the package inside an `Installing:` block and a
`[n/N] Installing <pkg>` progress line — a green run whose log never names it means
the manifest edit sat in a block that phase does not install — and
`skopeo inspect --no-tags --format '{{index .Labels "org.opencontainers.image.version"}}' docker://ghcr.io/wegweg7979/hurunagus-hyprland:lean`
must read `latest.<date>-<pushed sha>`. That sha is the only thing tying the published
tag to your commit: the workflow builds the default branch itself, so a dispatch on
the wrong tip publishes a correct-looking image without your change in it. Note the
side effect of the same push: `build.yml` ignores only `**/README.md`, so a lean-only
or payload-only commit also spends a full `:latest` rebuild — put **`[skip ci]` in the
commit body** for those, confirm no `Build container image` run appeared, then
dispatch `build-lean.yml` yourself.

**A fix found while the build is running needs a cancel, not a second push.**
`build-lean.yml` builds the default branch as of dispatch, so a commit pushed mid-run
lands in no image: `gh run cancel <id>`, re-dispatch, and confirm the new run's
`headSha` is your tip (`gh run list --json databaseId,headSha`) before spending the
11-13 minutes. Otherwise the artifact passes every check you run — including `rpm -q`
on the pulled tag — and is still missing the package you just added.

**Strongest proof: read it out of the artifact.** `podman pull -q
ghcr.io/wegweg7979/hurunagus-hyprland:lean` is a DELTA pull when that tag is already in
local podman storage (previous lean images stay cached as ~7.7 GB tags), so it costs
minutes rather than a full download — then use the image's own binaries against it:

```bash
IMG=ghcr.io/wegweg7979/hurunagus-hyprland:lean
podman image inspect $IMG --format '{{.Digest}}'          # must equal the signed digest
podman run --rm --entrypoint /usr/bin/rpm $IMG -q <pkg>   # package really baked
podman run --rm --entrypoint /bin/cat $IMG /usr/share/xdg-desktop-portal/portals/gtk.portal
podman run --rm --entrypoint /bin/cat $IMG <payload path>  # payload file really shipped
```

A log line proves dnf installed something into a layer; only this proves what the
pulled tree contains, which is the claim the user is actually making about a box.

## Audit the BUILT image against the FEATURE list, not the package list

Before calling the line complete, sweep the design's inventory inside the built
container with `command -v` for every tool it names. A manifest review cannot see:

- **features delivered by `build.sh` curl blocks** — `bgutil-pot`, and `cliamp` (a
  release binary: no package, no manifest line, so it disappears silently; also worth
  re-asking whether it is still wanted at all),
- **packages that only arrive as transitive deps** (`toolbox` under `distrobox`,
  `qemu-user-static` under `qemu-kvm`).

Measured here: the package audit came back clean while **`rclone` — the two FUSE
cloud mounts — was missing from every manifest**. One `for b in …; do command -v $b;
done` loop found it and simultaneously proved the absences that were intended.

### The stronger sweep: what the session's own scripts CALL

The feature list is the agent's memory of the design; the scripts are the ground truth,
and a booted box can prove the difference. A box can "work" while Hyprland itself
complains about missing Hyprland utilities, because a package list cannot contain what
was never in it:

1. Walk `/usr/share/omarchy/{bin,shell,default/hypr}` **and `default/systemd/**`** and
   extract every command token (line start, and after `|`, `&&`, `;`, `$(`, `exec`). That
   yields hundreds of names, most of them QML/Lua identifiers. The unit files matter:
   omarchy's `default/systemd/user/bt-agent.service` execs `bt-agent`, and a sweep that
   skips `default/systemd` misses it while the unit restart-loops on a box whose adapter
   is up — QML string literals name commands too (`dbus-monitor` in
   `Commons/InputMethodState.qml`). `Exec=` in a unit and a `Process.command` in QML are
   both manifest obligations.
2. Keep only the tokens that are real executables on a KNOWN-GOOD box (the flagship):
   `shutil.which(c)`. This is the step that removes the noise, and it is why the
   comparison needs a working reference rather than the lean image alone.
3. Ask the lean box which of those are missing (one `while read c; do command -v` loop,
   fed over ssh or into `podman run`). **Do not interpolate the list into `ssh`**: a
   `while read … ; do ssh box …` loop has `ssh` eat the loop's stdin, so exactly one
   line gets tested and the loop exits looking successful, and
   `ssh box "for d in $(…); do …"` dies on the first soname containing `()`
   (`libgtk-3.so.0()(64bit)`). Ship the list and a three-line script instead —
   `scp deps.txt check.sh box:/tmp/ && ssh box 'bash /tmp/check.sh'` survives both. Measured: 575 tokens, 74 missing on the first
   pass — of which **eleven were real gaps**: `hyprland-guiutils` (Hyprland's own
   dialogs, the visible complaint), `hyprland-preview-share-picker`, `hyprsunset`
   (nightlight service), `fcitx5` + `fcitx5-configtool` (the IME),`just` (`ujust` and
   the Lua monitor helpers shell out to it), `ImageMagick` (the background plugin
   processes stills with `magick`), `pulseaudio-utils` (`pactl`), `tmux`, `lua`,
   `wtype`.

The other 63 are correct to be missing, and saying why is part of the audit: dropped
features (`firefox`, `cliamp`, `dotnet`, `tailscale`, `voxtype`, printing, fingerprint,
`ibus-hangul`), per-user installs (`gh`, `hermes`, the agent CLIs), `sbverify` (the sign
phase installs it, so it is absent only in unsigned builds), standalone Omarchy apps
nobody launched (`hype`, `omacalc`, `monologue`, `signed`), and positional
noise from QML/Lua. **`omasnap` sat in that residue once and was not benign** —
`omarchy-capture-screenshot` execs it, so filing an unfamiliar token under "standalone app,
nobody launches it" is exactly how the sweep hides a real gap. Grep the token's callers
(`grep -rn '<token>' /usr/share/omarchy /usr/bin/omarchy-*`) before putting it in the noise
column. Turn the residue into a committed `intentional-absent.txt` if this
becomes a build gate; until then the sweep is a manual last step before publishing.

## Reading a rebase diff: "N downgraded" is the build's repo snapshot, not the commit

`rpm-ostree status` on a staged upgrade prints counts like `36 upgraded, 8 downgraded,
2 added`, and the downgrades are the line worth explaining before he reboots.

1. Dump both trees: `podman pull` the booted deployment by DIGEST (keep the tag for
the new one), then `podman run --rm --entrypoint /usr/bin/rpm <img> -qa --qf '%{NAME}
%EVR}\n'` for each. Diff in Python, never by string: **comparing EVR as text mislabels
a real upgrade as a downgrade** (`xcb-imdkit 1.0.9-7 → 1.0.11-1` sorts lower), which is
why the image diff can show one MORE downgrade than rpm-ostree counted.
2. For each downgraded name ask a live F45 host what the repos carry now:
`dnf list --showduplicates --available <pkg>` prints every version with its repo
(`fedora`, `updates`, `updates-archive`). `--showduplicates` goes AFTER the
subcommand — `dnf repoquery --showduplicates` is rejected, and misplaced flags make
the query print nothing rather than fail usefully.
3. Read the build log's package table, which names the source repo per package
(`qt6-qtbase 0:6.11.2-3 fedora` next to `neovim 0.13.0-2 updates`). One transaction
mixing `updates` packages with `fedora`/`updates-archive` ones means that builder's
`fedora-updates` metadata lagged the newest Bodhi pushes — a slow metalink mirror,
not a pin (`Containerfile.lean` and `lean/build.sh` pin no snapshot) — and there is no
`Downgrading:` line because dnf simply resolved lower.

Judge by what moved: KDE/Qt/plasma/fcitx release bumps one notch down while hyprland,
mesa, systemd, glibc and the kernel stay put is harmless, and the next build jumps
forward again. Report the package table with that verdict instead of "it looks fine".

**Staging on a fleet box is his keystroke.** `sudo -n rpm-ostree upgrade` over ssh
answers `a password is required`, so hand him
`ssh <box> 'sudo rpm-ostree upgrade && rpm-ostree status'` and verify from the status
he pastes back (digest + `latest.<date>-<sha>` + the diff), rather than burning turns
trying to drive it.

## Moving a live box onto `:lean`, and answering "will I lose X?"

1. **Answer data questions from the mount layout, not from reassurance.** A rebase
   replaces `/usr`, three-way merges `/etc`, and does not write `/var` (or `/var/home`)
   at all. Browser profiles (`~/.config/<Vendor>`, `~/.var/app/*`), flatpak installs
   (`/var/lib/flatpak`), podman storage and keyrings therefore survive by construction;
   what changes is *which binaries exist*. The `/etc` merge is the only deletion surface
   a rebase has.
2. **A browser that looks "reset" usually was not.** Two mechanisms produce that symptom
   without any loss: an rpm↔flatpak swap points the app at a different profile root
   (`~/.config/<Vendor>` vs `~/.var/app/<id>/config/<Vendor>`), and a missing
   `gnome-keyring` / `gnome-keyring-pam` / `libsecret` breaks Chromium-family decryption
   of cookies and saved passwords. Check both before announcing a risk: resolve the
   profile root each line would use, and read `os_crypt` out of `Local State` — no
   `encrypted_key` means the profile is not keyring-encrypted, so there is no
   decrypt-loss path to warn about.
3. **`rpm-ostree rebase` compares REF STRINGS, never digests.** If the target ref string
   already exists in the deployment list — a previous attempt's unbooted `:lean`
   deployment is enough — the rebase is refused as a no-op:
   `error: Old and new refs are equal: ostree-image-signed:docker://…:lean`, even when
   the tag now points at a newer commit. `rpm-ostree 2026.3` has no `undeploy`, so change
   the string instead: rebase to the dated tag the lean workflow publishes
   (`:lean-<date>-<sha>`, same digest as the floating tag) or to `:lean@sha256:<digest>`,
   and boot from that.
4. **Un-pin right after the first good boot.** A dated tag or digest origin never moves,
   so `sudo rpm-ostree rebase …:lean` once booted (the string differs now, so it is
   accepted) yields a deployment with the floating origin on the same commit; after that
   every build arrives by plain `rpm-ostree upgrade`.
5. **Do not attribute everything on screen to the rebase.** The SDDM greeter runs its own
   compositor (`Hyprland --watchdog-fd 4 --config /usr/share/sddm/hyprland.lua`, owned by
   the `sddm` uid, not the user's), and it SIGSEGVs a few seconds in before SDDM falls
   back to the real session — on the flagship as readily as on lean, so with equal
   `hyprland` versions and identical config files it is neither a regression nor the
   user's config. Confirm from `coredumpctl list --no-pager` (`UID` and `Command Line`
   columns) before blaming an image; the dump belongs to `sddm`, so a user-shell
   `coredumpctl info` prints only the module list and the stack needs sudo. Same
   discipline for `hyprctl configerrors`: empty on the working boot with the identical
   config means the config is innocent and the complaint came from somewhere else.
   Classify any failing unit the same way — count the same line in an earlier flagship
   boot before fixing it: `journalctl -b -2 --no-pager -o cat | grep -c '<unit>: Failed'`.
   That is what separated the dbus-monitor denial and the podman wait unit from the
   real package gaps, and it is the difference between a fix and a wildcard change.

## Lean does not rebuild on push, and weakness is silent

**`build-lean.yml` is `workflow_dispatch` only.** Measured 2026-12: a commit that changed
`build_files/lean/packages/30-host.txt` produced a flagship run and **no** lean run at all
(`gh run list --workflow build-lean.yml` still showed the previous one at an older commit).
So a lean fix is invisible until someone dispatches it
(`gh workflow run build-lean.yml --ref main`), a lean box can trail the repo by weeks, and
"I fixed it in the package list" is not the same claim as "lean has it". After any lean
change: dispatch by hand, watch it, then prove the binary inside the PUBLISHED image —
`podman run --rm --entrypoint /bin/sh ghcr.io/wegweg7979/hurunagus-hyprland:lean -c 'command -v <binary>'`
— never in the manifest alone. `-f fresh=true` only when a package layer must be rebuilt.

**The shape behind every lean feature gap: the wrapper ships, its backend does not.** Lean
carries the desktop's *front* half — the script, the panel, the unit, the daemon — and not
the tool that half calls, so the feature dies with nothing in the log. Four measured
instances of one class: `speech-dispatcher` without `speech-dispatcher-utils` (no
`spd-say`, urgent pages silent), `brightnessctl` without `ddcutil` (external monitors: the
wrapper hands them to `omarchy-brightness-display-ddc`, which execs a missing `ddcutil` and
exits 1, so the brightness keys do nothing), `avahi` without `nss-mdns` (`<name>.local`
resolves nothing while every daemon looks healthy), and `grim`/`slurp` without `omasnap`
(`omarchy-capture-screenshot` ends in `exec omasnap --notify …` and `omarchy-clipboard-open`
execs it for an image on the clipboard, so PRINT and the screenshot menu row do nothing at
all and nothing is logged — lean named the pre-4.5 capture tools and omitted the one 4.5
calls). Each was named on `omarchy-base.packages` and absent from the lean lists.

- **The audit unit is a CAPABILITY, not a package**: for each thing the desktop does, name
  the script/unit/widget that does it, then the binaries that half calls, and check those
  binaries inside the built image with `command -v`. A wrapper that exists proves nothing.
- **`rpm -q --whatrequires <pkg>` answering *nothing* on the flagship means it must be named
  on BOTH lists.** Weakly-satisfied packages (`speech-dispatcher-utils`, `nss-mdns`) arrive
  there by luck and leave the flagship the same way on a metadata-only rebuild.
- **A package can be the permission, not only the binary.** `ddcutil` also ships
  `60-ddcp-i2c.rules`, which is what gives the seated user the ACL on `/dev/i2c-*`; without
  it the devices stay `crw------- root root` even if something else could drive them.
  Compare across boxes in one line: `ls -l /dev/i2c-0` (flagship `crw-rw----+`, lean
  `crw-------`) plus `rpm -q ddcutil` on the lean box.
- **Diagnose a "feature does nothing" report by comparing the two lines first**, not by
  reading manifests: `/usr/lib/os-release` (`NAME`/`OSTREE_VERSION` — `hurunagus-hyprland-lean`
  vs `hurunagus-hyprland`), then `command -v <backend>` on both boxes.
- **The gate now ships: `build_files/capabilities.tsv` + `build_files/check-capabilities.sh`.**
  `capabilities.tsv` is one line per feature — `feature<TAB>binary<TAB>why` — naming the
  binary a user's key actually calls; `check-capabilities.sh` reads it and fails the build
  listing every miss with its reason. It runs as the LAST step of `phase_base` in both
  `build_files/lean/build.sh` and `build_files/build.sh` (`bash /check-capabilities.sh
  /capabilities.tsv` — `COPY build_files /` puts both files at the image root), so one list
  answers to both lines and a feature cannot land on one without its backend.
  - Adding a feature = add its package to BOTH lists plus one row here. A row for a tool the
    payload never calls only invents work.
  - Dogfood it against a booted box before trusting it: `bash
    build_files/check-capabilities.sh build_files/capabilities.tsv` on the lean host
    reproduced exactly the two known gaps (`ddcutil`, `spd-say`) and nothing else, and
    returned 0 for a list that box satisfies.
  - It proves a BINARY exists, never that a stream or a device works: RAOP sinks
    (`pipewire-config-raop`), `vainfo`, `pactl list short sinks` and udev permissions still
    need a booted box.
  - **A row can be stale and let the gate pass on a DEAD feature.** A row states the binary
    the wrapper execs TODAY, so re-read the wrapper's `exec` line before trusting it:
    `build_files/capabilities.tsv` still carries `screenshot grim omarchy-cmd-screenshot`,
    which passes on lean because `grim` is in `00-desktop.txt` — while the command a key
    actually calls is `omarchy-capture-screenshot`, whose exec is `omasnap` (not installed).
    When a feature is reported dead, open the script the keybinding / menu row names
    (`/usr/bin/omarchy-<cmd>`), read its `exec` / `exec omasnap`-style line, `command -v` THAT
    binary and `rpm -q` its package, then grep both manifests for the package. Fix the row
    together with the package so the gate cannot stay green on the next omission.
  - **A keypress that does nothing logs nothing** — there is no journal trace for a missing
    exec target. Diagnose from the wrapper, not the log.
  - **A fifth shape has no binary to `command -v` at all: a feature discovered through an
    XDG registry entry.** Flea never decodes a grid thumbnail itself — it looks the MIME
    type up in `/usr/share/thumbnailers/*.thumbnailer` and runs that entry's `Exec=` — so
    on lean every photo and PDF showed blank, with no error, while `ffmpegthumbnailer` and
    a `libheif` entry (whose `TryExec=heif-thumbnailer` is not in the package) made the
    list look covered. `ls /usr/share/thumbnailers` and `dnf5 repoquery -l <pkg>` to see
    which entries a package actually ships; the Fedora split is `glycin-thumbnailer`
    (images — `glycin-loaders` alone has no `.thumbnailer` file) + `evince-thumbnailer`
    (PDFs, ~16 KB; flagship got it via `evince`). Neither shows up in the capability sweep
    because no script names the program. Detail: `references/flea-port.md`.
  - **Two read-only diagnostics that waste a turn on this host:** `rpm-ostree status` has no
    `--no-pager` flag (unlike journalctl/systemctl), and a broad `journalctl --user | grep
    <word>` drowns in hermes `systemd-run` scopes that journal the agent's whole command
    line — filter with `-t <tag>`, `-u <unit>`, or an exact message fragment, and never
    grep the full journal for a word your own command contains (it matches itself).

### Requirements, not parity (the line's direction)

**Lean is the intended end state; the flagship retires once lean covers his needs.** A lean
gap is therefore decided against the FEATURE inventory (`docs/feature-inventory.md` and its
KEEP/CUT verdicts), never against flagship parity. Measured: the installed sets differ by
**794 packages** (2,252 vs 1,536), and most of that is flagship weight lean is right to
lack — 140 `*-devel`, 137 `default-fonts-*` language packs, the CUPS printing tree (already
`cut` in the inventory), and the GNOME block (`gnome-control-center`, `orca`,
`gnome-disk-utility` …) that a `fedora-bootc` base cannot even carry. Reconcile group by
group before touching a list, and label each one: real gap / deliberate cut /
flagship-only weight / needs a decision.

**A package named on the flagship is not evidence that anything calls it.** Grep the
payload for the call before adding a binary to the lean lists or to `capabilities.tsv`:
`pamixer` sits in `omarchy-base.packages` while the bar's volume path is `wpctl` + `pactl`
(`Commons/UntypedInput.qml`), and `omarchy-read` falls back through `paplay` → `pw-play` →
`mpv` — both looked like missing audio halves and neither is. Ask the same question the
other way round to find the real ones: `grep -rn '<tool>' /usr/share/omarchy
/usr/share/omarchy/default/systemd`.

**An app that shells out to a tool must resolve it and say so when it cannot.** The same
wrapper/backend class from the app side: a detached child with `>/dev/null 2>&1` hides a
missing program completely (fleetmsg's urgent speech called an absent `spd-say` for weeks).
Search explicit candidate paths first (`/usr/bin`, `/usr/sbin`, `/usr/local/bin`) then
`QStandardPaths::findExecutable`, fall back to the engine underneath (spd-say → `espeak-ng`),
and emit one journal line when nothing resolves — and unit-test that whatever the resolver
returns is executable.

**Quote digests, version labels and run ids only from output printed in the same turn.**
They cannot be reconstructed from memory — reciting them produced a report that had to be
retracted mid-answer; re-run the one-liner (`skopeo inspect …`, `gh run list --json`) and
paste from that.
