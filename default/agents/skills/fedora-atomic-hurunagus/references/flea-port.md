# Flea (Omarchy file manager) → hurunagus-hyprland — recon and plan

Status: **phase 0 proven, phase 1 submitted** — the spec is published and the COPR
build submitted; the image bake (phase 2) has not been done. Load this instead of
re-doing the upstream recon, and for any later bump of the same app.

- Packaging repo: `github.com/wegweg7979/flea-rpm` — `rpm/flea.spec` +
  `rpm/flea.spec.sources` + `bin/spec-sources`, the same layout as the other
  `*-rpm` repos. `Source0` is the upstream **release asset** (its sha256 is
  knowable before any tag), so no tag is needed to build.
- COPR **`wegweg7979/flea`**, one chroot `fedora-45-x86_64`, `enable_net: true`,
  GitHub webhook subscribed to `create`+`push` on the packaging repo.
- No source patch was needed for the BUILD. The one code-level Arch assumption (the
  pacman-based Settings→About probe below) is **deferred by the user's own call** for
  this release, so the Fedora package ships that row honest about owning nothing.
- The **first COPR attempt (upstream's fat-LTO profile) was cancelled at COPR's
  5-hour ceiling** and its record deleted; the replacement builds the thin-LTO spec
  (result pending at hand-off). A re-derived spec must keep that divergence — see the
  phase-0 block for the numbers.

## What flea is (measured from upstream `thisisgm/flea` @ v0.4.3, MIT, 1.3k stars)

- **Omarchy-first GUI file manager**, Arch-only upstream: Omarchy Package Repository
  (`omarchy pkg add flea`), **no AUR entry** (needs Omarchy), **no Fedora packaging**.
- Two Rust binaries in ONE cargo workspace: `flea` (backend + launcher + TUI, `src/`)
  and `flea-gui` (the GPUI window, `crates/flea-gui/`). Plus Python D-Bus helpers
  from `make install`: `flea-portal` (XDG FileChooser backend), `flea-filemanager1`
  (org.freedesktop.FileManager1), `flea-mpris`; shell helpers `flea-gio-auth`
  (needs `expect`) and `flea-udisks`.
- A **retained Quickshell QML entry** is still shipped as data (`/usr/share/flea/ui/`,
  `paths.rs` refuses to start without `ui/boot/shell.qml`) even though the shipped
  window is GPUI. `shelf/` is an **Omarchy bar plugin** (`bar-widget`), installed to
  `~/.config/omarchy/plugins/io.github.thisisgm.flea-shelf` and enabled by
  `src/shelfplugin.rs` via `omarchy plugin enable <id>` + `omarchy-shell shell rescanPlugins`.
- Build: `cargo build --locked --release --workspace --bins`. Workspace rust floor
  **1.99**, `rust-toolchain.toml` pins **1.100.0**. **637 crates** in Cargo.lock and
  **exactly one git dependency**: `github.com/thisisgm/gpui-omarchy` (packages
  `gpui-pre`, `gpui-pre-platform`, features `font-kit,x11,wayland,runtime_shaders`)
  pinned at rev `9b2f11b9e3abfdaa6ac68e8b57f9a598b835a3c9` → 15 `gpui-pre-*` crates.
- Hard runtime deps: `omarchy` **and** `quickshell` (the QML entry's `qs.Commons`
  symlinks point into `/usr/share/omarchy/shell/`).
- Release asset `flea-v0.4.3.tar.gz` is **47.8 MB** and complete for a spec:
  Cargo.lock, rust-toolchain.toml, Makefile, ui/boot/shell.qml, shelf/manifest.json,
  packaging/flea.portal, THIRD-PARTY-LICENSES.txt, LICENSE (docs/gifs make it big).

### Offering the port upstream (2026-11-21) — issue #507

Raised as an **issue, not a PR**, with the user's go-ahead: `thisisgm/flea#507
"Fedora packaging — do you want the spec in-tree?"`. The shape was chosen from
their own documents, not guessed: `CONTRIBUTING.md` requires PRs to pass
`./tests/run-all.sh` and be hand-tested on Omarchy (impossible from Fedora, and
the packaging-only diff cannot honestly tick those boxes), while
`.github/ISSUE_TEMPLATE/config.yml` has `blank_issues_enabled: true`, so a
free-form issue is allowed. The body names only measured facts and asks whether
they want the spec in-tree (suggesting `packaging/fedora/`), with the two
divergences declared for them to overrule: thin LTO, and the `pacman`-based
About/update row. It also reports the fresh-user folder-handler ordering effect.
Nothing in `wegweg7979/flea-rpm` changes either way — it stays the source of truth.
The user expects no engagement (upstream is Omarchy/Arch-shaped; "they prob wont care as
its fedora") and declined a watcher on the thread, so **do not offer to monitor it or
re-raise the offer** unless they ask. Its value is the public record: anyone else
searching for a Fedora port lands on it.

## Phase 3 — DONE (2026-11-21, desktop + workstation, user-confirmed)

The user rebased **desktop** first and reported flea "works well", then rebased
**workstation** (the flagship) and ran it: `pgrep -x flea-gui` → 1, window
`com.thisisgm.flea` 1896x1011 tiled on a workspace, title "Flea", and a `grim` crop
of it showed real content (36,834 distinct colours, dark `#1e1e27`, ~36k
accent-blue pixels) — not an empty frame. The user waved off further screenshot
proof ("i can see it thats proof lol"), so do not keep re-verifying a running app
on their screen.

Verified read-only over ssh afterwards, which closes the chain commit → COPR →
image → booted box:

| Check | Result |
|---|---|
| Booted deployment | `ostree-image-signed:docker://ghcr.io/wegweg7979/hurunagus-hyprland:latest`, **Digest `sha256:ed721b241980…f640`** — byte-for-byte the manifest digest read earlier, on BOTH boxes — `Version: latest.20261121-a6bc73a` |
| `command -v flea` prints `/usr/sbin/flea` | that is `/usr/sbin` → `bin` on F45's userland merge, not a spec bug (the RPM says `/usr/bin/flea`) |
| Package | `flea-0.4.3-1.fc45.x86_64`, built Sat 21 Nov 19:56:50 GMT |
| Binaries | `/usr/bin/flea` 14,187,800 and `/usr/bin/flea-gui` 53,729,248 — identical sizes to the image payload |
| Actually running | `pgrep -c -x flea-gui` → 1 |
| Folder handler unchanged | `xdg-mime query default inode/directory` → `de.leopoldluley.Clapgrep.desktop` (their own pin; no `flea` line in `~/.config/mimeapps.list`), and no `flea --default` block in `~/.config/hypr/bindings.lua` yet |

So on a host with its own handler pin, the fresh-user ordering effect does NOT
appear — the user's box behaves exactly as the plan promised. Still untested by
the user: `flea --default` / `--picker` / the shelf bar widget.

Known gap, **closed by decision (2026-11-21): leave it.** Settings → About reports
no package owns flea, because upstream queries `pacman` (`src/update.rs`,
`crates/flea-gui/src/window/settings/provenance.rs`). The user's ruling: "i could
care less about the about screen" — so do NOT re-propose the `~/.local/bin/pacman`
adapter, the three-shim variant, or the rpm/dnf5 code patch unless they raise it.
For the record, the adapter contract (only these two calls and four fields) and the
`checkupdates`/`vercmp` trap behind the `Validated By: Signature` line are documented
in the conversation that closed this port; the one-line `%files`-side facts are:
`pacman -Qqo <path>` → rpm owner name, `pacman -Qi <pkg>` under `LC_ALL=C` →
`Name`/`Version`/`Build Date`/`Validated By`, all available from
`rpm -qf`, `%{NAME} %{VERSION}-%{RELEASE}`, `%{BUILDTIME}`, `%{rsaheader:pgpsig}`.

## Phase 2 — DONE (2026-11-21, image commit `a6bc73a`)

- Block added to `build_files/build.sh` right after the hyprglaze block (the app
  region, before the `install_packages` definition); group/endgroup count checked
  25/25 → 26/26, `bash -n` clean. Pushed after a `git fetch` (the README had two
  web-UI commits: fast-forwarded first, then pushed clean).
- CI run **44946339049** → success for `a6bc73a`; its log is the cheap proof:
  `flea x86_64 0:0.4.3-1.fc45 ... wegweg7979:flea 80.8 MiB` → repo disabled again →
  `flea installed: flea-0.4.3-1.fc45`.
- Published image (`ghcr.io/wegweg7979/hurunagus-hyprland:latest`, label
  **`latest.20261121-a6bc73a`**) carries: `flea-0.4.3-1.fc45.x86_64`, signed by key
  `1f4967a50091cbe5`, 84.7 MB installed; `/usr/bin/flea` 14.19 MB and
  `/usr/bin/flea-gui` 53.73 MB (the thin-LTO pair); all five helpers; the QML entry,
  shelf manifest, both D-Bus services, the portal, the desktop entry, **50 i18n
  catalogs**, and **0** libalpm entries. Its Requires pulled `bsdtar`, `gvfs-afc`,
  `gvfs-gphoto2`, `quickjs-ng`, `expect` into the image; `omarchy` resolves to
  `omedora-0.3.0~beta.1`. Every own-app repo file is `enabled=0` (flea included),
  `omedora-4` is `enabled=1`.

### The finding that contradicts "just registers it" — the image pins NO folder handler

On the published image `gio mime inode/directory` and `xdg-mime query default
inode/directory` **both answer `com.thisisgm.flea.desktop`**. Nothing pins it: no
`inode/directory` line exists in `/usr/share/applications/mimeapps.list`, in
`/etc/xdg/mimeapps.list`, or anywhere under `/etc/skel`. Three desktop files
declare the type (`com.thisisgm.flea.desktop`, `disktree.desktop`,
`org.gnome.Nautilus.desktop`), so with no configured default the answer is the
**first declaration in the association order**. Proven by hiding the entry in a
throwaway container: `with flea installed → com.thisisgm.flea.desktop`, `with flea
hidden → disktree.desktop`.

Consequences to state honestly in any report:
- a FRESH user gets flea as the folder handler without running `flea --default`
  (so "installing only registers it" is only true for a user who already has a
  `~/.config/mimeapps.list` pin — the user's own host pins the Clapgrep flatpak, so
  there nothing changes until they ask);
- `flea --default off` after `flea --default` removes the user pin and falls back
  to that same system answer, i.e. **to flea again** — the undo looks like a no-op.
- Fix if the documented behaviour is wanted: ship a one-line
  `/usr/share/applications/mimeapps.list` from `system_files/`
  (`inode/directory=org.gnome.Nautilus.desktop`, which is also what upstream's own
  docs assume a stock Omarchy box has) so flea genuinely only registers.
- Note `disktree.desktop` also claims the type here, so the pre-flea answer was
  already an accident of ordering rather than nautilus.

## Phase 1 — DONE (2026-11-21)

- Repo **`github.com/wegweg7979/flea-rpm`** (`main`): `rpm/flea.spec` +
  `rpm/flea.spec.sources` (Source0 pinned to the release asset
  `934958e886b7cec946026a8b01ffbeb22f1d7d6701a4a228b4fb1f89597c595c`),
  `bin/spec-sources`, README, LICENSE.
- COPR **`wegweg7979/flea`** (project id 273210, `fedora-45-x86_64`, `enable_net: true`).
  Created with `python-copr` from a scratch venv; the GitHub webhook is registered
  on the packaging repo (id 714955356, `create`+`push`, ping `200`).
- **The FIRST build (11371469) never finished and had to be cancelled.** It sat in
  `%build` for 2h46m with the live log frozen at 160,436 bytes and was heading for
  the project's 5 h ceiling. That is the fat-LTO link: see the %build divergence
  below. Cancelled → dead record deleted, so the project never held two artifacts
  at one NVR.
- **Second build (11372165) succeeded in ~23 min** (submitted 19:55, ended 20:18)
  with thin LTO. Artifact verified: `flea-0.4.3-1.fc45.x86_64.rpm`, 23.0 MB
  (84.7 MB installed), 570 files, signed by COPR key `1f4967a50091cbe5`, MIT.
  Payload checks: both binaries, the five `/usr/lib/flea` helpers, the desktop
  entry, icon, `flea.portal`, both D-Bus services, `%license` pair, and
  `flea/{ui,shelf,i18n}` with the QML entry and the four `Commons`/`Ui` symlinks
  intact — and **no `/usr/share/libalpm` entry** (the hook drop worked).
  Requires: 49 auto-generated soname requires plus the explicit set; the only
  name that does not resolve in plain Fedora is `omarchy` (omedora Provides it).
- **The `%build` divergence to keep**: upstream's `[profile.release]`
  (`lto = true, codegen-units = 1`) is unusable on COPR's builders —
  `export CARGO_PROFILE_RELEASE_LTO=thin` + `export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16`
  builds the same workspace in **10m49s locally** vs 31m+19m, for binaries
  ~15-20 % larger (flea 14.0 vs 12.3 MB, flea-gui 51.6 vs 42.0 MB). Upstream
  makes exactly this trade for its own test harness in PKGBUILD's `check()`.
  The fat-LTO link also peaked past a 12 GiB cgroup cap and was OOM-killed there.

### Repo/COPR mechanics that cost a round trip

- `create_from_scm` BOTH creates the SCM package and submits the build — the
  package does not exist as an entity until then, so `package_proxy.get_list`
  returns `[]` right after submission (and a package deleted with its build
  leaves the project with no package at all, so the GitHub webhook has nothing to
  rebuild: a push alone built nothing).
- `python-copr` has **no `package_proxy.add_scm`** (2.10); `package_proxy.edit`
  takes `(ownername, projectname, packagename, source_type, source_dict)`, and
  `webhook_rebuild` is NOT echoed back in `source_dict`, so the write cannot be
  confirmed by reading.
- The **live build log is public while the build runs**, which is how the wedge
  was diagnosed: `https://download.copr.fedorainfracloud.org/results/<owner>/<project>/<chroot>/<build_id>-<pkg>/builder-live.log`
  (the `.gz` variant 404s mid-build). Read the build's `result_url` from
  `build_chroot_proxy.get(build_id, chroot)` rather than building the path by hand.
- **The scratch pruner deletes `coprvenv` and extracted source trees mid-session**
  (observed at 18:08, ~2.7 h into the session): the venv and `src/` vanished while
  files survived. Recreate the venv when a poll suddenly reports
  `No such file or directory` — it is not a COPR problem.

## Phase 0 — MEASURED (2026-11-21, throwaway F45 container, 8 CPUs / 12 GB, powersave)

```
registry.fedoraproject.org/fedora:45 + dnf5 install cargo rust git gcc gcc-c++ make \
  pkgconf-pkg-config fontconfig-devel freetype-devel gdk-pixbuf2-devel \
  libxkbcommon-devel libxkbcommon-x11-devel wayland-devel libxcb-devel
cargo build --locked --release --workspace --bins      # upstream's own invocation
```

- **It builds on Fedora's rust 1.100.0, first try, with no source patch.** First run:
  **31m17s** wall (75m user) and it died at the FINAL LINK of `flea-gui`:
  `cannot find -l:libgdk_pixbuf-2.0.so.0` and `cannot find -lxkbcommon-x11`. Those two
  are the entire `-devel` gap — **`gdk-pixbuf2-devel` + `libxkbcommon-x11-devel`**.
  After installing them, the re-link took **18m38s** (18m10s user — fat LTO with
  `codegen-units = 1` is effectively single-threaded; it sat at 184 % CPU, not stuck).
  Expect ~35–50 min for a real COPR build of this crate locally — and on COPR's
  shared builders that fat-LTO link does not fit at all: the submitted build sat in
  `%build` for 2h46m with its live log byte-frozen and was killed at COPR's **5-hour
  ceiling**. **The spec therefore ships thin LTO**: `%build` exports
  `CARGO_PROFILE_RELEASE_LTO=thin` and `CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16`, a
  deliberate, documented divergence from `Cargo.toml`'s `lto = true,
  codegen-units = 1`. Measured on the same workspace: **10m49s** instead of ~50 min,
  for binaries ~15–20 % larger (`flea` 14.0 vs 12.3 MB, `flea-gui` 51.6 vs 42.0 MB);
  upstream sets those two variables itself for its PKGBUILD `check()` harness. Any
  version bump or `%build` change should expect ~10–25 min on COPR, not hours. Do not
  "restore" upstream's fat-LTO profile while re-deriving this spec.
- Artifacts: **`flea` 12.3 MB** (backend/launcher/TUI) and **`flea-gui` 42.0 MB**.
  `make DESTDIR=<root> VERSION=0.4.3-1 install` produced **586 entries / 69 MB**, and the
  only files the spec must delete are the alpm hook (`/usr/share/libalpm/hooks/flea.hook`)
  and the Makefile's license copies (re-claimed via `%license`), so `rm -rf`
  `%{_datadir}/libalpm` and `%{_licensedir}/flea` in `%install`.
- **The five `/usr/lib/flea` helpers are `#!` scripts** (portal, filemanager1, mpris,
  gio-auth, udisks) — that is where the python3-gobject / expect / udisks2 Requires come from.
- **What is LINKED vs dlopen'd** (this is what the spec's explicit Requires must name,
  because rpm's soname generator only sees the former): `ldd` on **`flea`** shows
  *only* libc/libgcc_s/libm. `ldd` on **`flea-gui`** links fontconfig, freetype,
  **gdk-pixbuf-2.0**, gio/glib/gobject/gmodule, **libglycin-2** (provided by Fedora's
  `glycin-libs`, already in the image), xcb + xcb-xkb, xkbcommon + xkbcommon-x11, xml2,
  png16, harfbuzz, graphite2, blkid, mount, selinux, seccomp, systemd, ffi, pcre2, z,
  bz2, brotli*, Xau. NOT linked → explicit Requires: **vulkan-loader, libglvnd-egl,
  libwayland-client, libwayland-egl, mpv-libs, libheif, poppler-glib**.
- `%autosetup -n flea-%{version}` is right (the release asset's root dir is `flea-0.4.3/`).
- **Fedora rpm 6.1 needs care when reusing a built tree**: `rpmbuild -bb --noprep` fails
  (`%{_builddir}/<name>-<version>-build/rpmbuild.env` missing — the build dir is not the
  source dir on this rpm generation), and `--build-in-place` recompiles everything because
  rpm's CFLAGS reach the `-sys` build scripts and change the fingerprints. To validate
  `%files`/`%check`/auto-Requires cheaply, run the fake-root install and diff the file list
  against the `%files` globs instead of rebuilding.
- `/usr/lib` is a REAL directory on this Fedora (not the lib64 symlink), so listing the
  helpers as `%{prefix}/lib/flea/...` matches the buildroot and the D-Bus `Exec` paths.
- **The link is the memory peak, and it can breach a tight container cap.** A second
  full run in the same container died with bash's bare `Killed`: the container's own
  cgroup (`memory.events` → `oom_kill 3`, `memory.peak 15.0 GB`) plus
  `journalctl -k | grep oom-kill` naming `task=cargo` under `CONSTRAINT_MEMCG` is what
  proves it. So cap CPUs, not memory, on a fat-LTO Rust build, and read the cgroup and
  kernel log before diagnosing a killed compile as a code error — a COPR builder that
  is tight on RAM dies the same way at the same point.

## Fedora/omedora mapping — measured on workstation (F45, omedora 0.3.0~beta.1)

| PKGBUILD need | Fedora reality |
|---|---|
| rust 1.99+/1.100 | **F45 Updates has rust+cargo 1.100.0** → no rustup tarball needed (unlike hyprglaze's Zig) |
| `omarchy` | omedora **Provides `omarchy = 0.3.0~beta.1…`** → `Requires: omarchy` works |
| `quickshell` | `quickshell 0.3.2` in the image |
| QML entry's `qs.Commons` | `/usr/share/omarchy/shell/{Commons,Ui}` exist; `omarchy-shell` + every `omarchy-plugin-*` ship in the `omedora` rpm |
| `/usr/share/omarchy/themes`, `/usr/share/omarchy/default/i18n` | both exist (`flea-gui`'s theme gate fails loudly without the first) |
| `flea --default`'s Hyprland block | compatible as written: omedora `helpers.lua` `command_from()` accepts `{ launch = … }` → `o.launch()` → `uwsm-app --` (`/usr/sbin/uwsm-app` present), and `hl.unbind` is stock Lua API |
| `bsdtar` | **NOT part of Fedora's libarchive** (libs only) — `bsdtar 3.8.9-2.fc45` is its **own package**; flea keeps tar formats on bsdtar on purpose ("`7z x` on a .tar.gz writes the inner .tar") → `Requires: bsdtar` |
| gvfs set | `gvfs-afc`, `gvfs-gphoto2`, `gvfs-mtp`, `gvfs-nfs`, `gvfs-smb` exist; **`gvfs-dnssd` does not** (dnssd is `/usr/libexec/gvfsd-dnssd` inside `gvfs`) |
| `quickjs-ng`, `expect`, `vulkan-tools`, `mesa-vulkan-drivers` | all in F45 (TUI/maths helper, gio-auth helper, Vulkan + lavapipe for Iris Xe) |
| alpm hook `packaging/flea.hook`, `replaces=(flea-bin flea-git)`, AUR/OPR prose | no Fedora analogue — drop; document the per-user undo in the README instead |

## The one code-level Arch assumption (found in SHIPPED code, not packaging)

`pacman` is queried at runtime for Settings → About's provenance/update rows:

- `src/update.rs` — `pacman -Qi <owner>`, `pacman -Qqo <exe>` (under `LC_ALL=C`), failing
  with `pacman could not find the package that installed Flea`
- `crates/flea-gui/src/window/settings/provenance.rs` — two more `pacman` invocations

On Fedora both fail → About shows the refusal. Port options: (a) patch those two files
onto `rpm -qf` / `rpm -q --qf` + `ujust update`/`dnf5 repoquery` for the "newer version"
row (recommended, after phase 0 proves the build so it rides the first release);
(b) ship as-is, document the degraded About. Nothing else in the source is Arch-bound —
the PKGBUILD's `check()` suite (needs bwrap namespaces, tmpfs, 40 GiB free, Hyprland,
network), the alpm hook and the AUR verbs are packaging/test-only.

Archive/preview tools it shells out to (`src/backend/archive.rs`): `bsdtar` + `7z`
(`magick` for image conversion, `ffmpegthumbnailer` for video posters). Host already
has 7z, magick, ffmpegthumbnailer, evince-thumbnailer, zstd, unzip, zip and a thumbnailer
table covering glycin (image/jxl/svg/heif) + ffmpegthumbnailer + gst/gsf + evince.

### Thumbnails are XDG-registry driven — every image/PDF thumbnail needs a `.thumbnailer` package

flea never decodes a grid thumbnail itself. The backend matches the file's MIME type
against `/usr/share/thumbnailers/*.thumbnailer` and runs the program in the entry's
`Exec=` (validating `TryExec` too). The only fast paths are the long-lived
`libffmpegthumbnailer` worker for video, which still exists because ffmpegthumbnailer's
`.thumbnailer` file is what names it. Consequence for a minimal (lean) image: a box with
`ffmpegthumbnailer` alone shows blank thumbnails for every photo and PDF, with no error
logged — and `~/.cache/thumbnails/fail/flea` stays empty precisely because no thumbnailer
was ever matched (entries there are real decode failures, not missing specs).

What Fedora splits out, and what `build_files/lean/packages/00-desktop.txt` carries:

- images (png/jpeg/webp/heif/jxl/svg) → `glycin-thumbnailer` (ships
  `/usr/share/thumbnailers/glycin-*.thumbnailer` + `/usr/bin/glycin-thumbnailer`;
  `glycin-loaders` alone contains only `/usr/libexec/glycin-loaders/2+/*`, no entries,
  which is what made `glycin-loaders` being installed look like coverage)
- PDFs → `evince-thumbnailer` (~16 KB; the flagship gets it via `evince` in
  `omarchy-base.packages`; it pulls `evince-libs`, and `poppler-glib` is already there
  through flea's own Requires)
- video → `ffmpegthumbnailer` (already present; its `.thumbnailer` file is the only
  reason video is not nearly blank too — do not remove it as "the image picker tool")
- `libheif` ships `heif.thumbnailer` whose `TryExec=heif-thumbnailer` is NOT in the
  package, so that entry is dead weight on lean; glycin's heif entry replaces it.

Office-doc thumbnails/preview need LibreOffice (`soffice`, deliberately not added on
lean), and flea's TUI preview/Convert paths exec `pdftoppm`/`pdfinfo` from
`poppler-utils` (also not on lean; grid thumbnails do not need them).
To diagnose from a live box: `ls /usr/share/thumbnailers`, `rpm -q glycin-thumbnailer
evince-thumbnailer`, and `~/.cache/flea/` + `~/.cache/thumbnails/fail/flea` timestamps.

## Delivery shape (house pattern — icloud-for-omarchy / hyprglaze)

1. `~/Work/flea-rpm` → `github.com/wegweg7979/flea-rpm`: `rpm/flea.spec` +
   `rpm/flea.spec.sources` + `bin/spec-sources` (sha256 the upstream release asset,
   re-pinned per version — same script shape as icloud-for-omarchy-rpm).
2. COPR `wegweg7979/flea`, **`enable_net: true`** (cargo fetches crates.io AND the gpui
   git fork), `auto_prune` off, built from the packaging repo.
3. Spec: `ExclusiveArch: x86_64`; `%global debug_package %{nil}`; BuildRequires
   `cargo rust git gcc pkgconf-pkg-config` + phase-0's measured devel list (candidates:
   `fontconfig-devel`, `freetype-devel` — from `yeslogic-fontconfig-sys 6.0.1`,
   `freetype-sys 0.20.1`, `zed-font-kit`); `%install` = upstream `Makefile`'s
   `make DESTDIR=… VERSION=… install` (minus the alpm hook) or explicit installs;
   `%files` = 2 binaries, 5 `/usr/lib/flea` helpers, `/usr/share/flea/{ui,shelf,i18n}`,
   desktop entry, icon, `flea.portal`, both D-Bus services, licenses.
4. `%check` = `desktop-file-validate` only (upstream's suites need namespaces/tmpfs/
   40 GiB/Hyprland/network — same call as icloud-for-omarchy).
5. Image bake: unguarded `copr enable wegweg7979/flea` → `dnf5 install -y flea` →
   `copr disable`, in the app block of `build_files/build.sh` beside airgraph/huruwave/icloud.
6. **Never the image default**: the package only registers; the user runs `flea --default`
   and `flea --picker` (per-user mimeapps, `~/.local/share/dbus-1/services/`,
   `~/.config/hypr/bindings.lua`, `~/.config/xdg-desktop-portal/…`), both byte-exact
   undoable. On this host `~/.config/xdg-desktop-portal/hyprland-portals.conf` exists,
   so `--picker` writes there rather than `portals.conf`.
7. **No rebrand**: app id `com.thisisgm.flea`, `/usr/share/flea`, the QML ShellId
   pragmas, the plugin id and the shelf's `fleaCommand` are one namespace; flea is a
   third-party port, not one of the user's own apps.

## Phases (go/no-go between each)

0 — throwaway F45 container: toolchain + measured deps, `cargo build --locked --release
--workspace --bins`, `make install DESTDIR=<fake root>`; deliverable = wall time, real
BuildRequires, exact file list. 1 — repo + spec + COPR, prove the RPM with `dnf5
download` (not just repoquery). 2 — bake, push `main`, watch `build.yml`, confirm
version label/digest, prove the payload inside the pulled image. 3 — boot-test on a TEST
box first, GUI on the live session with screenshot proof, `flea --default` →
`hyprctl configerrors`/`binds` → `--default off` round trip. 4 — optional: bar shelf,
then default on workstation.

Open questions put to the user: (1) name `flea` / `flea-rpm` ok? (2) image default or
per-user only? (recommended per-user) (3) manual upstream bumps like icloud/hyprglaze?
(recommended yes).
