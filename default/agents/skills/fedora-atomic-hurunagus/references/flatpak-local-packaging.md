# Local-only Flatpak app packaging for hurunagus (no Flathub publish)

Use when the app must not change the image and the user has ruled out Flathub: build a
bundle on this machine, install it per-user from a local file or repo, and keep any
non-redistributable assets out of the bundle. The image stays untouched — no rebuild, no
rebase, no package trim, no migration.

The class is "ship a third-party app locally, updateably, without an image change". It
covers manifest, build, install, per-user assets and verification. For whether a Flatpak
is the right shape at all (system units, Hyprland IPC, keyring/home access, default
handler) → `references/adding-a-package.md` "When a Flatpak is the wrong shape"; for
launching/proving the window and stopping audio → `references/driving-the-live-desktop.md`.

## Choose the shape before the manifest

- Flatpak fits a self-contained GUI or helper that needs Wayland/PipeWire, a writable
  `~/.var/app/<app-id>/data`, and no system unit or `/etc` writes. It is a good fit for a
  GUI drum machine, a tray app with a sandbox-visible headline feature, or a client of a
  system D-Bus service.
- It is the wrong shape when the app writes Hyprland/compositor config, owns a headless
  daemon with a user unit, reads `/usr` and drives its own binaries, needs keyring +
  whole-home sync, or must be the default handler/picker. Those need the RPM path or a
  rewrite; do not force a manifest.
- Distribution: local bundle/repo only, no Flathub. The deliverable is `flatpak install
  --user --bundle <file>` (or a local repo the user refreshes); the app must not be added
  to a remote. A base SDK/runtime fetched from Flathub as a build dependency is separate;
  if the user's rule is absolute, use the SDK/runtime already installed locally.

## Manifest

- Stable reverse-DNS app id; runtime/SDK the version the image family has (25.08 here).
- `finish-args` only what the app needs: `--socket=wayland --socket=pulseaudio
  --device=dri`; add a `--filesystem=` only for a specific directory, not `$HOME`.
- `buildsystem: simple` — flatpak-builder 1.18 rejects `plain`.
- Install steps: binary, any redistributable assets the bundle genuinely needs, the
  wrapper, the `.desktop`, and a square icon (256x256; a non-square icon fails validation
  with "Expected a square icon"). The `.desktop` and icon are separate install steps; the
  wrapper must set the CWD/data paths the app expects.
- The build branch/arch must match the install (`<app-id>/<branch>/x86_64`; default
  `master`). A bundle built for one branch cannot be installed under another.

## Build

1. Make sure the Platform/SDK the manifest names is installed in the flatpak installation
   flatpak-builder uses (`flatpak install --user flathub org.freedesktop.Sdk//25.08
   org.freedesktop.Platform//25.08`, or the host's existing installation). A stock Fedora
   container with flatpak-builder does not auto-provide them; a missing SDK fails before
   the build.
2. Build in a container with flatpak-builder and the SDK installed. Keep the build repo as
   a plain temp dir inside the container (`/tmp/repo`), not a bind mount of a host path:
   a mounted repo can fail at bundle export with
   `error: opening repo: opendir(object): No such file or directory`. Export the bundle to
   a host-mounted output dir (or copy it out) and install it on the host.
3. `flatpak-builder --repo=/tmp/repo build <manifest>`, then
   `flatpak build-bundle /tmp/repo /tmp/out/<app>.flatpak <app-id>/<branch>/x86_64`.
   The bundle is unsigned; `flatpak install --user --bundle --noninteractive` accepts it.
4. If the build needs a library the runtime lacks or the SDK has headers without a
   pkg-config file (SDL2 is the usual case: headers present, no `.pc`), fix the build to
   use the runtime's include/lib paths or drop the unused dependency — do not add a
   `-devel`/runtime package the image does not have or that swaps a runtime package. Check
   `ldd` on the packaged binary and that it starts in the sandbox.
5. Rebuild only for manifest/build changes. Updating an installed app: `flatpak install --user --bundle` refuses an app id that is already installed ('already installed'), so uninstall the old deployment first — the per-user data in `~/.var/app/<app-id>` survives — then install the new bundle and confirm the commit is the new one (`flatpak info`). Stop the old instance first if it is still running — two windows from old and new binaries make screenshots lie (assert exactly one window before measuring). The build reads the working tree: before a clean rebuild after editing or reverting the app source, revert it to the pristine upstream state (`git checkout -- <source files>`) or the build mixes stale/experimental sources with the manifest patch; rebuild clean (`--force-clean`/clean state) after source changes.

## Assets that may not be redistributed

- Never bake non-redistributable samples, fonts or vendor assets into the bundle or the
  image. Ship the binary plus a fetch step that downloads the upstream archive, checks a
  pinned sha256, extracts idempotently into `~/.var/app/<app-id>/data`, and prints the
  entry/sample count. Run it before first launch (or from a first-login/launcher path); if
  the files are absent the app may start silently with zero samples.
- If the app loads assets relative to CWD, the wrapper must `cd` to the asset root under
  the app's private data dir and exec the binary (and point `XDG_DATA_HOME`/the app's
  asset path there if it reads one). Without that, the installed app runs but shows no
  samples even though the fetch succeeded.
- Keep the fetch script outside the bundle (host-side or a first-login unit) so the
  archive is not redistributable through the app. The vendor's licence/no-redistribution
  rule wins over convenience: if it forbids shipping, do not copy the samples into the
  bundle, a repo or the image; fetch them per user from the upstream source.
- Verify the data dir and the app's own sample count/log, not just the script's exit 0.

## Verify (installed is not working)

- `flatpak list --app --columns=application,branch,commit,size` shows the app; the commit
  is the one you built, not an old one. `flatpak info <app-id>` shows the runtime and the
  install location.
- Launch with the live session env (`scripts/wayland-env.sh`: `WAYLAND_DISPLAY`,
  `XDG_RUNTIME_DIR`, `HYPRLAND_INSTANCE_SIGNATURE`), not `SDL_VIDEODRIVER=dummy`; a dummy
  driver keeps the process alive but proves nothing about a real window. Prove the window
  with `hyprctl -j clients` (class/title/size/mapped), and read the app log for its own
  startup/sample/audio lines.
- GUI: a window can map and still be frozen; use the two-frame/pixel and control-click
  checks in `references/driving-the-live-desktop.md` ("A window can be real and still
  frozen"). For an app that should animate, two frames ~1 s apart of its own rect must
  differ where it draws; for a mouse-driven app, click a known control and confirm the
  state/audio change. Do not accept a static screenshot or a live process as proof.
- Audio: a PipeWire sink input owned by the app with `corked=false` and the app's sample
  spec is the proof it is playing; a window that maps is not. If the app has no audio, say
  so; do not infer it from the window.
- Assets: check `~/.var/app/<app-id>/data` for the expected files/count and the app log's
  loaded-sample count; a successful fetch with an empty data dir means the wrapper/CWD or
  the extract path is wrong.
- Stop when done, and for an audio app the user asks to stop, kill it and prove no process by its name and no sink input owned by it remains (`pactl list short sink-inputs`; a flatpak instance/zombie can linger). See `references/driving-the-live-desktop.md`.

### Bundled SDL2 GUI: per-draw-call memory leak (verified diagnosis, not fixed)

In this Flatpak/SDL2 stack the renderer leaks per draw call. A full UI redraw every frame grows the process ~80–140 MB/s (the software renderer; an accelerated-renderer sample leaked at least as fast) and systemd-oomd kills the app, not the system. A BMP-only redraw (one clear/blit/present per frame) was flat (~285 MB over 48 s), which isolates the leak to per-draw-call cost rather than the app logic or the beat/audio. A font texture (blits instead of per-pixel draws) reduced it (~140 → ~79 MB/s) but did not eliminate it. The leak was not fixed; the app was stopped (`flatpak kill`, then prove 0 processes and 0 sink inputs owned by it). Do not run a build with this leak for long sessions.

Method that isolates it: run silent with `SDL_VIDEODRIVER=dummy` and `SDL_AUDIODRIVER=dummy` (no real audio/oom risk), sample the process RSS over time (`ps -o rss= -p <pid>`), and compare the full UI against the BMP-only control. A window that maps, or a process that stays alive, is not evidence of no leak. The font-texture change is a verified partial reduction, not a fix.