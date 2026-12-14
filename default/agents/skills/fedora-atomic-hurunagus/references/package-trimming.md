# Trimming packages out of the image

The mirror of *Adding a package*: same evidence-first discipline, one extra
decision (which seam) and one trap that aborts the migration queue on the next
rebase.

## Where the bake set comes from

`build_files/omarchy-base.packages` + `fedora-baseline.packages` (vendored copies
of upstream's Arch-name lists) are resolved through `build_files/fedora.toml` by
`fedora-resolve.py`, then filtered by `EXCLUDED_PACKAGES`, then `EXTRA_PACKAGES`
and the app-install blocks are added. The resolver is the authority on the RPM
names a change must match — run it, never read the list text:

```bash
python3 build_files/fedora-resolve.py --map build_files/fedora.toml \
  build_files/omarchy-base.packages build_files/fedora-baseline.packages
```

**A name you excluded still appears in that output.** `EXCLUDED_PACKAGES` is a
shell-side filter applied *after* the resolver runs, so "the resolver still emits
it" is not evidence the exclusion failed. Verify by emulating the filter (read
the array out of `build.sh`, subtract it from the resolver output) and check the
count moved by exactly the number of names you added.

## Pick the seam by who ADDS the package

| Who adds it | Seam | Why |
|---|---|---|
| nothing at runtime — the bake list is the only source | `EXCLUDED_PACKAGES` in `build_files/build.sh` | one line, matches the resolver's RPM names, keeps the vendored Arch list comparable with upstream |
| a migration, a menu row's installer, or a `setup` command calls `omarchy-pkg-add <name>` | a `source = "skip"` entry in `install/packages/fedora.toml` | an `add` for a skip entry prints the reason and exits **0**; an unmapped, not-baked package answers "bake it into the image build" and exits **1**, which aborts `omarchy-migrate`'s whole `set -e` loop and hides every later migration |

One family can need BOTH seams: the CJK fonts are bake-only, so they go in
`EXCLUDED_PACKAGES`, while the CJK engines are added at runtime by a migration and
by the Input Methods setup command, so they take `skip` entries — one change, two
seams, and picking one seam for the whole family would have broken the migration
queue or left a menu row offering a package that never installs.

Find the runtime adders before choosing:

```bash
grep -rn 'omarchy-pkg-add' migrations/ bin/ install/ | grep -w <arch-name>
```

Probe the runtime behaviour read-only instead of reasoning about it:
`OMARCHY_PKG_DRY_RUN=1 python3 bin/omarchy-ostree/pkg.py add <name>` exits 0 with
`already baked` / `skipping …` and 1 only when a real run would abort the queue.

## The map's VALUES are the trim's real surface

A migration fails on a FRESH system (not on your dev host, not in CI) when it asks
for a package the image does not carry: the ostree adder cannot install at runtime,
so it answers `'<rpm>' is not in the image … bake it into the image build and
rebase` and exits 1, which aborts the whole chain. Two things follow when you are
the one removing packages:

- **Check what the map RESOLVES TO, not the Arch name you recognise.** The
  migration calls `omarchy-pkg-add <arch-name>`; the error names the FEDORA rpm,
  which can be a `-devel` twin of a runtime package you deliberately kept. Resolve
  the migration's whole argument list through `build_files/fedora.toml` (mirrored
  in the image at `/usr/share/omarchy/install/packages/fedora.toml`) and diff the
  resulting rpms against what you are dropping — a family can be kept in the image
  at runtime and trimmed only in its `-devel` form.
- **A `dnf5 remove` trim block is a THIRD removal surface**, separate from
  `EXCLUDED_PACKAGES` and from `skip` map entries. A package trimmed there is
  invisible to a grep of the exclusion array, so grep both lists for the resolved
  rpm.

Diagnose a reported failure read-only, starting at the name in the error — that is
the end of the chain:

```bash
python3 - <<'PY'   # Arch name -> Fedora name, straight from the map
import tomllib; d = tomllib.load(open('build_files/fedora.toml','rb'))
for n in ('qt6-multimedia',):
    print(n, '->', d.get(n, {}).get('names', d.get(n, {}).get('source', 'UNMAPPED')))
PY
rpm -q <resolved-rpm>                            # host package set == the image's
grep -n '<resolved-rpm>' build_files/build.sh    # the trim/removal block
```

A `source = "skip"` entry can never produce this failure (it is withheld and `add`
exits 0), so the failure always means a MAPPED name whose rpm is missing — the
lookup above IS the diagnosis. Fix by keeping the package in the image (one line
out of the trim list, and rewrite the comment that argued for trimming it), or by
mapping the name to `skip` if nothing at runtime genuinely needs it.

Whichever seam you pick, keep the image's `build_files/fedora.toml`
**byte-identical** to omedora's `install/packages/fedora.toml` — it is a vendor
copy with no sync job, so edit the canonical file and re-copy.

## Close the user-facing seam too

A row whose command needs the dropped package must hide, not fail: the port's
idiom is a `when` gate on the row, `"when":"omarchy-cmd-present <cmd>"`.
`default/omarchy/omarchy-menu.jsonc` is an upstream file, so the replaced line
needs a byte-identity ALLOW entry — and the value must be **appended into the
existing per-file blob**, because a second `ALLOW["<file>"]=` assignment
overwrites the first (bash assoc arrays) and silently drops every earlier
deletion recorded for that file.

## Find candidates with evidence, not vibes

- Installed size, biggest first: `rpm -qa --qf '%{SIZE}\t%{NAME}\n' | sort -rn`.
- What actually runs: `systemctl list-units`, `pgrep -a <name>`; what nothing
  needs: `rpm -q --whatrequires <pkg>`. "Installed but nothing requires it" is a
  candidate, not a verdict.
- Packages absent from the resolver output arrived as dependencies or weak deps.
  Name the parent before proposing a drop:
  `dnf5 repoquery --installed --whatrecommends <pkg>` (e.g. `nvidia-gpu-firmware`
  ← `linux-firmware`'s Recommends; `ibus` ← `gnome-shell`'s).
- Split-package batteries hide the same way, one half at a time. `gnome-keyring-pam`
  (PAM hooks in `/etc/pam.d/sddm`) can be named in the manifest while the daemon
  package `gnome-keyring` arrives only as a weak dep: it looks installed, yet the
  `org.freedesktop.secrets` D-Bus file names a binary that is not there, so
  Brave/Electron silently stop saving passwords. Same shape for `libsecret` vs
  `libsecret-libs`, and `pipewire-libs` vs `pipewire-config-raop`. Verify BOTH
  halves in the PUBLISHED image (`rpm -q` each, then `ls` the binary the `.service`
  Exec line names), never the manifest alone.
- The lever for that class is `--setopt=install_weak_deps=False` on the image's
  dnf calls — a wide hammer that also drops WANTED weak deps (`iw` for the Wi-Fi
  tooling is the standing example). If you take it, add the wanted ones to
  `EXTRA_PACKAGES` explicitly and diff the resulting package set against the
  previous build. **Wi-Fi firmware is the part that bites:** the bootc base ships
  `atheros-firmware`, `brcmfmac-firmware`, `realtek-firmware`, `mt7xxx-firmware`,
  `nxpwireless-firmware`, `tiwilink-firmware` — but NOT `iwlwifi-*-firmware`, which
  arrives only as a weak dep of `linux-firmware`. A weak-deps-off line must therefore
  name every radio the fleet actually has (`iwlwifi-mvm-firmware`, `realtek-firmware`,
  `brcmfmac-firmware` here) or a box silently loses Wi-Fi with no build error.
- Locale trap: `glibc-all-langpacks` is a weak dep nothing requires, and no
  `glibc-langpack-*` ships beside it — dropping it alone leaves C-only locale data
  (dates, currency, collation). Swap in a langpack, never just remove it, and pick
the one that carries the host's actual locale: read `localectl status`
  (`LANG=en_GB.UTF-8` here → `glibc-langpack-en` covers it; the per-language split
  is by language, not by territory). The swap is not optional or deferrable:
  `glibc` carries a **hard** `Requires: glibc-langpack = <evr>`, so `remove
glibc-all-langpacks` cannot resolve at all until the replacement is INSTALLED —
  the same change has to add it to `EXTRA_PACKAGES`.
- Read the user's own complaint as the priority signal: something visibly RUNNING
  that they never use (a daemon in btop) beats a big package they never notice.

### The usage census: what the box actually uses

When the ask is "a lean line with nothing unused" rather than "drop X", the evidence
base is a census of the live box. Collect it before pricing anything, and say what it
cannot prove: it is one moment in time plus a sampled history, so every CUT is
evidence-based, not proof of never-use, and stays reversible by one list line.

**`/usr` is composefs, so atime is 1970 — file access time proves nothing.** Do not
build a "last run" story on `stat`/`find -atime`; use processes, history and on-disk
state instead.

| Source | What it proves |
|---|---|
| `/proc/[0-9]*/exe` → strip ` (deleted)` → `rpm -qf` | what is running right now, and its package |
| `~/.bash_history` → first token per `|`/`&&`/`;` segment, strip `sudo`/`env`/`time` and `VAR=` prefixes → `command -v` → `rpm -qf` | what gets typed; unresolvable tokens are `~/.local/bin`, mise shims or flatpak binaries — expected, not a bug |
| `~/.var/app/*` mtime | Flatpak **last launch** (per-app data dir). `flatpak history` only lists pulls/deploys, never launches — do not read it as usage |
| `~/.config/<name>`, `~/.local/share/<name>` | positive evidence of use. Absence proves nothing, and a config for a tool that is NOT installed is a leftover from an older image (a box whose terminal is `foot` still carries kitty/alacritty/wezterm/ghostty/cosmic/niri dirs) |
| `~/.config/mimeapps.list`, `~/.config/xdg-terminals.list` | which tool the desktop actually hands a file to — and it frequently names a **Flatpak**, so an RPM viewer can be installed and unused while the mime answer is the flatpak one |
| `systemctl list-unit-files --state=enabled` + `systemctl --user list-units --state=running` | daemons that are enabled vs daemons that answer |
| `lsusb`, `ls /dev/video*`, `lpstat -p`, `bluetoothctl devices`, `lspci -nn` | decides fprintd / ModemManager / CUPS / camera / firmware packages with one command each |

**`rpm -qf` with many paths does not print positionally zippable output** — the
`--qf` lines do not line up with the argument order, so zipping the owner list against
the path list yields nonsense (`<browser>.desktop` reported as owned by the file
manager's package). Either call it once per path or take the union only, never the
zip.

**Check every fleet box's hardware, per RADIO, before cutting a firmware package — and
never generalise from a sample.** The image serves several machines, and `lspci -nn |
grep -i network` is not enough: a USB Wi-Fi dongle is not on the PCI bus at all, and one
box can carry two radios at once. Collect three facts per box:

```bash
ssh <box> 'lspci -nnk | grep -A3 -iE "network|wireless"; \
  for i in /sys/class/net/wl*; do \
    echo "$(basename $i): $(basename $(readlink -f $i/device/driver)) \
          $(readlink -f $i/device | sed "s|/sys/devices/||")"; done; \
  ip -brief addr show | grep -E "wl|en"'
```

Driver + USB path + address is what identifies the chip (an Intel `8086:` id in `lspci`
says nothing about the TP-Link dongle next to it). Measured cost of skipping this: "every
fleet Wi-Fi is Intel", written from two hosts, was wrong twice over — the MacBook's radio
is Broadcom and the mini's second interface is a Realtek RTL8812BU USB dongle. Write the
per-box result into `references/fleet-hardware-and-codecs.md` (the fleet's radios, GPUs and
decode capability, kept there so the next session reads it instead of re-deriving it), and
when the user disputes a hardware fact, answer with the command output (hostname, subsystem
id, driver, address), not a restatement of your summary. When they correct the census, re-do
it — a card that was swapped by hand keeps the previous owner's belief alive for years.

**Deliver the census as a repo document, not a chat table that evaporates.**
`docs/feature-inventory.md` in the image repo, five sections: (1) features → the ONE
tool each → delivery (rpm/flatpak/payload) → evidence; (2) cut table: package(s) →
real `%{SIZE}` MB → why, one row per family; (3) overlaps (two tools for one task)
with which one wins and what stays; (4) a kept-despite-looking-cuttable list so
nobody re-litigates the 331 MB font package or the 184 MB `mise`; (5) the open
decisions with a marked default each. Commit it locally — a push builds the image.

## Verify a trim without spending a build

Two dry runs, both change nothing. They are the proof that the list is solvable and
that the runtime delta is exactly what you intend:

- **On the running host** (its package set is the image's): `dnf5 remove -y --assumeno <names>`
  prints the whole transaction, including `Removing dependent packages:` and
  `Removing unused dependencies:`. A real trim of 15 names resolved to 15 + 3 dependents
  (`python3-boto3`, `python3-s3transfer`, `python3-ibus`) + 8 orphaned `*-devel`
  (~24 MB) with no solver failure — those two extra groups are what grepping cannot predict.
- **In build order, inside the cached base** (already local, 6.1 GB): a removal that is
  only solvable once something else is INSTALLED can never show up on the host, because
  `remove` never adds a package.
  ```bash
  podman run --rm ghcr.io/ublue-os/base-main:latest bash -lc \
    'dnf5 -y install <dep> >/dev/null && dnf5 remove -y --assumeno <names>'
  ```
  This is what caught `glibc`'s **hard** `Requires: glibc-langpack = <evr>`: with no
  langpack installed, `remove glibc-all-langpacks` fails to resolve ("The operation would
  result in broken dependencies … installed package glibc requires glibc-langpack"), and it
  only resolves once the replacement is installed first — so the swap must be an
  `EXTRA_PACKAGES` addition in the same change, not a note for later.

Ground truth for "base-inherited or image-added": the cached base lists its own packages
— `podman run --rm ghcr.io/ublue-os/base-main:latest rpm -qa` (1 358 names). Anything
absent there, absent from the resolver output and absent from `EXTRA_PACKAGES` arrived as a
dependency, and `--whatrecommends` / `--whatrequires` names its parent. Order the removal
block **last** in `build.sh` (just before the cleanup section) so a later omedora refresh
cannot pull a removed package's dependency back in.

**Then verify the BUILT image, not the resolver output — the filter cannot see two whole
classes of package.** `EXCLUDED_PACKAGES` prunes the build's own resolved list only:

- **base-inherited**: already in `ghcr.io/ublue-os/base-main`, so filtering the name drops
  this build's copy while the base's survives (the F44→F45 upgrade even refreshes its NEVRA,
  so its install time reads as "added by this change"). Worked examples here:
  `google-noto-sans-cjk-fonts` (124.6 MiB) and `qemu-user-static` (~175 MiB, deliberately
  kept — but it is the same trap).
- **dependency-pulled by a base package**: never on the resolved list, so there is no line to
  filter. `google-noto-{sans,serif,sans-mono}-cjk-vf-fonts` (116 MiB) arrive as `Requires` of
  `default-fonts-cjk-{sans,serif,mono}`, which are themselves in the base — so the removal
  block must name the metas as well, or the fonts come straight back.

Both classes are invisible to the two dry runs above: the resolver, `--assumeno` and the
cached-base simulation all reason about the build's list, and they all agreed a 241 MiB CJK
font stack was gone while it shipped. The only real check is on the artifact:

```bash
rpm -qa --qf '%{NAME} %{SIZE}\n' | grep -i <family> | sort -k2 -nr   # on the box after the rebase
podman run --rm <built-image> rpm -q <names>                          # or on the image itself
```

## What a trim does NOT do

- It does not uninstall from the running host: a baked RPM cannot be
  `omarchy-pkg-drop`ped, and a `system-flatpaks.list` edit only affects NEW
  installs — an already-installed flatpak needs `flatpak uninstall --system <id>`.
  Say that plainly instead of implying the box changed.
- It does not shrink the current deployment: the effect lands on the next image
  build plus rebase.

## Keep-list (do not trim these)

- `herdr` — deliberately kept: its server runs inside the graphical session so
  panes inherit `WAYLAND_DISPLAY`, which is what lets a remote `ssh` login read the
  clipboard. It is a real feature, not an idle daemon that merely shows up in btop.
- `fcitx5` + `fcitx5-gtk` + `fcitx5-qt` (the framework: layout switching and
  XCompose) even when the CJK engines go; the non-CJK Noto fonts.
- `podman` — the image's own recipes use it.
- `qemu-user-static` (~175 MB) — foreign-architecture emulation for `--arch` containers and
  foreign binaries (31 live `binfmt` registrations in `/proc/sys/fs/binfmt_misc`), **not**
  VM tooling. `containers-common-extra` (a 0-byte podman package) is what pins the aarch64
  subpackage, so dropping the set means dropping that too. The user keeps it.
- `qemu-guest-agent`, `spice-vdagent`, `spice-webdavd`, `osinfo-db`, `libosinfo` — 6.9 MB of
  guest-side agents; they make the image's own VM boot tests nicer.
- `gcc`, `gcc-c++`, `kernel-cachyos-devel` — needed to build modules against the running
  kernel; deliberately kept by the kernel-swap module (`*-devel-matched`).
- **Brave**: the `brave-origin` RPM is the browser (already the session default), and the
  Flathub `com.brave.Browser` was removed from `system-flatpaks.list` for NEW installs only —
  the user explicitly keeps the flatpak on the boxes that already have it.
- **There is no RPM virt stack to de-duplicate** on this box: `virt-manager` plus its Qemu
  *extension* flatpak (both declared in `system-flatpaks.list`) are the entire virtualisation
  stack — no host `libvirt`, `qemu-kvm`, `virt-manager` or `edk2-ovmf` RPMs exist and `virsh`
  is not installed. Don't go looking for a duplication that isn't there.

## A whole lean line: the base is the biggest lever (measured)

When the ask is "a new image with as few packages as possible" rather than "drop X",
the package LISTS are not the fat — the BASE is. Measured on F45:

| base | packages |
|---|---|
| `quay.io/fedora/fedora-bootc:45` | **542** |
| `ghcr.io/ublue-os/base-main:latest` (what the flagship builds on) | 1,376 |
| flagship `hurunagus-hyprland` built | 2,253 / 8.73 GB installed |

**Never quote the raw base gap (~834) as the win from swapping the base.** Measured: the
flagship's whole request set — resolver output, `EXTRA_PACKAGES`, the app COPRs, the CachyOS
kernel + `-devel-matched` — installed on `fedora-bootc:45` comes to **1,722 packages / 7.12 GB**,
not ≈1,400, so a base swap alone buys **−531 packages / −1.6 GB**. The closure the new base does
not carry but the desktop needs (mesa, llvmpipe, langpack, gtk/pipewire bits) is pulled straight
back. The rest of the way to 1,141 comes from payload cuts, not the base: firefox 300 MB,
CachyOS kernel+modules+`-devel` 345 MB plus the ~80-package toolchain it drags, kde-connect
70 pkgs, the virt stack, voxtype 117 MB, rclone 115 MB.

What ublue supplied that a bootc-base line
must re-add by hand (each measured absent from `fedora-bootc:45`): `mesa-dri-drivers` +
`mesa-vulkan-drivers` (no GL at all), `ffmpeg` (only negativo17's multimedia repo has it —
`huru-cam` hard-Requires it), a `glibc-langpack-*` (bootc is C-only, unlike base-main's
`glibc-all-langpacks`), and the `ujust` recipes (4 call sites in the image; `60-custom.just`
is droppable). The flatpak first-boot installer is NOT a ublue dependency —
`flatpak-system-install.service` + `install-system-flatpaks.sh` are the image's own
`system_files/` and port unchanged. There is also **no polkit agent package in F45's repos**
(`*polkit*agent*` resolves to nothing) — the flagship has none either, so it is a carried
gap, not a regression of the lean base.

### Price it with a staged container ladder, never by estimating

Install block by block in a throwaway container of the candidate base and count after each
step; bind-mount a host dir so the size/name dump survives the `--rm`. A second run re-does
the install in seconds because podman's local storage already holds the packages.

```bash
podman run --rm -v "$PWD":/out:z quay.io/fedora/fedora-bootc:45 bash -lc '
  n(){ echo "$1 : $(rpm -qa | wc -l)"; }
  dnf5 -y install dnf5-plugins >/dev/null
  dnf5 -y copr enable <owner>/<project> >/dev/null
  dnf5 -y config-manager addrepo --from-repofile=<repo.repo> >/dev/null
  n 0-base
  dnf5 install -y --setopt=install_weak_deps=False <block> >/dev/null; n 1-block
  rpm -qa --qf "%{SIZE}\t%{NAME}\n" | sort -rn > /out/final.tsv
'
```

Measured ladder for a Hyprland + Omarchy desktop on `fedora-bootc:45` (the shape any future
lean variant starts from):

| stage | pkgs |
|---|---|
| bare base | 542 |
| + Hyprland core (`hyprland`, `quickshell`, `uwsm`, `xdg-desktop-portal-hyprland`, `foot`, mesa, pipewire, Xwayland) | 745 |
| + `omedora` + `omedora-settings` | 752 |
| + `sddm` + `sddm-wayland-generic` | 777 |
| + `brave-origin` | 800 |
| + `flatpak` | 817 |
| + the huru apps, cava, yt-dlp, nerd fonts, themes | **1,141 / 4.72 GB** |

**Measured twice more, block by block (2026-12-10), for the `:lean` line.** The
second pass installs each block as its own transaction so the deltas are real:
`hyprland-no-session` **+260** (its X11/xcb/mesa closure — Hyprland is not in
Fedora, so a COPR is unavoidable) · quickshell +26 (it IS in Fedora, 0.2.1) ·
uwsm +4 · sddm+greeter+Xwayland **+105** · portals+polkit +11 · keyring +4 ·
mesa vulkan/vaapi +2 · pipewire +0 · foot/fzf/gum/jq +5 · omedora+settings +5 ·
theme data +1 · owe+speedtest +24 (owe pulls the ffmpeg/mpv libs) · **the 12 huru
apps +229** (qt6-qtwebengine 277 MB via huruwave, webkitgtk 93 MB via icloud,
gpui via flea, Go via hcal) · mpv/yt-dlp/cava +0 (already pulled by owe) ·
**qemu+libvirt+virt-install +168** · dev/hw/net basics +43 · cachyos kernel +
`-devel-matched` +8. Totals: **1,470 pkgs / 6.47 GB** vs the flagship's
2,253 / 8.73 GB — and 705 MB of that total is weak-dep garbage
(`awscli2` 148 + `python3-botocore` 121 + `fluid-soundfont-lite-patches` 186 +
`nvidia-gpu-firmware` 101 + `atheros-firmware` 49 + `nodejs22-docs` 50 +
`tailscale` 50), so `install_weak_deps=False` + naming the wanted ones is worth
more than any list edit.

Two findings worth carrying: **`hyprglaze.spec` Recommends `awscli2`** (it drags
awscli2 + python3-botocore, 270 MB, into every image — fix the spec), and
`atheros-firmware` is inherited from the BASE via `linux-firmware`, so a lean manifest
cannot decline it — it takes an explicit `dnf5 remove`. Justify that removal from the
per-box radio census (this fleet: AX210 · AX101NGW + RTL8812BU · Broadcom · wired-only),
never from "the fleet is all Intel". The lean line
itself is `Containerfile.lean` + `build_files/lean/{build.sh,packages/*.txt}` in
`hurunagus-hyprland`: no resolver, no `EXCLUDED_PACKAGES`, no trim block, one
manifest per feature block, and `lean/build.sh kernel|sign` execs the flagship's
`build.sh` so the kernel swap and SB signing have one implementation.

Per-app deltas on that base (the same app can cost 2 packages or 100 — price the app, not the
family): huruwave **+100** (`qt6-qtwebengine` alone is 277 MB, its Apple-Music half),
flea **+73**, omacontrol **+71**, huru-calendar +5, huru-cam +3, hurutube / airgraph /
hyprglaze / radio-atlas +2 each, icloud-for-omarchy small but pulls `webkitgtk6.0` (93 MB).

### `omedora` is only 7 packages, but it pins a floor

`rpm -q --requires omedora` is the list that decides what a lean line can drop:
`foot fzf gum hyprland-no-session jq mise omarchy-themes-backgrounds omedora-settings
python3 quickshell uwsm`. Consequences worth knowing before promising a number: `mise` is
184 MB, `omarchy-themes-backgrounds` 79 MB, and `hyprland-no-session` is a subpackage of
`hyprland` (not a separate build). The 145-package vendored `omarchy-base.packages` is
legitimately skippable on a lean line — the Omarchy payload runs without it — but every
binary those packages provided then stops existing, so the menu rows that call them must be
gated (`omarchy-cmd-present`) rather than left to fail.

### Traps in the pricing itself

- **Enable every repo a block needs BEFORE that block, and never mask a block's failure.**
  A measured ladder that ends a step with `|| true` / `|| echo FAILED` reports a number for a
  step that never installed: one run's kernel block "completed" at the pre-kernel count
  because the CachyOS COPR was not enabled yet, and another lost `brave-origin` (20 packages)
  because the Brave repo was added in the other script but not that one. Enable the repos
  first, let the install fail loudly, and re-check each block's delta is non-zero where you
  expect packages to arrive.

- **A verification loop must assert it saw its input, or it passes vacuously.** A
  `podman run -v "$PWD/pkg":/pkg:ro …` came back with an EMPTY `/pkg`, so
  `for f in /pkg/*.txt` iterated the literal glob and the check printed
  `MISSING_TOTAL=0` — a green result over zero files. Two habits kill that class of
  false pass: mount with `:z` (the `:ro` mount was unreadable to the container), and
  have the script print and assert the count it scanned (`n=$(ls /pkg/*.txt | wc -l);
  test "$n" -gt 0`) before it reports a verdict.

- **`dnf5 repoquery --requires --resolve` output is INDENTED**, so filtering it with
  `grep -v '^ '` returns nothing and reads as "this package has no dependencies". Strip the
  NEVRA instead: `| sed 's/-[0-9].*//' | sort -u | tr '\n' ' '`.
- **`rpm -q --whatrequires` answering "no package requires" does not decide a cut** —
  weak-dep arrivals (Recommends) have no requiring package at all. Measured clean in the
  `dnf5 remove` block on this base: `nvidia-gpu-firmware` (101 MB), `python3-botocore`
  (121 MB), `fluid-soundfont-lite-patches` (186 MB). Do NOT cut `llvm-libs` (146 MB) even
  though nothing "requires" it — mesa's software GL links it.
- **`--setopt=install_weak_deps=False` on a bootc base takes wanted things with it**
  (`glibc-langpack`, `iw`, fonts). Add them explicitly to the install list in the same change
  and diff the resulting package set against the previous run.

### Decompose the bake set before answering "why 2,200 packages?"

That question is an inventory request, not a brief for a new image line. Answer with the
provenance and the arithmetic, priced from a container of the real install:

- `omarchy-base.packages` (171 Arch names) + `fedora-baseline.packages` (36) → resolver
  (`--fedora-version 45`) → **145** rpm names → minus the 10 `EXCLUDED_PACKAGES` = **135 names,
  ~1,084 MB**, i.e. only ~135 of the 2,253. Quote the resolved count, never the files' line count.
- Group and price them (`rpm -qa --qf '%{SIZE}\t%{NAME}\n' | sort -rn`): fonts 377 MB
  (`omedora-nerd-fonts` 331), lang/runtime 263 (`mise` 184 + `dotnet-runtime-10.0` 71), cli
  toolkit 141, omarchy apps/tools 127, desktop/files 53, qt `-devel` 51, hw/network 15,
  media/misc 10.
- Separate real candidates from the floor: `dotnet-runtime-10.0` (71 MB) and the six
  `qt6-*-devel` packages (51 MB) have no requirer at all (weak-dep arrivals); `mise`, `foot`,
  `quickshell`, `uwsm`, `gum`, `fzf`, `jq` are hard `Requires` of `omedora` and cannot go.
- Attribute the toolchain before blaming the list: gcc, gcc-c++, cpp, binutils, cmake and
  libstdc++-devel arrive with `kernel-cachyos-devel-matched`, not with any Omarchy package.

### `EXTRA_PACKAGES` cannot remove a base package — it only re-pins one

`firefox` (300 MB + 48 MB `firefox-langpacks`) ships in `base-main`, so an `EXTRA_PACKAGES`
entry for it is a no-op that only LOOKS like ownership, and deleting that entry changes
nothing. The seam that reaches it is the `dnf5 remove` block. Establish the class first
(`podman run --rm <base> rpm -q <name>`, or `grep -x <name>` the base's `rpm -qa` dump), then
prove the transaction with `dnf5 remove -y --assumeno <name>` — measured for firefox: exactly 2
packages, no dependent cascade. A second reason to want it gone on this image: an installed
firefox can win the mimeapps web-app answer over brave
(`references/browser-default-and-webapps.md`).

## Prove the built image, not the manifest

A green build proves the list resolved. It does not prove the image boots, logs
in, or kept the features the trim was allowed to keep. Do both checks below;
this line has found every desktop regression here, none of them in the lint.

### Boot it in a VM with bootc-image-builder

```bash
# BIB will not pull the image: load it into ROOT's storage first. `podman save`
# must run unprivileged (root's storage is unreadable), `load` privileged.
podman save -o /tmp/lean.tar localhost/hurunagus-lean:test
sudo podman load -i /tmp/lean.tar
sudo podman run --rm --privileged --pull=never \
  -v /var/lib/containers/storage:/var/lib/containers/storage \
  -v "$PWD/output:/output" -v "$PWD/smoke.toml:/config.toml:ro,Z" \
  --security-opt label=type:unconfined_t \
  quay.io/centos-bootc/bootc-image-builder:latest \
  build localhost/hurunagus-lean:test --type qcow2 --rootfs btrfs \
  --config /config.toml --output /output --chown 1000:1000
```

Traps, each measured:

- **`--rootfs` is mandatory** even though the Containerfile says btrfs: bare
  Fedora bootc ships an empty `/usr/lib/bootc/install/`, so BIB has no default and
  fails with `missing required info: DefaultRootFs`. `--local` is gone (default).
- **A config is required for any login test.** With no accounts, `root` has a null
  password and PAM refuses it (`Login incorrect`), which reads as a broken image.
  Add a throwaway user; **only `wheel` exists** (`group 'users' does not exist`
  aborts the osbuild users stage), and `customizations.kernel.append` must be a
  string, not a list.
- Boot with `-machine q35,accel=kvm -cpu host -smp 4 -m 4096 -vga virtio
  -display none -nographic -serial file:<log> -monitor unix:<sock>,server,nowait
  -drive file=disk.qcow2,if=virtio,format=qcow2,snapshot=on`; `snapshot=on` keeps
  the disk reusable. Keys go through the monitor (`sendkey support-meta_l-b`
  sequences), the screen through `screendump` — re-dump a truncated PPM rather
  than debugging the decoder.
- "Booted" has to mean: `systemctl get-default` is `graphical.target`, sddm draws
  the Hurunagus greeter, the session starts, the bar appears, `hyprctl clients`
  lists windows, `systemctl --user list-units --state=failed` is empty, and the
  browser opens by its real keybind (SUPER+SHIFT+B). The payload's bindings are a
  feature; a missing package looks like "nothing happens".
- `bootc container lint` warnings `nonempty-run-tmp` / `var-tmpfiles` are content
  in `/run`, `/tmp`, `/var` that systemd regenerates — not a defect.

### Parity sweep: commands the payload calls but the image lacks

A trimmed image fails at the point of use, silently: a menu row, keybind or script
calls a command that no longer exists.

```bash
# 1. every command token the payload can reach, collected on a box that WORKS
ssh studio 'grep -rhoE "[a-z][a-z0-9._+-]{1,30}" \
  /usr/share/omarchy/bin /usr/share/omarchy/shell /usr/share/omarchy/default \
  | sort -u | while read c; do command -v "$c" >/dev/null && echo "$c"; done'
# 2. on the booted VM: for c in <list>; do command -v $c || echo MISSING $c; done
```

The gap list is the trim's real cost, and where ublue's "batteries" surface —
things no manifest names because the base carried them: `hyprland-guiutils`
(Hyprland prints *"no hyprland utilities"*), `just`, `ImageMagick`,
`pulseaudio-utils`, `iwlbluetooth-firmware`, `fcitx5`, and the decode split
(**`intel-media-driver` for Gen8+, `intel-vaapi-driver` i965 for the Haswell
boxes** — old boxes lose hardware decode without it).

### The ublue battery that locks a box out of its own updates

`/etc/containers/policy.json` is not cosmetic. ublue ships it; rebasing to an
image that lacks it makes ostree **delete** the file, after which rpm-ostree
refuses every pull, including its own next update (`containers-policy.json
specifies a default of insecureAcceptAnything; refusing usage`). The only way out
is a root-written file copied out of a live ostree deployment.

Ship it in `system_files/etc/containers/policy.json` and treat an image without
it as unshippable. Same class, smaller blast radius: `pipewire-config-raop`
(HomePod/AirPlay sinks vanish), `adw-gtk3-theme` (GTK3 apps and Brave's chrome go
light while the Hyprland theme stays dark — two independent theme systems), and
`iwlwifi-*-firmware` (a weak dep, absent from any `install_weak_deps=False` list
that does not name it).

### Build-script pitfalls that cost a build each

- **`set -euo pipefail`, or the manifest is a suggestion.** A phase script without
  `-e` reported success while a `command -v`-guarded install skipped every
  package: the image built, booted, and had no desktop. An unresolvable name must
  fail the build.
- **`rpm -e --nodeps=false` is not dnf5 syntax** (it parses `=false` as a
  package) and a trailing `|| true` makes that error a silent no-op. Use
  `dnf5 remove -y <names>` and let it fail.
- **`rpm -q --whatrequires <pkg>` misses soname dependencies**: `rpm -e --test
  <pkg>` prints the real cascade, and the solver's answer is what decides.
- **A verification loop must assert it saw its input** — a glob over an unmounted
  directory prints a green zero. Print and assert the file count first.
- Rebase-time failures to fix by package, not by hand: `tuned-ppd` dies on SELinux
  (`/var/log/tuned` born `var_log_t`, so it cannot write its own log) → use
  `power-profiles-daemon`; the `intel_lpmd` package ships `intel_lpmd.service`
  (package hyphen, unit underscore).
