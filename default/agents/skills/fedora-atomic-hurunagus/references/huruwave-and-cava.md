# huruwave (the media player) and its cava analyser

`~/Work/huruwave` is the user's Omarchy-native music player: Qt Quick + C++ (7 QML
files, ~2.4k lines), playback through **mpv over its JSON IPC socket**, search through
**YouTube Music's inner API** (`WEB_REMIX`), playlists/URLs through **yt-dlp**, spectrum
bars through **cava**. GitHub repo `github.com/wegweg7979/huruwave` (branch `main`),
packaged as an RPM from the in-repo `rpm/huruwave.spec` (CMake, not qmake) and
published to its own COPR `wegweg7979/huruwave`. Its README is the
concise-for-GitHub style the user wants; deep notes live here.

## Why cava, and what it costs

cava (`dnf install cava`, in Fedora) is ~90 KB, has **no library** and needs no audio
work from the app: it reads a PulseAudio/PipeWire **monitor source**, runs the FFT and
prints bar heights. So the app spawns a process and parses lines -- no DSP, no device
handling. All of cava's declared requirements already resolve to packages the image
ships (`pulseaudio-libs`, `fftw-libs-double`, `iniparser`, `ncurses-libs`, `alsa-lib`).

Working config (fields that matter): `[input] method = pulse`, `source = <monitor>`;
`[output] method = raw`, `raw_target = /dev/stdout`, `data_format = ascii`,
`ascii_max_range = 100`, `bar_delimiter = 59` (`;`), `frame_delimiter = 10` (newline).
One frame = one line of 0..100 ints, low frequency first, **with a trailing delimiter**
(parse the empty last field away, and drop a garbled line whole rather than drawing part
of it). Verified: 24 bars at framerate 30 arrives as ~24-30 lines/second over a pipe.

## Rules the integration encodes

- **Resolve the monitor yourself; never leave cava on its own default.** cava's default
  input is the default SOURCE, which on these boxes is the microphone -- a
  microphone-reactive "music visualiser" is a defect. Monitor =
  `pactl info | awk -F': ' '/Default Sink/{print $2".monitor"}'`; if it cannot be
  resolved, do not run the analyser at all.
- **The config belongs to the app** (`~/.config/huruwave/cava.conf`), written whole and
  rewritten only when the monitor changes (device switches move the monitor). The user's
  own cava config, if any, is never touched.
- **Lifecycle:** run while a stream is loaded, stop when the engine goes idle and with
  the app. Pausing deliberately keeps it alive -- real silence is an honest flat line,
  and respawning per pause is churn. **But it must NOT run while the DRM surface is up:**
  that surface fills the window, so the bars are behind it and every analyser frame is a
  Qt Quick repaint of pixels nobody can see (measured on workstation: the render engine sat
  at ~28% with the Apple panel open and playback stopped, cava costing 3.3% of a core for
  nothing). `Main.qml`'s rule is therefore `audioActive: !appleWebOpen && player.playing`,
  `NowPlaying` carries `surfaceOpen: window.appleWebOpen` and `PulseWave` must be told to
  stop with it (`playing: panel.playing && !panel.surfaceOpen`, `values: []` then) or the
  synthetic fallback takes the live data's place and the repainting continues. Rate and
  bar count are 15/s and 16 in `visualizer.cpp` (kBars/kFrameRate) with PulseWave's
  `bars` default matching -- lower than the original 30/24 because those frames ARE the
  app's only continuous render load.
  The analyser is started on **playback start**, so a
  freshly launched window has NO `cava` process (`pgrep -a cava` empty) and a synthetic
  panel -- that is the design, not a broken install; judge it only while a track plays.
- **Always keep a fallback.** A missing or failed cava must degrade to the synthetic
  animation (an empty value list means "no analyser" to the QML), or the panel looks
  broken on every box that has not baked cava yet. `HURUWAVE_CAVA=<path>` overrides the
  binary, which is how that path is tested.
- **`QProcess` reports the deliberate SIGTERM as `QProcess::Crashed`.** An error handler
  that logs every non-`FailedToStart` error therefore calls a working analyser broken on
  every pause; only a crash that happens *while the analyser is wanted* is a failure.

## Tuning the user's own cava -- "save the running settings as the default"

cava has **no save**: nothing in the binary writes the running settings back (its only
write path is creating the default config when `-p`'s file is missing). So this request is
answered by writing explicit keys into `~/.config/cava/config` **from values the user gives
you** -- the live state cannot be read out of the process, and trying costs a round:
`/proc/<pid>/mem` is denied by yama `ptrace_scope = 1` for a non-child, and there is no
dump flag, IPC socket or state file anywhere.

Keys, and the config entry each one sets (verified against the 0.10.2 source, `cava.c`):

| key | entry it changes | effect |
|---|---|---|
| `Up` / `Down` | `[general] sensitivity` (default 100) | x1.05 / x0.95 per press; a display gain applied after autosens normalisation, so it reproduces what is on screen exactly |
| `Right` / `Left` | `[general] bar_width` (default 2) | +-1, floor 1. The help text calls it "number of bars", but it is the WIDTH: count = `(cols + bar_spacing) / (bar_width + bar_spacing)`, forced EVEN while `channels = stereo` (the default), capped at 512 |
| `f` / `b` | `[color] foreground` / `background` | cycle index 0-7 = black, red, green, yellow, blue, magenta, cyan, white |
| `r` / `c` | -- | re-read the whole config / colours only: **both DISCARD the arrow-key tweaks**, so ask whether either was pressed before trusting any number the user quotes |

Procedure:

1. Identify the process and what it is actually doing: `ps -o lstart= -p <pid>` and
   `/proc/<pid>/cmdline` (bare `cava` = the user's own config; `-p <path>` = an app's
   generated one, e.g. `~/.config/huruwave/cava.conf`), `readlink /proc/<pid>/fd/0` for its
   tty, and `pactl list source-outputs` for the capture target -- `stream.capture.sink =
   true` with `target.object = ...sink` is the sink monitor, which cava gets from a
   module-stream-restore entry named `source-output-by-application-name:cava`.
2. Compare the config's mtime against the process start time: an instance older than the
   file is stale, and its `r` would change what the user sees.
3. Ask for the values with the ladders pre-computed -- `Up` from 100 gives 105, 110, 116,
   122, 128, 134, 141 -- and give bar counts for THEIR terminal width, read off the
   process's own fd with `stty -F /dev/pts/<n> size` rather than guessed from the emulator
   window: `(cols + bar_spacing) / (bar_width + bar_spacing)`, even for stereo.
4. Back the file up, then write only the keys they named, as explicit entries, leaving the
   rest of the shipped template commented.
5. Verify IN the running process: `kill -USR1 <pid>` re-reads the config (`SIGUSR2` =
   colours only), so the display must NOT change if the written values are the ones that
   were running. **Only do this when the file is known to hold the values that are on
   screen:** the reload DISCARDS any arrow-key tuning that was never captured, and that is
   how a session's hand-set look gets destroyed -- measured, after a reload was suggested
   before the numbers were known. When the values came only from the user's word, say the
   reload is destructive before mentioning it at all.
6. Offer the follow-on, never substitute it: `~/.config/cava/config` is a legitimate
   payload delta for `omarchy-hurunagus-configs`, so the same file can become the default
   on every box -- see `references/user-config-delta-capture.md`.

## Verifying an audio-reactive feature (what actually works)

- **Measure the pixels, and use PAUSED as the control.** Two captures ~0.6s apart of the
  wave band: playing changed **10.8%** of that band, paused changed **0.0%**. A
  clock-driven animation would keep moving with the sound off, so this distinguishes
  real analysis from decoration. (The shapes vision models describe are not reliable
  evidence either way -- one called a real spectrum "synthetic" and vice versa.)
- **Isolate the data path from the audio with a fake analyser.** A shell script that
  prints one bar at 100 and 23 at 0 (pointed at by `HURUWAVE_CAVA`) produced exactly one
  tall bar among 23 baselines, proving C++ -> QML independently of any sound at all.
- **Colour masks have two traps.** `theme.accent` (#7aa2f7) and `theme.brightForeground`
  (#c0caf5) BOTH satisfy "blue-dominant"; the title text sat inside the first crop and
  made the envelope measurement nonsense (require `R < 170` for accent-only). And the
  cover art is colourful, so it, not the bars, dominates any "find the accent pixels in
  the panel" box: crop the known band from the layout maths (panel right 344px, wave
  ~y 406..490 in a 1011px-tall window) instead of searching.
- **A standalone cava run tells you nothing about the app's own.** With the app's cava
  already reading the monitor, a second cava process printed all-zero frames while audio
  was audibly playing -- that red herring cost a full diagnosis round. Judge the app's
  analyser by the panel, not by a parallel probe.
- **Assert ONE instance/window before measuring.** A rebuild leaves the previous process
  alive (its `/proc/<pid>/exe` reads `.../build/huruwave (deleted)`, which
  `endswith()` misses -- match the suffix and strip ` (deleted)`), and a fresh launch then
  gives two windows: `hyprctl -j clients` lists both and screenshots land on whichever is
  first, so a playing app can be measured through an idle window. Probe:
  `scripts/stop-by-cmdline.py`.

## What the app itself costs on the GPU (measured, Iris Xe, 2x1080p@120/100Hz)

`intel_gpu_top` runs UNPRIVILEGED on these boxes (perf_event_paranoid=0) -- `-s <n> -o
<file>` writes plain text (one header + n samples; **`-s` is the sample COUNT, not an
interval**, so `-s 1000` is a 17-minute run), and `/sys/class/drm/card*/power/rc6_residency_ms`
is readable as a second opinion. Playing an Apple full track in the DRM surface measured
**~37% render-engine busy (32-45), ~76% of samples out of RC6, 1.2-2.2 W GPU, ~12 W
package, and 0% on every video engine** -- it is all rendering, never decode. CPU for that
state: Chromium renderer 20.7% + huruwave 14.7% + CDM broker 4% + cava 3.3% + Chromium
audio service 1.7% (~45% of one core). With playback stopped but the panel still open:
~28% render engine. Two 1080p outputs at 120/100 Hz are a fixed share of that regardless
of the app (VRR is DP/eDP-only on this iGPU, so HDMI cannot help). Attribution per process
is NOT available here: `intel_gpu_top`'s text output has no clients section and
`/proc/<pid>/fdinfo/*` carries no `drm-engine-*` on this kernel -- so attribute by A/B
(huruwave open vs closed), not by client busyness.

## Verifying an analyser change: the harness traps that fake a result

Four separate attempts produced a PASS-that-was-not, all of them harness artefacts:

- **`APPLE_WEB=OFF` cannot test anything about the surface.** `--apple-web` then returns
  false from `openAppleWeb()` (appleWebAvailable is compile-time OFF) and Main.qml falls
  back to `Qt.openUrlExternally`, so no surface exists, `appleWebOpen` stays false, and
  the analyser runs in BOTH arms -- the fix looks broken or, worse, a control run looks
  like a pass.
- **A scratch `XDG_RUNTIME_DIR` hides PulseAudio.** It is the right move to stop the
  test's mpv from stealing the user's `huruwave-mpv.sock`, but it also removes the Pulse
  socket, so `pactl info` yields no monitor and cava never starts in ANY arm. Pass
  `PULSE_SERVER=unix:/run/user/<uid>/pulse/native` (plus the pulse cookie) or nothing is
  being tested. Wayland survives this: `WAYLAND_DISPLAY` may be an ABSOLUTE path
  (`/run/user/1000/wayland-1`), which libwayland uses as-is.
- **In a container, a positional track may never play.** Both a network URL and a local
  WAV left the app's mpv idle (`media-title=None`) while a standalone mpv in the same
  container played the identical WAV -- and mpv accepted a later `loadfile` over its own
  IPC and reported `success` while still loading nothing. Treat "no cava" in a container
  as unproven; if playback will not start, the analyser cannot be tested at all.
  **Do NOT turn this into a fixed "startup race" in `player.cpp`:** the code already
  queues commands until the socket connects (`send()` appends to `m_pending`,
  `connected` -> `flushPending()`, `ServerNotFound`/`ConnectionRefused` retry every
  300 ms) and the same path plays correctly on the host -- a container-only observation
  with no host reproduction is a harness artefact, and shipping a speculative fix for it
  is exactly the wrong move. Say the container result is unexplained and stop.
- **Offscreen QtWebEngine in a container never created a renderer** (0 renderer children,
  no page) even with the CDM mounted, `/dev/shm` at 2 GB and `--no-sandbox`; the surface
  window appeared only on the live Wayland session. So a surface-open arm needs a real
  display (the skill's container-GUI recipe), not `QT_QPA_PLATFORM=offscreen`.

Cheap static checks that DO work and should be run first: `qmllint -I src <file>` (it
flags an unknown property such as a `surfaceOpen` typo, and the only warnings left are the
pre-existing `unqualified access` ones for context properties) plus `ctest`, which covers
the C++ half (the cava frame parser).

## Delivery and build traps

- **cava reaches the boxes through the image, not a layer** (`build_files/build.sh` in
  `hurunagus-hyprland`, in its own group next to the airgraph block, unguarded: a player
  whose visualiser silently cannot work is worse than a red build).
- **The RPM's dependency split is deliberate -- do not "fix" it:** `Requires: mpv,
  yt-dlp` (the engine and the URL resolver; the app is useless without them) but
  `Recommends: cava`, because a missing analyser degrades to the synthetic animation.
  Promoting cava to a hard Require would make every install pull a package the image
  already bakes, and would contradict the fallback the code is built around.
- **Check a package's requirements with `rpm -q --whatprovides '<so>()(64bit)'`**, not
  `rpm -q '<so>()(64bit)'`: the latter answers "no such package" for every library
  provide and reports a 25-item MISSING list that is entirely fiction.
- **A new `Q_OBJECT` header added to a CMake `file(GLOB ...)` target is missed by AUTOMOC
  on an incremental configure** -- the class compiles, then the link fails with
  `undefined reference to <Class>::<signal>()` and no moc file is generated. Fix: wipe the
  build dir (`rm -rf build && bin/build`). Editing the glob's `CONFIGURE_DEPENDS` list is
  not enough; a fresh configure is.
- `docs/screenshot.png` in the repo predates the real analyser; regenerate it when the
  user wants the README picture updated.

## The QML disk cache serves the PREVIOUS build's UI

A shipped huruwave can present as the OLD version after an update while its binary is
perfectly correct: Qt caches QML compiled at runtime in
`<cache>/<org>/<app>/qmlcache/<sha1(document url)>.qmlc` and reuses a unit an EARLIER
build wrote. Measured: with 0.2.0 installed the Now-Playing panel still drew
`"the full track opens in your browser"` (the pre-0.2.0 string — no F line, no DRM
surface) while the same binary's own CLI printed `apple-web: built in … can play
in-window (F)`. The user read it as "as if it's the old version" — they were right.

- **Prove it from the cache, never from the binary.** `grep -a` over the binary is a
  FALSE NEGATIVE: QML text in the qrc may be compressed per file, so a shipping binary
  returns 0 hits for strings it demonstrably uses (measured: `APPLE MUSIC` and
  `jump to the search box` are plain text in it; every NowPlaying.qml string is not).
  Compare the cached unit against a freshly compiled one instead — same file name
  (sha1 of the document URL), stale 14092 B carrying only the old string vs fresh
  15868 B carrying both. Search each unit for the string as UTF-8, UTF-16-LE and
  UTF-16-BE; a stale cache dates EARLIER than the QML file's own mtime.
- **User-side fix:** rename `~/.cache/<org>/<app>/qmlcache` aside and relaunch — the
  fresh unit is written and the UI is correct (no app rebuild needed).
- **App-side fix:** compile the QML at build time — `qt_add_executable` +
  `qt_add_qml_module(URI <uri> VERSION 1.0 QML_FILES …)` + `engine.loadFromModule("<uri>",
  "Main")`. A unit shipped inside the binary is never resolved through that cache.
  Three traps in the port: (1) the module's generated `qmldir`/sources default to
  `<build>/<uri>/` and collide with the executable name in the build root (`ld: cannot
  open output file huruwave: Is a directory`) — set `OUTPUT_DIRECTORY <build>/qml/<uri>`,
  and keep the binary in the build root because the spec installs
  `%{_vpath_builddir}/huruwave`; (2) set `RESOURCE_PREFIX /qt/qml` explicitly — without
  it the module lands at `:/<uri>/` and `loadFromModule` fails with NO message at all
  (just an exit 1, from the empty `rootObjects()` check); (3) QML files living in `src/`
  need `set_source_files_properties(src/<f> PROPERTIES QT_RESOURCE_ALIAS <f>)` so they
  sit at the module root and Main.qml's relative `Loader { source: "AppleWeb.qml" }`
  keeps resolving.
- **Verify as an A/B, offscreen, on the live box:** run the binary with a scratch
  `XDG_CACHE_HOME` **and a scratch `XDG_RUNTIME_DIR`** — the latter so the test's mpv
  binds its own `huruwave-mpv.sock` instead of stealing the user's running player's -
  with `QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software`: the old build writes 7
  `.qmlc` units, the new one writes 0 and exits 124 (running to the timeout = the module
  loaded; exit 1 means the root object was empty). The packaged (`APPLE_WEB=ON`)
  configuration needs a container of the user's own image for `qt6-qtwebengine-devel`.

## Apple Music: previews only, and why installing a CDM changes nothing

The Apple provider is Apple's public **iTunes Search API**, and it plays only the
30-second `previewUrl` Apple publishes. A row with no preview is never offered as
playable — it opens its `music.apple.com` page externally and the panel says "preview ·
the full track opens in your browser", so a 0:30 timer is never mistaken for a broken
full track. Full-track streaming needs DRM: **Widevine** in the Chromium family on Linux
(FairPlay is Safari-only), so "the Widevine issue" is about the engine, not a library.

- **mpv cannot be the DRM engine, so a CDM install is not the fix.** mpv has no EME/CDM
  host, and a `libwidevinecdm.so` cannot be loaded by an app that does not implement the
  CDM host interface (the CDM's own `manifest.json` declares `x-cdm-host-versions:
  10,11`). What is missing is a DRM-capable **engine** — a project change, not a config
  change. Establish this before pricing anything, or the conversation becomes "which
  package do I install".
- **The CDM is per-user and can never ship — that is the whole redistribution boundary.**
  On these boxes the browser's own component updater has already delivered it
  (`~/.config/BraveSoftware/<variant>/WidevineCdm/<version>/_platform_specific/linux_x64/libwidevinecdm.so`),
  and there is no `widevine` package in Fedora or in the negativo17 multimedia repo, so
  the acquisition routes are the component updater or a Google Chrome install. The image
  may carry only the engine.
- **The engine options, cheapest first:**
  1. **Drive an installed browser as a hidden engine** — no image change: spawn
     Brave/Chromium with its own `--user-data-dir` and `--app=<track url>`, control it
     over CDP. It inherits the CDM and the login the browser already has; the cost is
     brittle UI automation plus a separate volume/queue.
  2. **Embed QtWebEngine for the Apple provider.** Qt 6 ships HTML5 DRM, finds the CDM in
     well-known locations or takes
     `QTWEBENGINE_CHROMIUM_FLAGS=--widevine-path=/path/libwidevinecdm.so`. Measured on
     F45: `qt6-qtwebengine` is **+304 MiB installed / 104 MiB download** (drags qtpdf,
     qtwebchannel, qtpositioning, minizip-ng-compat), so it is an image-size decision.
     Prefer Apple's MusicKit JS over scraping the web player. cava keeps working on
     either route — it reads the sink monitor, not the engine.
  3. **Fetch-and-decrypt to local files** (yt-dlp + a Widevine device blob) fits the mpv
     engine and is DRM circumvention — name it and decline to build it.
- **Do not try to prove DRM capability with a binary grep or a headless probe.**
  `grep -a -i widevine` over the browser binary returns 0 hits while that same browser's
  profile keeps component-updating the CDM (a stripped browser binary is evidence
  neither way), and headless EME probing yields nothing usable: `--headless=old` has no
  DRM pipeline, and `--headless=new --dump-dom` with the CDM seeded into a scratch
  profile never returned a result. The usable signals are the profile's
  `WidevineCdm/<version>/` tree and the user's own word that DRM playback works in their
  browser — take the latter as settled and stop probing.

## cava's own config: what persists, what the build allows

- **Fedora's cava is a PULSE-ONLY build** (`ldd /usr/bin/cava` has
  `libpulse-simple`/`libpulse` and no `libpipewire`); `method = pipewire` aborts with
  `Error loading config. cava was built without 'pipewire' input support`. Write
  `method = pulse`.
- **`method = pulse` + `source = auto` IS the default sink's monitor, not the mic**
  (`input/pulse.c`'s server-info callback rewrites the source to
  `default_sink_name + ".monitor"`), so a plain config is safe on these boxes — the
  old "cava's default input is the microphone" reading does not hold for 0.10.2. The
  mic risk is real only when a config pins `source` to the default *source* — which is
  why huruwave resolves the monitor itself.
- **cava has NO save.** The runtime keys are the whole story: `↑`/`↓` `sens *= 1.05` /
  `0.95`, `→`/`←` `bar_width ±1` (floor 1), `f`/`b` cycle the colour index 0-7 =
  black,red,green,yellow,blue,magenta,cyan,white, `c` re-reads only the colours, and `r`
  re-reads the whole config — i.e. `r`/`c` DISCARD every arrow-key tweak. Nothing is
  ever written back; the only write path in the binary is the default template when the
  config file is missing. So "save the running instance's settings" cannot be done by
  reading it: the values live in process memory and
  `yama/ptrace_scope = 1` refuses a non-child attach. Ask the user for the numbers
  (sens = 100 x 1.05^n, bar_width from 2, colour name) and write them explicitly.
- **`sensitivity` is an integer read into a double** (`iniparser_getint`) and applied as
  a plain display gain after PULSE's autosens normalisation, so a written value
  reproduces the screen exactly; `bars = 0` is auto (count = terminal columns /
  (bar_width + bar_spacing), forced even by the default stereo output).
- **Prove a config change without touching the user's cava:** fix an A/B control with a
  deliberately bad value and run both under a pty —
  `timeout 3 script -qec "cava -p $PWD/<file>" /dev/null` returns 124 when the config
  runs and 1 with `Error loading config. ...` when it does not, and the `TERM is not
  defined` chatter in the log is harmless. Never signal the running instance
  (`kill -USR1` = the `r` key) to "check" a file, and never tell the USER to press `r`
  to adopt a new file either: both re-read from disk and silently destroy whatever they
  had dialled in with the keys.
- **Do not build machinery for "save the running instance's settings".** A pty key-logger
  (relay stdin through `pty.fork()`, replay cava's byte-at-a-time key semantics,
  reconstruct sens/bar_width/colour) does work and is exact, but its verdict from the
  user was "a ridiculous way to edit a config file" and it was removed on request. For a
  handful of values, ask for them or edit the file by hand; offer tooling only when the
  capture genuinely has to be repeatable.
