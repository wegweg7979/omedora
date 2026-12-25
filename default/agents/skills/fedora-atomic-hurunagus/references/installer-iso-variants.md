# One installer ISO, a variant menu (`hurunagus-installer`)

Repo: `~/hurunagus-installer` — **live as github.com/wegweg7979/hurunagus-installer**
(created and pushed 2026-11, branch `main`, local checkout tracks it) — builds ONE
anaconda-iso that installs any variant, chosen from the boot menu. `variants.conf`
is the single source of truth (address / label / desktop / `offline|pull`); the
kickstarts, the menu entries and the CI gates are all generated from it. Probe:
`python3 tools/make-variant-iso.py --variants variants.conf --input <iso> --output <out>`.

**Variant scope the user set (2026-11) — three, and only these:**
`hurunagus-hyprland` (the `offline` payload), `hurunagus-silverblue` (now F45),
`hurunagus-ublue`. `omarchybazzite` is deliberately NOT in the installer set and
the dead names stay out; a **KDE variant is the acknowledged gap** (needs an image
repo first, then one line here). The same turn settled the `offline` + `pull`
split (one embedded payload for a no-network install, the rest pulled at install
time) and "keep it separate" in `hurunagus-installer`.

## The upstream constraints (all verified, none guessable)

- **Anaconda cannot pick a bootc image in its own UI** — the image comes from the
  kickstart a boot entry points at. So "choose the distro at install time" is
  always "choose a boot entry", and BIB emits exactly ONE working entry.
- **`bootc` is a real kickstart command in F45** (`python3-kickstart` ships
  `commands/bootc.py`: F43 base + F45 `--bootloader`, `--composefs`).
  `--source-imgref` requires a `registry:` prefix, `--target-imgref` must NOT have
  one, and `conflictingCommands = [ostreesetup, ostreecontainer]` applies **within
  one parsed document** — which is why a *separate* `<variant>.ks` fetched by
  `inst.ks=` may use `bootc` even though BIB's `/osbuild-base.ks` uses
  `ostreecontainer`, and why an `%include` of that file would break it.
- **BIB's `anaconda-iso` cannot do an offline install as shipped.** It writes
  `/osbuild.ks` (`%include /run/install/repo/osbuild-base.ks` + the config.toml
  `%post`) and `/osbuild-base.ks`, whose `%post --erroronfail` runs
  `bootc switch --mutate-in-place --transport registry <ref>` — that needs the
  network, so an offline install dies at the switch. Any "offline + pull" design
  must own its own kickstart (as this repo does) and retry the switch at first
  boot; the generated oneshot does `bootc switch … && touch /var/lib/hurunagus-origin-fix-attempted`.
- **The boot menu lives in TWO places.** BIOS: `/boot/grub2/grub.cfg` on the
  ISO9660. EFI: `/EFI/BOOT/grub.cfg` **inside `images/efiboot.img`** — the
  ISO9660 copy of that path is what `mkefiboot` copied in, so patching only the
  ISO9660 file changes nothing for firmware.
- **The volume id varies by builder** (`Fedora-S-dvd-x86_64-44` from BIB,
  `hurunagus-x86_64-latest` from the bluebuild ISO job). Read it from the input
  ISO; never hardcode it in an `inst.ks=hd:LABEL=…` line.
- **`mkksiso` cannot add menu entries** (read `pylorax/cmdline/mkksiso.py`: it
  adds files, edits the cmdline of *existing* entries, rebuilds `efiboot.img`,
  re-implants the md5). Entries must be written by hand.

## The menu contract

- **A variant's menu text is built in ONE place** (the generator's `menu_label`):
  the label in `variants.conf` is the NAME, and `Install ` is added by the
  generator. Writing `Install …` in `variants.conf` as well puts
  `Install Install Hurunagus Silverblue (…)` in both GRUB menus — cosmetic to the
  install, obvious to anyone booting it, and invisible to a test that only looks
  for filenames. Assert the absence: `! grep -q 'Install Install' <cfg>`.
- **The `offline` variant must own the FIRST entry.** GRUB boots the first entry
  when its timeout expires, so inserting the `pull` entries *before*
  bootc-image-builder's own install entry makes a network-requiring variant the
  default — the exact thing the embedded payload exists to avoid. Insert the
  extras after that entry's closing brace, re-label it to the offline variant so
  every row reads the same way, and assert that the FIRST `menuentry` block's
  `inst.ks=` names the offline kickstart (not merely that it appears somewhere).
- `test/test-repack.sh` runs these against the fixture ISO (28 assertions today —
  7 of them cover the network ISO's payload-stripping mode) — the
  only cheap place a menu contract can be enforced, since nothing else reads the
  generated entries before firmware does.
- Booting the result, BIOS and EFI: `references/boot-testing-images-headless.md`.

## The depsolve trap: Fedora 45 moved the base repos out of `/etc/yum.repos.d`

**A bootc-image-builder ISO build of a hurunagus image fails with `No match for
argument: coreutils` (…for all 22 installer-env packages) because the image no
longer ships Fedora's repo definitions in `/etc/yum.repos.d`.** Evidence, all
read-only: the CI diagnostic (`podman run --entrypoint bash <ref> -lc 'ls
/etc/yum.repos.d'`) lists only the COPRs, brave and negativo17 — no `fedora.repo`;
on the live host `rpm -ql fedora-repos` shows the files now live in
**`/usr/share/dnf5/repos.d/`** (image-owned, read-only) while `/etc/yum.repos.d`
keeps only third-party repos; `dnf5 repolist` on the host does list `fedora`/`updates`,
because dnf5 reads both directories. BIB's installer-env depsolve reads the
image's `/etc/yum.repos.d` only, so it resolves nothing, with **no** download
attempt in its (debug-level) log — the same failure with `--use-librepo=True` and
`False`.

Fix, if a payload image must be ISO-installable: copy the repo files into `/etc`
in the image (copies, not symlinks — osbuild copies `/etc` as files). The shipped
patch is in the image's `build_files/build.sh`, at the end of `phase_base`:
`install -m 0644 /usr/share/dnf5/repos.d/{fedora,fedora-updates,fedora-cisco-openh264}.repo /etc/yum.repos.d/`.
**Three files, not two**: the installer env resolves `openh264` from
`fedora-cisco-openh264` (it was the only package from that mirror in a working
build's manifest). Verify the premise without a build — point `dnf5 --config` at a
scratch `reposdir` holding just those files and query BIB's missing list: all 22
resolved that way. The alternative — a throwaway `FROM <image>` wrapper that only
adds those files — works but changes the payload's own image reference, so the
generated `/osbuild-base.ks` switch target stops naming a real registry ref and
the tool's base-image check has to rewrite it.

## The repack, and why it needs no root

- **BIB no longer pulls the image it builds from.** CI and `just build` both die
  with `failed to inspect the image: image not known` / "bootc-image-builder no
  longer pulls images, make sure to pull it before running" unless
  `sudo podman pull <ref>` runs first into **rootful** storage (the flagship
  Justfile's `_rootful_load_image` exists for exactly this). A wrapper that only
  runs `podman run … bootc-image-builder` reproduces the failure.

`xorriso -indev IN -outdev OUT -boot_image any replay -overwrite on`
`-update <patched bios.cfg> /boot/grub2/grub.cfg`
`-update <patched efi.cfg> /EFI/BOOT/grub.cfg -update <new efiboot.img> /images/efiboot.img`
`-map <variant>.ks /<variant>.ks … -append_partition 2 C12A7328-… <new efiboot.img>`

- The EFI FAT image is edited with `mcopy -o -i efiboot.img cfg ::/EFI/BOOT/grub.cfg`
  instead of by mounting it — which is what keeps the whole tool rootless. A real
  20 MiB BIB FAT image has ~12 MB free, so a longer config fits in place; verify
  with `mdir`/`mcopy` read-back rather than trusting the write.
- `-update` for files that already exist on the ISO, `-map` for the new kickstarts.
  `-append_partition <ESP guid>` is what makes the new EFI image take effect.
- Then `implantisomd5` (the "Test this media" entry checks it), and verify:
  volume id unchanged, `El Torito boot img :` still 2, kickstarts listed at `/`,
  no `/osbuild.ks` left in either GRUB config, and the FAT copy carrying the new
  entries.

## Booting an ISO on this machine

- **Keep ISO files on local disk, never on `~/GoogleDrive`.** QEMU takes a
  "consistent read" lock on the image; through a FUSE mount (`~/GoogleDrive` is
  `fuse.rclone`) or the Flatpak document-portal path (`/run/user/1000/doc/…`,
  which flatpak virt-manager uses) that lock fails with `Failed to get
  "consistent read" lock: Input/output error` and the VM dies before it starts
  ("process exited while connecting to monitor"). The old `~/GoogleDrive/junk/*.iso`
  ISOs therefore cannot be booted in place — copy them local first. Workarounds:
  `<shareable/>` in the libvirt disk XML, or skip libvirt entirely.
- The paths that do work here, both with no libvirt involved: `just run-vm`
  (qemux under podman with the ISO bind-mounted) and a headless
  `qemu-system-x86_64 -enable-kvm … -display none -vga std -device virtio-tablet-pci
  -qmp unix:/tmp/qmp.sock,server,nowait`, driven over QMP with screendump + send-key
  (boot menu proof, `/proc/cmdline` inside the installer on tty2 via ctrl-alt-f2,
  mouse clicks as `input-send-event` abs coords scaled to 0..32767).
  `docker.io/qemux/qemu` itself fails on this host with `dnsmasq: failed to create
  inotify: Too many open files` (inotify max_user_instances=128), which is a host
  sysctl — use plain qemu instead.

## Proving it without a multi-GB build

- `test/make-fixture-iso.sh` builds a ~40 MiB ISO with BIB's exact layout
  (`xorrisofs -b images/eltorito.img -no-emul-boot -boot-load-size 4 -boot-info-table`
  `-eltorito-alt-boot -e --interval:appended_partition_2:all:: -no-emul-boot`
  `-append_partition 2 C12A7328-… efiboot.img -isohybrid-gpt-basdat`).
  `test/test-repack.sh` = 28 assertions on it, green in CI.
- Then run the same tool against a REAL ISO (the archived ones under
  `~/GoogleDrive/junk/*.iso` are BIB-built anaconda-isos and work); it is
  read-only apart from the output copy. 20/20 here.
- `ksvalidator` (F45 pykickstart extracted from `python3-kickstart`) validates the
  generated kickstarts offline — the cheapest proof that `bootc --source-imgref=…`
  parses on the target release. ShellCheck likewise comes out of the RPM into the
  scratch dir; never layering either on the running system.

## CI shape that works for this repo

`test` (fixture repack) → `refs` (every address anonymously pullable via
`skopeo inspect --no-tags docker://` **and** present in `hurubase --list-refs`,
cloned at depth 1) → `iso` (BIB build, then the repack inside
`registry.fedoraproject.org/fedora:45`, so xorriso/mtools/isomd5sum match the
ISO's own tooling). The `refs` gate keeps a typo or a privatised image out of the
menu; the `iso` job is what caught the BIB-pulls-nothing change — a new image
tool is worth one real CI run before believing it. With the repo fix in the image
it runs end to end: BIB → 7.0 GiB anaconda-iso → repack → 6.96 GiB
`hurunagus-installer-iso` artifact, `implantisomd5` run and `checkisomd5` passing,
BIOS 7 / EFI(ISO9660) 6 entries, all variants present. Dispatch it with
`gh workflow run iso.yml -R wegweg7979/hurunagus-installer --ref main` — no commit
needed, the job pulls `latest` with `--pull=newer`.

## Two ISO shapes from one build: the full offline one and the payload-free network one

Both come out of the SAME bootc-image-builder `anaconda-iso`; only the repack
differs, so the expensive BIB build runs once (`just variant-iso` and `just net-iso`
locally, two repack steps in one CI job).

Measured on the full ISO: `/container/` payload **5.81 GiB**, `/images/`
(Anaconda env 988 MiB + initrd + kernel) **1.12 GiB**, grub/EFI/kickstarts 11 MiB —
the payload is 83 % of the file. Read the same breakdown out of any ISO with
`xorriso -indev <iso> -find / -exec lsdl`, summing by top-level path.

**A GitHub release can host the network ISO and can never host the full one:**
release assets cap at 2 GiB per file. Embedding a *smaller* payload does not rescue
the full ISO — `quay.io/fedora/fedora-bootc:45` measures 0.99 GiB compressed, so it
would land at ~2.15 GiB, still over. Stripping the payload is therefore not a size
nicety; it is what makes the ISO publishable at all.

`--strip-payload` in `tools/make-variant-iso.py`, with each part asserted:
* generates **every** kickstart — including the `offline` variant's — as a registry
  install (`bootc --source-imgref=registry:…`): in a network ISO `offline` only means
  "owns the default entry", because nothing is installed from the ISO;
* deletes `/container` plus BIB's own `/osbuild.ks` and `/osbuild-base.ks`, which
  would otherwise install the bare payload image off the ISO;
* verifies by reading each kickstart back OFF the output ISO: no `/container`, no BIB
  kickstarts, and every kickstart names `registry:` — a network ISO that could still
  install the payload fails the build instead of shipping;
* CI fails the job if the result exceeds 1.5 GiB, so a future size regression breaks
  at build time rather than at release upload.

Publishing: a `workflow_dispatch` input (`publish-release: true`) creates the release
with the job's `permissions: contents: write` and attaches the network ISO. Default
OFF, or every push creates a release.

**Skip the duplicate expensive build, not the gates.** When a push's only effect
would be a second 20-minute BIB run (the ISO is unchanged in substance and an
explicit dispatch builds the same thing), put `[skip ci]` in the commit message and
dispatch instead. `[skip ci]` suppresses only the push event, and the dispatched run
still runs test → refs → iso, so no gate is lost — say why in the commit body, or the
empty run list for that sha reads as a broken trigger.

## Delivering a multi-GB ISO to the user

* **`gh run download` is not resumable** and dies mid-transfer on a slow link (a
  7 GiB artifact did not finish inside a 10-minute foreground call). It also refuses
  to extract when the target filename already exists (`error extracting …: file
  exists`) — which is what a leftover copy at that path produces; move the old file
  aside and download into the freed path rather than deleting it first.
* For an artifact too big for one call, fetch it **resumably** instead: a client that
  resumes and retries (curl's `-C -` semantics) against the run's artifact URL, with
  the auth `gh` already holds and the token never printed. Compare the received byte
  count against that artifact's `size_in_bytes` from
  `gh api repos/<o>/<r>/actions/artifacts` BEFORE extracting, then extract with
  `python3 -m zipfile -e` (the artifact is zipped at compression-level 0).
* **Extract as the invoking user** so the ISO lands `<user>:<user>` 0644. The artifact
  zip itself stores mode 644 (`external_attr >> 16`), so a foreign-owned or 0666 file
  comes from whatever ran qemu/libvirt locally — not from the artifact, and not from
  the download method. Changing a file's ownership requires root (a user cannot even
  chown a file back to themselves), so hand the user the one-line fix to run rather
  than reporting the perms as fine.
* **A stale ISO in the user's hands is a defect report waiting to happen.** Say which
  artifact is superseded and which is current, from behaviour you verified (menu
  labels, which entry wins the timeout) — not from file dates. When they say clean up,
  delete the stale copies YOU created and name both what you removed and what you kept
  deliberately (e.g. the exact path `just run-vm` reads, so the recipe does not end up
  pointing at nothing).

## hurubase from the menu (the "GUI")

No new app: the Omarchy menu IS the picker.

- User seam: `~/.config/omarchy/extensions/omarchy-menu.jsonc`
  (`Menu.qml`: `userMenuPath`), shipped by this image from the payload tree
  `/usr/share/hurunagus/config` — `omarchy-hurunagus-configs` walks that tree with
  `find`, and a plain `cp` keeps the executable bit, so a payload `.local/bin/<cmd>`
  arrives runnable (verified by replaying into a fake `$HOME`).
- **`Menu.qml` cannot take a new `provider` name**, so a variant list must be
  static rows (one per variant) — no dynamic list without editing the shipped
  shell. `when: omarchy-cmd-present <cmd>` gates a row; submenu = row with no
  `action`.
- The wrapper (`omarchy-hurunagus-rebase`) exists because hurubase's prompts read
  `/dev/tty`: it finds hurubase (`$HURUBASE`, `~/.local/bin`, `/usr/bin`, the
  checkout), else clones it into `~/.cache` — the same first-use fetch the image
  already sanctions for per-user tools — then `exec omarchy-launch-or-focus-tui`.
  `--check` mode derives the booted address from `rpm-ostree status --json`
  (`container-image-reference`, stripping `ostree-image-signed:docker://`), so a
  row can show the plan without hardcoding a variant.
- Test the wrapper with a stubbed `omarchy-launch-or-focus-tui` on `PATH` (records
  `"$@"`) plus `HURUBASE=<stub>`: proves the exact command line without popping a
  window on the user's session.
- **There is no polkit agent on these images** — only `polkitd` and
  `polkit-agent-helper-1`; `hyprpolkitagent` and `polkit-gnome` are not in the
  Fedora repos (only `mate-polkit`/`lxqt-policykit` are). So a GUI cannot obtain
  interactive authorisation for a rebase today: keep the privileged path in a
  terminal, or ship an agent deliberately.
