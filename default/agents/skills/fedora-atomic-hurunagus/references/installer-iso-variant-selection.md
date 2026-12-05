# Installer ISO: how the installed image is chosen, and how a variant menu is built

For "can the hurunagus installer let me choose WHICH hurunagus image to install?" — the
answer shape, the mechanisms, and the traps. Two facts decide the whole design:

1. **Anaconda cannot choose a bootc image in its UI.** The installation source must come
   from a kickstart (Red Hat's image-mode docs are explicit; still true through RHEL 10 /
   Anaconda 45-46). So "pick the distro" can never be an installer spoke — it is a
   boot-time kickstart selection.
2. **BIB's `anaconda-iso` emits exactly ONE boot entry** and auto-adds the source command.
   A menu therefore means editing the generated ISO's boot config, or moving to the newer
   `image-builder` `generic-iso` family where `iso.yaml` defines entries natively.

The good news that removes most of the work: **every hurunagus variant is anonymously
pullable from ghcr**, so an installer never has to embed any of them — it can pull the
chosen one. Probe (works unauthenticated; `gh api /users/<owner>/packages` needs
`read:packages` and 403s):

```bash
skopeo inspect --no-tags docker://ghcr.io/wegweg7979/<image>:latest | \
  python3 -c "import sys,json; j=json.load(sys.stdin); print(j['Digest'], j.get('Labels',{}).get('org.opencontainers.image.version'))"
```

## Read what BIB actually generated, without building

`output/manifest-iso.json` (written by a previous BIB run, pure JSON: `version` /
`pipelines` / `sources`) is the authority — grep it instead of relying on memory:

```bash
python3 - <<'EOF'
import json,re; s=json.dumps(json.load(open('output/manifest-iso.json')))
for pat in ['ostreecontainer','inst.ks','inst.stage2','grub2.iso']:
    print(pat, len(re.findall(re.escape(pat), s)))
EOF
```

Measured shape of this family's ISO:

- the generated kickstart sits at the **ISO root as `/osbuild.ks`**, and the boot entries
  carry `inst.stage2=hd:LABEL=<isolabel>` + `inst.ks=hd:LABEL=<isolabel>:/osbuild.ks`
  (`<isolabel>` is generated, e.g. `Fedora-S-dvd-x86_64-45` — not something you choose);
- the payload is exported to `/container` (OCI, `remove-signatures`) and installed with
  `ostreecontainer --url=/run/install/repo/container --transport=oci --signatureverification=false`;
  BIB's own `%post` then runs `bootc switch --mutate-in-place`, and the repo's
  `disk_config/*.toml` `%post` re-points that switch at the registry ref;
- **the boot config lives in TWO places** — stages `grub2.iso` (EFI) and `grub2.iso.legacy`
  (BIOS): `EFI/BOOT/grub.cfg` inside `images/efiboot.img` (a FAT image embedded in the ISO)
  and `boot/grub2/grub.cfg` + `images/eltorito.img` for BIOS. Any menu patch must cover both,
  and the EFI one needs the FAT image rebuilt, not just recompiled grub config;
- ISO size is dominated by that embedded payload (an OCI export of the whole image — ~5.8 GiB
  compressed for the flagship), so it stays huge no matter how many variants a menu offers.
  Embedding N variants is never the answer; pull them.

## Which kickstart commands the installer env really has (verify, never recall)

The kickstart command set is in pykickstart, and in F45 the package **`pykickstart` is only
CLI + docs** — the library is `python3-kickstart`:

```bash
dnf5 repoquery --available --whatprovides 'python3dist(pykickstart)'   # -> python3-kickstart
dnf5 download python3-kickstart && rpm2cpio python3-kickstart-*.rpm | cpio -idm
sed -n '1,60p' usr/lib/python3.*/site-packages/pykickstart/commands/bootc.py
```

What the `bootc` command (F43+) does, read from that file:

- `bootc --source-imgref=registry:<ref>` is **required** and only resolves with a transport
  prefix (`registry:`); `--target-imgref=<ref>` must **not** carry one; `--stateroot`
  defaults to `default`; F45 adds `--bootloader` and `--composefs`;
- `conflictingCommands = ["ostreesetup", "ostreecontainer"]` — **it cannot coexist with
  `ostreecontainer`**, which is exactly what BIB's `anaconda-iso` auto-adds.

Consequence for this repo: on the `anaconda-iso` path the variant switch must stay the
`%post bootc switch --mutate-in-place --transport registry ghcr.io/wegweg7979/<variant>:latest`
line the `disk_config/*.toml` files already use. `bootc --source-imgref` is only usable where
you own the kickstart — the image-builder example puts it in
`/usr/share/anaconda/interactive-defaults.ks`. Also: **Anaconda refuses kickstart installs from
a Live ISO**, so "Live ISO + inst.ks" is not a route either.

## mkksiso (lorax): injects files, cannot add a menu entry

`dnf5 repoquery --available lorax` (F45 has it). Read the source before trusting it:
`usr/lib/python3.*/site-packages/pylorax/cmdline/mkksiso.py` → `MakeKickstartISO`.

- **CAN**: add files (`--add` maps each to the ISO **root basename**), set/replace `inst.ks`
  on EXISTING entries (`--ks`, `-c`), remove/replace kernel args, change the volid, rebuild
  `efiboot.img` (needs root), `-update` the changed configs, repack with
  `xorriso -indev … -outdev … -boot_image any replay`, re-implant the md5 (`implantisomd5`).
- **CANNOT**: add a boot-menu entry. So a real menu is a custom repack — extract, patch BOTH
  grub configs, rebuild `efiboot.img`, repack with the replay form, re-implant md5 — and it is
  not trusted until booted in **BIOS and EFI** in a VM.

## The native-menu path (BIB's successor)

`bootc-image-builder` is deprecated in favour of `image-builder` (BIB types seen in
`build --help`: `ami, anaconda-iso, bootc-installer, gce, iso, ova, pxe-tar-xz, qcow2, raw,
vhd, vmdk`; image-builder adds `generic-iso` / `ostree-iso` / `bootc-generic-iso`).
`generic-iso` reads `/usr/lib/image-builder/bootc/iso.yaml` **from the container**:

```yaml
label: "Hurunagus-Installer"
grub2:
  timeout: 5
  default: "Hyprland"
  entries:
    - name: "Hyprland"
      linux: "/images/pxeboot/vmlinuz inst.stage2=hd:LABEL=Hurunagus-Installer hurunagus.variant=hurunagus-hyprland"
      initrd: "/images/pxeboot/initrd.img"
```

Sibling config files in that directory: `disk.yaml`, `blueprint.json`/`blueprint.toml`,
`extras.yaml`, plus `variant.d/<name>/` override dirs selected with `--bootc-variant`.

Trade-off: that family is a **live-root ISO (dracut-live), not Anaconda**, and you cannot add
files to the ISO9660 root — so variant resolution there is a kernel argument, or a picker in
the live environment running
`bootc install to-disk --source-imgref registry:ghcr.io/wegweg7979/<variant>:latest`.

## The options, priced

| | Shape | ISO surgery | Cost | What it buys |
|---|---|---|---|---|
| **A** | Keep `anaconda-iso`; repack to add N menu entries + N tiny per-variant ks files, each doing the `%post bootc switch` | yes, custom repack | ~1 day incl. BIOS+EFI VM boot test | One ISO, real install-time menu, payload still usable offline |
| **A'** | Same, but the ISO is built from a minimal `fedora-bootc` payload instead of the flagship | same | same, ISO shrinks to ~1 GB | Thin network installer; nothing usable offline |
| **B** | No surgery: one ks per variant, build N ISOs from one CI matrix job | no | hours | "Download the right ISO", not a menu |
| **C** | Move to `image-builder` `generic-iso`: menu natively from `iso.yaml` + a live picker (`bootc install to-disk`) | no | days, new pipeline | Best UX (real picker, disk/user flow), least proven |
| **D** | Don't touch the installer: install one variant, choose the distro at first boot via a `hurubase`-backed menu row | no | ~free | Covers already-installed boxes; costs a second full image pull |

Default recommendation: **A for the installer plus D as the cheap complement** (A's menu only
helps someone holding the ISO, D covers everything already installed). B if no menu is actually
required; C only if Anaconda is deliberately dropped.

## Traps in this repo — check them before planning

- **CI and the Justfile build different ISO types.** `.github/workflows/build-disk.yml` uses
  the `anaconda-iso` matrix with `disk_config/iso-gnome.toml`; the Justfile's `build-iso`,
  `rebuild-iso`, `run-vm-iso` and `build-server-iso` still pass the legacy `iso` type. A
  workstation ISO and a CI ISO are not the same artifact family.
- **`disk_config/iso-gnome.toml` DISABLES `org.fedoraproject.Anaconda.Modules.Network`, while
  its `%post` performs a registry `bootc switch`.** A switch has to reach the registry from the
  installer environment. Before relying on the switch (or on a variant selected by it), boot a
  real ISO and read `bootc status` on the installed system to see whether the origin really moved
  to ghcr — a variant-selecting ISO needs the Network module back on, or the switch moved to
  first boot.
- **`hurunagus-silverblue`'s `.github/workflows/build-iso.yaml` mounts `./config.toml`, which
  that repo does not contain** — check it before folding that ISO job into anything.
- `bootc switch --mutate-in-place` in `%post` is the *only* image-changing seam available on the
  BIB `anaconda-iso` path; do not plan around `bootc --source-imgref` there.
