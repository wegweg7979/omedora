# Virtualisation host on a hurunagus box

Why "a VM with a real LAN IP" never worked here, what actually fixes it, and the
F45 packaging facts that make the image-side change small. Every number below was
measured on a running hurunagus-hyprland host (F45, image `25f27a6`).

## The diagnosis, in order (do not stop at the first plausible cause)

1. **Wi-Fi is the usual root cause and it is not a distro defect.** A host
   associated to an AP can only carry one MAC per association: a `br0` holding
   `wlp4s0` cannot pass a second MAC (802.11 three-address framing needs 4-addr
   mode / WDS, which consumer APs do not do), and macvtap on a wireless-backed
   link is unsupported for the same reason. A host on Wi-Fi therefore has exactly
   two options: NAT (virbr0/SLIRP, outbound only, never a LAN IP) or nothing.
   Check `ip -br link` + `ip route get 1.1.1.1` BEFORE proposing anything. On
   workstation both I226-V ports read `<NO-CARRIER>` while `wlp4s0` carried the
   default route, which is what "bridging never worked, even baked in" really was.
2. **Session-mode libvirt is rootless and cannot create the interface at all.**
   The virt-manager flatpak runs session libvirt only (no host libvirt on the
   box: `libvirt-daemon-kvm`/`qemu-kvm-core` were absent, the libvirtd units do
   not exist), and creating a macvtap or bridge device needs CAP_NET_ADMIN. So
   the flatpak path can never produce a LAN IP, cable or no cable.
3. Only once 1 and 2 are excluded is it firewalld, `ip_forward`, or SELinux.
   For macvtap/bridge none of those matter: that traffic bypasses the host
   stack, so `net.ipv4.ip_forward = 0` and a `public`-zone-only firewalld are
   both fine.

## The recipe that gives a VM its own LAN address

**macvtap**, created by libvirt per VM at start, no host network change:

- `virt-install --network type=direct,source=enp2s0,source_mode=bridge`
- or on an existing VM, `<interface type='direct'><source dev='enp2s0'
  mode='bridge'/><model type='virtio'/></interface>`.
- The guest DHCPs its own 192.168.0.x from the router. The host keeps its address.
- **macvtap in `bridge` mode blocks host↔guest traffic on that NIC** (packets do
  not loop back to the host stack). Pair it with a second virtio interface of
  `type='user'` plus a hostfwd rule when host↔guest is needed: `hostfwd` gives
  host→guest, and the guest reaches the host at <lan-ip>. Do NOT try to get
  host↔guest from the macvtap NIC.
- `mode='passthru'` hands the whole NIC to the guest (host loses it) — never the
  default choice on a box that needs its own connectivity.

## F45 packaging facts (read from the RPMs, not from memory)

- The modular daemon units are NOT in `libvirt-daemon` (that package ships only
  the monolithic `libvirtd.{service,socket}`, `-ro`, `-admin`, `-tcp`, `-tls`):
  - `virtqemud.{socket,service}` → **libvirt-daemon-driver-qemu**
  - `virtnetworkd.{socket,service}` → **libvirt-daemon-driver-network**
  - `virtproxyd.{socket,service}` → **libvirt-daemon-proxy**
- `virt-ssh-helper` (what makes `qemu+ssh://` remote GUI work) → **libvirt-daemon-common**.
- `libvirt-daemon-kvm` already requires driver-qemu, driver-network, driver-nodedev,
  driver-storage, driver-interface, driver-nwfilter, driver-secret, daemon-lock,
  daemon-log, daemon-proxy, **libvirt-ssh-proxy** and `qemu-kvm` — so the daemon
  stack is one package plus `-config-network` and `libvirt-client` for `virsh`.
- `dnf5 repoquery -l <pkg>` returned NOTHING for these unit files on this host
  (filelists metadata unavailable); `dnf5 download` + `rpm2cpio | cpio -t` is the
  reliable way to enumerate shipped units. Same for `dnf5 repoquery --whatprovides
  '/usr/lib/systemd/system/virtqemud.socket'`: use the download-and-extract route.
- **Fedora's `90-default.preset` DOES contain `enable virtqemud.socket`**, but
  `systemctl preset` only fires from a package `%post` under a running systemd —
  in a container build it does not, which is why the image needs explicit
  `enable_unit virtqemud.socket` / `virtnetworkd.socket` (same reason `sshd`
  needed one). Confirm the socket pair actually shipped before assuming.
- **The default NAT network cannot be created at build time.**
  `libvirt-daemon-config-network` defines it via `virsh net-define` in `%post`,
  which needs a running daemon and is silenced in the container, so
  `/etc/libvirt/qemu/networks/default.xml` does not exist in a built image. Bake
  it from `/usr/share/libvirt/networks/default.xml` plus the autostart symlink
  `/etc/libvirt/qemu/networks/autostart/default.xml -> ../default.xml` (that
  symlink is the mechanism `virsh net-autostart` itself uses).
- **Group gids in `/etc/group` overrides: only the base device groups have fixed
  ids.** `audio 63 / video 39 / kvm 36 / render 105 / input 104` are stable, but
  `libvirt`'s gid is allocated by the packaging's sysusers file (962 on this box),
  so read it with `getent group libvirt` instead of hardcoding a number.
- `add-default-user-groups.service` is MARKER-guarded
  (`/var/lib/.user-groups-initialized`) and therefore runs ONCE per system: adding
  a group to that script reaches fresh installs only. Existing boxes need a
  one-off `usermod -aG <group> <user>` — and do not just bump the marker, that
  re-appends every other group line to `/etc/group` a second time.

## Cost, measured (so the size argument is never guessed)

| Set | Packages | Download | Installed |
|---|---|---|---|
| `qemu-kvm libvirt-daemon-kvm libvirt-daemon-config-network libvirt-client virt-install` | 152 | 68 MiB | **266 MiB** |
| the same plus `virt-manager` | 160 | 70 MiB | 276 MiB |

**virt-manager itself is only ~10 MiB** — its GTK stack is already in the image.
So "keep the flatpak GUI to save image size" is NOT a real argument; the real one
is that Flathub updates it without an image rebuild. `swtpm` and `edk2-ovmf`
(47 MiB) stay out until a VM needs a TPM or UEFI firmware.

## Flatpak QEMU, measured (what the session-mode setup actually gets)

- The pair `org.virt_manager.virt-manager` + `org.virt_manager.virt_manager.Extension.Qemu`
  bundles QEMU (11.0.1 on this box — the extension's AppStream says 9.2.0, trust
  the binary) and libvirt 12.9.0; F45 RPMs were QEMU 11.1.3 / libvirt 12.6.0.
  A wash, and the flatpak's libvirt is the NEWER one.
- The extension binary cannot be run from its path directly
  (`libfdt.so.1: cannot open shared object file`) — check versions with
  `flatpak run --command=sh <app> -c 'qemu-system-x86_64 --version'`.
- `/dev/kvm` is visible and writable inside the sandbox, and `/dev/vhost-net` is
  `0666 root:kvm`, so guests are KVM-accelerated with host-passthrough CPU — there
  is no performance penalty for the flatpak, which is why the answer to "is the
  RPM more optimal" is no.
- **SLIRP cannot use kernel-side offload:** `-netdev user,id=n0,vhost=on` fails
  with `Invalid parameter 'vhost'`, so all guest traffic is processed in QEMU
  userspace. That is a session-mode/network-backend limit, not a flatpak one.
- The flatpak grants `filesystems=...;/run/libvirt;xdg-run/libvirt` and
  `devices=all`, so the GUI is *designed* to reach a host `qemu:///system` once
  the daemons are baked — but that pairing is UNVERIFIED on this box (no host
  libvirt existed to test against). Verify it after the first bake: if the
  sandbox cannot pass the libvirt group / reach `virtqemud-sock`, the fallback is
  one line — add `virt-manager` to `EXTRA_PACKAGES`.

## Post-deploy checks after baking the daemons

```bash
rpm -q qemu-kvm libvirt-daemon-kvm libvirt-client virt-install
systemctl is-enabled virtqemud.socket virtnetworkd.socket
ls -l /run/libvirt/virtqemud-sock /run/libvirt/virtnetworkd-sock   # mode + group
virsh -c qemu:///system nodeinfo
virsh net-list --all            # default present and autostart=yes
virt-host-validate qemu         # /dev/kvm, iommu, etc.
```
Run these over ssh on the wired box, then create one VM with the macvtap
interface and confirm from another LAN host that the guest answers on its OWN
192.168.0.x — that is the only proof the capability actually landed.

## Testing a foreign-distro app in a throwaway VM (the Omarchy VM-image route)

An app that is an Arch package (`*.pkg.tar.zst`) and expects pacman + Omarchy +
Hyprland cannot be judged by running its extracted binary on the live session —
that executes unreviewed third-party code with the user's session privileges.
Prove it in a throwaway VM, and do not install a distro to do it: Omarchy
publishes a PREINSTALLED image of its current release, so there is no installer
wizard, no archinstall config and no root.

**Where the artifacts are.** `https://nightly.omarchy.org/stable/latest.json`
(and `.../edge/latest.json`) is the index; a published file is never replaced,
only `latest.json` changes. Fields that matter:

| Field | What you get |
|---|---|
| `.url` / `.sha256` / `.size` | the release ISO (~6.5 GB, interactive installer) |
| `.vm.url` / `.vm.sha256` / `.vm.size` | a PREINSTALLED qcow2 of the release (~4.2 GB) |
| `.vm.unpacked` + `.vm.unpacked_files` | `vmlinuz`, `initrd`, `cmdline`, the `vm-boot` helper, `SHA256SUMS` |
| `.vm.user` / `.vm.password` | the image's own published throwaway desktop login |
| `.vm.ssh` | keys only, password auth off |

Fetch the `unpacked/` files beside the image and `sha256sum -c SHA256SUMS` them —
those are what make the fast, firmware-free boot possible.

**Read the published `vm-boot` before writing your own; it is the reference
implementation.** What it does, and what you need to reproduce:

- Boots the image's own kernel — `-kernel vmlinuz -initrd initrd -append "$(cat
  cmdline)"` — skipping firmware and the boot loader, which is seconds to SSH
  instead of ~20 s. The published cmdline already carries the root PARTUUID,
  `rootflags=subvol=@` and a serial console.
- Runs the machine on a qcow2 overlay so the downloaded image is never written
  to; guest state then survives reboots if you keep the overlay.
- Hands a per-boot SSH public key into the guest through the firmware tables as a
  systemd credential (an SMBIOS type 11 string carrying a couple of `tmpfiles.d`
  lines). Guest SSH takes keys only, so that channel IS the way in; copy the
  script's approach rather than re-deriving the payload. QEMU takes it as `-smbios
  "type=11,value=…"`; libvirt needs `<smbios mode='sysinfo'/>` inside `<os>`
  plus an `<oemStrings><entry>` under `<sysinfo type='smbios'>`.
- Every boot is a fresh machine unless the disk keeps its writes: the first boot
  takes its machine ID from the SMBIOS UUID and generates new SSH host keys. The
  published desktop login belongs to the image and stays inside this throwaway
  VM; the user's own accounts and keys are never involved.

**Keep the whole thing rootless.** `/var/lib/libvirt/images` on these hosts is
root-owned and an agent shell cannot authenticate for privilege escalation, so run
plain `qemu-system-x86_64` with everything under the agent's own directory: the
download, the overlay, the key, the pidfile and the QMP socket. Session libvirt
(`qemu:///session`) is the alternative shape. The `qemu:///system` VMs on this box
belong to the user — do not repurpose, reconfigure or delete them. A 4 GB image
left in the scratch dir is pruned after a day idle: say so, and move it under the
user's home when it has to outlive the session.

**The QEMU shape Omarchy's own CI verifies the image with** (so "the desktop comes
up" is not something to re-derive): `-machine q35,accel=kvm -cpu host -smp 4 -m 4G`,
the disk as `-drive file=run.qcow2,format=qcow2,if=none,id=d0 -device
virtio-blk-pci,drive=d0`, `-device virtio-vga`, `-device virtio-rng-pci`,
`-netdev user,id=n0,hostfwd=tcp:127.0.0.1:$port-:22 -device virtio-net-pci,netdev=n0`,
`-qmp unix:$state/qmp.sock,server,nowait -pidfile … -daemonize`. **`-device
virtio-vga` with NO 3D (no virgl, no venus) is enough for a Hyprland desktop** — do
not fight GL to get a first look. To let the user see and click it, swap
`-display none` for `-display gtk`, launched with the live session's environment
(`scripts/wayland-env.sh`), and pin the panel with `-global virtio-vga.xres=1920
-global virtio-vga.yres=1080` so the guest's monitor matches the resolution under
test.

**Verify the guest the way their harness does**, not from a screenshot alone:
`pgrep -x Hyprland` for the session, `systemctl is-system-running --wait` in
`{running, degraded}`, `systemctl --failed` empty — then capture with the guest's
own `grim`. Their reusable seams: `VM_STATE_DIR` (where the overlay lives; it needs
room to grow), `SMP`/`MEM`, `SSH_PORT`, `VM_UUID`, `APPEND` (extra kernel args),
`QEMU_EXTRA` (extra QEMU args, split on spaces). **Omarchy ignores the power
button**, so a hypervisor shutdown request does nothing — power off from inside the
guest or destroy the domain.

**A VM has no GPU, so Vulkan is CPU-only.** Install `vulkan-swrast` (lavapipe) in
the guest when the app demands a Vulkan device, and report plainly that encode
speed, frame rate and any AI filter are NOT representative of the real hardware —
proving the code path is not proving the performance.

**The other route — a real install — is heavier:** the release ISO's configurator is
interactive, and its unattended mode is driven by a cloud-init NoCloud seed on a
second drive (`cidata` label), a shape Proxmox, libvirt and Packer already know how
to attach. Take it only when the VM must persist as a machine, not for a look at
one app.

## Booting a bootc qcow2: build the disk as root, run the VM rootless

Converting the image to a disk is the one step on this box that needs the user's
password: `sudo` is password-only (no NOPASSWD rule) and BIB is only ever run
under it — a `--rootfs=btrfs` disk cannot be assembled in a rootless userns.

- Put the privileged half in ONE script and run it as a top-level
  `sudo /abs/path/script.sh` — that is the form Hermes turns into the masked
  password prompt, and the single prompt then covers everything inside it,
  including the rootful podman pulls.
- **Do not reuse the Justfile's `_rootful_load_image`.** It moves the image over
  `ssh $(id -u)@localhost`, and `user` has no `~/.ssh/authorized_keys` on this box,
  so it dies `Permission denied (publickey)`. Have the root script `podman pull`
  the registry ref instead.

Inside the script, mirror `_build-bib`: `podman run --rm --privileged
--pull=newer --net=host --security-opt label=type:unconfined_t`, mount the config
as `/config.toml:ro`, a `mktemp -d` dir as `/output`, and
`/var/lib/containers/storage`; then `mv $BUILDTMP/* output/` + `chown -R user:user
output/` so the repo's `output/qcow2/disk.qcow2` layout matches what
`just run-vm-qcow2` expects.

**A disk_config customising only the filesystem yields a VM nobody can log into**
(SDDM up, no account). Put the user in the throwaway config instead of editing the
repo — `[[customizations.user]]` with `name`, `key = "<contents of
~/.ssh/id_ed25519.pub>"` and `groups = ["wheel", "audio", "video", "kvm",
"render", "input"]`, plus `[[customizations.files]]` for the two test-only files:
`/etc/sudoers.d/90-vmtest-nopasswd` (mode `0440`, `root:root`, `user ALL=(ALL:ALL)
NOPASSWD: ALL`) and `/etc/sddm.conf.d/60-vmtest-autologin.conf` (`[Autologin]`,
`User=user`, `Session=<desktop-file basename>`). Key-only SSH + NOPASSWD + autologin
means no password exists anywhere in the test, and it is plainly test-only rather
than a change to the image's shipped posture — say both out loud to the user.

Then boot it rootless exactly as in the section above (`-display gtk` launched
through `scripts/wayland-env.sh`, `-device virtio-vga`, hostfwd for SSH): the disk
lives under the user's home, so no libvirt domain and no `/var/lib/libvirt/images`
access is involved.

## Fleet note

`workstation` and `desktop` run the same image digest, so ONE bake covers both;
the user's rule is that capabilities belong in the image ("all systems have equal
capabilities"), never layered on a running box.
