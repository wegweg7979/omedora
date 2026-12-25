# Pricing a port of an Arch/Omarchy-only app to omedora

A repeatable read-only triage that answers "how hard is this port?" before any build. It exists because
most of the OmaTools-style apps are *Arch-first by design*: the code is portable, the build glue is not.
The verdict is nearly always decided by three things — the app's build glue, the licence of what it carries,
and whether the desktop integration it plugs into already exists on omedora. **None of them is visible from
the README.**

Answer with a verdict line first, then verified facts with their evidence, then an options table with a
marked recommendation, then the files it would touch and what it deliberately does not — then stop.

## 1. Find the distro coupling in the BUILD GLUE, not the source

The source of a Wayland/Qt app is usually distro-neutral. The build scripts are not:

```bash
# call sites that will not exist on Fedora
search_files pattern='pacman|makepkg|\.pkg\.tar|PKGBUILD' path=<clone>/bin <clone>/*.pro
```

Measured on omabroadcast 0.1.0: four `pacman` sites, all in `bin/build-ffmpeg` (what version a carried
library is, its licences, and `/usr/share/licenses/spdx/*.txt` — an Arch-only path) plus `bin/install`
shelling to `makepkg` and `.pro` reading the version out of `PKGBUILD`. No runtime coupling at all. That is
typical and it is cheap to fix.

## 2. Check every dependency against the repos THIS host already has

The running omedora host mirrors the image's repos, so one loop prices the whole port (see SKILL.md's
"Adding a package or service to the image"; query a COPR's repo ad hoc, never `copr enable` it to look):

```bash
for p in <build-and-runtime deps>; do
  dnf5 repoquery --available --qf '%{name}-%{evr} [%{reponame}]' "$p" | head -1
done
```

Fedora 45 results worth not re-deriving: `qt6-qtdeclarative` **is** Quick Controls 2 (there is no
`qt6-qtquickcontrols2` package), `qmake6` comes from `qt6-qtbase-devel`, `lrelease`/`lupdate` from
`qt6-linguist`, upstream's `ffnvcodec-headers` is Fedora's `nv-codec-headers`, `spirv-headers` has no
package (it rides in `glslang-devel`/`spirv-tools`), and there is no bare `wayland` package — it is
`wayland-devel`. Hyprland-side deps (`hyprland`, `xdg-desktop-portal-hyprland`, `uwsm`, `quickshell`) come
from the `omedora-4` COPR, which is already enabled in the image.

**Resolve the implementation the image already provides, not just the package name.** F45
ships no `SDL2` package: `sdl2-compat` provides `libSDL2-2.0.so.0` and `SDL2 = 2.32.x`, and
`SDL2_image` is installed against it. `SDL2-devel` is satisfied by `sdl2-compat-devel`, and
installing it in the final image *replaces* `sdl2-compat` 2.32.74 with 2.32.76. Price the
missing runtime (`SDL2_mixer`), never the core, and build the binary in a throwaway stage
rather than installing `-devel` into the image.

**Prove the binary on the published image, not in a bare container.** `podman run --rm <img>`,
install only the missing runtime packages, mount the binary and a sample dir, and run it with
`SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy` under `timeout` — the version line plus exit 124
(still running) is the smoke test. Then repeat with a real renderer (`Xvfb` +
`LIBGL_ALWAYS_SOFTWARE=1`, `SDL_RENDERER_DRIVER=opengl` and `software`, both must stay alive)
and with the audio stack (`pipewire` + `pipewire-pulse`, check a sink input named after the
app). A bare container's audio stack is not a desktop; the failure path needs its own run —
an app that exits after mixer init can hang instead of quitting, and a dummy-driver smoke
test will not catch it.

## 3. Check the licence of anything the app CARRIES

An Arch-first app often ships its own FFmpeg/GStreamer build to get encoders the distro lacks. Read the
configure flags and the carried-libraries list, then check each carried library's Fedora availability.
x264/x265 are **not in Fedora at all** (patent policy) — only RPM Fusion / negativo17. A package carrying
them cannot live in a Fedora COPR; it needs the user's own repo or a `build.sh` bake. Measured: Fedora 45
ships `ffmpeg-free 9.0.2`, so a dependency on "FFmpeg 9.1 for the Vulkan APV encoder" costs you a full
FFmpeg compile per build unless you accept the feature loss.

**Licensing also covers third-party DATA the app loads, not only libraries it links.** A sample
pack that is "royalty-free, do not redistribute" cannot be baked into an image even when it is
small enough: the user fetching it is permitted, the image shipping it is not. Treat such assets
as a per-user fetch (verify size + sha256, extract on first run) and say so in the plan. For a
remote zip you do not need to download it to know its size: read the end-of-central-directory
record with an HTTP `Range: bytes=-N` request, then the central-directory range, and sum entry
sizes — entry count and uncompressed size come back without fetching the payload.

## 4. Check whether the desktop-integration seam already exists

This is where an Arch-first app silently goes from "port" to "port + rewrite". Look for what it actually
touches and verify THAT PATH on the user's own desktop, not in the app's docs:

- Omarchy bar plugin: the app copies into `$XDG_CONFIG_HOME/omarchy/plugins/<id>` and shells out to
  `omarchy`, gated on `~/.config/omarchy/shell.json`. Measured on this user's desktop: `shell.json`,
  `plugins/` and third-party plugin ids are all present → maps 1:1, and degrades to a tray icon when absent.
- Hyprland-only features (`hyprctl`, `slurp`, `wlr-screencopy`, `hyprland-toplevel-export-v1`) are fine on
  omedora because it IS Hyprland; they would be the rewrite on any other DE.
- Portal work (`org.freedesktop.portal.ScreenCast`, restore tokens) depends on
  `xdg-desktop-portal-hyprland` from the COPR.
- File/path contract: if the app loads assets relative to the CWD (`img/foo.bmp`,
  `./**/*.wav`), decide between a launcher that `cd`s to a data dir and execs the binary
  (keeps the app byte-identical to upstream) and a compile-time path patch (only if it must
  run from arbitrary CWDs) — that is the difference between a port and a port plus a shim.

## 5. Read the app's ambient (not declared) requirements

Same class as the packaging lessons elsewhere in this skill, but for a port: a version string read from a
`PKGBUILD`, a `depends` list that names Intel *and* AMD Vulkan drivers unconditionally, an unsigned
`.pkg.tar.zst` (`Signatures: None`), and no upstream spec to derive from. Say each out loud — the absent
upstream spec is the expensive one, because it makes every future rebase a re-port rather than a merge.
