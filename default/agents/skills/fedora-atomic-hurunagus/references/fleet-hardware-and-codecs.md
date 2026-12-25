# Fleet hardware and hardware decode

The image serves several machines with different silicon, so every change to firmware or
media packages is a FLEET change. Read this before cutting a firmware package, before
claiming "decode works", or when a box reports no VA-API.

## The fleet, per box (measured, not assumed)

| box | CPU | GPU (PCI id) | VA-API driver | radios |
|---|---|---|---|---|
| workstation | i9-12900HK | Iris Xe `8086:46a6` | iHD | Intel AX210 |
| mini (DeskMini) | N100 | UHD `8086:46d1` | iHD | Intel CNVi **AX101NGW** `8086:54f0` (`wlp0s20f3`) **+** TP-Link Archer T3U, Realtek RTL8812BU `rtw88_8822bu` (`wlp0s20f0u1`) |
| desktop | i5-4690K (**Haswell**) | HD 4600 `8086:0412` | **i965** | wired only |
| MacBook Pro | Haswell-class, per the user | unverified (asleep at probe time) | i965 expected | Broadcom (`brcmfmac`) |

Two boxes are Haswell and hardware decode there is a hard requirement, not a nicety.
**Cards get swapped by hand and the user's belief keeps the old part's name alive** — the
mini was thought to be MediaTek, the box reports an Intel AX101, and the answer to that is
kernel output (`iwlwifi … Detected Intel(R) Wi-Fi 6 AX101`, `iwl855`-style firmware line,
the interface's association), not a restatement of your own summary. Re-census rather than
inheriting this table when a machine has been opened.

## Read it, do not infer it

```bash
lspci -nn | grep -iE 'vga|display'                    # GPU model + PCI id
ethtool -i <iface>; ls /usr/lib64/dri | grep -iE 'i965|iHD'   # which VA driver is installed
vainfo                                                # driver name + version + profiles
vainfo | grep VAEntrypointVLD                         # what actually decodes in HW
ip -brief addr; iw dev; iw dev <iface> link           # association is the proof a radio works
```

Per-radio census across boxes (driver + USB path + address, because a dongle is not on the
PCI bus): see the census block in `references/package-trimming.md`.

## Two VA-API generations — one image must carry both

| generation | package | driver file | covers |
|---|---|---|---|
| Gen8+ (Skylake…) | `libva-intel-media-driver` | `iHD_drv_video.so` | Iris Xe, Alder Lake-N UHD |
| Gen4.5–9.5 | **`intel-vaapi-driver`** | `i965_drv_video.so` | Haswell, Broadwell |

- **The old name is retired.** `libva-intel-driver` resolves to NOTHING in F45 — a
  `repoquery` for it prints nothing and reads as "already fine". The real name is
  `intel-vaapi-driver`. Resolve by FILE when unsure:
  `dnf5 repoquery --available --whatprovides '*/i965_drv_video.so'`.
- Neither driver pulls the other, and no desktop package pulls either one: Hyprland's
  closure does not touch them, so a bootc-base line that names only iHD silently ships
  software-only video on every Haswell box — and on an immutable image the missing driver
  cannot be layered in later. Name `libva`, both drivers, `vulkan-loader` and `libva-utils`
  explicitly, and `igt-gpu-tools` (that is what ships `intel_gpu_top`; `intel-gpu-tools` is
  not an F45 package). `libva-utils` is the only source of `vainfo`, i.e. the only way to
  prove decode after a boot.
- **Haswell's decoder is narrow.** Measured on desktop: 11 VLD entrypoints — H.264
  (ConstrainedBaseline/Main/High/Multiview/Stereo), MPEG2, VC1, JPEG. No VP9, no AV1, no
  HEVC. YouTube therefore decodes in software on those boxes whatever the image ships
  (h264ify or an H.264 format pick is the workaround), so do not promise HW decode for a
  codec the silicon lacks.
- `mesa-va-drivers` and `gstreamer1-vaapi` are absent from this image family on purpose:
  Intel decode goes through iHD/i965 directly and Flatpak apps carry their own GStreamer
  stack from their runtime. Their absence is not a regression.

## Firmware ↔ hardware, and the weak-dep trap

The bootc base carries `atheros`, `brcmfmac`, `realtek`, `mt7xxx`, `nxpwireless`,
`tiwilink`, `amd-gpu`, `intel-gpu`, `nvidia-gpu`, `cirrus-audio` — but **not `iwlwifi-*`**,
which arrives only as a weak dep of `linux-firmware`. So:

- with `--setopt=install_weak_deps=False`, name every radio the fleet has:
  `iwlwifi-mvm-firmware` (AX210, AX101), `realtek-firmware` (the mini's dongle),
  `brcmfmac-firmware` (the MacBook);
- `atheros-firmware` and `nvidia-gpu-firmware` are base-inherited, so declining them takes
  an explicit `dnf5 remove`, never a manifest omission;
- keep `cirrus-audio-firmware` — Apple's codec is Cirrus.

## What ublue's batteries supplied, in the decode half

`mesa-dri-drivers`, `mesa-vulkan-drivers`, `libva` + the Intel driver(s), `vulkan-loader`,
`ffmpeg` (only negativo17's multimedia repo has a VA-API-capable build — `huru-cam`
hard-Requires it). A bootc-base line must name all of these; the rest of ublue's batteries
(podman, flatpak, fonts, akmods, GNOME) are separate decisions recorded in
`references/package-trimming.md`.

## Proving it after a boot

`vainfo` (driver name + profiles) → `mpv --hwdec=auto` on a file whose codec the box can
actually decode (`--hwdec=yes` to force the error) → read `hwdec-current` from mpv's IPC,
not the absence of stutter. A codec the silicon lacks falls back to software silently, so
the proof is `hwdec-current` naming a hardware entry, plus a rising `time-pos`.

## "A recent upgrade improved / broke graphics or decode" — attribute it by deployment diff

Never answer this from version numbers you recognise, and never from a timestamp. Read what
the running box actually changed.

1. **Get real ostree checksums, not container digests.** `rpm-ostree status --json`, then pull
   `dep['checksum']` / `dep['version']` / `dep['booted']` / `dep.get('staged')` per deployment.
   Feeding `rpm-ostree db diff` the `sha256:` container digest printed by `rpm-ostree status`
   fails with `Failed to load package list: No such metadata object …commit` — it wants the
   ostree commit checksum.
2. **Diff every retained deployment pairwise** (`rpm-ostree db diff <older> <newer>`), so each
   package change is attached to the deployment that carried it. Grep the result for the
   component class in question (`mesa|libva|intel-media|libdrm|kernel|firmware|ffmpeg|mpv|hypr`)
   rather than eyeballing the list; a full diff is alphabetical and can run 50+ lines.
3. **Map deployments to boots, and boots to kernels:** `journalctl --list-boots -o short-iso`,
   then `journalctl -b <n> -k -o cat | grep -m1 'Linux version'` per boot. This is the only way
   to say WHEN a kernel bump went live: the deployment tag's date is the image's, not the boot's,
   and two consecutive booted deployments can carry the same kernel.
4. **`rpm -qa --last` install times do not rank components.** Inside one deployment the base
   layer's packages carry the base image's build time while the derived layer (a COPR kernel,
   the payload) carries the later local build — so "mesa at 03:55, kernel at 17:58" in the same
   deployment is layer order, not history. Commit stamps are inherited from the base image too
   (pitfall 16). Use the db diff.

**Attribution rule — a symptom that spans every app is the compositor, not the decoder.** On an
Intel box the whole VA path is iHD/i965 (`mesa-va-drivers` is deliberately absent), so if the
deployment diffs show mesa/libva/iHD/libdrm unchanged, mesa *cannot* be the explanation whatever
its version looks like. Rank the layers like this:

| layer | packages | why it moves system-wide CPU+GPU |
|---|---|---|
| compositor + backend | `hyprland-no-session`, `aquamarine`, `hyprgraphics`, `hyprutils`, `hyprcursor`, `hyprtoolkit`, `xdg-desktop-portal-hyprland` | decides how decoded dma-buf frames reach a plane: direct scanout, explicit-sync fences, the GL/GLES render path |
| kernel | `kernel-cachyos*`, `linux-firmware`, `intel-gpu-firmware` | i915/drm submission and power behaviour, GuC/HuC |
| app/engine | `ffmpeg*`, `mpv`, the user's own players | decode selection and hwaccel flags, one app at a time |

**Read the COPR changelog — the omedora specs state the render-path change.** `rpm -q
--changelog aquamarine` / `hyprland-no-session` names it outright (e.g. aquamarine 0.16 links
`OpenGL::GLES3` instead of desktop `OpenGL`, SONAME 14→15 with every dependent rebuilt in the
same wave). That line settles which layer changed far better than the version digits.

**Prove the modern path is live on the running session** (`XDG_RUNTIME_DIR=/run/user/<uid>`,
`HYPRLAND_INSTANCE_SIGNATURE` from `/run/user/<uid>/hypr/`):

```bash
hyprctl version                                   # the tag the compositor actually runs
hyprctl getoption render:direct_scanout           # int: 0 == enabled (debug:disable_direct_scanout is gone)
grep -iE 'Explicit sync supported|supportsAddFb2Modifiers|Plane .* has type' /run/user/<uid>/hypr/<sig>/hyprland.log
journalctl -b 0 -k -o cat | grep -iE 'GuC|HuC'    # submission enabled + HuC authenticated = media engine fully on
```

**Do not A/B with a short synthetic clip.** A 20 s 1080p `testsrc2` encode decodes faster in
software than through VA-API (0.32 s vs 0.60 s measured) because setup dominates — that says
nothing about throughput and would "prove" the opposite of the truth. A real A/B of a
graphics-layer change means booting the pinned older deployment (a reboot, so the user's call),
or decoding a long high-bitrate file with `-benchmark`.

**Say which half improved.** "Hardware decode got faster" and "the frames got cheaper to put on
screen" are different findings: when `vainfo` and `hwdec-current` show the same hardware path on
both sides, the win was compositing/scanout cost — which is exactly what a whole-system CPU+GPU
drop with no driver change looks like.
