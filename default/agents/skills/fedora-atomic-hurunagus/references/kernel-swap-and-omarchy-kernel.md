# Kernel swap into an atomic image + building the Omarchy kernel for Fedora

Two distinct halves of "run a custom kernel on the hurunagus image": the swap
mechanism into the image (proven) and packaging the Omarchy kernel as an RPM
(not yet done on Fedora — genuinely novel).

## "A Fedora kernel with just full preemption" — no such build exists, and none is needed

Fedora ships ONE kernel build with `CONFIG_PREEMPT_DYNAMIC=y`. Measured in
`kernel-core-7.3.8-300.fc45` (download the rpm, `rpm2cpio`, read
`lib/modules/*/config`): `PREEMPT_LAZY=y`, no `CONFIG_PREEMPT=y`, `HZ=1000`
(so a "1000 Hz kernel" is also already true on stock), `SCHED_CLASS_EXT=y`,
BFQ+Kyber built, `GENERIC_CPU` (no v3). The preemption model is a BOOT-TIME
choice — `preempt= [KNL] Select preemption mode if you have
CONFIG_PREEMPT_DYNAMIC`, values `none|voluntary|full|lazy` (kernel.org
admin-guide/kernel-parameters): **`preempt=full` gives full preemption on the
stock kernel**, no fork, no rebuild. `kernel-debug` is a debugging config, not a
preemption variant, and F45's enabled repos publish no `kernel-rt`.

Verify on a live box with `journalctl -kb | grep 'Dynamic Preempt'` (the CachyOS
kernel reports `full` because it builds `PREEMPT=y`). Setting it, cheapest first:
one boot at the GRUB prompt for a test; `rpm-ostree kargs --append=preempt=full`
per machine; or **`/usr/lib/bootc/kargs.d/40-preempt-full.toml` with
`kargs = ["preempt=full"]` in the image**, which bootc applies on install and on
every upgrade (TOML; `match-architectures` optional; bootc's own doc is
`bootc.dev/bootc/building/bootc-kernel-arguments.7.html`). The drop-in is the
right fleet-wide route and the only one that costs no per-host state.

Two consequences when a line drops the swap for the stock kernel:

- **Rebuild the initramfs in the build.** The base image builds one for its own
  kernel BEFORE the payload's plymouth theme and `plymouthd.conf` land, so the
  splash regresses silently unless the build runs dracut again (same flags as
  `phase_kernel`: `DRACUT_NO_XATTR=1 dracut --no-hostonly --kver <kver>
  --reproducible --add ostree -f <img>`). Assert it by reading the archive
  (`grep` for `usr/share/plymouth/themes/spinner/watermark.png`, not the word
  plymouth), not by size and not by dracut's exit code — measured in the base
  container: dracut printed `dracut-install: ERROR: installing '/root' to
  '/root'` and still exited 0 while writing a 273 MB initramfs with plymouth
  inside (43 matches).
  **Never write that check as `lsinitrd <img> | grep -q <pattern>` under
  `set -o pipefail`:** `grep -q` exits on the first match, lsinitrd dies of
  SIGPIPE, the pipeline reports **141**, and a perfectly good initramfs fails
  the assert with a message about a missing theme (this cost two CI runs).
  Capture first — `listing="$(lsinitrd <img>)"` then
  `grep -q <pattern> <<<"$listing"` — measured: same archive, pipeline exit 141
  vs here-string PASS. `fedora-bootc` also carries **no plymouth at all**, so a
  lean line that ships a plymouth theme and `plymouthd.conf` in the payload must
  name `plymouth` + `plymouth-theme-spinner` + `plymouth-plugin-two-step` or the
  box boots to a black `rhgb` screen with dead theme files.
- **The Mac needs `kernel-devel-matched` named in the manifest.** The swap used
  to supply `kernel-cachyos-devel-matched` for its layered `akmod-wl`. Fedora's
  `kernel-devel-matched` Requires are versioned per available kernel
  (`kernel-core = 7.3.8-300.fc45` and friends), so with the base's kernel-core
  installed dnf picks that same NEVRA: measured 78 packages, `kernel-devel`
  7.3.8-300, **no second kernel and no kernel upgrade**. Guard the other case
  loudly: if it ever resolves to a different version the solver installs another
  kernel, and a "exactly one `/usr/lib/modules` entry" assertion turns that into
  a red build instead of two kernels in a bootc image.

x86-64-v3 is not an argument either way: measured and published kernel `-march`
A/Bs put real-world gain at ~0 (`-march` GCC tuning: "only slight performance
differences"; Linux 6.19 `X86_NATIVE_CPU` on 100+ benchmarks: "minimal benefit
overall among real-world workloads"; `-O3 -march=native` on Alder Lake came out
slightly SLOWER on geomean). The kernel already runtime-dispatches its AVX2
crypto/memcpy/crc32c paths, and only the kernel was ever v3 here — Fedora
userspace is plain x86-64.

## Where the user's proven kernel-swap module lives

`hurunagus-silverblue/modules/custom-kernel/` (`module.yml` + `custom-kernel.sh`
+ README) — the working BlueBuild module this user built. It is the reusable
reference for swapping a kernel into a ublue/atomic image at build time.
Port its logic (don't reinvent) when wiring a custom kernel into any image.

Its mechanics, in order (this is the skeleton to re-use):
1. **Disable the kernel-install hooks** so the base-image kernel packages don't
defend themselves during the swap: back up `/usr/lib/kernel/install.d/05-rpmostree.install`
and `50-dracut.install`, replace each with a `/bin/sh`
`exit 0` stub; restore after. (Hook files, not systemctl units — `mv`/stub, no
`systemctl`.)
2. **Remove the stock kernels**: `dnf -y remove kernel kernel-core kernel-modules
 kernel-modules-core kernel-modules-extra kernel-devel kernel-devel-matched || true`
 then `rm -rf /usr/lib/modules/*`.
3. `dnf -y copr enable <owner>/<repo>`, install the custom kernel's
`-core`/`-modules`/`-devel-matched` packages (the module's case table selects
CachyOS variants and their COPRs). `-devel-matched` matters so DKMS/akmods
find the right headers.
4. Restore the hooks, `rm -f /etc/yum.repos.d/*copr*`.
5. Optional scope toggle for later, NOT v1: `initramfs` regeneration
(`dracut --no-hostonly --reproducible --add ostree`), NVIDIA akmod build for
the exact `KERNEL_VERSION`, and Secure-Boot signing (MOK key/cert/password +
first-boot `mok-enroll.service`). Keep these out of a first cut.

`hurunagus-hyprland` is a **ublue-template** repo (Containerfile + `build.sh`),
NOT BlueBuild — so the module can't drop in as a `module.yml`. **It has since
been ported and shipped** (commits `ba703d2` for the swap, `107d504` for the
cleanups) as a `::group:: Swapping in the CachyOS kernel` block that sits **last
in `build_files/build.sh`, immediately before `::group:: Cleaning up`**, so
nothing later can pull the stock kernel back. Live state: `KERNEL_FLAVOR="cachyos"`
(the GCC build) with `kernel-cachyos{,-core,-modules,-devel-matched}` from
`bieszczaders/kernel-cachyos`, a generated initramfs, and a size assertion.

## The port, as shipped

- `KERNEL_FLAVOR` + a case table for the five flavors, so switching flavors is a
  one-line edit. COPR `bieszczaders/kernel-cachyos` is the official CachyOS port
  to Fedora (fedora-44/45 chroots exist). **There is no `-modules-extra`
  subpackage** — CachyOS does not split it the way Fedora does, so never assume a
  Fedora `kernel-modules-extra` driver exists.
- **Secure-Boot signing: SHIPPED since 2026-11** as its own build phase
  (`phase_sign` in `build_files/build.sh`, Containerfile phase 3/4) — the image
  signs the CachyOS kernel with a key it owns, commits the public cert, and ships
  `hurunagus-enroll-secure-boot-key` + a `ujust enroll-hurunagus-kernel-key`
  recipe. Secure Boot stays OFF by default; the signing exists for upstream
  parity (the owner keeps SB off on every box). Full design, traps and the
  OVMF verification rig: `references/secure-boot-signing.md`. Do not describe the
  kernel as unsigned any more.
- **Still not ported:** the NVIDIA/akmods half (Intel iGPU, no out-of-tree
  modules). `-devel-matched` is nevertheless installed, so that stays possible
  later — and if it ever happens, module signing is already covered: the kernel
  signs its own modules with the build-time key baked into the vmlinuz, and our
  cert is a CA, so it can be reused for `sign-file` plus `mokutil --trust-mok`
  (the `.machine` keyring needs `CONFIG_IMA_SECURE_AND_OR_TRUSTED_BOOT`, which
  this config has).
- **`initramfs: true` is MANDATORY here, not optional.** The base image bakes
  `/usr/lib/modules/$kver/initramfs.img` (~240 MB, mode 0600) via the dracut hook
  and the swap *stubs* `50-dracut.install`, so nothing else would create one. The
  image already supplies the right flags from config (`20-atomic-nohostonly.conf`
  → `hostonly=no`; `20-atomic-bootc-ostree.conf` →
  `add_dracutmodules+=" ostree bootc "`, comment: "so the system is actually
  bootable when derived container builds regenerate the initramfs"), which makes
  the module's `--no-hostonly --add ostree` belt-and-braces. Ordering matters for
  anything that must land in the initramfs (e.g. a plymouth theme): `system_files/`
  is copied at ~line 200 and dracut runs at ~line 452, so it already works.
- **Narrow the repo cleanup.** The module ends with
  `rm -f /etc/yum.repos.d/*copr*`, which here **deletes the omedora-4 repo the
  build deliberately keeps enabled**. Use
  `rm -f /etc/yum.repos.d/_copr:copr.fedorainfracloud.org:bieszczaders:*.repo`.
- **`-devel-matched` costs ~100 MiB, not ~50**: `kernel-cachyos-devel` (88 MiB)
  drags in bison, flex, m4, openssl-devel, zlib-ng-compat-devel,
  elfutils-libelf-devel, libzstd-devel. Removing the stock kernel also removes
  `virtualbox-guest-additions` (it depends on kernel modules).

## Pitfalls, all hit for real on the first build

- **`kernel-cachyos-devel` is load-bearing — and it is what drags Fedora's toolchain into the kernel transaction.** One of the user's machines builds its Wi-Fi module against the kernel (an akmod on the laptop, because no prebuilt kmod exists for a CachyOS kernel), so the devel tree has to stay in the image. Measured in a container against the same COPR: the kernel packages alone resolve to **3** packages, adding `kernel-cachyos-devel` takes it to **81**, and `-devel-matched` to **82** — the meta itself costs one package, and everything else is the compiler toolchain the devel tree pulls (gcc, binutils, cpp, glibc-devel, kernel-headers, make, perl-*, openssl-devel, elfutils-libelf-devel, **libzstd + libzstd-devel**). That last pair is the one to remember: Fedora moved libzstd to 1.6.0 while the base image's `zstd` CLI was still 1.5.7, and the CLI refuses to run against a newer library, so dracut could not write the initramfs and images failed on a package with nothing to do with kernels. Keep `dnf5 upgrade -y zstd` in the kernel block, placed *before* the COPR is enabled so the upgrade can only come from Fedora's own repos. When a kernel-stage failure looks like this again, read what the devel tree pulled instead of blaming the kernel.
- **Pin the kernel NEVRA rather than floating it.** The COPR publishes daily, and the kernel phase sits BELOW the payload phase, so it re-runs on any commit touching `build_files/` or `system_files/` — every real commit. Floating re-rolls the kernel dice on almost every build. Use `ARG KERNEL_PIN` declared at the phase itself (not with the other ARGs, or a bump invalidates the ~10 minute base layer), install `${pkg}-${KERNEL_PIN}`, and assert the landed `/usr/lib/modules/<kver>` matches the pin — arch-stripped, because the kver carries `.x86_64` and a dnf spec does not, and getting that wrong false-alarms every build. Let only the weekly scheduled build move the pin, and only after the image carrying that kernel has been pushed and signed; a candidate that fails to build must commit nothing, so the previous pin keeps every other build working. A pin does NOT stop the phase re-running (a RUN's cache key includes its parent layer, so mounting a narrower context changes nothing — moving the kernel above the payload would, which the plymouth theme forbids because it must be in place before dracut).
- **Before pushing while a scheduled run is in flight, look at the workflow's `concurrency` group.** Same group plus `cancel-in-progress: true` means an ordinary push cancels the weekly run — and with a pinned kernel that run is the only chance to move the pin that week. Gating it to `cancel-in-progress: ${{ github.event_name == 'push' }}` lets pushes cancel each other while a scheduled run is left to finish.

1. **`kernel-install add` RUNS during a container build.** The kernel's
   `%posttrans` guards it with `[ ! -e /run/ostree-booted ]`, and a build
   container has no such file — so the un-stubbed hooks (`20-grub`,
   `90-loaderentry`, `90-uki-copy`, `95-set-boot-entry`, `99-grub-mkconfig`)
   write `/boot/vmlinuz-*`, `config-*`, `System.map-*`, `symvers-*.zst` (all
   hardlinks to the module dir) plus a `/boot/loader/` directory into the image.
   bootc lint's **nonempty-boot** then flips pass → warning: `Checks passed`
   12→11, `Warnings` 2→3, with no red text anywhere. **Fix: snapshot `/boot`
   before the transaction and delete only what appeared afterwards** (`comm -13`
   over sorted listings). A snapshot rather than hardcoded paths, so a future base
   image that ships something in `/boot` is not clobbered.
2. **grub2-probe / grub2-editenv errors in the `%posttrans` output are
   cosmetic** (`failed to get canonical path of 'overlay'`, of `/boot/grub2`):
   no `/boot/grub2` in the image, overlay root. They do NOT fail the RPM
   transaction; the swap continues.
3. **dracut logs a failure and still exits 0.**
   `dracut-install: ERROR: installing '/root' to '/root'` — `/root` is a symlink
   to `var/roothome` and that target does not exist in the build container. The
   stock initramfs omits `/root` too (verified against the base image), so it is
   harmless — **but `set -e` cannot catch it**, and a real dracut failure
   returning 0 would ship a kernel that cannot boot. Hence the explicit
   post-dracut assertion (file exists, > 100 MiB) and the
   `initramfs verified: <bytes>` line in the log.
4. **`/var/lib/rpm-state/kernel-cachyos`** is left by the kernel's `%post` and
   shows up in lint's `var-tmpfiles` warning. Add `/var/lib/rpm-state` to the
   cleaning-up `rm -rf` list. With that plus the `/boot` snapshot the image is
   back to `12 passed / 2 warnings` — the exact pre-kernel baseline, whose two
   remaining warnings (`/run/sddm`, `/var/lib/tuned`) are inherited.
5. **The `zstd` CLI and `libzstd` drift apart, and dracut fails for real — with no
   local change involved.** Installing `kernel-cachyos-devel-matched` pulls
   `kernel-cachyos-devel`, which requires `libzstd-devel`, which requires an
   **exact** `libzstd`; the solver therefore upgrades `libzstd` out from under the
   image's `zstd` CLI (the base image's build) and the CLI refuses to run:
   `Error : incorrect library version (expecting : 1.5.7 ; actual : 1.6.0 )` /
   `Please update library to version … or use stand-alone zstd binary`. dracut
   compresses the initramfs with it, so the kernel-stage run dies with
   `dracut[F]: Creation of /usr/lib/modules/<kver>/initramfs.img failed`. Unlike
   pitfall 3 this is a genuine failure — non-zero exit, no initramfs — and the
   harmless `/root` line sits directly above it, so read the exit status and the
   `initramfs.img` assertion, not the last dracut line.
   **Because it depends only on what Fedora's `updates` repo currently holds, it
   appears between two otherwise identical builds.** A kernel-stage failure on a
   `push` that changed nothing in the kernel block is repo drift, and the fix
   belongs in the build:

   - **Move the CLI in the same transaction — `dnf5 upgrade -y zstd`, placed
     BEFORE `dnf5 -y copr enable <kernel COPR>`** so the upgrade can only come
     from Fedora's own repos and a kernel COPR can never win the solver. It is a
     no-op once the base image ships a matching pair.
   - Alternative: drop `-devel-matched`, since nothing else requires
     `libzstd-devel` — at the cost of the DKMS/akmod headers.

   **Reproduce a kernel-stage failure in a throwaway container before spending a
   CI run.** It takes seconds and proves both the mechanism and the fix:

   ```bash
   # check it is cached first, so the run does not silently pull a multi-GB image
   podman images --format '{{.Repository}}:{{.Tag}}' | grep base-main
   podman run --rm ghcr.io/ublue-os/base-main:latest sh -c '
     dnf5 install -y libzstd-devel        # what -devel-matched does, transitively
     printf x | zstd -c >/dev/null 2>&1; echo "before: exit=$?"
     dnf5 upgrade -y zstd
     printf x | zstd -c >/dev/null 2>&1; echo "after:  exit=$?"'
   ```

   Reading the build log the same way: in dnf5's solver output a package row with
   a **leading space** is a dependency rather than an explicit install — that
   indentation is what identifies WHICH package dragged the offending dependency
   in.

## Verification chain (reuse it — all read-only)

1. **Digest match.** The CI push step prints `digest=sha256:…`; `podman pull` +
   `podman images` must show the same digest, proving the registry artifact is
   what CI built rather than a stale tag.
2. **In-image sweep** (root inside the container): `kernel-cachyos*` present and
   `kernel`/`kernel-core` absent · exactly ONE dir under `/usr/lib/modules` ·
   `initramfs.img` present, 0600, ~250 MB, with `lsinitrd` counts proving its
   contents (kernel modules, systemd, plymouth **and the theme's
   `watermark.png`**) · both hooks restored, no `.bak` left · omedora-4 repo still
   present while bieszczaders is gone · `grep CONFIG_…
   /usr/lib/modules/$kver/config` for the flavor's real config (`CC_IS_GCC`,
   `SCHED_BORE`, `HZ=1000`, `PREEMPT_DYNAMIC`). `/usr/lib/modules/$kver/vmlinux`
   is absent in **both** the stock and CachyOS layouts here — not a BTF
   regression (and no BTF consumer is installed anyway).
3. **bootc lint as a comparison, not an absolute.** Totals vary with bootc
   version and applicability, so read them against the previous build's log: the
   count must return to its old value. A pass→warning flip is how a new problem
   appears with nothing red.
4. **A VM boot is the only proof of boot**, and the only way to see the splash.
   Nothing about the image substitutes for it. (Confirmed for this swap: the
   CachyOS kernel booted and the spinner theme + custom watermark rendered.)
5. **Reading a build mid-flight:** the per-job log endpoint 404s
   (`BlobNotFound`) until the job finishes and the browser live view needs a
   signed-in session; the **step-level API** (`/actions/jobs/<id>` → `.steps[]`)
   shows which step is running, and the **run-level archive**
   (`gh api repos/<o>/<r>/actions/runs/<id>/logs > x.zip`) is the post-completion
   source of truth. To rule the base image in or out as a cause, extract each
   run's base-pull layer set from its log — same-day rebuilds sharing every base
   layer means the delta is yours, not the base's.

## Should the image carry a custom kernel at all? Stock Fedora, measured

Asked to "fork the stock kernel to get <a config option>", check what stock already sets BEFORE
pricing a fork. Read the config out of the repo's own `kernel-core` rpm — no layering, no install,
no container:

```bash
dnf5 download --destdir "$SCRATCH/kcore" kernel-core --arch x86_64     # current F45 updates NEVRA
cd "$SCRATCH/kcore" && rpm2cpio kernel-core-*.rpm | cpio -idm --quiet
# the config is ./lib/modules/<kver>/config (NO /usr prefix; /boot/config-<kver> is the same file)
grep -E '^CONFIG_(HZ|PREEMPT|SCHED_BORE|SCHED_CLASS_EXT|IOSCHED_BFQ|X86_64_VERSION|GENERIC_CPU)' \
  ./lib/modules/*/config
```

Measured, F45 stock (`kernel-core-7.3.8-300`) vs CachyOS (`kernel-cachyos-7.3.8-1`):

| key | stock Fedora | CachyOS |
|---|---|---|
| `CONFIG_HZ` | **1000** | 1000 |
| preemption | `PREEMPT_LAZY=y` (+`PREEMPT_DYNAMIC=y`) | `PREEMPT=y` (full) |
| scheduler | no BORE; `SCHED_CLASS_EXT=y` (sched_ext) | `SCHED_BORE=y` + sched_ext |
| CPU baseline | `GENERIC_CPU` | `X86_64_VERSION=3` |
| I/O scheds | BFQ + Kyber + mq-deadline | BFQ |

Two conclusions that kill most fork requests outright:

- **The tick rate is never a reason to fork** — Fedora's x86_64 kernel is 1000 Hz, same as CachyOS.
- **Full preemption is a BOOT ARG, not a build.** Fedora ships `CONFIG_PREEMPT_DYNAMIC=y`, so
  `preempt=none|voluntary|full|lazy` selects the model (kernel.org admin-guide: `full` = any section
  not explicitly preempt-disabled can be preempted, contended spinlocks yield; `lazy` = the task gets
  one HZ tick to yield itself first). Lazy is only Fedora's default. Deliver it three ways: `e` at
  GRUB for a one-boot test; `sudo rpm-ostree kargs --append=preempt=full` per machine (a real host
  change — the user's to run); or image-wide as a bootc TOML drop-in,
  `system_files/usr/lib/bootc/kargs.d/40-preempt-full.toml` containing `kargs = ["preempt=full"]`
  (bootc applies kargs.d diffs on upgrade, so no box needs a manual karg). Prove it with
  `journalctl -kb | grep 'Dynamic Preempt'` → `full`.
- **`-march=x86-64-v3` on the KERNEL is noise.** Published same-source kernel A/Bs: GCC `-march`
  tuned vs generic = "only slight performance differences"; `X86_NATIVE_CPU` over 100+ benchmarks =
  improvements only in synthetic I/O and kernel micro-tests; `-O3 -march=native` on Alder Lake was
  slightly *slower* on geomean. Mechanism: kernel hot paths already runtime-dispatch (AVX2 crypto,
  crc32c, ERMS memcpy), and the rest is branch-heavy scalar code v3 cannot vectorize — it only pays
  in vectorizable C loops (RAID6, hashing, compressed memory). Size the ceiling before arguing:
  `ffmpeg -benchmark` on hardware-decoded 1080p reads ~`stime` 0.35 s vs `utime` 0.83 s, i.e. the
  kernel is a third of a workload that is itself ~2 % of one core. And on these images only the
  KERNEL is v3 — Fedora userspace is plain x86-64 — so v3 was always in the least valuable half.
  Check `zramctl` (zstd here) as the one path where it could show, invisibly.
- If the user misses BORE's desktop feel on a stock kernel, use sched_ext — `CONFIG_SCHED_CLASS_EXT=y`
  is already on, so `scx_bpfland` / `scx_lavd` is a package, not a kernel.

**Dropping the swap is the cheap direction; forking Fedora's spec is the expensive one.** A fork
means you are the kernel distributor: Fedora rebases 2-6×/month, each rebuild is 1-3 h inside
COPR's 5 h ceiling, every week you lag is a kernel security-patch gap on your own boxes, and you keep
the whole signing/MOK/hook-stub/`zstd` apparatus. Going stock instead *deletes* it: shim already
trusts Fedora's `fedoraca`-signed vmlinuz (no own key, no MOK enrollment), akmods/DKMS get the
`kernel-devel` they were designed for (the mac's Wi-Fi module stops depending on a COPR kernel), and
the kernel rides the base image with no `KERNEL_PIN` and no weekly pin-bump commit.

Surface a "drop the swap" change touches: `Containerfile` phases 2/4 + 3/4 (+ `KERNEL_PIN` /
`KERNEL_BUST`), `Containerfile.lean`, `build.sh` `phase_kernel` + `phase_sign` + the `sign` arm of
the dispatcher, `system_files/usr/bin/hurunagus-enroll-secure-boot-key`,
`system_files/usr/share/hurunagus/secureboot/README.md`, the enroll recipe in
`system_files/usr/share/ublue-os/just/60-custom.just`, and the weekly pin-bump steps in
`build.yml` + `build-lean.yml`.

**KEEP one `dracut -f` for the stock kver when the swap goes.** The plymouth theme (and anything else
that must be in the initramfs) rides in only because OUR build regenerates it — `build.sh` copies
`system_files/` and then runs dracut; the base image's initramfs was built long before that copy.
Delete the kernel block wholesale and the splash regresses silently at the next boot, with no build
failure anywhere.

## The Omarchy kernel (`linux-omarchy`) — what it is and where

- `linux-omarchy` = the Omarchy-custom kernel: **BORE CPU scheduler + ADIOS I/O
  scheduler**, ~170 patches over vanilla `linux-7.2.x`. Patch families: archlinux
  base, bore, tlbpull/smp-preempt/sched-*, mm (zsmalloc/mglru/ksm-rmap), btrfs,
  fuse, drm/i915 + drm/xe (incl. Dell XPS / Panther-Lake panel-replay quirks),
  amd display, sound/ASoC (incl. Dell XPS SOF), media/IPU7/ipu-bridge, HID, USB/
  thunderbolt, PCI/vmd, futex-wait-multiple, crypto/zstd. It also builds an
  optional NVIDIA-open module set in the same recipe.
- Source of truth: `omacom/omarchy-pkgs/pkgbuilds/linux-omarchy/PKGBUILD` (and
  the now-transitional `linux-omarchy-bore` — BORE became `linux-omarchy` itself;
  the namespaces all derive from `pkgbase`). It is **Arch/pacman only**.
- **No Fedora RPM or COPR of `linux-omarchy` exists** (verified — the
  `whelanh/omarchy-fedora` port uses Fedora's stock kernel explicitly because
  "Arch's custom kernels have no direct analog"). So this is a from-scratch
  port, not a repack.
- Versioning note (Arch): `pkgrel` is used to out-rank a same-name meta package;
  when an intermediate PR sets `pkgbase=linux-omarchy-bore` back into
  `linux-omarchy`, edge publishes under `-bore` names while `linux-omarchy`
  lags — always read the CURRENT PKGBUILD's `pkgbase`/`pkgver`/`pkgrel`, don't
  trust the repo listing.

## Building it for Fedora (proposed approach, v1)

The plan shape agreed with the user (plan-only, not yet executed; verify each
step before trusting):
- New COPR project `kernel-omarchy`, **separate from the `omedora-4` stack** — a
  kernel is huge/slow and would clutter the fast Omarchy package builds. Chroot
  `fedora-44-x86_64` only. Same `COPR_API_TOKEN` secret flow as `omedora-4`.
- Build the spec from the **vanilla Fedora `kernel.src.rpm` spec** and graft the
  omarchy patches + `config.x86_64` in (recommended) rather than translating the
  PKGBUILD from scratch — Fedora's spec carries correct `kernel-{core,devel,
  modules*}` subpackage boilerplate and firmware split.
- **Vendor the ~170 `.patch` + `config.x86_64` into the repo** for deterministic
  builds (they live one-per-file in `omarchy-pkgs`); fetching at build time
  risks remote breakage.
- Drop the `-nvidia-open` subpackage for v1 (Arch-specific prebuilt NVIDIA open
  modules); re-add later if wanted.
- **Build cost & risk:** full kernel with this patch set ≈ 1–3+ hrs in COPR
  (COPR timeout is 5 h — the runs already showed `Build timeout: 5 hours`). The
  genuinely uncertain part is the ~170 patches applied to a Fedora tree — most
  apply clean against the matching 7.2.x but DRM/sound/config ones can reject or
  need adaptation, and it's hours per retry. The image-side swap is the proven
  half (silverblue module). Concentrate debugging effort on the spec/patches,
  not the swap.

## Where the user's repos live on disk

All the user's repos are cloned under **`/var/home/user/Documents/GitHub/`**
(hurunagus, hurunagus-hyprland, hurunagus-silverblue, ublue) — NOT at the home
root. A `find ~ -maxdepth 2 -name .git` misses them (they're depth 4 under
Documents); look there first before cloning. The `/var/home/user` siblings
(`hurunagus`, `hurunagus-hyprland`, `omedora-inspect`) are separate worktrees,
and `hurunagus-hyprland.iso` is a 7 GB build artifact, not a repo.
GitHub repo list vs local clones: silverblue/ublue are on GitHub but the stock
`hurunagus` shell repo (umbriel/dank line) may not be cloned locally.
`git clone` from GitHub is NOT rate-limited like the unauthenticated REST API —
use shallow clones to search other repos instead of curl'ing the API.
