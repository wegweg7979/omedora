# Hurunagus/Omedora project map — load this FIRST

Orientation for this user's Fedora-atomic work: what the names mean, where the
code lives, which boxes exist, and which of them a session may touch. This is
the material that used to sit in agent memory; it lives here now so it loads on
the tasks that need it instead of on every turn.

**Safety before any command: never signal the live session.** No
`omarchy logout|reboot|shutdown`, `omarchy-system <action>`, `uwsm stop` or
`systemctl --user stop wayland-*` from the agent shell, and stubbing one binary is
not protection — `bin/omarchy` resolves a direct route by scanning `bin/`, so a
carried `bin/omarchy-system-<action>` still reaches a real `uwsm stop` and the
desktop drops to the login manager. Probe `--help` / `commands --json` only, and
run the repo's L1 suites in CI or a nested container, never against the live
compositor.

## Vocabulary

- **omedora** — a Fedora/ostree rebase of Omarchy: an RPM literally named
  `omedora` (`0.3.0-beta.x`, tracking the Omarchy 4.5 base) that installs
  `/usr/share/omarchy`. It is how Omarchy's Hyprland desktop reaches Fedora
  atomic hosts. Source checkout: `/var/home/user/omedora-inspect` (GitHub
  `wegweg7979/omedora`).
  **It is a porting fork, not "the main project"** — the flagship is
  `hurunagus-hyprland`; never describe omedora as the main project. Its own CI is
  not his to-do list: the inherited nightly `Sync translations` schedule checks out
  upstream's branch name (`quattro`), which does not exist in the fork, and the
  fork never had the `MUSE_API_KEY` / `I18N_SYNC_TOKEN` secrets — so it fails
  nightly and will keep failing. Leave that workflow alone unless he asks for it,
  and do not offer a repo-health sweep's omedora line as a task.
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

**The Hermes desktop exists twice, and the RPM copy is not necessarily the one
running.** `build.sh` bakes the `hermes-desktop` RPM (`Name=Hermes One`,
`/opt/Hermes One/hermes-desktop`, 528 MB — the largest single package in the
image), while the per-user agent install ships its own desktop at
`~/.hermes/hermes-agent/apps/desktop/release/linux-unpacked/Hermes`. Read
`/proc/*/exe` and the mtimes of `~/.config/hermes-desktop` vs `~/.config/Hermes`
before crediting either, and never trim the RPM silently: it is the only way a
brand-new box gets a GUI out of the box, so its removal is the user's decision.

Two huru apps exist for the payload loop itself, both Qt Quick/C++ at
`~/Work/<name>`, installed **user-local** (`~/.local/bin`, `~/.local/share/applications`,
icon) rather than baked into the image, and published as GitHub repos + COPR:

- **hurureplay** – reads `omarchy-hurunagus-configs --plan` and says when a replay
  is due; `--autostart` (absolute `Exec=` in `~/.config/autostart`, the systemd xdg
  generator skips a bare name) opens the window only when drift exists.
- **hururebase** – hurubase in a window: `--check` plan parsed per section, runs
  under a pty (`script -qfec`) so hurubase's own `[y/N]` is answered in the UI, and
  hands off to foot when `sudo -n` fails (never handles passwords).

**Publishing lesson (COPR):** an SCM package needs `rpm/<name>.spec.sources` to
match the committish, but that hash can only be computed from a tag archive that
already exists — so the file and the tag can never coexist. Ship an **source RPM**
instead (`bin/copr-setup --srpm-only`): `rpmbuild` is not installed on an atomic
host and layering it is out of the question, so the script builds it in a
`fedora:45` podman container with `-v …:z`. Full recipe (tree shape, version from
the spec, `%check` in mock, artifact verification, autostart, driving a
prompt-on-`/dev/tty` CLI): `references/qt-app-copr.md`.

**Packaging gotcha: the replay command is image content, not a package.**
`/usr/sbin/omarchy-hurunagus-configs` is written by `build.sh` from `system_files/`;
`rpm -q --whatprovides omarchy-hurunagus-configs` says "no package provides". A spec
that hard-`Requires` it builds fine on COPR and then fails the image's
`dnf5 install` (one release was spent on this). Require `rpm-ostree` and the Qt
modules only — the app reports the missing payload itself (`hurureplay` exits 2).

### fleetmsg — LAN pager (user-level, deliberately not in the image)

`~/Work/fleetmsg` — now a C++17/CMake/Qt6 app (same shape as hurutube: `src/`,
`bin/build`, `bin/test`, `pkgbuild/`, `rpm/fleetmsg.spec`), installed at
`~/.local/bin/fleetmsg` on workstation / desktop / mini; laptop gets it from
`fleetmsg deploy laptop` while it is awake. The window is the default no-arg
mode; `ls`, `send`, `chat`, `reply`, `log`, `news`, `deploy`, `install`, `--recv`
are subcommands of the same binary (the original stdlib python is kept at
`python/fleetmsg` as a bootstrap, same `--recv` contract).
`news` and `lessons` are two inboxes for daily pages built on one store
(`src/bulletin.{h,cpp}`): `news` lists the pages this box holds,
`news open [date]`, `news read`, and `news push [box|all]` publishes the day's
page from a spool, asking each box `news have` first so a re-run sends nothing
twice. hurunews lands in `~/.local/state/fleetmsg/news/` (7 kept, one per date,
`Ctrl+N`), Ember's lessons in `~/.local/state/fleetmsg/lessons/` (10 kept, id
`<date>-<subject>`, `Ctrl+L`, default target mini). Both carry
`index.jsonl` + `latest.html` and show up as nav entries with unread counts. The 08:00 digest job runs `~/NewsDigest/bin/push-news`, the 09:00 lesson job runs
`fleetmsg lessons push`, and `fleetmsg-inbox-catchup.timer` (user, hourly at :10)
backfills a box that was asleep.
`fleetmsg hermes ["…"]` / the window's `hermes` pane (`Ctrl+H`) drives the local
`hermes` CLI one turn at a time (`chat -Q --query-file - --format stream-json`,
`--max-turns 10`, never `--yolo`, never `--run-budget` — the gateway refuses it),
keeping the session id in `~/.local/state/fleetmsg/hermes/session` and the
transcript in `chat.jsonl`. It is that box's Hermes (own memory/skills), not the
desktop chat's history. `~/.config/fleetmsg/hermes.conf` `host = workstation`
makes a box with no provider of its own (mini, desktop) run the turn over ssh
while keeping its own transcript/session. Every question is prefixed with a
`[fleetmsg context …]` sentence naming the asker's box and the brain box, so "my"
means the asker's machine; `@<box> …` or `--on <box>` aims a turn at another box.
Transport is ssh + `notify-send`, picked over a UDP-discovery daemon because it
needs no port, no unit and no image change, and the "fleet only" boundary is
inherited from `authorized_keys`. Things that cost time to rediscover:

- The ssh aliases (`mini`, `desktop`) exist ONLY in workstation's `~/.ssh/config`,
  and they drift — `mini` is .42 on mDNS today while the config says .81. Resolve
  peers as `<name>.local` and pass the IP — but only on a box whose glibc can
  actually do mDNS: `avahi-daemon` being active is NOT enough (see next bullet).
- A remote `notify-send` over ssh needs `XDG_RUNTIME_DIR=/run/user/1000` and
  `DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus`; without them it dies
  silently. The `org.freedesktop.Notifications` owner on omarchy is **quickshell**,
  and `--urgency=critical --expire-time=0` is what keeps a message on screen.
- **A `:lean` box cannot resolve `<name>.local` at all** — the lean package list
  (`build_files/lean/packages/30-host.txt`) carries `avahi` for fleetmsg's mDNS
  but not `nss-mdns`, so there is no glibc NSS module and `getent ahostsv4
  mini.local` returns nothing while everything (ping by IP, ssh, avahi-daemon)
  looks healthy. Symptom: `fleetmsg hosts` shows every peer blank, `fleetmsg ls`
  says `unreachable` for all but local, and `fleetmsg send` reports
  "no address (mDNS/DNS/hosts.conf)" — it reads exactly like a missing binary.
  Not a LAN fault: the same lookup succeeds from a `:latest` box. Fix on lean =
  copy `~/.config/fleetmsg/hosts.conf` as the interim, and add `nss-mdns` next to
  `avahi` for the real one (done 2026-12-11: lean builds carry it now, and the
  rebase itself regenerated `/etc/authselect/nsswitch.conf` with the mdns token —
  no `authselect apply-changes` was needed). `fleetmsg deploy` ships only the binary, never config,
  so a freshly deployed box has no pins either. Verify with `fleetmsg hosts`
  (all four addresses filled) rather than a `send` (that pops a screen).
- **mDNS answers come only from an awake host — no cache.** `laptop.local`
  times out because the mac is asleep, not because mDNS is broken; do not read
  one unanswered name as "mDNS is dead" (that misreading is already baked into a
  comment in `hosts.conf`).
- Verified end-to-end 2026-12-04: send 104-114 ms (ControlMaster), reply back
  works, broadcast to `all` fails cleanly on the sleeping laptop with rc 2.

### Local shell plugins (clones — and now shipped in the payload)

`~/.config/omarchy/plugins/` holds the clones this host runs: `user.weather` (the
weather pill's retro popup, standing in for stock `omarchy.weather`),
`user.weatherboard` (`panel` kind, full-screen retro board), `huru.calendar`,
`huru.hyprglaze`, `thord.powerprofile`, `huru.workspaces` (five plain digits per
monitor, the bar's left slot) and `huru.fleet` (`panel` kind, the full-screen fleet
board). `thord.workspaces` (Workspaces plus) stays on disk and in the payload but is
NOT in the bar: it is the pre-4.5 clone, which with no workspace rules falls back to
"1-5 plus every open workspace" and lists both monitors' ids on both bars.
All of them also ship from `/usr/share/hurunagus/config`, together with the bar
layout that places them (`user.weather` beside the clock, `thord.workspaces` on
the left), the menu rows that reach the boards, and the HuruPixel font — so a
fresh machine gets the lot without depending on this host's `~/.config`.

**`huru.omacontrol` is no longer a payload plugin.** It is a standalone
Quickshell app in `~/Work/omacontrol-fedora`, packaged from COPR
`wegweg7979/omacontrol` and installed by `build_files/build.sh`; the payload
carries only a `Setup > OmaControl` menu row that runs `omacontrol`. On a host
still booted into an older image the plugin is still on disk and enabled by
`shell.json`, the replay re-adds it after a manual disable, and the app comes
from the checkout — rebase to an image that ships the package to end that. The
conversion itself is the `quickshell` skill's
`references/panel-plugin-to-app.md`; publishing plus the payload swap is
`references/qt-app-copr.md` here.
The fleet board's data comes from `.hermes/scripts/fleet-probe.py` (stdlib-only
python3, one unprivileged JSON snapshot of the fleet, local host read directly and
remotes over `ssh -o BatchMode=yes`), which the payload carries too — and which it
therefore OWNS: a live edit to that script is reverted by the next replay. It was the
last to be added to the payload, so a machine only reaches the board through the payload
once it is built from an image that includes it.

Three things that look like faults and are not:

- **A clone keeps the stock `moduleName`/`ipcTarget`** and re-registers under its
  own id — that is the clone contract. A payload grep for `omarchy.weather` or
  `omarchy.workspaces` hits plugin source deliberately, not a stale reference.
- **An image-side check that every *default* bar-widget id resolves now flags
  both `omarchy.weather` and `omarchy.workspaces`** — the payload's layout lists
  their clones in those slots instead. Expected, not a broken rebase.
- **The board has no shipped keybinding.** It is reached from the menu (Trigger >
  Weather board); `SUPER + ALT + W` in `~/.config/hypr/bindings.lua` is this
  host's own, because the payload must not own a file that other tools (flea)
  also write to.

Reverting an id is one command (`omarchy plugin enable omarchy.weather`); pre-edit
plugins, `shell.json` and `bindings.lua` are in
`~/.config/omarchy/plugin-backups/`. The HuruPixel face is installed image-wide at
`/usr/share/fonts/hurunagus/`, and its generator lives in `~/NewsDigest/fonts/`,
so the committed TTF and the source that makes it can drift.

### Replaying the payload: what a run replaces, and what it silently turns off

`omarchy-hurunagus-configs` (`/usr/sbin/omarchy-hurunagus-configs` — its header is the
authoritative list of what it replays, plus the per-file coexistence contract) writes
whole files, never a key-level merge, so checking a machine that just ran it means
reading what it actually touched:

- **Dry-run it first: `omarchy-hurunagus-configs --plan`** prints `create` / `backup` /
  `identical` per payload path and writes nothing — the cheap way to see a machine's
  drift from the image instead of diffing files by hand. `hurureplay` (Qt Quick app in
  `~/Work/hurureplay`) wraps exactly this: any create/backup line is "replay needed",
  plus the booted-deployment change for context, and `--autostart` opens the window
  only when that is true (`--check`/`--json` exit 1 when due).
- **The payload's 16 wallpaper `backgrounds` entries are absolute symlinks into
  `/usr/share/backgrounds`.** Any post-copy `touch` must be `touch -h` on the link:
  touching through it writes to the read-only image and, under `set -e`, killed the
  replay at the first wallpaper on a machine that did not have them yet (fixed in the
  script — keep `stamp()`'s `-h` when editing it).
- **"Enabled" is not a plugin attribute — it is a reference in `shell.json`.**
  `PluginRegistry.isEnabled()`
  (`/usr/share/omarchy/shell/services/PluginRegistry.qml`) answers "is this id named in
  `shell.json`" — inside `bar.layout.*` for bar widgets, in the top-level `plugins[]`
  for panels/overlays/services (first-party ones are implicitly on and are switched off
  the other way round, via `disabledPlugins[]`). So a replay that rewrites `shell.json`
  **disables every locally enabled panel/overlay the payload does not carry**:
  `huru.fleet` was the class's own example — a panel that lived only in `$HOME`, which is why
  it now rides the payload (the payload-entry rule and its data-layer script:
  `references/user-config-delta-capture.md`). Until an image carrying it is built and
  deployed, re-enabling after each run is all that holds it. Its QML and the `SUPER + ALT + M` binding survive, the IPC
  target goes quiet, and `omarchy-shell shell toggle huru.fleet` becomes a silent no-op.
  Read live state with `omarchy plugin list` (or `--json`, look for `enabled: false`),
  prove the plugin itself is intact with `omarchy plugin validate <plugin-dir>`
  (exit 0, no output), and restore with `omarchy plugin enable <id>`. A plugin the user
  is meant to keep belongs in the repo payload — re-enabling after every run is the
  workaround, not the fix.
- **The same rewrite undoes deliberate local reverts**, since the payload owns the whole
  bar (left slot `thord.workspaces`, widget order, `background`, idle times): diff the
  file the run backed up before calling anything a regression:
  `diff -u <path>.pre-hurunagus-<ts> <path>`.
- **Identify what a run replaced by the timestamp inside the backup's filename, never by
  mtime.** The tool stashes a differing file with `cp -a`, which keeps the *original's*
  mtime, so `find … -newermt "<run time>"` misses every backup of an older file. Match the
  run's own stamp instead — `find ~/.config ~/.local -name '*pre-hurunagus-<ts>*'` — and
  keep that walk off `$HOME` as a whole, because a home-wide find stalls on the rclone
  FUSE mounts (`~/GoogleDrive`, `~/iCloudDrive`). The stamp is the script's start time, so
  one that predates the boot means the replay ran in the *previous* boot.

### Login chain: greeter compositor -> startup cover -> shell

Three separate things happen between the login screen and a usable desktop, and
each has its own failure mode — never read one as evidence about the other:

- **The greeter runs its own Hyprland** (`CompositorCommand=start-hyprland --
  --config /usr/share/sddm/hyprland.lua`, owned by the `sddm` uid, not the
  user's). It SIGSEGVs a few seconds in on this fleet, then SDDM relaunches the
  session through `/etc/sddm/wayland-session` + `uwsm start`, which works — so a
  flickering or delayed login screen is that crash, not the desktop. The dump
  belongs to `sddm`, so a user shell cannot symbolize it; hand the user
  `sudo coredumpctl info <pid> --no-pager | tail -40`.
- **`omarchy-startup-cover` is the post-login splash — quickshell, not plymouth.**
  `omarchy-launch-shell` starts it beside the real shell
  (`/usr/share/omarchy/shell/startup-cover.qml`). It paints a flat fill
  (`Commons.Color.splashBackground`), the Omarchy wordmark from
  `/usr/share/omarchy/default/splash/ui/Logo.qml` (inline path data, no external
  asset) tinted with `Commons.Color.splashAccent`, and a progress bar whose value
  comes from `/run/omarchy-splash-progress` (+ `/run/omarchy-splash-scale` for the
  splash's pixel scale); it quits when the shell signals the reveal (about 2 s
  normally, hard fade at 10 s). Colours come from the theme's
  `~/.local/state/omarchy/current/theme/colors.toml` (`background`, `accent`, no
  `splash_*` keys there → Tokyo Night defaults), so a dark theme legitimately paints
  a near-black screen; a *fully* blank one means the cover never mapped — its layer
  is only visible once Hyprland has reported the monitor (`splashUnit > 0`).
- **The pre-SDDM splash is a different program per distro.** Fedora carries
  plymouth (`/etc/plymouth/plymouthd.conf`, `Theme=spinner` + the Hurunagus
  watermark at `themes/spinner/watermark.png`), while omarchy-on-Arch draws its own
  sway-based splash. "The other boxes show the omarchy splash at boot" therefore
  compares two renderers; only the post-login cover is common to both.

Compare hosts from the journal, not by eye: the cover's `Launching config` /
`Configuration Loaded` lines and the shell's socket `PeerClosed` (the reveal) bound
its lifetime on each box.

### Radios per box (measured 2026-12-10 — do not generalise from one host)

| Box | Radio(s) | Driver / firmware | Interface + address |
|---|---|---|---|
| workstation | Intel AX210 | `iwlwifi` (`iwlwifi-mvm-firmware`) | `wlp*` |
| mini (DeskMini) | Intel CNVi **AX101NGW** `[8086:54f0]` **and** a TP-Link Archer T3U USB dongle (Realtek RTL8812BU) | `iwlwifi` + `rtw88_8822bu` (`realtek-firmware`) | `wlp0s20f3` .42 (Intel, the one the box routes on) and `wlp0s20f0u1` .81 (dongle, the address `fleetmsg` pins); `enp1s0` down |
| laptop | Broadcom | `brcmfmac` (`brcmfmac-firmware`, in the base) | — |
| desktop | none | — | wired only |

Consequences that cost a session each: the fleet is MIXED, so "all Intel" is false; a
udongle never appears in `lspci`; and `atheros-firmware` is safe to drop only because no
box has an Atheros/Qualcomm-Atheros radio — one USB dongle of that make means deleting one
line. The mini answering on two addresses is the same fact as "`mini` is .81 in
`hosts.conf` while mDNS says .42": they are two interfaces on one box.

## Updating a lean box (and why `omarchy update` cannot)

- **The deployment ref decides whether an upgrade exists.** A box rebased onto a
  *dated* tag (`:lean-20261210-b01f23d`) is frozen — that tag never moves — so
  `rpm-ostree upgrade` honestly reports "already on latest" while a newer build is
  published under `:lean`. Rebase to the floating tag once
  (`sudo rpm-ostree rebase ostree-image-signed:docker://ghcr.io/wegweg7979/hurunagus-hyprland:lean`)
  and later upgrades follow every lean build. Rebase + reboot both need root and a
  seat session on that box: `sudo -n` fails there (password-required), so the user
  runs them, not the agent. `rpm-ostree upgrade --check`'s `AutomaticUpdateTrigger
  not allowed for user` is polkit noise, not a verdict.
- **`omarchy update` on fedora-ostree: the DRIVER decides whether it can work.**
  `bin/omarchy-update` execs `omarchy-ostree/update` at the top of the file
  (`exec`, before `authorize_update` is reached), and that sibling has no `sudo`
  of its own — so whatever driver it picks runs unprivileged. `bootc upgrade`
  therefore died outright ("Querying root privilege: This command must be
  executed as the root user" — bootc has no polkit path at all), while
  `rpm-ostree upgrade` authenticates through polkit and always worked. Fixed in
  omedora: driver order is ujust → rpm-ostree → bootc, and only the bootc arm
  asks for sudo. Do not "fix" such a failure by authorizing earlier — pick the
  polkit-capable driver, which is what ublue's own recipe does (`rpm-ostree
  update`, `flatpak update -y`, `distrobox upgrade -a`, no sudo).
  `ujust` is ublue-only (RPM `ublue-os-just`, COPR `ublue-os/packages`:
  `/usr/share/ublue-os/just/*.just`, `/usr/bin/ujust`, `/usr/lib/ujust/*.sh`,
  while `just` itself is Fedora's), so a lean box has `just` + the payload's
  `60-custom.just` whose ublue justfile import does not exist — leaning on ujust
  there is a dead end; the transferable part is the driver choice.
- **Testing a `bin/omarchy-ostree/*` change**: run the script with
  `PATH=<stub dir>` only, and shim `bash` (drivers are invoked as `bash -c`), and
  `true` (`sudo true` is the authorization) — real `exec` shims, not stubs, so
  what the driver does stays the driver's. `chmod +x` every stub written after
  the first `chmod +x "$BIN"/*`, or a later-created stub (the sudo one) silently
  is not found and the case passes for the wrong reason. Prove the new test reds
  on the old script (`git stash push -- <file>`, run, `git stash pop`) before
  trusting it: a green test that never went red guards nothing.
- **Agent Screen (VNC) is declined — keep it out of the images.** The Hermes screen
  pane needs `tigervnc-x11-server` plus the Xfce set (`xfce4-panel`, `xfwm4`,
  `xfdesktop`, `xfce4-settings`, `xfce4-terminal`, `dejavu-sans-fonts`, `xset`) —
  26 packages / 68 MiB resolved on this host — and the user said plainly he does not
  want VNC (2026-12-11). Don't raise it again unless he does, and never press the
  pane's "Install on host" button: it `sudo dnf install`s against a read-only `/usr`.

### Automatic updates: the base policy reboots the box on its own

- **A lean box pulls each new `:lean` image and restarts itself 1-3 h later, with
  nobody asking.** `quay.io/fedora/fedora-bootc` ships
  `/usr/lib/systemd/system-preset/86-bootc-standard.preset`
  (`enable bootc-fetch-apply-updates.timer`; `85-bootc.preset` beside it), and the
  `bootc` rpm's service is `ExecStart=/usr/bin/bootc upgrade --apply --quiet`.
  `bootc upgrade --help` is where the behaviour is stated: `--apply` = "Restart or
  reboot into the new target image"; without it the image is only staged and
  `ostree-finalize-staged.service` applies it at the next shutdown. Timer windows:
  `OnBootSec=1h`, `OnUnitInactiveSec=8h`, `RandomizedDelaySec=2h`. Diagnose from
  `journalctl -u bootc-fetch-apply-updates.service --no-pager --since -7days`
  (staged digest → `plymouth-reboot` → `ostree-finalize-staged`), not from "did
  the box reboot" alone.
- **`rpm -q <file>` saying "not owned by any package" is the tell that a policy is
  BASE IMAGE content.** No rpm owns either preset, so no package change can move
  it — it can only be countered from the image side, and only with a drop-in for
  the rpm-owned unit (`ExecStart=` cleared, then the wanted command). Ship it in
  `build_files/lean/build.sh` inside the "Enabling services" block, guarded by
  `systemctl cat <unit> &&` so a base that drops the unit does not fail the build.
  Lean's shape is stage-only (`bootc upgrade --quiet`); swapping to
  `systemctl disable bootc-fetch-apply-updates.timer` is the "never touch the
  registry unattended" variant — ask him which, it is a fleet-wide policy.
- **The fix does not protect the box that installs it.** Boxes running an image
  that predates the change still carry `--apply`, so each self-reboots **once more**
  to reach the first image containing it. Say that out loud when handing over the
  build, and offer a manual `rpm-ostree upgrade` + user-initiated reboot (or a
  temporary `systemctl mask bootc-fetch-apply-updates.timer`) to absorb it.
- **Read update state without root: `rpm-ostree status`, not `bootc status`.**
  `bootc status` / `--json` die with "Preparing for write: Querying root privilege:
  This command must be executed as the root user" (no polkit path at all). In
  `rpm-ostree status` the booted deployment is marked `●` and an unmarked entry
  below it is the **rollback** — a *staged* update says so explicitly, so never read
  "two deployments" as "an update is pending". Compare the booted digest against
  `skopeo inspect --no-tags docker://…:lean` to answer "will the timer reboot this
  box tonight".
- **Proving a systemd drop-in offline: `systemctl --root=… cat|show` refuses**
  ("Verb 'cat' cannot be used with --root= or --image="). Build a scratch fake root
  with the unit plus its `.service.d/` drop-in and run
  `SYSTEMD_LOG_LEVEL=debug systemd-analyze verify <unit path>` — the debug log
  lists the `DropIn Path:` and the reset `ExecStart`, so pickup is proven, not
  assumed. Then drop a second drop-in with a bogus key (`BogusKey=nope`) and confirm
  verify flags it: that proves the directory is *read*, which a silent exit 0 does
  not. Verify's exit code stays 0 for these, so the log line is the evidence.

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
  Everything else that needs root there (a rebase included) is the same shape:
  probe `ssh <box> 'sudo -n true'` to prove the agent cannot, then hand him a
  numbered `ssh -t <box> '<sudo cmd>'` block — pre-check, act, verify — which is
  exactly what "give me the commands to run it from here" means.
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
- **A PAM line naming a module the image does not ship is silently skipped.**
  `/etc/pam.d/sddm` has always carried `pam_gnome_keyring.so` for auth and
  `session … auto_start`, but the module lives in `gnome-keyring-pam`, which the
  image did not install — so SDDM's login password never reached the keyring and
  every login began with a locked keyring and an "Unlock Keyring" prompt. Check
  `ls /usr/lib64/security | grep <module>` before believing a PAM file, and fix it
  in the image (`gnome-keyring-pam` is now in `EXTRA_PACKAGES`). PAM can only
  unlock the keyring literally named `login`; a separate default keyring still
  prompts until its passphrase is merged into `login` or blanked.

## omedora COPR

The fork serves its own COPR: **`wegweg7979/omedora-4`** (upstream was
`agaspar/omedora-4`). Details:

- The project's owner default lives in `bin/omedora-copr` (`OMEDORA_COPR_OWNER`).
- Builds run through the repo's `copr-build.yml` `workflow_dispatch` with an
  **explicit package list — a blank list builds nothing** — from the dispatched
  ref.
- **A push only submits the specs its own diff touched, and a rewritten branch
  breaks that diff.** On a force-push the workflow's `before` commit is orphaned, so
  it falls back to `HEAD~1` and submits nearly nothing. Publishing a re-port is an
  explicit dispatch of names, in dependency waves (bottom of the Hyprland stack
  first, then the upper wave, then one retry of whatever failed) — the full procedure
  is `references/upstream-fork-rebase.md` §10.
- `wegweg7979/omedora-4` is the repo the running images actually consume, so its
  contents are a live dependency of every image build (see the image-drift
  gotchas in SKILL.md: same commit + rebuilt COPR = different image).
- **Land a payload fix with `git push origin HEAD:omedora-4`**, after
  `git merge-base --is-ancestor origin/omedora-4 HEAD` confirms it is a
  fast-forward. The local `omedora-4` branch in `~/omedora-inspect` drifts
  hundreds of commits from the remote, so `git reset --hard` there destroys real
  commits and checking it out to merge is unnecessary — push the port branch's
  HEAD at it. Only `omedora-4` triggers the COPR; a side branch (`port/
  upstream-<date>`) is safe to push for history and fires just the i18n job.
- **A lean-only change needs a dispatch, not a push**: `build-lean.yml` is
  `workflow_dispatch` only (`gh workflow run build-lean.yml -R
  wegweg7979/hurunagus-hyprland`), while any push to `main` re-builds `:latest`
  even when it only touched `build_files/lean/**` (the sole `paths-ignore` is
  `**/README.md`).

### Shipping order for an omedora change (verified 2026-11-29, foot alpha)

The image resolves omedora at build time, so the COPR must be **published before**
the image repo is pushed, or the image gets the previous NEVRA.

1. **Push `omedora-4`.** `copr-build.yml` fires on push for `config/**`,
   `default/**`, `bin/**`, `install/**`, `themes/**`, `shell/**`, `migrations/**`,
   `applications/**` and `version` — no `workflow_dispatch` needed for a payload
   change — and submits **both** self-sourced packages (`omedora`,
   `omedora-settings`). A dispatch is only for a spec outside those paths or an
   explicit set.
2. **Wait for both builds to reach `succeeded`.** Anonymous read, no token:
   `https://copr.fedorainfracloud.org/api_3/build/list?ownername=wegweg7979&projectname=omedora-4&limit=4`
   (`state`, `ended_on`, `source_package.version`). Noarch builds took ~3 min each.
   Two traps in that JSON: it is newest-first and keeps the PREVIOUS green pair
   beside the new ones, so "all items succeeded" seconds after a push is usually
   the old build — match the new build ids, or `submitted_on` plus the
   `<date><time>git<sha>` in `source_package.version`. And the non-terminal states
   are not only pending/running/importing: a poller that sleeps just on those
   exits early on `starting`. Wait on the terminal set
   (succeeded/failed/canceled) instead.
3. **Verify the artifact, not the build status.** The srpm URL embeds the built
   commit (`…202611291219git39c3f72`), and the binary RPM can be read directly:
   `curl -sSL` the `repomd.xml` (**it 301s — without `-L` you get an empty file
   and a silent no-op parser**), take the `primary` href, gunzip it, pull the
   package href, then `bsdtar -xOf pkg.rpm <path>` and grep for the change.
4. **Then push the image repo** (push to `main` runs `build.yml`). Confirm from
   its log that `dnf5 install -y omedora omedora-settings` resolved the new NEVRA
   (grep `omedora-settings 0:` — the old version appearing **zero** times is the
   proof), and that `dnf5 -y --refresh upgrade omedora omedora-settings` then says
   `Nothing to do`.
5. **Confirm the tag moved**: `skopeo inspect --no-tags
   docker://ghcr.io/wegweg7979/hurunagus-hyprland:latest` gives `Created`, the
   `…image.version` label (`latest.20261129-b6d6eb1` — the pushed tip) and a
   `Digest` that matches the digest the run's cosign step printed. `ghcr.io`
   answers **404 to a manifest GET whose `Accept` lacks an OCI index/manifest
   type**, so send `application/vnd.oci.image.index.v1+json` (or let skopeo).

`gh` in these checkouts resolves the repo from the **`upstream`** remote
(AndrewGaspar/omedora) and 404s on `gh run watch` — pass `-R wegweg7979/omedora`
explicitly. And a successful build is not a released one: the rebase is his
action, and a boot test on a second box is not a step he always takes — ask
rather than assume.

**A `Build Image` failure reading `failed pushing cache … image not known` is a
GHCR cache flake, not the commit.** It surfaces as `Error: failed pushing cache
to ghcr.io/…: reading blob sha256:…: locating image with ID …: image not known`,
usually on the first `RUN` step, and it aborts the build before any payload is
copied — so the change under test is not implicated. Fix is one command, not an
debug round: `gh run rerun <id> -R wegweg7979/hurunagus-hyprland --failed`. The
last two builds that hit it succeeded on the retry (~11 min).

## Branches here: `main` moves on its own

`main` in `hurunagus-hyprland` receives automated commits — weekly
`kernel: pin <ver> (weekly bump)` with `[skip ci]`, plus dependabot action bumps —
so any long-lived feature branch carries stale pins, most visibly
`ARG KERNEL_PIN` in `Containerfile`. A push to `main` is what builds the image, so
merging a stale branch back without resolving that line silently reverts the kernel
bump and spends a full rebuild on the old kernel. Two rules before landing a branch:
compare trees, not ancestry (`git diff --name-status origin/main origin/<branch>`) —
work already squash-merged through a PR still reports as commits ahead while
contributing nothing — and resolve every pin toward main's value. `main` here has no
branch protection, so a direct push is legitimate; the step-by-step is in the
`github` skill's `references/pr-workflow.md`, "Landing a Long-Lived Branch on main".

**Never push this repo to finish a task.** A push to `main` runs `build.yml` — a
full image build — so work is committed locally and left unpushed until the user
asks for it; report the commit hash and how far ahead of `origin/main` the branch
is instead of pushing to "complete" the change.

**When he does say push, inventory what is about to leave the machine.**
`git rev-list --left-right --count origin/main...HEAD` first: a push ships EVERY
local commit ahead, not just this session's, and an unrelated one widens the
blast radius — a commit that adds a COPR package to `build_files/build.sh` fails
the image build unless that package is already built, so check
`api_3/build/list?ownername=wegweg7979&projectname=<pkg>` for `succeeded` before
letting it ride along, and tell him it went out. `origin/main` also moves on its
own (automated README/kernel commits), so `git pull --rebase` first and re-read
the log after: the local commit gets a new hash.

## hurubase, in one breath

Safe rebase helper for moving a box between hurunagus variants. The interface is
the image ADDRESS, not a name:
`hurubase ghcr.io/wegweg7979/hurunagus-hyprland:latest`. It needs a controlling
terminal (prompts read `/dev/tty`, so plain `ssh host './hurubase …'` dies — use
`ssh -tt`, a real terminal, or `HURUBASE_ANSWERS`), keeps state in
`/var/lib/hurubase/state`, and is re-run with the same address rather than with
`--continue`/`--finish` ceremony. Full mechanics and the test seam are in
SKILL.md's hurubase section.
