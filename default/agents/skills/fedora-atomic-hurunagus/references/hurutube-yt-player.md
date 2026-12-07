# hurutube — the user's YouTube player (~/Work/hurutube)

A C++/Qt6 video player built the huruwave way (CMake, `bin/build`, `bin/test`,
own COPR spec, `pkgbuild/`): search through YouTube's inner API, channel/playlist
listings through yt-dlp, playback in **mpv's own window** over its IPC socket, and
Shorts blocked. Load this before touching it, or before building any other
player on this stack — every number and trap below was measured on workstation,
and several of them fail *silently*.

## Shorts are separable structurally — never filter by duration

YouTube's inner **WEB search** reply keeps Shorts in their own renderer:
`videoRenderer` for videos, **`shortsLockupViewModel`** for Shorts (title in
`overlayMetadata.primaryText`, id as `entityId` = `shorts-shelf-item-<11-char id>`,
URL `/shorts/<id>`).

- Measured, one query: **"cats being stupid" → 12 `videoRenderer` + 30 `shortsLockupViewModel`**;
  "kdenlive tutorial" → 17 videos, 0 Shorts. A duration filter (`duration <= 60`)
  would have thrown away real short videos and still missed the point.
- The block is therefore: read only `videoRenderer`, refuse `/shorts/` URLs by
  name, and browse a channel's **`/videos` tab** (Shorts live under `/shorts`).
- `lockupViewModel` also appears in search and is **not** a video: its
  `contentType` is `LOCKUP_CONTENT_TYPE_PLAYLIST` / `_COURSE`. Parsing it as a
  video would put playlists in a video list.
- `videoRenderer` fields that matter: `videoId`, `title.runs[0].text`,
  `lengthText.simpleText`, `ownerText.runs[0].text` +
  `navigationEndpoint.browseEndpoint.browseId` (channel id), `viewCountText`,
  `publishedTimeText`, and `badges` for a LIVE badge. Build thumbnails from the
  id (`i.ytimg.com/vi/<id>/mqdefault.jpg`) — the payload's own URLs are signed.

## The inner *browse* endpoint is useless anonymously — yt-dlp for lists

`POST /youtubei/v1/browse` with `browseId` (a channel or `VL<playlist id>`) and
the `videos`-tab params answers an anonymous WEB client with
`responseContext/header/alerts/trackingParams/topbar` and **no `contents` at
all** — no `videoRenderer`, no `gridVideoRenderer`, nothing to parse. Do not
debug the params: use `yt-dlp --flat-playlist --playlist-end <n> -J <url>`
(measured 8.7 s channel, 8.6 s playlist) and normalise its numeric
`duration`/`view_count` into the same row shape the search route produces.

## Pre-resolve, or Enter-to-picture costs ~18 s

Letting mpv resolve a URL itself took **17.5 s** to first frame (that is yt-dlp
extracting formats inside the playback path). The working fast path:

```python
# 1. in the background, on selection change (debounced):
yt-dlp -g -f 'bestvideo[height<=1080]+bestaudio/best[height<=1080]' <url>   # ~12 s, two URLs
# 2. hand mpv the two direct URLs
{"command": ["loadfile", video_url, "replace", -1, {"audio-file": audio_url}]}
```

Measured: **0.7–1.8 s** to first frame that way. Traps:

- **The per-file options object needs time values as STRINGS.**
  `{"start": 40}` is rejected with `invalid parameter` and **the whole loadfile
then does nothing** (idle-active stays true, no error in the log, no file
  loaded); `{"start": "40"}` works. Same for any time-valued option.
  A list (`["start=40"]`) is also rejected. `audio-file` and
  `force-media-title` take strings and work as-is.
- **`set_property audio-file` before `loadfile` attaches no audio at all** —
  measured `audio-out-params` empty while video played. It only works as part of
  the loadfile call.
- A pre-resolved googlevideo URL is IP- and time-bound: timestamp it, expire it
  (~90 min), and on `end-file reason=error` drop the cache entry and retry once
  through the plain YouTube URL.

## Codec lock (Haswell): ask for what the GPU can decode

`codec = auto|avc|vp9|av1` in `~/.config/hurutube/config.toml`, `V` cycles it for
 the session, `HURUTUBE_CODEC` is the env seam for verification runs (so a probe
never edits that read-only file). One expression builder (`src/codec.cpp`) feeds
both mpv's `--ytdl-format` and the app's own `yt-dlp -g -f` resolve, so the two
paths cannot disagree — note `resolveArguments()` already passed `-f
formatSelector()`, which is why fixing `formatSelector()` alone fixed both.

- **`auto` reads `vainfo`, never the CPU model or a PCI id.** Haswell/Broadwell
  decode H.264 only, so their `bestvideo` (AV1/VP9) silently decodes on the CPU —
  the failure that looks like the network. Iris Xe reports H264+VP9+AV1 → nothing
  to restrict. No driver answer → restrict nothing and say so.
  **Confirmed on the user's Haswell laptop: the footer reads `auto → H.264` and
  playback decodes in hardware** — the driver's profile list steering the choice,
  and the hardware path that results, both observed on the one machine an
  H.264-only GPU cannot be simulated for here.
- **Only VLD entrypoints count** (`VAEntrypointVLD`): Haswell advertises H.264 for
  encoding too, and "I can encode" is not "I can decode".
- **On the legacy `i965` driver, `auto` picks H.264 even if VP9 is advertised.**
  i965 serves pre-Skylake parts, and the VP9 it reports as VLD there is hybrid —
  part of the work stays on the CPU — so fully hardware H.264 is the better
  answer. The user confirmed this for a Devil's Canyon. It is driver-derived (what
  the driver calls itself in its version line), never a CPU-model table, and iHD
  is untouched. `describe()` distinguishes the two reasons: *partly accelerated*
  when the driver does advertise the newer codec, *decodes H.264 only* when it
  does not (the real Devil's Canyon advertises no VP9/AV1 at all — captured in
  `tests/fixtures/vainfo-devil-canyon.txt` via `ssh desktop vainfo`).
- **When two explanations are possible, check absence before partiality** in any
  message: an explicit AV1 preference on the haswell fixture was described as
  "partly accelerated" when the GPU has no AV1 whatsoever. The suite caught it.
- **Every expression ends in the unfiltered fallback** `bestvideo[height<=1080]+bestaudio/best[height<=1080]`;
  a preference must never make a video unplayable.
- Filters, measured on a real video: `auto`→itag 399 `av01.0.09M.08`, `vcodec~="^avc"`→299
  `avc1.64002A`, `vcodec~="^vp0?9"`→303, `vcodec~="^av0?1"`→399. Regex forms on
  purpose (`vp09.*` spellings exist). Confirmed end-to-end by mpv's `video-codec`
  (AV1 / H.264 / VP9) with `HURUTUBE_VO=null`.
- Fixtures: `tests/fixtures/vainfo-iris-xe.txt` is a REAL capture; `vainfo-haswell.txt`
  is reconstructed (no Haswell box here) and says so in its header.
- **Changing it restarts the engine, so the video reloads** — the preference is a
  command-line option, not a runtime property. Drop the resolve cache with it: those
  direct URLs were chosen under the OLD selector, so reusing one plays exactly the
  codec the user just moved away from.
- **Apply it BEFORE `start()`**, as `main()` does for the cookie source and the codec
  alike: both setters restart a *running* engine, so applying either after `start()`
  kills the engine the app had just launched.
- **Terminate → wait → KILL on timeout.** `startEngine()` refuses to start a second
  process, so a wait that times out leaves the app with NO engine at all (measured: a
  socket refusing connections while an mpv process still existed). A process that
  outlives SIGTERM is killed, not waited on.

### Probing the app without touching the user's state

Set `XDG_RUNTIME_DIR` to a private dir (0700) so the mpv socket is not the real
app's — otherwise `stopStaleEngines()` kills the user's running engine and the
probe talks to the wrong mpv. History uses `GenericStateLocation`, so
`XDG_STATE_HOME` isolates it; `Config::path()` uses `QDir::homePath()`, so `HOME`
is what isolates the config. `HURUTUBE_VO=null` keeps it windowless and silent
(`hwdec-current` then reads "no" by design — that seam is for codec checks, not
for hardware claims, which need a real render path).

**Do not read a moving `history.json` mtime as your own contamination:** the user
may be using the app at the same time. Check for your own video id instead.

## The wordmark assets (help screen + READMEs)

Two shapes per app, from the same keyed art, and they are not interchangeable:

- `<name>-readme.png` — the art on the theme's own background (`#1a1b27`) as an
  opaque card. A transparent mid-green wordmark **washes out on GitHub's light
  theme**, so the README gets the card.
- `<name>-help.png` — transparent, for the app's help overlay, which is already
  themed dark.

Downscale with LANCZOS, not NEAREST: the sources are JPEG renders of pixel art
(no clean pixel grid — the run-length GCD collapses to 1), so nearest-neighbour
sampling gives uneven strokes.

In the repo: `assets/<name>-wordmark.png` (the card, referenced from the README as
`![name](assets/<name>-wordmark.png)` directly under the H1) and, when the app
itself shows it, `src/images/<name>-wordmark.png` wired into the QML module:

```cmake
set(hurutube_qml_assets src/images/hurutube-wordmark.png)
set_source_files_properties(${hurutube_qml_assets} PROPERTIES QT_RESOURCE_ALIAS images/hurutube-wordmark.png)
qt_add_qml_module(... QML_FILES ${hurutube_qml_sources} RESOURCES ${hurutube_qml_assets})
```

Checked without a GUI: the alias string **and** the PNG magic are findable in the
built binary, and its size grows by about the PNG's size. A wrong alias shows up at
runtime as `Cannot open: qrc:/qt/qml/hurutube/images/...` in the app's journal — so
if the image is missing on screen, read the journal rather than guessing.

## Verifying a release: two ways a check can lie

Both of these produced a confident green that meant nothing:

- **`dnf5 install` does not upgrade.** The image already ships hurutube, so
  installing it from COPR is a no-op and the container runs the OLD package while
  the check prints its status happily. Use `dnf5 -y upgrade hurutube`, and
  **assert the version** (`rpm -q --qf '%{version}'`) instead of printing it for
  the operator to eyeball.
- **`cmd | sed ...; echo $?` reports SED's exit code, not the command's.** That is
  how `hurutube --status` looked like exit 0 for two releases. Capture into a file
  or variable first, then read `$?`.
- `hurutube --status` exits **1 when there is no render node** (`/dev/dri/renderD*`)
  -- so 1 is the CORRECT answer inside a container and on any machine without
  hardware decode, and 0 on a desktop with a GPU. It is a real answer about the
  machine, not a failure, and it must not be "fixed" into always-0.
- **Prove the FEATURE shipped, not just the NEVRA.** Inside a container of the image,
  `hurutube --status` now prints a `codec:` line, and `HURUTUBE_CODEC=avc <bin> --status`
  exercises the branch with no GPU present — that is what shows the new code reached the
  RPM. `strings | grep 'codec: %1'` finds nothing (a `qsTr` string is UTF-16 in the
  binary, so grep the UTF-16LE bytes), while the symbols (`codecChanged`, `cycleCodec`,
  `codecSummary`) are plain and are the cheaper signal.

## Load time: the measured ladder, and the duplicate-extraction bug

Measured on workstation (`yt-dlp 2026.11.23`, mpv 0.41, Iris Xe):

| case | time |
| --- | --- |
| pre-resolved → first frame (the app's fast path) | **1.05 s** |
| one cold resolve, alone | **7–13 s** (range over 11 runs: 7.0–31.3 s) |
| mpv's own cold resolve, alone | 13.4 s |
| **our resolve while mpv also extracts the same video** | **23.5 s** (3.4× its solo time) |
| three resolves at once | **73 s each** (≈9× solo) |

**Where a cold resolve's seconds go** (`yt-dlp -v` with elapsed timestamps): ~1 s
overhead, **~6 s of network** (watch page, then the 2–3 MB player JS + the
tv/visionos player API JSON), ~1 s solving the JS challenge with `node`, ~2 s
formats. Network-bound: the only way under it is not resolving on the critical
path.

**The bug this exposes (FIXED, in `main` after 0.1.5):** `play()` used the cache when
fresh (≤90 min → 1.05 s), but with no cache it handed mpv the *plain YouTube URL* —
while our own background resolve for that same row was often still in flight. Two
full extractions of one video, each fetching the same megabytes, throttling each
other. What was done: (1) **never two extractions** — on play, if a resolve is in
flight for that URL wait for it, else start ours; mpv's own path only as a
fallback, and only after killing ours (`fallBackToMpv()`); (2) `presolveSoon()`
resolves the current row plus the next two, one at a time, never in parallel and
never preempting a play's resolve; (3) the cache is now persisted
(`~/.local/state/hurutube/resolves.json`, `Resolves` in `src/resolves.{h,cpp}`,
90-min TTL, capped, atomic writes, dropped when the codec preference changes);
(4) the footer says "resolving…".

Verified app-level, isolated (`XDG_RUNTIME_DIR` + `XDG_STATE_HOME` of its own,
offscreen, `vo/ao=null`), measuring who extracts — our resolve runs `yt-dlp -g`,
mpv's runs `-J`:

| | first video track | peak yt-dlp at once | who extracted |
| --- | --- | --- | --- |
| packaged 0.1.5 (before), cold | **60.9 s** | **3** | ours ×2 AND mpv's |
| new build, cold | 8.8 s | 1 | ours |
| new build, warm (cache survived the process) | **1.1 s** | **0** | nobody — direct URL |

Probe: `scratch/loadprobe.sh <label> <binary> <url> <keep-state> <wipe>` — and note
its own trap: wiping the state dir at the START of every run makes a "warm" run
impossible, which silently turned the persistence test into a second cold run. The
fifth argument exists so `WIPE=no` can carry state between runs.

**Dead ends, do not re-investigate:**

- `--js-runtimes node` makes no difference — yt-dlp auto-detects node
  (`JS Challenge Providers: bun (unavailable), deno (unavailable), node, …`). A
  sequential A-then-B test made it look like a 40% win; the **interleaved** test
  (same video back to back) showed 7.97 vs 11.89 s and 13.14 vs 11.34 s — noise.
  Any timing claim about resolves needs interleaving.
- Other player clients (`tv`, `ios`, `web_safari`, `web`) exit 1 without PO
  tokens; only the default (tv + visionos) and `mweb` work.
- There is no useful warm cache inside yt-dlp: the same video took 12.2 s then
  19.1 s.
- Scrolling cannot pile up resolves: `presolve()` goes through `Restart::process`,
  which kills the in-flight one. That part is sound — do not "fix" it.
- `-q` suppresses `-g` output, so a `wc -l` on the result reads 0 and a *measurement*
  built on it is empty. Use `--no-warnings -g` (no `-q`) when capturing URLs.

## Embedding the video in our own window: X11-only shortcut, ~2–3 days done properly

**DECISION (2026-11, with the user): keep the separate mpv window.** He likes it,
and the costs below are real. Revisit only when the complaint becomes concrete —
"I want my controls drawn over the video" — since overlays are the one thing the
separate window can never do.

**The door is `mpvqt`, not Haruna** (investigated from KDE/haruna's CMakeLists and
KDE/mpvqt's README + source list):

- `mpvqt` is KDE's libmpv wrapper, **LGPL-2.1+ and packaged in Fedora 45**
  (`mpvqt 1.1.1-3`, `mpvqt-devel`) — so no COPR bootstrap problem, and dynamic
  linking from MIT hurutube is fine. It provides `MpvAbstractItem` (QQuickItem +
  the render API), `MpvController` (get/set/**observe** → signals, which maps onto
  our existing observation plumbing) and `MpvRenderer`. Its README expects you to
  subclass `MpvAbstractItem` yourself (~20–100 lines for our `MpvItem`).
- **Haruna itself is not reusable**: 10 KF6 frameworks all REQUIRED (Kirigami, KIO,
  KConfig, I18n, IconThemes, WindowSystem, Crash…), plus FFmpeg, KDSingleApplication
  and Qt Core5Compat; its *look* is Kirigami QML and is separable from the embedding.
  Its application C++ must not be lifted into MIT hurutube without checking its
  `REUSE.toml` — and is not needed, since mpvqt is the piece that matters.
- **Retire the VA-API risk before committing**: mpv's render API + `hwdec=vaapi` on
  i965/Haswell under Wayland is the one thing to prototype (~half a day on the
  laptop) and prove via `hwdec-current`, not assume from Haruna/PlasmaTube shipping
  it elsewhere.
- Then the work is: rewrite `player.cpp` from QProcess+JSON IPC to `MpvController`
  (the `Q_PROPERTY` surface can stay identical, so the QML barely changes, with the
  video becoming an item), inherit fullscreen/mouse-on-video/OSD duties that mpv's
  window does today, and add `BuildRequires: mpvqt-devel` + `Requires: mpvqt`.
- **What is lost**: crash isolation (a GL/driver bug takes the UI process down,
  where a wedged external mpv cannot).

mpv's window is deliberately a separate toplevel (no new build deps, VA-API free).
Asked to put the video *inside* the app window, the honest answer:

- **There is no cheap embed on Wayland.** `--wid` foreign-window embedding needs X11
  window ids; Wayland has none across clients, and running the app under XWayland
  (`QT_QPA_PLATFORM=xcb`) to get them degrades everything else. So the real path is
  **libmpv's render API** — `mpv_render_context_create/render/update/set_update_callback`
  into a Qt Quick item (Qt 6.11 → `QQuickRhiItem`; force Qt's RHI to OpenGL, since
  mpv's render API is GL) with `mpv_create` + `mpv_observe_property` replacing the
  process and its JSON IPC.
- That is a rewrite of `src/player.cpp` (703 lines: process, socket, IPC parsing,
  observation, engine lifecycle). Keep the Q_PROPERTY/Q_INVOKABLE surface identical
  and the QML side needs only a new video item.
- Effort against this codebase: prototype 0.5–1 day (GL/EGL on Wayland is where it
  fights: black frames, colour matrix, tearing), integration 1–1.5 days (seek,
  resume, pre-resolve cache, fullscreen, audio-only, error paths), packaging and
  verification 0.5 day (`BuildRequires: mpv-devel`, present in F45; local builds then
  need a container, since this host has no mpv headers and rpms are never layered —
  add a `bin/build-container`).
- **Costs to weigh before doing it**: crash isolation is LOST (a GL/driver bug takes
  the UI process down, where a wedged mpv process cannot today), and mpv's own CLI
  semantics stop applying the same way (`--vo=gpu-next` and friends give way to the
  render API). `hwdec=vaapi` still works with the GL render API, but verify it rather
  than assume.
- Cheap alternative (~1 hour) when the complaint is window wrangling rather than "one
  window": leave mpv a toplevel but make it borderless and positioned/sized relative
  to the app with a Hyprland rule driven via `hyprctl`. It cannot clip inside our
  frame, and our UI cannot overlay the video.

## Subscriptions: the list and the feed both come from yt-dlp + the cookie ladder

Measured on workstation (726 real subscriptions):

- **The channel list needs NO Takeout export**: `yt-dlp --flat-playlist
  --cookies-from-browser <src> https://www.youtube.com/feed/channels` returned all
  **726 channels in 6 s** (`%(channel_id)s` + `%(channel)s`), alphabetically. A
  Takeout `subscriptions.csv` remains the only portable seed for a machine with no
  browser session at all.
- **Two ways to get "what's new", and they differ on exactly the thing this app
  cares about**:
  | source | cost | Shorts |
  |---|---|---|
  | `/feed/subscriptions` via yt-dlp + cookies | one call, ~6 s, 300 entries, real durations | **0 `/shorts/` URLs seen in 300 entries** — so nothing to refuse structurally; 11 entries were ≤3 min and indistinguishable from Shorts without resolving each |
  | per-channel RSS `feeds/videos.xml?channel_id=` | 0.33 s each, 726 channels ≈ **29 s at 10 parallel** (≈14 s at 20), 15 latest each | **Shorts ARE labelled** — RSS carries `/shorts/` URLs, so the existing refusal rule applies |
- So the RSS route is the one that keeps "Shorts are refused structurally" true; the
  feed route is faster but can only guess by duration. Merge RSS entries by
  `<published>` across channels and cap the view (726 channels × 15 is ~11k rows).

**Probe HTTP timings with `curl`, never this environment's python `urllib`.** The
same 12 RSS URLs: curl 0.28 s/request (0.55 s wall at `xargs -P 10`), python
`urllib` **8–20 s each**, and one 40-channel thread-pool run averaged 55 s per
request — which nearly killed the design on a false measurement. curl is the
truthful client here.

## The keyboard is split across two windows, and mpv's bindings win while watching

A QML `Shortcut` only fires when the APP's window has focus, so while a video is
up (mpv's window focused) every key goes to mpv's own input system: space already
pauses there, and the arrows use mpv's built-in ±5 s. So:

- **`--left`/`--right` do not exist** (mpv 0.41: `option not found`). Align the
  windows over IPC instead: send `keybind LEFT "seek -10"` / `keybind RIGHT
  "seek 10"` on every socket connect (so an engine restart re-applies it).
- **`keybind` REPLACES a built-in default, it does not join it** — measured with
  `keypress` against a throwaway engine: one press moved 10.3 s, not 15.
- **`get_property input-bindings` is NOT the proof**: it keeps listing the
  shadowed built-in (`LEFT -> ['seek -5', 'seek -10']`) in both cases. Prove a
  binding by pressing it: `{"command": ["keypress", "LEFT"]}` over IPC, then read
  `time-pos` before/after (park at a known position with `seek 60 absolute` first).
  A throwaway engine needs `--ao=null` — with `--no-audio` an audio-only file has
  nothing to play and mpv exits 2 with no socket at all.
- A `Shortcut` bound only to a toggle is a trap: space did nothing until a video
  was loaded, which is why Return felt like the play key. Make it context
  sensitive — `player.playing` really means "the engine has a file" (it tracks
  `idle-active`, so it stays true while paused), so it is the right test for
  "play the highlighted row" versus "toggle pause".

## A helper process that will not die drops the request silently

`QProcess::start()` on a process that still reads `Running` does **nothing**: it
warns (`QProcess::start: Process is already running` — six times in one real
session, and Qt never names the process) and returns, so the resolve or listing is
silently lost. For this app that means playback falls back to mpv's own extraction
(~18 s instead of under 2), or a channel listing that never arrives.

The old `kill(); waitForFinished(500); start();` pattern reproduced CLEAN here —
even killing a resolve 2 ms after starting it — so the trigger is not reproducible
from outside the app, and a state check alone is not a fix. What works
(`src/restartprocess.h`): SIGTERM, then SIGKILL, then wait, then when the process
**still** reads `Running`, DEFER the start through `finished` +
`Qt::SingleShotConnection` so the request outlives its predecessor — and warn with
the caller's name so the next occurrence identifies itself in the journal. Sites
that need their output synchronously (the engine start, the theme's `hyprctl`
poll) cannot defer: they warn by name instead, and the poll must wait for its kill
to be reaped, otherwise the process is left behind and the guard makes every later
poll skip silently.

## mpv flags that fail silently

- **`--watch-later=no` does not exist.** mpv exits 1 without even creating the
  IPC socket (`--watch-later-dir`, `--watch-later-options` exist; there is no
  plain flag). `--save-position-on-quit=no` is what actually keeps mpv's resume
  database out of the way.
- `--no-terminal --really-quiet` hides a parse error like that completely — the
  app saw "no engine" with no message anywhere. **Capture the engine's stderr and
  report it when it exits with something to say.**
- Command-line options beat `~/.config/mpv/mpv.conf` (loaded first), so state
  `--vo=gpu-next` and `--hwdec=vaapi` explicitly: a user whose mpv.conf sets
  `vo=sixel` for a TUI player would otherwise get no window at all. (The user had
  no mpv.conf; mpv's `--vo=help` lists what is available.)
- **AV1 is fine on this hardware** — Iris Xe reports
  `VAProfileAV1Profile0 : VAEntrypointVLD`, and mpv decoded an AV1 1080p60 stream
  with `hwdec-current: vaapi`, `video-params.pixelformat: vaapi`. omayt's AV1
  exclusion is unnecessary here; the app can leave the codec up to mpv and simply
  report what it really used. `video-format` stays readable ("av1") while
  `video-params` reports the pixel format as "vaapi": read the codec from
  `video-format`, not from `video-params.codec` (which does not exist).

## Do not orphan the engine — and never touch the user's own mpv

**SIGTERM/SIGKILL never run Qt destructors**, so the engine outlives the app and
keeps holding the IPC socket path; the next start then talks to a process nobody
drives, which presents as "the app does nothing, with no error". Measured: two
orphaned `mpv` processes after a few test runs. Two fixes, both in the app:

1. `std::signal(SIGTERM/SIGINT, quit)` so the event loop exits and the
destructor stops the engine.
2. A startup sweep for leftovers, **scoped to this app's socket path and to a
process whose argv[0] basename is `mpv`**. The user's own long-lived mpv
   (`huruwave`'s engine, `/run/user/1000/huruwave-mpv.sock`, seen alive for
   days) must never be caught: match on the socket path, never on `pkill -x mpv`.

With video this matters more than in an audio player: closing mpv's window is the
normal way to stop watching, so an engine exit with nothing on stderr is treated
as "end of playback" (save the position, start a fresh idle engine) rather than
as an error.

## QML traps that produced real defects

- **`visible: false` still occupies layout space.** A hidden empty-state `Text`
as a `ColumnLayout` child squeezed the status line at a small tile size. Put
  mutually exclusive content in one `Item` (overlay) or give the row
  `Layout.preferredHeight: visible ? … : 0`.
- **`Shortcut.autoRepeat` defaults to TRUE.** One long `Enter` counted as
  "watched 2 times" and a held Space would flap pause. Set
  `autoRepeat: false` on every toggle/action shortcut; leave it on for seek keys,
  where repeats are what scrubbing means.
- **After a search, move focus to the list** (`list.forceActiveFocus()`), or the
  next Enter goes back into the `TextField` and searches again — and the list's
  Enter shortcut is disabled while the field has focus, so Enter appears to do
  nothing.
- A Material `TextField` stretched to the full height of its row clips its
  floating placeholder label off the top: give it an explicit height (~46).
- Don't fight the compositor over window size: this app opens **tiled** at
  ~941×498 on the user's layout regardless of `minimumHeight`, so the layout has
to work there (`minimumHeight: 380`), not only at the designed 1120×760.

## Paths

`QStandardPaths::StateLocation` **inserts the organization name**
(`~/.local/state/hurunagus/hurutube/history.json`). For a flat, predictable
namespace use `GenericStateLocation + "/<app>/…"`. Config stays
`~/.config/hurutube/config.toml` (a hand-rolled reader, like huruwave's: the file
holds cookie settings, so nothing in the app ever writes it).

## Headless paths must NOT construct a QGuiApplication

**A Qt GUI app aborts (core dump) before `main()` can print anything when there is
no display**, and that hits the *headless* commands too, because the usual
`QGuiApplication app(argc, argv);` is constructed unconditionally. Measured: the
packaged `hurutube --status` died inside a container (`Aborted (core dumped)`)
while working perfectly in a terminal on the desktop — because a terminal there
still has a session, which is exactly what hid it. Every headless smoke test run
inside the user's live session passes and proves nothing.

- Choose the class from the arguments, before constructing anything:
  `--status`, `--history`, `--no-window`, `--help`, `--version` → `QCoreApplication`;
  otherwise `QGuiApplication` (hold it in a `std::unique_ptr<QCoreApplication>`).
- Guard the GUI-only calls with `qobject_cast<QGuiApplication *>(&app)`:
  `setApplicationDisplayName`, `setDesktopFileName`, `QIcon::fromTheme`.
- Verify with **`env -i <binary> --status`** (no display, no session), and again on
the *packaged* build inside a container of the image. That container run is what
found this bug, after local tests and CI were both green.
- A flag that only works in combination is a trap: `--history` originally did
nothing unless `--no-window` was also passed. It now prints and exits on its own.
- In a container `--status` legitimately reports `render: (none)` and
  `vaapi-vld: (none found)`: no `/dev/dri` there. That is the tool reporting the
  machine it is on, not a regression.

## Cookies: a fallback, never the default — and never blamed for a yt-dlp version bug

Two facts under this policy measured differently once the tool was current, and
both are properties of the TOOL, not of the session:

| yt-dlp | no cookies | Brave session | Firefox session |
|---|---|---|---|
| a distro rpm a month behind | 37 | **0** | **0** |
| the current upstream release | 38 | 38 | 23 |

A signed-in cookie source returning ZERO formats — storyboards only, across every
`player_client` — is an **old-yt-dlp symptom**: that build fails the n-challenge
(`TypeError: a.addOnDisposeCallback is not a function` inside
`player_ias.vflset`) and presenting a session is what exposes it. Same cookies,
same video, current binary: 38 formats. So before designing around "cookies break
playback", run the version × cookie-source matrix and check `&n=` in the
`yt-dlp -g` output: the lever is the binary (see the *n-challenge* section of the
`cliamp-ytmusic` skill), not the cookie source or the EJS solver package.

A browser sweep that only globs `~/.mozilla/firefox` and Chromium-shaped paths
will also report "no Firefox profile" and be wrong: this box has the **flatpak**
one at `~/.var/app/org.mozilla.firefox/config/mozilla/firefox/<hash>.default-release`,
holding a real session (6 session cookies), and that is the rung the ladder
resolves here. The policy does NOT stand on "anonymous always first" — that flipped. The resolves are now **cookies-FIRST when a cookie source exists, anonymous as the one retry** (`startResolve(url, hasCookieSource())`, and the failure path retries anonymous): cookies defeat YouTube's throttle of anonymous streams, which is the real intermittent "won't play" (below), so the signed session is used on the first attempt and anonymous only steps in if the signed resolve comes back empty (the old-yt-dlp 0-format case). The measured FORMAT-count facts above (anonymous offering the most formats) stay true but are now the reason for the *retry*, not the default ordering. The rest stands:

- **Resolve WITH cookies first when a source exists; anonymous is the one retry.**
  Cookies on the first attempt defeat the anonymous-stream throttle (the
  intermittent "won't play"); anonymous steps in only if the signed resolve
  returns nothing (old-yt-dlp 0-format case) — offered the most formats when
  the tool was current, needs no keyring, and is immune to whatever the
  signed-in clients require next. The ladder's explicit `cookies_file`/
  `cookies_from` configs still let a user force either path.
- **mpv's own yt-dlp call must carry no cookies**: it is the last resort (the app
  hands mpv a direct URL when its resolve worked), and a fallback that cannot play
  is worse than an anonymous one that can.
- Report which attempt worked, from what happened, not from the config: the footer
  gets "needed cookies" only when the cookie retry succeeded.
- Config ladder (huruwave's, with two rungs added): explicit `cookies_file` →
  explicit `cookies_from` → `~/.cache/hurutube/cookies.txt` **only if it carries a
  session** → Firefox → that file even session-less → huruwave's then cliamp's
  `cookies_from`. `#HttpOnly_` rows ARE cookies: skipping every `#` line reads a
  signed-in export as empty.
- With nothing found the ladder leaves the app anonymous, which is a working state
  and not a failure: the status line says which source it is, and there is no
  reason to hand-edit a config just to match what a browser already offers.

### Signing in is not an upgrade — measured on five videos

The hypothesis worth testing ("being signed in, i.e. Premium, gets me higher
quality and less waiting") does not survive contact with the tool. Anonymous →
signed in, same videos: formats 172→103, 187→111, 125→77, 61→42, 47→30, and the
best *known* bitrate at the top resolution falls **every single time** — 2160p
27987→17174 kbps; 1080p 4534→816, 2817→711, 2648→392, 888→430.

- **The "Premium" stream is not cookie-gated.** On a video that has one, the app's
  own selector picks `616+251` anonymously: 1920x1080, 4534 kbps,
  `format_note='Premium'` — and that format is ABSENT from the signed-in set of the
  same video. A Premium account already gets its enhanced bitrate on the anonymous
  path, and *loses* it by signing in.
- **Throughput is equal on the same stream**: 11.5–13.0 MB/s anonymous against
  13.2–13.4 MB/s signed in (format id 399, 76.4 MB, 3 interleaved rounds).
- **Signing in is SLOWER to start**: the same `yt-dlp -g` resolve took
  10.0/12.3/12.4 s anonymous versus 16.1/14.8/14.7 s with a browser source —
  reading the browser's cookie DB is real work.
- **There are no ads to remove either way**: yt-dlp playback never invokes
  YouTube's player, so Premium's ad-removal cannot matter here. Never sell sign-in
  on it.

Two measurement rules this cost, both of which produced wrong numbers first:
- **Measure throughput with `--load-info-json`** (extraction out of the timing)
  **and always compare the SAME format id.** Two different ids produced a fake
  "10–13 MB/s signed in vs 2–4 MB/s anonymous" that was pure format variance.
- **Chromium-family cookies need `secretstorage` in whatever runs yt-dlp.** The
  Fedora rpm has it; the standalone zipimport binary does NOT — it fails with
  `ERROR: secretstorage not available` plus `failed to decrypt cookie (AES-CBC)`.
  Firefox needs no keyring at all, which is the other reason the ladder prefers it.

## "Sometimes it won't play": a fresh resolve can come back THROTTLED, not stale

A "won't play this video" that is intermittent, on a non-age-gated video, is its
own failure class and it is NOT the stale-cache path (which is covered by the
90-min TTL + `end-file reason=error` retry). Reproduce it quickly off the real
stack: read the `video`/`audio` URLs straight from
`~/.local/state/hurutube/resolves.json` and hand them to mpv directly with the
app's exact engine flags (`--hwdec=vaapi --audio-file="$A" "$V"`); the app runs
`--no-terminal --really-quiet`, so the engine stderr it swallows is exactly the
diagnosis. The discard signal is a web search also failing — versus a stream that
ISP/CDN throttles to some clients.

**The tell: it plays a few seconds, then the stream cuts at ONE fixed byte offset
and reconnects into the same dead spot forever** (`[ffmpeg] https: Stream ends
prematurely at 1622016, should be 39591479 / Will reconnect … Input/output
error`). That fixed-offset cut is YouTube throttling the anonymous stream, not
a bad cache entry.

- **A Range GET pulls the file fine while a plain GET (what mpv sends) is
trotted to nothing.** Probe fewer bytes with `curl -r 0-4000000` (server returns
`206`, correct `Content-Range`, full byte count) and then a plain GET: if the
Range succeeds and the plain GET stalls around 1–2 MB, it is a throttle, not a
dead node. This single A/B separates "server dead" from "server throttling
anonymous" without guessing.
- **The picture window opens and the audio dies**: the truncation usually hits
the separate `audio-file` stream first (its `clen=` in the error/duration is the
smaller number), which is why a video "plays then fails".
- **The app's old cookie retry could never catch this** — it fired only when the
  resolve FAILED (non-zero exit / no stdout / empty line), and `yt-dlp -g`
  *succeeded* and returned a throttled URL which got cached and handed to mpv. The
  fix that landed (0.1.7) is **cookies-first resolve**: the first attempt uses the
  session when one exists, so the throttled anonymous URL is never what mpv gets;
  anonymous becomes the one retry. If you still see a fixed-offset cut, re-check
  that a cookie source actually resolved (`hurutube --status`) and wasn't
  `no cookies — anonymous search only`.
- It is intermittent by nature — the same video can get a full node one resolve
and a throttled one the next — so "it works now" after a restart is consistent
with the diagnosis, not evidence against it.

### The engine's stderr accumulator can ORPHAN it on a later normal close

the next `else if` block: `m_engineError` is set on ANY stderr byte at ANY point of
the session and cleared only at the next `handleEngineExit`. So one stray warning
line (a VA-API/avcodec/vo note printed during an earlier load, routine even with
`--really-quiet`) is still set when the user later closes the video window — and
that normal close is then misread as a fault: `setError(...)` and the engine is
left down with no restart, so every subsequent `loadfile` writes to a dead socket
until the app is relaunched. **FIXED (0.1.7): judge the exit by the EXIT CODE, not
by stderr.** `handleEngineExit` treats `status == NormalExit && code == 0` as a
clean close (window-close / our `quit`) and restarts the idle engine; only a
non-zero or `CrashExit` is a fault reported and left down (no restart loop).
stderr stays, but as the *reason text*, never the verdict — with `exit code N` as
the fallback when mpv said nothing. Symptom that pointed here: "nothing plays, no
window at all, until I restart the app."

## Testing playback without disturbing a running app (and without lying to yourself)

- **Isolate three ways**: `HOME=<scratch>/.config`-bearing temp home (its own
  config), `XDG_RUNTIME_DIR=<scratch>/run` (its own engine socket — the
  stale-engine sweep is scoped to the socket path, so a probe cannot kill the
  user's engine), `HURUTUBE_AO=null HURUTUBE_VO=null` (no sound, no window) plus
  `QT_QPA_PLATFORM=offscreen`. Verified: the user's live mpv was untouched.
- **Count only the `data` field of an mpv IPC reply.** An unavailable property
  replies with an `error` *string*, so `msg.get("data", msg.get("error"))` turns
  "property unavailable" into a value and a failed load reads as a green verdict
  (this produced a false pass before it was fixed). Success = numeric `duration`.
- A cold resolve is ~17 s, so ONE early sample proves nothing: poll until
  `duration > 0`.

## Proving it works (the recipe that answered every question here)

```bash
eval "$(bash scripts/wayland-env.sh)"
HURUTUBE_AO=null ./build/hurutube "<query>"      # audio seam: silent, user is away
```

- **Keys**: `wtype -k Return` / `wtype -k a`. The app focuses the list once its
  startup search lands, so **one** Enter plays row 0 — send two and you will
  conclude something false about the search path.
- **Engine is the authority**: `hwdec-current == "vaapi"` plus
  `video-params.pixelformat == "vaapi"` plus `time-pos` ADVANCING proves hardware
  decode; `audio-out-params` proves the audio output is live even under
  `--ao=null`. `scripts/mpv-ipc-probe.py --socket /run/user/1000/hurutube-mpv.sock`
  exits 0 only when audio is flowing. The two tiny helpers worth keeping in
  scratch: a property reader and a "wait until property > N since t0" timer.
- **The app's own status line is a diagnosis**: `mpv: invalid parameter` in the
  footer is what identified the `start`-as-number bug, with nothing in any log.
  `grim -g "$(scripts/window-rect.py hurutube)"` + vision reads it.
- **`hyprctl keyword` does not work on this Hyprland** ("can't work with
  non-legacy parsers. Use eval."), and `hl.dsp.window.resize({w,h})` is not the
  signature (it wants positions or `keep_aspect_ratio`). Don't spend turns there:
  resize nothing, and verify the layout at the tile size the compositor gives.

## Packaging deltas vs huruwave

No QtWebEngine, no Widevine, no cava, and **no `mpv-libs-devel`** (mpv is a
separate process, never linked). BuildRequires are `cmake`, `gcc-c++`, `make`,
`desktop-file-utils`, `qt6-qtbase-devel`, `qt6-qtdeclarative-devel`; Requires are
`mpv`, `yt-dlp`, `qt6-qtbase`, `qt6-qtdeclarative`, `qt6-qtwayland`. The tests read
**real captured payloads** from `tests/fixtures/` (one search, one Shorts-heavy
search, one yt-dlp channel listing) via `HURUTUBE_FIXTURE_DIR`, so the parsers are
checked against what the services really send — including the test that extracts
every Shorts id from the payload and asserts none of them became a row.
