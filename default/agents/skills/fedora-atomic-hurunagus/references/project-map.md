# Hurunagus/Omedora project map — load this FIRST

Orientation for this user's Fedora-atomic work: what the names mean, where the
code lives, which boxes exist, and which of them a session may touch. This is
the material that used to sit in agent memory; it lives here now so it loads on
the tasks that need it instead of on every turn.

## Vocabulary

- **omedora** — a Fedora/ostree rebase of Omarchy: an RPM literally named
  `omedora` (`0.3.0-beta.x`, tracking the Omarchy 4.5 base) that installs
  `/usr/share/omarchy`. It is how Omarchy's Hyprland desktop reaches Fedora
  atomic hosts. Source checkout: `/var/home/user/omedora-inspect` (GitHub
  `wegweg7979/omedora`).
- **hurunagus** — the user's image-family name. `hurunagus-hyprland` is the
  FLAGSHIP, actively developed variant; the bare `hurunagus` repo is dead and
  archived on GitHub (its old local clones are deleted).
- **hurubase** — the safe rebase helper: `~/Documents/GitHub/hurunagus-rebase`,
  standalone and deliberately NOT inside omedora, because not every hurunagus
  variant ships omarchy/omedora, so nothing in it may call `omarchy-*`.
- **omarchybazzite** — the same Omarchy desktop on a **Bazzite** base
  (`ghcr.io/ublue-os/bazzite`, CachyOS kernel) instead of ublue base-main.
  Checkout `/var/home/user/OmarchyBazzite`, published as
  `ghcr.io/wegweg7979/omarchybazzite:latest`; boot-verified working.

## Disk layout (which checkout is which)

| Path | What it is |
|------|------------|
| `/var/home/user/hurunagus-hyprland` | Working clone of the flagship image repo (`github.com/wegweg7979/hurunagus-hyprland`). |
| `~/Documents/GitHub/hurunagus-silverblue` | The mini box's line (Silverblue + Niri + DMS). |
| `/var/home/user/omedora-inspect` | omedora source used for inspection/porting. |
| `~/Documents/GitHub/hurunagus-rebase` | hurubase, standalone helper repo. |
| `/var/home/user/OmarchyBazzite` | Omarchy-on-Bazzite variant (Vocabulary). |

The SKILL.md "user's 7 repos" table carries the full repo list; the gotcha about
TWO hurunagus-hyprland clones (and how to tell which one built the running host)
is there too — read it before editing any checkout.

### omarchybazzite: what the image actually contains (read off the image)

- **No human user.** `/etc/passwd` has no uid ≥ 1000, and `disk_config/disk.toml`
  customises only the filesystem — so a qcow2 built from that config alone boots to
  SDDM with nobody able to log in. Inject a test user through a throwaway BIB
  config kept in gitignored `output/`, never through a repo edit (recipe in
  `references/virtualization-host.md`).
- **SDDM is the enabled display-manager**, and the session file it offers is
  `hurunagus.desktop` (Bazzite's `gnome.desktop` is there too) — so an autologin
  entry needs `Session=hurunagus`.
- Still a bootc/ostree image on the Bazzite parent: `PRETTY_NAME="OmarchyBazzite"`,
  `IMAGE_ID=bazzite-45.<date>.1`, and `VERSION="45.<date>.1 (Kinoite)"` — the
  Kinoite token in `VERSION` is Bazzite's parentage showing through, not a bug.

## Editing rule: `/usr` is read-only

The running host is a bootc/rpm-ostree image (`hurunagus-hyprland`), so `/usr`
(including `/usr/share/omarchy`) is read-only. **Distro-level changes go into
the omedora repo — never hand-edit `/usr/share`.** `/etc` is editable, `/var` is
left untouched by rebases (which is why hurubase keeps state in
`/var/lib/hurubase/state`).

## Apps on this host that are NOT in the image

The user's own apps are Flatpaks (`flatpak list --columns=application`) or
`~/.local/bin` shims, so a trim or a rebase never touches them. Three rules
before working on one:

- **A sandboxed app cannot use `/usr` paths for its plugins.** The DAW here is
  Bitwig Studio (`com.bitwig.BitwigStudio`); VST3 plugins go in `~/.vst3/` — the
  VST3 spec's per-user location and one Bitwig scans by default, and the only
  option anyway given the read-only `/usr` above. Per-app state lives under
  `~/.var/app/<app-id>/config/`.
- **Prove the sandbox can see a host path instead of assuming it.** That flatpak
  carries `filesystems=…;host;`, so host paths appear unchanged inside it:
  `flatpak run --command=ls com.bitwig.BitwigStudio -la /var/home/user/.vst3/`,
  and `flatpak run --command=ldd com.bitwig.BitwigStudio <plugin.so>` catches a
  plugin that resolves against the host but not against the runtime's libs.
- **A `~/.local/bin` file shadows the image's command of the same name** — it is
  ahead of `/usr/bin` and `/usr/sbin` on PATH. Some are deliberate (the
  `powerprofilesctl` shim exists because Fedora's tuned-ppd ships no CLI), but a
  stale hand-written override is invisible until the command misbehaves: diff
  `~/.local/bin` against `/usr/bin` + `/usr/sbin` and check `command -v <cmd>`
  resolves where you think it does before debugging the command itself.

## Hosts (ssh aliases)

| Alias | Address / notes |
|-------|-----------------|
| `workstation` | **This host** (the one agent sessions run on). Desktop chassis, no system battery. Displays: 2x1920x1080 — HDMI-A-2 (Acer V227Q) at 0x0, HDMI-A-1 (Philips 27E1N1200A) at 1920x0 — measured 2026-11-21: HDMI-A-1 at **120 Hz**, HDMI-A-2 at **100 Hz**, `vrr False` on both. Hyprland composites both at those rates, which is a fixed GPU cost behind any "why is the iGPU busy" question (measured: the render engine sat at ~28% with huruwave idle and panel-covered). A third panel, an Acer K272HL, is gone but still owns workspace block 0 in `~/.local/state/omarchy/monitor-workspaces`, so the live monitors run on ostree workspace ids 11-20 / 21-30 (each bar still labels its own block 1-10). |
| `desktop` | .24 — libvirt gid 959, `user` already in the group (verified: `virsh -c qemu:///system list --all` returns a clean empty table). |
| `laptop` | .20 — the ONE box where the user allows a layered RPM, for Wi-Fi drivers; layering stays forbidden everywhere else. |
| `mini` | .149 — Intel N100 / DeskMini. **Also on the `hurunagus-hyprland` F45 line** (verified: same image digest as workstation/lounge, `latest.20261118-25f27a6`) — not the F44 silverblue line, libvirt gid 962, `user` **not** in the group → `sudo usermod -aG libvirt user`. |

### workstation silicon (Minisforum Venus NAB9, board `AHBNB`)

- i9-12900HK (Alder Lake-H, 14C/20T), 32 GB DDR4-3200 **SO-DIMM** (2 slots), Iris
  Xe (Alder Lake-P GT2), 2x I226-V 2.5GbE, Wi-Fi 6E AX210, 1 TB Kingston OM3PGP4 NVMe.
  The RAM generation comes from the NAB9 spec, not from the host — SPD/DMI needs
  root (`sudo dmidecode -t 17`), so confirm there before betting on a carry-over.
- The user runs it in a **deliberate low-power profile** (RAPL PL1 35 W / PL2 45 W,
  `intel_pstate` EPP `power`). Local benchmark, thermal and sustained-throughput
  numbers therefore understate the silicon: when comparing this box against other
  hardware use published spec ratings, not a local run, and do not read the low
  clocks as a fault.
- Anything sourced for this box should be checked against DDR5 LGA1851 upgrades:
  its DDR4 SO-DIMM cannot carry over.

### workstation display hardware (Minisforum NAB9, Alder Lake-P / Iris Xe)

- Video out is **2x HDMI + 2x USB-C in DP alt mode** — the `card1-DP-1` /
  `card1-DP-2` DRM connectors ARE the USB-C ports (hardware mux, no firmware
  involvement). There is **no USB4/Thunderbolt host**: one xHCI controller in
  `lspci`, no TB/USB4 device, and no `typec`/`ucsi`/`tcpm` driver loaded. ODM
  SSDT is named `TbtTypeC`, which is where reseller "USB4" claims come from.
- **VRR on this GPU is DP/eDP only, never HDMI.** i915's
  `intel_vrr_is_capable()` handles `eDP`/`DisplayPort` and `default: return
  false` for HDMI (upstream comment: "currently we support VRR only for
  DP/eDP"; HDMI 2.1 VRR is BMG/LNL-and-later). So on the HDMI-connected panels
  `vrr_capable` is 0 and `monitor=...,vrr,1` is a silent no-op.
- Both panels DO advertise adaptive sync (AMD VSDB: Philips 27E1N1200A 48-120Hz,
  Acer V227Q E3 48-100Hz; both also have DP 1.2 inputs). VRR is therefore
  reachable only by cabling a monitor's DP input to a USB-C port with a
  **passive USB-C-to-DP cable** — a dock/hub or DP-to-HDMI converter is a DP
  branch/PCON device and the driver refuses (`drm_dp_is_branch`).
- **Read VRR capability without root**: aquamarine logs it per connector —
  `grep -i vrr /run/user/1000/hypr/<sig>/hyprland.log` shows
  `connector HDMI-A-N crtc is incapable of vrr: props.vrr_capable -> 0`.
  Also readable: parse the connector EDID at `/sys/class/drm/*/edid`.

- **Rebooting a remote host is blocked from here**: polkit refuses a
  non-interactive ssh reboot and there is no NOPASSWD `systemctl` rule. The user
  has to run reboots on those boxes themselves — do not promise to do it.
- **`ujust update` needs no sudo here — the recipe is innocent; polkit is the gate.** Verify before claiming otherwise: on these boxes `/usr/share/ublue-os/just/10-update.just` takes its **else** branch (its `uupd.timer` check is `not-found`, and there is no `uupd.service`), which runs plain `rpm-ostree update`, `flatpak update -y` and `distrobox upgrade -a` — no `sudo` anywhere (the `sudo systemctl start uupd.service` line is the other branch, which these hosts never take). What actually blocks a remote run is that an ssh session is not an active seat session, so polkit **refuses instead of prompting**: `error: rpmostreed OS operation Upgrade not allowed for user`, plus `Flatpak system operation Deploy/DeployAppstream not allowed for user`. `rpm-ostree upgrade --check` on its own reports a *different* action (`AutomaticUpdateTrigger not allowed for user`), so do not quote that as the upgrade verdict. In the user's own session it either works or prompts for their password — which is why it behaves for them and not from here. Hand them `ujust update` to run locally rather than trying to elevate.
- **`ujust update` lies in its default verbosity.** `full` (the default) runs `$command` with no exit-code check and prints `Completed rpm-ostree update` even after `error: ... not allowed for user`; only `minimal` checks `$?`. When verifying an update actually landed, read the output or use `ujust update minimal` — "Completed" is not evidence.
- **System libvirt access is membership of the `libvirt` group, not a polkit edit.**
  Both hosts ship `/usr/share/polkit-1/rules.d/50-libvirt.rules` (libvirt group →
  `org.libvirt.unix.manage` = YES) and the socket is `srw-rw-rw- root root` (0666 —
  *not* Fedora's usual `root:libvirt 0770`), with no `libvirt*.conf` overrides. So
  without the group, `qemu:///system` fails as `authentication unavailable: no polkit
  agent available to authenticate action 'org.libvirt.unix.manage'`; with it, access is
  granted even from a session whose process groups predate the `usermod` (polkit
  resolves the group from the user DB), so a re-login is not required. Gids differ per
  host: 962 on workstation/mini, 959 on lounge.
- **`virt-manager` is the flatpak, and it can already do `qemu:///system`.**
  `org.virt_manager.virt-manager` declares `filesystems=/run/libvirt;xdg-run/libvirt`
  and bundles its own `virsh`, so the end-to-end check is
  `flatpak run --command=virsh org.virt_manager.virt-manager -c qemu:///system list --all`
  (verified working on workstation: exit 0, empty table, no polkit error). In the GUI
  that is the **QEMU/KVM (system)** connection — only system mode can do macvtap/LAN-IP;
  `qemu:///session` is rootless and cannot bridge (and a Wi-Fi uplink cannot be bridged
  anyway: 802.11 three-address framing).
- The desktop shell is `quickshell -n -p /usr/share/omarchy/shell`; its logs come
  from `journalctl -t omarchy-shell`.

## omedora COPR

The fork serves its own COPR: **`wegweg7979/omedora-4`** (upstream was
`agaspar/omedora-4`). Details:

- The project's owner default lives in `bin/omedora-copr` (`OMEDORA_COPR_OWNER`).
- Builds run through the repo's `copr-build.yml` `workflow_dispatch` with an
  **explicit package list — a blank list builds nothing** — from the dispatched
  ref.
- `wegweg7979/omedora-4` is the repo the running images actually consume, so its
  contents are a live dependency of every image build (see the image-drift
  gotchas in SKILL.md: same commit + rebuilt COPR = different image).

## hurubase, in one breath

Safe rebase helper for moving a box between hurunagus variants. The interface is
the image ADDRESS, not a name:
`hurubase ghcr.io/wegweg7979/hurunagus-hyprland:latest`. It needs a controlling
terminal (prompts read `/dev/tty`, so plain `ssh host './hurubase …'` dies — use
`ssh -tt`, a real terminal, or `HURUBASE_ANSWERS`), keeps state in
`/var/lib/hurubase/state`, and is re-run with the same address rather than with
`--continue`/`--finish` ceremony. Full mechanics and the test seam are in
SKILL.md's hurubase section.
