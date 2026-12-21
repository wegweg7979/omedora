# Third-party desktop integrations on the image (phone sync, tray/indicator apps)

Adding something like KDE Connect, LocalSend or an indicator app to the bootc image is four decisions, not one: where the packages go, what the package is actually CALLED, what the firewall needs, and what starts it in the Hyprland session. Verify the first three against the published image in a container so a build is the last step, not the debugging step.

For the build/install procedure of a local-only Flatpak bundle (manifest, build container, branch, per-user assets, no Flathub publish) → `references/flatpak-local-packaging.md`.

## Choosing the delivery shape

For a self-contained device/phone bridge, the decision is whether the headline
feature survives the sandbox, not package size:

| Need | Shape |
| --- | --- |
| Full feature set plus native integration; image build acceptable | RPM baked into `EXTRA_PACKAGES`; enable its units, add firewall/autostart |
| Zero image change; headline feature works in the sandbox; only system D-Bus names and a writable download dir | Flatpak (user or system); accept the sandbox limits |
| Trial only / no build; full features | AppImage; manual updates/FUSE; not a packaged feature |

- A Flatpak can host a daemon if it only talks to system D-Bus names
  (`org.bluez`, `org.bluez.obexd`, Avahi, notifications) and writes to a sandbox
  directory. It cannot install a system unit or write `/etc`; a package that
  ships a system service needs the RPM path or an explicit `--install-*`
  command the user runs.
- The usual Flatpak failure is clipboard: privileged data-control may be
  unavailable, so a clipboard-centric bridge may be RPM-only. Test the headline
  feature in the actual sandbox, not the README's claims.
- A third-party app can be Flatpak-appropriate if it does none of the
  integration work listed under "When a Flatpak is the wrong shape" in
  `references/adding-a-package.md` and its headline feature survives. Do not
  apply that "no" wholesale to third-party apps.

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

### Speech output: Azure neural voices via `sd_generic` (what the user actually likes)

> **Canonical reference: [`speech-tts.md`](speech-tts.md)** — engines and their
> measurements, the auditions, the read-aloud command (`omarchy read`), narrated
> lessons and the image recipe all live there. The steps below are the short form
> that was verified on this box; keep edits in one of the two, not both.

The shipped voice is espeak-ng through speech-dispatcher — robotic. Offline
neural options were auditioned and rejected as "none of those are great": Piper
(`en_US-lessac-high`, `en_US-ryan-high`) and Kokoro-82M (`af_heart`, `am_michael`,
`bf_emma`, `af_bella`, `am_onyx`) at RTF ~0.21 on the Iris Xe. What won was
**`en-GB-SoniaNeural` through `edge-tts`** (Microsoft's Azure voices over the
network, no key). Recipe that works:

1. `uv tool install edge-tts` → `~/.local/bin/edge-tts`. **7.x has no stdin mode**:
   text must arrive as `-t`/`--text`; `--write-media -`/piping text in is gone.
2. `~/.config/speech-dispatcher/speechd.conf` — creating this file makes SD use
   `~/.config/speech-dispatcher` INSTEAD of `/etc/speech-dispatcher`, so it must
   `AddModule` every module you want (both `edge` and `espeak-ng`) and re-state
   `LogLevel/LogDir/DefaultVolume/SymbolsPreproc`. Do NOT copy the
   `SymbolsPreprocFile` lines: they resolve relative to the config dir and only
   produce `Failed to open file …/locale/…` noise.
3. `~/.config/speech-dispatcher/modules/edge-tts.conf` with
   `AddModule "edge" "sd_generic" "edge-tts.conf"`:
   - `GenericExecuteSynth` → `edge-tts -t '$DATA' --voice '$VOICE' --write-media <tmp>.mp3 && ffmpeg -y -ac 1 -ar 24000 <tmp>.wav && $PLAY_COMMAND <tmp>.wav`.
     Write a temp FILE, not a stdout pipe: `$PLAY_COMMAND` on the pulse backend is
     `paplay -n speech-dispatcher-generic`, and a streamed WAV is a header guess.
   - **`DefaultVoice "en-GB-SoniaNeural"` is mandatory.** A client that names no
     voice (`spd-say -o edge "text"`, `fleetmsg send -u`) sends the literal
     sentinel `no_voice`, `sd_generic` passes it through, edge-tts exits 1 and
     nothing plays — silent failure with exit code 0 from spd-say. `AddVoice`
     entries do NOT cover this; only `DefaultVoice` does.
   - `GenericPunctNone ""` etc. are rejected by the parser ("Missing argument");
     omit the four lines entirely.
4. Diagnose with `Debug 1` in the module conf: SD logs `child: synth command = |…|`
   to `/run/user/1000/speech-dispatcher/log/edge.log`, which shows the substituted
   `$VOICE`/`$DATA`. Set it back to `Debug 0` after.
5. **Never run `spd-say` from an agent shell without
   `PULSE_SERVER=unix:/run/user/1000/pulse/native`** — SD answers
   "300-Opening sound device failed. Reason: server audio is not supported", and a
   session started that way keeps poisoning the user's later calls. Worse: killing
   the session's SD (`pkill -f speech-dispatcher` also matches your own command
   line) leaves `speechd.sock` behind, and every later `spd-say` then believes a
   server is running and says nothing. Kill by PID from `fuser <sock>`, confirm no
   holder, and let the next client-side call autospawn.

Latency: ~5-6 s wall for a 3 s line (network round trip dominates), so this is for
pages/notifications, not for UI speech feedback.

### Narrating a page or a lesson: `say-page`

`~/.local/bin/say-page <url|file|->` reads text aloud in that same Sonia voice and
is what makes "read this web page" a one-liner. What it encodes:

- **Extraction**: `html2text --body-width=0`, then strip the markdown html2text
  itself emits (`## `, list bullets, backticks) — otherwise the voice reads the
  punctuation. Strip asterisks but NOT underscores: `_` occurs inside real words
  and package names (`.local`, `en_GB`).
- **Chunk, never request the whole page.** edge-tts synthesizes at roughly half
  real time over the network (measured: 3m45 of synthesis for an 8m20 lesson), so
  one big request leaves minutes of silence. Split on sentence boundaries at ~420
  chars and play each chunk as soon as it is ready: ~5 s to the first word, then
  synthesis stays ahead of playback and it runs continuously.
- **Player**: `paplay` at tempo 1.0 (no UI, blocks per chunk); `mpv --speed=` only
  when a speed is asked for, because paplay cannot alter tempo.
- **Silent testing**: `--out <mp3>` synthesizes without playing, `--text-only`
  prints exactly what will be spoken, `--no-play` synthesizes every chunk for a
  timing check. Use those three rather than firing audio at the user's speakers.

Narrating Ember's lessons is **decided and shipped**, not an open question:
`lessons-render.py` embeds the narration in the page as a data-URI
`<audio controls preload='none'>` — self-contained, works offline on her box, and
it rides the fleetmsg payload the page already uses (~4 MB per 8-minute lesson
against the 12 MiB cap; `--no-audio` still renders text-only). Choose the reader by
*trying* candidates, `say-page` then `omarchy read`: an installed `omarchy` is not
proof the `read` subcommand exists — a box can carry an omedora older than the
command, and the first attempt silently returns "synthesis failed". The two
alternatives (installing the per-user pieces on mini, pushing the mp3 as a second
fleetmsg file) were considered and rejected; do not re-open them.
