# Third-party desktop integrations on the image (phone sync, tray/indicator apps)

Adding something like KDE Connect, LocalSend or an indicator app to the bootc
image is four decisions, not one: where the packages go, what the package is
actually CALLED, what the firewall needs, and what starts it in the Hyprland
session. Verify the first three against the published image in a container so a
build is the last step, not the debugging step.

## Where the packages go

`build_files/build.sh` `EXTRA_PACKAGES`, never `build_files/omarchy-base.packages`
and never a `rpm-ostree install`. `omarchy-base.packages` is the vendored
upstream Omarchy list (the resolver maps it through `fedora.toml`, then
`EXCLUDED_PACKAGES` filters it); image-only needs and third-party apps are
`EXTRA_PACKAGES` entries, which keeps the vendored list diffable against
upstream. A package landing there must also survive `fedora-resolve.py`'s map if
it is in the Omarchy list — an EXTRA_PACKAGES entry is installed verbatim by
dnf5, so Fedora's own name is what belongs in it.

## Measure the cost before committing

```bash
podman pull -q ghcr.io/wegweg7979/hurunagus-hyprland:latest
podman run --rm ghcr.io/wegweg7979/hurunagus-hyprland:latest \
  dnf5 -y install --assumeno <package> 2>&1 | tail -15
```

`--assumeno` prints the real transaction against the real image: package count,
download size, install size, and any weak dependency that would come along
(measured example: `kde-connect` = 70 packages, 44 MiB down, 186 MiB installed).
Do this instead of guessing from the dependency list — the closure is what
costs image size, and `--assumeno` is the only honest number.

## Resolve a package by its BINARY, not its project name

Fedora's packaging does not follow upstream's names, and a glob on the project
name silently returns a subset. KDE 26 split the old single `kdeconnect` package
in two:

| Package | Contents |
|---------|----------|
| `kdeconnectd` | `/usr/bin/kdeconnectd`, `/usr/share/dbus-1/services/org.kde.kdeconnect.service`, `/etc/xdg/autostart/org.kde.kdeconnect.daemon.desktop`, the uinput udev rule |
| `kde-connect` | `kdeconnect-app`, `kdeconnect-cli`, `kdeconnect-indicator`, `kdeconnect-handler`, `kdeconnect-sms`, icons, `.desktop` entries |

`dnf5 repoquery 'kdeconnect*'` matches only the daemon. Find the rest with
`dnf5 search kdeconnect` or, better, `dnf5 repoquery --whatprovides "*/kdeconnect-cli"`.
Start every one of these from the command the user will actually run.

## Headless smoke test of a daemon in a container

Install inside the container, then run the daemon under a private session bus and
prove it listens — that catches a packaging/runtime break before a build:

```bash
podman run --rm ghcr.io/wegweg7979/hurunagus-hyprland:latest bash -lc '
dnf5 -y -q install kde-connect >/dev/null 2>&1 || { echo INSTALL_FAIL; exit 1; }
export HOME=/tmp/h XDG_RUNTIME_DIR=/tmp/r QT_QPA_PLATFORM=offscreen
mkdir -p $HOME $XDG_RUNTIME_DIR; chmod 700 $XDG_RUNTIME_DIR
dbus-run-session -- bash -c "
  kdeconnectd > /tmp/d.log 2>&1 &
  sleep 8
  ss -lunp | grep 1716; ss -ltnp | grep 1716
  kdeconnect-cli -l
  tail -8 /tmp/d.log"'
```

**PITFALL — a Qt daemon aborts with SIGABRT and an EMPTY log in a headless
container.** `kdeconnectd` is a `QGuiApplication`, so with no platform plugin it
quits before it logs anything useful (stderr empty, `rc=134`; `strace` shows
`Could not load the Qt platform plugin`). `QT_QPA_PLATFORM=offscreen` fixes it.
Generalize: an empty log next to a fast death is an environment/platform failure,
not a bad package — strace it before blaming the install.

## Firewall (firewalld)

- firewalld already ships a `kdeconnect` service (`1714-1764` tcp+udp) — check
  `firewall-cmd --get-services | grep -i kde` before writing any rule by hand.
- ublue's stock public zone is `ssh`, `mdns`, `dhcpv6-client`
  (`/usr/lib/firewalld/zones/public.xml`), and `/etc/firewalld/zones/` does not
  exist until something writes it.
- Prefer an idempotent oneshot system unit over shipping
  `/etc/firewalld/zones/public.xml`: a whole-file zone override pins that zone
  forever and shadows later upstream defaults (the `mdns` line arrived that way).

```ini
ExecStart=/bin/sh -c 'firewall-cmd --permanent --query-service=kdeconnect || \
  { firewall-cmd --permanent --add-service=kdeconnect && firewall-cmd --reload; }'
```

`--query-service` against the permanent config makes the unit a no-op on every
boot after the first, so nothing reloads the firewall repeatedly. Guard the unit
with `Wants=firewalld.service` + `After=firewalld.service` (starts firewalld
where it is merely disabled, which is how the image ships it) and
`ExecCondition=/usr/bin/systemctl is-active --quiet firewalld` — a masked
firewalld then reports "condition failed" (quiet) instead of a failed unit every
boot. Do NOT `|| exit 0` it inside ExecStart: that succeeds and hides a real
`firewall-cmd` error behind the same exit status.

### Prove the unit without booting the image

Two offline checks cover the whole unit. firewalld will not manage nftables
inside an unprivileged container, so do not try to run the daemon:

- **The service name is real** — `firewall-offline-cmd` edits the zone files with
  no daemon running: `--zone=public --query-service=kdeconnect` (rc 1) →
  `--add-service=kdeconnect` → query rc 0, and `/etc/firewalld/zones/public.xml`
  then contains `<service name="kdeconnect"`.
- **The branch logic is idempotent** — move the real `firewall-cmd` aside, drop a
  mock on `/usr/bin/firewall-cmd` that appends `$*` to a log and flips a marker
  file on `--add-service`, then run the exact ExecStart string twice: run 1 logs
  query+add+reload, run 2 logs query only, both rc 0.

`systemd-analyze verify <unit>` plus `systemctl enable <unit>` in the same
container catch a bad `[Unit]` section and prove the `multi-user.target.wants`
symlink lands.

## Autostart on the Hyprland session

- `/etc/xdg/autostart` IS honored: systemd's xdg-autostart generator turns each
  entry into `app-<id>@autostart.service` on this desktop
  (`XDG_CURRENT_DESKTOP=Hyprland`, `DESKTOP_SESSION=hurunagus`), so an RPM that
  ships an `/etc/xdg/autostart` entry gets its daemon started with no work —
  `systemctl --user list-units | grep autostart` is the check.
- A vendor's *GUI/tray* entry usually sits in `/usr/share/applications`, not
  `/etc/xdg/autostart`, and is filtered by `OnlyShowIn=KDE` / `NotShowIn=KDE`
  (KDE Connect's `nonplasma.desktop` is exactly that) — so ship your own
  `/etc/xdg/autostart/hurunagus-<app>.desktop` with an ABSOLUTE `Exec=` (the
  generator resolves nothing on PATH) and `NoDisplay=true`.
- The bar needs no config for a tray icon: `omarchy.tray` is in the default
  layout of both the packaged `shell.json` and the hurunagus payload, so any
  StatusNotifierItem appears there.
- **Test the generator itself, offline, instead of waiting for a login.** It is
  a plain user-generator that takes ONE argument (an output dir) and writes the
  units there; three arguments is an error. Feed it the session's env:
  ```bash
  HOME=/tmp/h XDG_CONFIG_HOME=/tmp/h/.config XDG_CONFIG_DIRS=/etc/xdg \
    XDG_CURRENT_DESKTOP=Hyprland \
    /usr/lib/systemd/user-generators/systemd-xdg-autostart-generator /tmp/gen
  ```
  A correct result is BOTH units present — `<email>`
  (the RPM's own entry, so the daemon starts by itself) and
  `<email>` (yours) — each with
  `SourcePath=` and `ExecStart=:/usr/bin/...`. A missing one means
  `OnlyShowIn`/`NotShowIn` filtered it or the `Exec=` was not absolute.

## Phone side: what KDE Connect iOS can actually do

The iOS app is the official native port and it obeys iOS background rules. Say
this before promising features:

- Works: file/photo send in both directions, remote touchpad + keyboard to the
  PC, ping, phone battery in the tray app.
- Missing: notification sync, SMS.
- Limited: clipboard is a **one-way manual push iOS→PC** (a button in the app);
  the connection dies when the app is backgrounded, so `ping` only lands with it
  open; remote input and run-command are iOS→PC only.
- Discovery is UDP broadcast on 1716. AP/client isolation kills it; the fallback
  is entering the PC's IP in the app, so always leave pairing for the user to
test on the phone and report the network path first (same subnet, no isolation).

GSConnect is the **GNOME Shell extension** speaking the same protocol and cannot
run on Hyprland/Quickshell — when the user asks for it, the answer is KDE's own
daemon (`kdeconnectd`) plus `kde-connect`.
