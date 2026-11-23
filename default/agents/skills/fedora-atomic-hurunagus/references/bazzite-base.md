# OmarchyBazzite — the Bazzite-based clone of hurunagus-hyprland

The one-line change this repo exists for is the base: `ghcr.io/ublue-os/bazzite:latest`
instead of `ghcr.io/ublue-os/base-main:latest`. Everything else is the hurunagus
payload. The base swap is NOT a one-line edit in practice — this is what it costs,
all of it measured on a real build (16.5 GB image, ~18 min, green, `bootc container
lint` 12 passed / 2 warnings — the same two warnings the parent image reports).

Checkout: `~/OmarchyBazzite` (cloned from the local `~/hurunagus-hyprland` so it
carries the parent's history). Live at **github.com/wegweg7979/omarchybazzite**
(lowercase — the house style for every wegweg7979 repo, and the image path
`ghcr.io/wegweg7979/omarchybazzite` matches it; pushing with the camel-case `origin`
prints a harmless "repository moved" notice, so keep the remote lowercase).
Its two CI secrets were set from files on workstation:

```sh
gh secret set SB_SIGNING_KEY -R wegweg7979/omarchybazzite \
  < ~/.config/hurunagus/secureboot/hurunagus-kernel.key
gh secret set SIGNING_SECRET  -R wegweg7979/omarchybazzite < ~/cosign.key
```

Both were verified as the right material *before* being set — repeat those checks if
either is ever rotated:

- kernel key: `openssl pkey -in <key> -pubout` and
  `openssl x509 -in system_files/usr/share/hurunagus/secureboot/hurunagus-kernel.pem
  -pubkey -noout` must hash identically. The private key has to be the pair of the
  certificate committed in the repo, because that certificate is what the user's
  machines enroll via MOK.
- cosign: `~/cosign.pub` must equal the committed `cosign.pub`, and the parent's
  runs show `Sign container image -> success` with the encrypted key passed as
  `SIGNING_SECRET` and **no** `COSIGN_PASSWORD` set — so do not "fix" that by adding
  one.

`build-disk.yml` additionally wants S3 secrets (`S3_PROVIDER`, `S3_ACCESS_KEY_ID`,
`S3_SECRET_ACCESS_KEY`, `S3_REGION`, `S3_ENDPOINT`, `S3_BUCKET_NAME`) to upload disk
images; not needed for the container build, and not set.

## What `bazzite:latest` actually is (probe it, do not assume)

- **KDE Plasma, not GNOME.** Bazzite's own Containerfile takes
  `BASE_IMAGE_NAME=kinoite`; `build.py`'s IMAGES table shows only `bazzite-gnome`
  (silverblue) is GNOME. Measured in the image: `plasma-desktop 6.8.3`, `kwin`,
  `plasma.desktop` as the only wayland session, no `gnome-shell`.
- **No SDDM.** The display manager is `plasma-login-manager` (unit
  `plasmalogin.service`, which owns the `display-manager.service` alias that
  `build.sh` removes before enabling sddm). The two do not conflict.
- **Its own kernel + 28 out-of-tree kmods**: `kernel-*-ogc*.fc45` plus
  `kmod-{ayaneo-platform,evdi,gcadapter_oc,hid-fanatecff,hid-tmff2,kvmfr,
  logitech-trueforce,nct6687d,new-lg4ff,openrazer,ryzen_smu,sc0710,system76-*,
  t150-driver,v4l2loopback,vhba,wl,xone,zenergy}` and their `*-akmod-modules`.
  The CachyOS swap removes them all (they are built for the ogc kernel), and
  `broadcom-wl`, `usbip` and `virtualbox-guest-additions` ride along because they
  depend on that kernel.
- **A terra overlay** (`terra-xorg-x11-server-Xwayland`, `terra-wireplumber*`,
  `terra-bluez*`, `terra-gamescope*`, `terra-mangohud*`) — newer rebuilds that
  each carry `Conflicts:` against the Fedora package they replace. See below; this
  is the only thing that broke the build.
- **Bazzite's own first-boot machinery** stays in the image: `bazzite-hardware-setup`,
  `bazzite-flatpak-manager`, `greenboot-*`, `ublue-os-media-automount`,
  `fedora-kinoite-plasmalogin-workaround` (harmless — it only appends
  shadow/gshadow entries), plus its `ujust` recipes in `/usr/share/ublue-os/just/`
  (ours adds `60-custom.just` there and collides with nothing).
- **`uupd.timer`, not `rpm-ostreed-automatic` staging.** Bazzite ships
  `AutomaticUpdatePolicy=none` and drives updates through `uupd`. Consequence for
  the family's updater path: `ujust update` takes the **uupd branch**
  (`sudo systemctl start uupd.service`) on this image, where on base-main hosts its
  `uupd.timer` check is `not-found` and it takes the plain branch.
- Base differences that cost nothing (both bases behave the same): Fedora repos
  live in `/usr/share/dnf5/repos.d/fedora.repo` (not `/etc/yum.repos.d`), and
  `/usr/local` is still the `../var/usrlocal` symlink.
- No `/usr/share/ublue-os/flatpaks/` and no `flatpak-system-install.service`: the
  image creates both (our `COPY` + our unit). Bazzite's own flatpak set lives at
  `/usr/share/ublue-os/bazzite/flatpak/install` (17 entries) and
  `bazzite-flatpak-manager.service` is enabled — every install path still present
  checks out, but confirm on a live boot which set actually lands.

## The terra trap: only one of the three collisions is a hard requirement

`dnf5 install -y omedora omedora-settings` fails outright on this base:

```
hyprland-no-session-0.56.2-1.fc45.x86_64 requires xorg-x11-server-Xwayland(x86-64),
but none of the providers can be installed
  - installed package terra-xorg-x11-server-Xwayland-26.0.99.903-1.fc45.x86_64
    conflicts with xorg-x11-server-Xwayland provided by xorg-x11-server-Xwayland-24.1.15-1.fc45
```

Root cause, worth internalising: terra's package Provides only the **unqualified**
`xorg-x11-server-Xwayland` (plus its own `terra-` name), while Omedora's
`hyprland-no-session` requires the **arch-qualified capability**
`xorg-x11-server-Xwayland(x86-64)`. Only Fedora's package provides the qualified
form, and terra's `Conflicts: xorg-x11-server-Xwayland` blocks installing it. So the
requirement has no installable provider at all.

Fix (in `phase_base`, before the Omedora install):

```bash
dnf5 install -y --allowerasing xorg-x11-server-Xwayland
```

Measured: this erases terra's Xwayland **alone** — `kwin`, `plasma-workspace` and
`terra-gamescope` all require the plain capability, which Fedora's package
satisfies. Verify the erase list, do not assume it.

The other two are duplicates, not requirements — terra provides the same
capabilities (`pipewire-session-manager`; `terra-bluez` owns `/usr/bin/bluetoothctl`),
so they belong in `EXCLUDED_PACKAGES` rather than being swapped: `wireplumber` and
`bluez`. Without that, the whole transaction aborts with the same
`conflicts with bluez provided by bluez-5.88-1.fc45`. Leaving `bluez-tools` in is
fine (no terra counterpart installed; it resolves against terra's libs).

## The session trap

Bazzite ships `/usr/share/wayland-sessions/plasma.desktop`. This image's SDDM config
(`99-hurunagus-login.conf`) sets `RememberLastSession=true` and **no fixed
`Session=`**, so a second session entry is what a fresh user's first login lands in.
`plasma.desktop` (+ `plasmax11.desktop`) was added to the session `rm -f` list.

**`gnome.desktop` is NOT this:** the parent hurunagus-hyprland image has it too,
because the resolved Omarchy list drags in `gnome-session-wayland-session`,
`gnome-shell`, `mutter` and `gdm` as dependencies of nautilus/gnome-keyring. It is a
pre-existing family trait, left alone on purpose in the clone — removing it is a
payload decision for both repos, not a base-change consequence.

## Pre-flight a full resolve in a throwaway container before rebuilding

A failed image build costs ~10 minutes to reach the same error; a container resolve
costs ~2 and catches **every** conflict at once:

```bash
podman run --rm --entrypoint /bin/bash ghcr.io/ublue-os/bazzite:latest -c "
  dnf5 -y copr enable wegweg7979/omedora-4
  dnf5 install -y --allowerasing xorg-x11-server-Xwayland   # the terra fix
  dnf5 install --assumeno <resolved-list> <EXTRA_PACKAGES>  # look for 'Problem' lines
"
```

`--assumeno` exits 1 by design — the signal is the `Transaction Summary` block
(`Installing: 440 packages`, no `Removing:` line) and the absence of `Problem N:`
lines. Doubles as the check that the EXCLUDED_PACKAGES filter is complete.

## Measured delta vs the Bazzite base (the artifact worth quoting)

`comm` on sorted `rpm -qa --qf '%{name}\n'` from each image: **-77 / +461** names.

- Removed: bazzite's ogc kernel + the 28 kmod-*/akmod-modules, the terra Xwayland,
  the trim list (cosign, cldr-*, CJK fonts, glibc-all-langpacks, ibus*, nvidia-gpu-firmware,
  python3-botocore/boto3/s3transfer), and broadcom-wl/usbip/virtualbox-guest-additions
  which ride the kernel out.
- Added: the Omarchy/omedora stack, the baked apps, brave/firefox, the qemu+libvirt
  host stack, sddm, and the GNOME libraries that come with the list.

## Verifying without booting (the in-image check set)

`bootc container lint` inside the build is not enough on its own — read the payload:
os-release identity keys, `/usr/share/wayland-sessions/`, `readlink -f
/etc/systemd/system/display-manager.service`, `ls /usr/lib/modules/` + initramfs size,
`rpm -q` for every baked app, `omarchy-distro` (returns `fedora` inside a container and
`fedora-ostree` on a booted host — the ostree marker is `/run/ostree-booted`, absent in
a container), `/etc/skel` file count, and the enabled-units list. Probe kept at
`scripts/`-style shape in that session's scratch; it is 40 lines and cheap to redo.

## Things left for the user (not the agent's to do)

- How the repo went live: `gh repo create wegweg7979/omarchybazzite --public`,
  secrets set **before** the push (a `main` push on a non-PR event is a hard failure
  when `SB_SIGNING_KEY` is missing — the workflow refuses to publish an unsigned
  kernel), then `git push -u origin main`, then `gh run watch <id> --exit-status`.
- `disk_config/{iso-gnome,server}.toml` were
  re-pointed from the parent image to `ghcr.io/wegweg7979/omarchybazzite:latest`
  (they `bootc switch` in a kickstart, so leaving them would install the parent).
- CI secrets in the new repo: `SB_SIGNING_KEY` (the same key the parent uses — the
  certificate is committed in `system_files/`, so the local test build ran
  `--build-arg SB_SIGNING=off` and the kernel is unsigned) and `SIGNING_SECRET` for
  cosign.
- `IMAGE_NAME=omarchybazzite` must stay lowercase (ghcr/podman); the display name
  `OmarchyBazzite` lives in os-release. `build-disk.yml` takes
  `github.event.repository.name` lowercased, so the repo name and the image name
  agree whichever case the repo is created with.
- os-release leftovers from Bazzite that the sed deliberately does not touch:
  `VERSION="45.<date>.<n> (Kinoite)"`, `CPE_NAME=cpe:/o:universal-blue:bazzite:45`,
  `BOOTLOADER_NAME="Bazzite Stable (...)"`, `IMAGE_ID`, `HOME_URL`/`SUPPORT_URL`
  (bazzite.gg / discord). `ID` stays `fedora` on purpose: `omarchy-distro` resolves
  `ID=fedora` + `/run/ostree-booted` to `fedora-ostree`, the token the immutable port
  dispatches on.
- `cliamp` is missing from BOTH images — its release URL is dead and it is the one
  sanctioned soft failure. Not a base-change regression.
