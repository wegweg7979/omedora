# Boot-testing a built ISO or image, headlessly

Load this when a build produced an ISO/qcow2/raw and something has to prove it
boots before anyone installs it, rebases onto it or ships it.

## The ladder — stop at the rung that answers the question

1. **Structure, out of the file itself** (seconds, no VM):
   `xorriso -indev <iso> -report_el_torito plain` (volume id, two El Torito
   images), `-ls /` for the files you added, `-extract` of the two GRUB configs,
   `mcopy -i efiboot.img ::/EFI/BOOT/grub.cfg` for the copy firmware actually
   reads, and `checkisomd5` when the build implanted an md5. Catches every repack
   defect without booting anything.
2. **Real firmware, headless** (minutes): the rig below shows the menu, and the
   in-guest proofs show which entry's kickstart was passed and whether that
   release's installer accepted it. Automate this rung; it is where the wiring is
   proven.
3. **The interactive install itself → the user.** `just run-vm` hands them VNC in a
   browser, where "pick the disk, Done, Begin Installation" is three clicks. In a
   headless rig each click costs a screenshot plus a vision round-trip, and a
   mis-click can quit the installer. Hand it over and say which rungs you proved.

## The rig

Direct `qemu-system-x86_64`, NOT the qemux container: qemux configures user-mode
networking through dnsmasq, which dies when the host's inotify instances are
exhausted (`dnsmasq: failed to create inotify: Too many open files` →
`ERROR: Failed to configure user-mode networking`), and `-netdev user` needs no
dnsmasq at all. Keep qemux for the interactive case.

```bash
# BIOS
qemu-img create -q -f qcow2 $S/disk.qcow2 40G      # sparse, throwaway target
qemu-system-x86_64 -name <tag> -enable-kvm -cpu host -smp 4 -m 6G \
  -drive file=$S/disk.qcow2,if=virtio,format=qcow2 \
  -drive file=<iso>,media=cdrom,readonly=on -boot order=d \
  -display none -vga std \
  -qmp unix:/tmp/qmp-<tag>.sock,server,nowait \
  -netdev user,id=n0 -device virtio-net-pci,netdev=n0 \
  -serial file:/tmp/serial-<tag>.log

# EFI: an OVMF pflash pair, with a COPY of the variable store
cp /usr/share/edk2/ovmf/OVMF_VARS.fd $S/vars.fd
qemu-system-x86_64 ... \
  -drive if=pflash,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd \
  -drive if=pflash,format=raw,file=$S/vars.fd \
  -device virtio-tablet-pci ...        # absolute pointer, needed for clicks
```

Drive it with `scripts/qemu-drive.py <sock> shot|key|chord|type|click|quit`. Start
the VM with `terminal(background=true)` — a `nohup`/`&` wrapper is refused — then
interact from later calls. `-display none` is fine: `screendump` reads the
framebuffer directly, so no window ever appears on the user's desktop.

## Two in-guest proofs, worth more than any screenshot

- **Which entry actually booted:** `chord ctrl alt f2` reaches Anaconda's root
  shell on tty2, where `cat /proc/cmdline` prints
  `inst.stage2=hd:LABEL=<volid> inst.ks=hd:LABEL=<volid>:/<variant>.ks`. That one
  line proves the menu entry → kernel arg → per-variant kickstart wiring on real
  firmware, and names the variant you selected.
- **Whether that release's installer accepted the kickstart commands:**
  `grep -i bootc /tmp/anaconda.log` → `WRN kickstart: Command bootc will be parsed
  in DBus module`. A syntax check (`ksvalidator`) is not runtime acceptance; this
  is.
- **The installed system's identity, before you reboot it:** the target is mounted
  at `/mnt/sysroot`, so `cat /mnt/sysroot/etc/os-release` names the variant, and an
  `ostree/deploy/<stateroot>/deploy/<commit>.origin` file holds the update ref —
  read the commit name off an `ls` screenshot, then `cat` that path.

## When the guest is a libvirt domain (not this rig)

The user's own test VM (`hurunagus-test-installer`, `qemu:///system`) is driven with
`virsh`, and the same questions have cheap answers — no serial console needed:

```bash
virsh -c qemu:///system screenshot <dom> /tmp/s.ppm   # then ffmpeg -i s.ppm s.png
virsh -c qemu:///system send-key <dom> --codeset linux KEY_LEFTCTRL KEY_LEFTALT KEY_F2
virsh -c qemu:///system domstats <dom> --cpu-total | grep cpu.time
virsh -c qemu:///system domblkinfo <dom> vda --human | grep Allocation
virsh -c qemu:///system net-dhcp-leases default
```

- `screenshot` + `ffmpeg` + vision is the ground truth for what is on screen. A
  frame frozen on GRUB's `Booting '<entry>'` that never advances is a HANG, not a
  slow boot — do not keep re-capturing it.
- `send-key` accepts CHORDS (several keycodes in one call); Ctrl+Alt+F<n> is how you
  force a console redraw or reach a text console.
- `cpu.time` climbing = the guest is alive. It RESETS on a power-cycle, so a small
  value means "just booted", never "idle" — sample it twice before concluding.
- **A closed TCP port is not evidence of a hang.** A `/dev/tcp` probe that answered
  seconds after boot can be refused once the guest's own firewalld is up; judge
  liveness by `cpu.time`, a renewed DHCP lease (a new expiry = fresh boot) and disk
  allocation, and hand the "is it really at a login prompt?" question to the user,
  who can see the console.
- Firmware/XML edits need a power-cycle to take effect, and OVMF CODE/VARS must be a
  matched pair — see `references/secure-boot-signing.md`.

## Traps

- **`screendump` needs an ABSOLUTE path.** QEMU resolves it against its own working
  directory, so a relative name fails with `Could not create '<rel>': No such file
  or directory` while the same path written absolutely works.
- **QEMU 11's `send-key` has no `hold_time`** — `Parameter 'hold_time' is
  unexpected`. Send `keys` only (add `delay` if you need it).
- **`-device usb-tablet` fails** with `No 'usb-bus' bus found for device
  'usb-tablet'` on the default machine; `-device virtio-tablet-pci` works. Its
  absolute axes are 0..32767, **not** pixels — scale with
  `round(px / width * 32767)`, which is what `qemu-drive.py click` does.
- **Never point the OVMF pflash at the real `OVMF_VARS.fd`** — the guest writes to
  it and the next EFI boot starts from a mutated variable store. Copy it per run.
- **Read guest state from the PNG size** when a vision call per frame is too
  expensive: a black or text-console frame is a few KB, a GTK installer screen is
  tens to ~100 KB. A heuristic for "has the graphical UI come up", never proof of
  what is on screen.
- **Do the GUI interaction in ONE unbroken sequence.** Switching VTs to read the
  guest's cmdline and then switching back did not bring the graphical UI back in
  testing; if you need both, take the GUI screenshot (or read the shell) first and
  click afterwards.
- A headless rig proves the image is structurally sound, boots both firmware
  paths, and hands the right kickstart to the installer. It does **not** prove an
  install completes — say so instead of implying it.
