# Moving virt-manager VMs from the flatpak's session to `qemu:///system`

Why do it: session mode is **rootless**, so it cannot create a macvtap or bridge —
no LAN IP, no inbound, no kernel net offload (and a Wi-Fi uplink cannot be bridged
anyway: 802.11 three-address framing). System mode enables all of it. Performance is
identical otherwise (session mode is already KVM-accelerated).

## First, find out where the VMs actually live

The `virt-manager` flatpak has its **own HOME and its own session libvirt daemon**
(`/app/bin/virtqemud`), so its VMs are *not* in the host's `~/.local/share/libvirt`:

```
~/.var/app/org.virt_manager.virt-manager/config/libvirt/qemu/<vm>.xml   # definitions
~/.var/app/org.virt_manager.virt-manager/data/images/<vm>.qcow2         # disks
```

Read those XML files directly. Do **not** trust `flatpak run --command=virsh …
-c qemu:///session list --all`: which daemon answers is inconsistent between runs
(observed: the same command listing `silverblue`, then `archlinux`+`fedora`, within
minutes). The files are the truth.

## The three XML edits (per VM)

1. **`<emulator>`** → `/usr/bin/qemu-system-x86_64` (it points at
   `/app/lib/extensions/bin/qemu-system-x86_64`, a sandbox path).
2. **`<source file>`** on the disk → `/var/lib/libvirt/images/<vm>.qcow2`.
3. **Delete the `<loader>` and `<nvram>` elements** (they hold sandbox firmware paths
   like `/app/lib/extensions/Qemu/share/qemu/edk2-*.fd`). Keep `<os firmware='efi'>`
   plus its `<firmware><feature …/></firmware>` children: libvirt then autoselects the
   pair for this host. Verified on workstation: both UEFI guests resolved to
   `OVMF_CODE_4M.secboot.qcow2` + `OVMF_VARS_4M.qcow2` — the same 4M secure-boot
   family the flatpak build used, so guest firmware expectations still hold. Drop
   these elements only when `<os firmware=` is present; a BIOS guest has neither.

MAC, qcow2 format and `machine='pc-q35-11.0'` all carry over untouched.

## The root steps

`/var/lib/libvirt/images` is root-only, and privileged steps are the user's to run
(standing rule: draft the command, do not execute it for them). Hand them **one
copy-paste block** so there is a single password prompt:

```bash
sudo -- sh -c '
set -e
SRC=/var/home/user/.var/app/org.virt_manager.virt-manager/data/images
for vm in <vms>; do
  cp --sparse=always "$SRC/$vm.qcow2" "/var/lib/libvirt/images/$vm.qcow2"   # add --reflink=never for a real copy
  chown qemu:qemu "/var/lib/libvirt/images/$vm.qcow2"
  echo "copied and chowned: $vm"
done
restorecon -Rv /var/lib/libvirt/images
'
```

`cp` on this box **reflinks by default** (GNU coreutils `--reflink=auto`), and the
sandbox's data dir and `/var/lib/libvirt/images` are separate **subvolumes of one
Btrfs pool**, so the copy is instant and costs no space:

- measured: 400 MiB copied in 0.003 s for +12 KB of pool usage, `filefrag` marking
every extent `shared`.
- The VM boots fine off it — Btrfs COW makes the copy independent for anything the
guest *writes* (during the boot tests a guest writing 1.4 GB grew pool usage by
~1 GiB as those blocks went private).
- **But deleting the original frees nothing**: the live copy still references the
shared extents. Do not promise reclaimed space, and do not report a copy as "a
real copy, give it a minute" — it is neither slow nor duplicative.
- Add `--reflink=never` only if a genuinely separate physical copy is wanted
(e.g. before deleting the source and expecting the space back, or for backup).
- `stat -c %d` differing between the two paths does NOT mean different disks: on
Btrfs each subvolume has its own device number while sharing one pool, so `df`
reports pool-wide usage for both. Confirm with `findmnt -no SOURCE,FSTYPE` and a
`filefrag -v | grep shared` probe before making any space claim.
- **`/var/lib/libvirt/images` is `drwx--x--x`**: traversable but not *listable* for an
  ordinary user, so a glob inside it — `ls /var/lib/libvirt/images/*.qcow2` — prints
  `No such file or directory`, which looks exactly like the disks having vanished
  (it fooled a check mid-migration). Stat explicit paths instead
  (`stat /var/lib/libvirt/images/<vm>.qcow2`) before reporting anything missing from
  under a root-only directory.

Then, as the user (no root needed — the `libvirt` group covers the libvirt API):

```bash
virsh -c qemu:///system define ~/<vm>-system.xml
virsh -c qemu:///system start <vm>
```

## The two SELinux gotchas, both on paths libvirt creates at runtime

These are what actually blocks a first system VM on an image where libvirt was baked
in. Neither is a VM problem, and both look like something else:

1. **Storage pool** — `Cannot access storage file '/var/lib/libvirt/images/x.qcow2'
   (as uid:107, gid:107): No such file or directory` (uid 107 = `qemu`). Fix:
   `sudo restorecon -Rv /var/lib/libvirt` → the pool and the file come back as
   `virt_image_t`. (Check with `matchpathcon <path>`; the dir starts out `var_lib_t`.)
2. **Logging** — `can't connect to virtlogd: Unable to open file:
   /var/log/libvirt/qemu/x.log: Permission denied`. virtlogd runs as root but is
   *confined*: the dir is created `var_log_t` where the policy wants `virt_log_t`.
   Fix: `sudo restorecon -Rv /var/log/libvirt`.

Both only need doing once per host — subsequent VMs reuse the corrected dirs.

## Verifying a guest really booted, with no console access

`virsh screenshot` fails with `no surface` when the domain uses SPICE with
`<gl enable='yes'/>`; there is nothing useful to capture. What does work:

- **`domblkstat <vm> vda`** — hundreds of MB of `rd_bytes` means the guest's own
  **virtio-blk driver** is running, which firmware alone does not exercise.
- **`cpu-stats <vm> --total`** twice, ~8s apart — a booted idle OS keeps ticking;
  firmware stuck at a prompt sits at ~0%.
- **`/var/lib/libvirt/qemu/nvram/<vm>_VARS.qcow2` appearing** (UEFI guests) — the
  firmware ran and rewrote its boot entries. Correct label is `svirt_image_t:*`.
- **The strongest and cheapest check: `virsh shutdown <vm>` succeeds.** The ACPI power
  button is handled by systemd *inside the guest*; firmware or a hung boot ignores it.
  If it does not go down, leave it running and report — do not `destroy` someone's VM.

Also useful: `/var/log/libvirt/qemu/<vm>.log` should have zero error lines.

## After the move

- The sandbox's session definitions and original disks are the rollback; keep them
  until every guest has booted on system mode, then offer to undefine the session
  copies (the disks are the user's call to delete — never delete them unasked).
- **Back up the definitions and their nvram first.** Copy
  `<flatpak>/config/libvirt/qemu/*.xml` and `…/qemu/nvram/*.fd` somewhere safe before
  undefining: the `.fd` files carry the guests' pre-migration firmware state, which the
  freshly generated system nvram does not have.
- **Undefine from inside the flatpak, with `--keep-nvram` for UEFI guests:**
  `flatpak run --command=virsh org.virt_manager.virt-manager -c qemu:///session undefine
  <vm> --keep-nvram`. A plain `undefine` is refused with `Cannot undefine domain with
  NVRAM/varstore` whenever the domain has an explicit nvram outside the standard path
  (the BIOS guest needs no flag). Confirm from the *filesystem* — `ls
  …/config/libvirt/qemu/*.xml` — since which daemon answers is the unreliable part.
- In virt-manager the VMs live under the **QEMU/KVM (system)** connection.
- Autostart is off by default: `virsh -c qemu:///system autostart <vm>`.
- A guest without `qemu-guest-agent` will not report an IP or shut down gracefully on
  request from the GUI; ACPI shutdown still works.
- Copy order matters: do **one VM at a time** if the host has little RAM to spare
  (three 8-11 GiB guests on a 31 GiB box will thrash).
