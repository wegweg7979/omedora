# Apple Music DRM in huruwave (Widevine, and why mpv cannot have it)

huruwave's Apple Music provider searches Apple's public catalog API and plays the
**30-second preview** (`previewUrl`, a plain AAC file mpv decodes). The **full
track** is DRM-protected, and that is an ENGINE problem, not a missing library:

- **mpv has no EME/CDM host at all** (no `drm`/`widevine` feature in its build). A
  Widevine CDM is not a codec ffmpeg can open — it is a module that needs a host
  application implementing CDM host interface v10/v11, which is why the only
  practical hosts are Chromium and QtWebEngine. So "install Widevine on the
  system" changes nothing for an mpv-based player; the fix is architectural.
- **Chromium/QtWebEngine does support it**: `QTWEBENGINE_CHROMIUM_FLAGS` with
  `--widevine-path=<abs path to libwidevinecdm.so>`. QtWebEngine never ships the
  CDM, and that is the whole reason it cannot be distributed.

## Where a CDM may legitimately come from (per user, never shipped)

Every Chromium-family browser fetches the CDM into its OWN profile through
Google's component updater — that per-user acquisition is the sanctioned path.
Measured on workstation: `~/.config/BraveSoftware/Brave-Origin/WidevineCdm/4.10.3112.0/
_platform_specific/linux_x64/libwidevinecdm.so` (21 MB, ELF, BuildID
`43a14f80…`), with `latest-component-updated-widevine-cdm` naming the live version.
The flatpak Chromium had the same build under
`~/.var/app/org.chromium.Chromium/config/chromium/WidevineCdm/`. Nothing to
install: on that box Apple Music already played in the browser.

**There is no `widevine` package anywhere useful** — `dnf5 repoquery 'widevine*'`
is empty in Fedora 45 and in negativo17's multimedia repo. Do not promise one; the
routes are a browser's own download, a Google Chrome RPM, or a tarball from
somewhere else, handed to the app by path.

## The shape huruwave uses (`src/widevine.*`, `src/AppleWeb.qml`, `src/main.cpp`)

- **A pure-QtCore finder** (`Widevine::find`) so it is unit-testable and links
  into the core lib: `$HURUWAVE_WIDEVINE` first (explicit wins outright), else the
  known browser profile roots, one level deep (Brave variants nest:
  `BraveSoftware/Brave-Origin/WidevineCdm`), and inside each, the **highest version
  directory that actually holds the module**. Rank versions with `QVersionNumber`:
  a name sort puts `4.10.970.0` after `4.10.3112.0`. A version dir whose module is
  missing (half-finished update) must not count.
- **The flag must be set before `QGuiApplication` exists**, i.e. before the command
  line is parsed, because QtWebEngine reads it at `QtWebEngineQuick::initialize()`.
  So discovery runs at the very top of `main()` and the result is reused by
  `--widevine-status`. `QCoreApplication::setAttribute(Qt::AA_ShareOpenGLContexts)`
  and `QtWebEngineQuick::initialize()` both precede the app object. Append to a
  user-set `QTWEBENGINE_CHROMIUM_FLAGS` rather than overwriting it.
- **QML only opens the surface when C++ says it can** (context property
  `appleWebAvailable` = built with WebEngine AND a CDM was found), so a build with
  neither keeps the external-browser path instead of showing a page that cannot
  play. The surface is a `Loader` created on open and destroyed on close (closing
  stops its audio), with a **persistent named profile** (`storageName:
  "huruwave-apple"`) so the sign-in survives. `httpUserAgent` is a Chrome string —
  but **match the spoof to the engine**: the first version claimed `Chrome/124` while
  the engine's own client hints (`navigator.userAgentData.brands`) reported
  `Chromium 140`, i.e. a browser disagreeing with itself. That mismatch was measured
  NOT to be the cause of the sign-in stall (see the A/B below) and is simply not a
  state worth shipping.
- **`--widevine-status`** mirrors the existing `--cookies-status` idiom: prints
  build state, the CDM path/version/origin, exits 0 only when it can really play.
- **The analyser moved from C++ to QML, and it follows audio the user can SEE.**
  main.cpp's `player.stateChanged → visualizer.setActive(player.playing())` had to go:
  the DRM surface plays audio mpv never sees. But the first version of that rule —
  `audioActive: appleWebOpen || player.playing` — was wrong in the other direction,
  because this surface FILLS THE WINDOW: while it is up the bars sit behind it, and the
  analyser was repainting invisible pixels (measured: the render engine still at ~28%
  with the panel open and playback stopped). 0.2.2 made it
  `!appleWebOpen && player.playing`, with `surfaceOpen` wired into NowPlaying/PulseWave;
  the full rule and numbers are in `references/huruwave-and-cava.md`.
- **Never offer "close the panel" as a way to cut load while a full Apple track plays** —
  for those tracks the surface IS the engine, so closing it stops the music. The user
  corrected exactly this suggestion; the removable load is the analyser, not the panel.
- **One Escape handler, not two.** Two `ApplicationShortcut`s on the same key are
  ambiguous and only one fires; Escape lives in Main.qml and closes the surface
  first, then the help overlay.
- **An app-wide plain-key `Shortcut` eats keystrokes typed INTO the embedded view.**
  `Space` (play/pause) and a bare letter key are `Qt.ApplicationShortcut`s, so a
  sign-in form the user is typing into can lose them. Gate every plain-key shortcut on
  the surface being closed (`enabled: !window.<surface>Open`) — a modifier-only
  binding (Ctrl+…) does not need it.
- **QtWebEngine DENIES every permission request when no handler is connected.** An
  unhandled `onPermissionRequested` is not "ask the user", it is "no". Any embedded
  surface that runs a third-party auth flow should answer it explicitly (grant by
  origin for the vendor's own domains, deny otherwise). Note the PermissionType enum
  in 6.11 has no `StorageAccess` — it lists media capture, MouseLock, Notifications,
  Geolocation, ClipboardReadWrite, LocalFontsAccess — so check the installed
  `plugins.qmltypes` rather than assuming a type exists.
- **`onNewWindowRequested: (r) => r.openIn(view)` is NOT a popup.** It navigates the
  same view, losing `window.opener` and any postMessage/`window.open` handshake. A
  flow that needs a real popup needs a second window with its own `WebEngineView`.
- **`QVersionNumber::fromString(QString, bool*)` does not exist in Qt 6** — that
  overload is Qt 5. Use the returned value: an unparseable name yields a null version,
  so `if (!QVersionNumber::fromString(dir.dirName()).isNull())` is the whole test and
  gives no false positives on names like `linux_x64`.

## Packaging and the image

- `option(HURUWAVE_APPLE_WEB … OFF)` + `bin/build` passing `${HURUWAVE_APPLE_WEB:-OFF}`
  keeps a plain local build working (qt6-qtwebengine-devel is NOT installable on an
  immutable host — build in a container). The **spec passes `-DHURUWAVE_APPLE_WEB=ON`**
  and carries `BuildRequires: qt6-qtwebengine-devel`, so a green COPR build cannot
  ship a huruwave without the feature.
- **The image needs NO edit**: `dnf5 install -y huruwave` pulls the app's own
  `Requires: qt6-qtwebengine`, which is **+304 MiB installed / 104 MiB download**
  (`qt6-qtwebengine` 6.11.2-4.fc45, plus qtpdf/qtwebchannel/qtpositioning/
  minizip-ng-compat). Price that to the user explicitly — it rides every image.
  The CDM never does: it stays per-user state.
- The RPM's Requires must be `qt6-qtwebengine`, NOT Recommends: the binary links
  `libQt6WebEngineQuick.so.6`, so on a machine without it the app would not start.

## Verifying DRM without an Apple account

- **Build in a container of the user's OWN image** (`ghcr.io/wegweg7979/hurunagus-hyprland`)
  with `--entrypoint sleep … infinity`, then `dnf install -y --setopt=install_weak_deps=False
  cmake gcc-c++ make qt6-qtbase-devel qt6-qtdeclarative-devel qt6-qtwebengine-devel
  qt6-qtwebengine`. Mount the repo `:ro` — a read-only bind of the LIVE checkout means
  host edits are picked up on the next `cmake --build` with no re-copy (and a
  `podman cp` into it fails with `read-only file system`, which is not a real problem).
- **Ask EME directly and read it back through a string property**, not the JS console:
  `QtWebEngineQuick::initialize()` → `QQuickView` → QML with `WebEngineView` loading a
  local page that runs `navigator.requestMediaKeySystemAccess('com.widevine.alpha', …)`,
  stores the answer in `window.__probe`, and a QML `Timer` + `runJavaScript` copies it
  into a `status` property that C++ reads with `QMetaObject::invokeMethod(obj,
  "report", Q_RETURN_ARG(QVariant, …))`. QtWebEngine only forwards JS console output
  when its logging categories are configured just so; the property read always works.
  Offscreen is enough: `QT_QPA_PLATFORM=offscreen QT_QUICK_BACKEND=software` plus
  `QTWEBENGINE_CHROMIUM_FLAGS="--no-sandbox --disable-gpu …"`.
- **Measurements (workstation, Qt 6.11.2, the Brave CDM 4.10.3112.0):**
  with `--widevine-path`: `OK keySystem=com.widevine.alpha | createMediaKeys ok`.
  Without it, and with a path that does not exist: `FAIL NotSupportedError:
  Unsupported keySystem or supportedConfigurations.` Run the control — the CDM flag
  is the only difference between working and not, and that is the whole proof.
- **Verify the surface's own QML by instantiating it** in the same harness
  (`Loader { source: "file:///src/src/AppleWeb.qml" }` + a dummy `theme` context
  property as a plain `QVariantMap`), so a type/property mistake is a Loader error
  rather than a blank panel the first time the user presses F.
- **Verify the packaging half with `dnf5 builddep -y --spec rpm/huruwave.spec`**
  (proves the declared BuildRequires resolve) and a real `rpmbuild -bb` on a staged
  tarball; then `rpm2cpio | cpio -idm` the result and run its
  `--widevine-status`. Read `grep -a 'Totals:'` in the rpmbuild log to confirm
  `%ctest` actually ran.

## Running the surface on the user's live session (container recipe)

An immutable host cannot install `qt6-qtwebengine-devel`, so the surface can only be
RUN from a throwaway container of the user's own image, wired to their compositor,
their audio and the CDM. Recipe: `scripts/container-gui-live.sh`. The parts that
matter, each of which produced a wrong diagnosis when absent:

- **`--device /dev/dri`** — without it Mesa reports `failed to retrieve device
  information` / `egl: failed to create dri2 screen` and no window ever appears.
- **`--shm-size=2g`** — podman's default 64 MB `/dev/shm` starves Chromium. Its
  dynamically imported modules then fail with `net::ERR_INSUFFICIENT_RESOURCES`
  (measured: Apple's `ModalPageOverlay~*.js`, `List~*.js`,
  `musickit-components/p-*.js`), the page half-mounts, and the visible symptom is a
  modal spinner that never resolves — which reads as "Apple's sign-in is broken".
  The same log carries `Less than 64MB of free space in temporary directory for
  shared memory files`. Do NOT chase fd or memory limits first: the container that
  was failing had `nofile 524288` and `memory.max = max`, with `/dev/shm` at 63 MB
  being the only starvation. **Caveat, stated honestly:** plain Chromium in that same
  63 MB container still sized Apple's widget, so the confound was real but the
  resource starvation was not proven to be the whole cause — set `--shm-size` first
  and re-test before concluding anything about the page.
- **Compositor + audio**: `-v /run/user/<uid>:/run/user/<uid>` with
  `WAYLAND_DISPLAY` / `XDG_RUNTIME_DIR` / `QT_QPA_PLATFORM=wayland`, and
  `-v ~/.config/pulse:/root/.config/pulse:ro` with
  `PULSE_SERVER=unix:/run/user/<uid>/pulse/native`. The app plays through the user's
  own sink — say so before starting it, and stop it when the check is over.
- **Persist the WebEngine profile OUT of the container**
  (`-v ~/.cache/<app>-apple:/root/.local/share/<org>`) so a sign-in survives the
  container being recreated, and bind the CDM directory read-only, pointing at it
  with `HURUWAVE_WIDEVINE`.
- **Recreating the container silently discards everything `dnf install`ed into it.**
  The build dir and profile survive (host mounts), so the next `cmake --build` dies
  with `Failed to find required Qt component "WebEngineQuick"` — that is the lost
  `-devel` package, not a code regression. Reinstall the dep list after every
  `podman rm`, or keep one container alive for the whole test.
- **Identify whose process is whose before killing anything.** `ps -eo pid,etime,args`:
  a long `etime` on `/usr/bin/<app>` is the USER's own instance running beside your
  test build (measured: 38 minutes vs 2). `podman exec <ctr> pkill -x <app>` is
  namespace-scoped and cannot touch theirs; two windows in `hyprctl -j clients` is the
  normal state here, not a bug in the app.
- `--security-opt label=disable` for the host binds; `Failed to connect to the bus` in
  the log is dbus noise caused by the container having no system bus, not a fault.

## Diagnosing a page inside the embedded engine (CDP)

Do not guess at CSS, UA strings or "the widget is broken" — give the app's Chromium a
DevTools port and read the page. Probe: `scripts/cdp-page-probe.py <port>`.

- **The port exists only after a view is instantiated.** QtWebEngine runs no Chromium
  process until a `WebEngineView` is created, and this surface is created only when
  the user opens it — so a probe before that answers "no page target". Either accept
  one keystroke from the user, or verify the page state separately.
- **Walk frames with `Page.getFrameTree` + `Page.createIsolatedWorld`.** Subframes are
  NOT separate `/json` targets, and `Runtime.executionContextCreated` events collected
  after `Runtime.enable` are lost (they race the enable response) — the probe then
  silently inspects nothing while appearing to work.
- **Capture exceptions, not screenshots, to find the cause**: enable `Runtime` + `Log`,
  reload, click, then drain `Runtime.exceptionThrown` / `Log.entryAdded`. This is what
  separated the real failure from convincing noise — noise included a `401` on
  `buy.music.apple.com/account/web/info`, a CORS error on Apple's own
  `shld/v1/verify.js`, a blocked font, and an "Unrecognized feature: 'bluetooth'"
  warning, none of which stops playback.
- **`offsetParent === null` is not "invisible"** — it is equally true for every
  `position: fixed` element, so it reports a visible fixed widget as hidden. Measure
  the element's own `getBoundingClientRect()`, and the iframe element's box from the
  PARENT document: a 0×0 iframe whose `height` attribute says `100%` is the real
  signature of "the parent never sized it".
- **A/B against plain Chromium in the same container before blaming the app.** The
  same URL in `chromium-browser --headless=new --remote-debugging-port` (note: the
  binary is `chromium-browser`; `chromium` is not on `$PATH`) with the same
  `--user-agent` isolates application from harness. That is how the UA was cleared:
  Chromium sized Apple's sign-in widget to 600 px with the SAME `Chrome/124` UA the
  app sends.

## The Apple sign-in blocker — UNRESOLVED, do not re-derive it from scratch

Everything up to the sign-in is proven working (page loads, Apple's widget lays out at
640×420, the CDM initialises, auth cookies land: `aasp` under `.idmsa.apple.com`). The
**sign-in itself does not complete on QtWebEngine**, and this is where the investigation
ended: it is Apple's own code failing, not the app, the engine choice, or the test
harness. Record it as blocked; do not spend another session proving it again.

What the exception capture showed, in order:

1. `https://auth.music.apple.com/auth/v1/liteReplayProtection/initializeSession` and
   `…/auth/v1/web/accountName/validate` are **blocked by CORS** from origin
   `https://music.apple.com` (the second is a failed *preflight*).
2. Apple's JS then throws `Uncaught (in promise) TypeError: Cannot read properties of
   undefined (reading 'trigger')`.
3. That exception IS the endless spinner next to the email field: Apple's wallet/modal
   app stops advancing, so no password step is ever offered.

Why this is Apple's side, not ours — each of these was measured:

- The **same CORS pair** appears in a fresh-scratch-profile **Brave on the host**
  (`--user-data-dir=/tmp/...`, no container, their real network) and in plain
  `chromium-browser --headless=new` inside the container. Three engines, one result.
- In Brave the flow **still advanced** to a device/2FA challenge (`auth/federate`,
  `auth/verify/device/key/challenge`) after the same CORS failures, while QtWebEngine's
  Chromium 140 dies on the TypeError. The variable is how a given Chromium version
  tolerates Apple's failed fetch, not the embedder's plumbing.
- **One curl comparison proves nothing here**: that endpoint answers `200 / 204 / 301 /
  404 / 500` for byte-identical OPTIONS requests, so the tempting "container 404 vs host
  200" reading was pure noise. Do not build a diagnosis on a single request. Networking
  was cleared the same way: DNS resolved identically on both sides, and
  `podman run --network=host` reproduced the failure — the container's network mode is
  not the variable, so do not spend a pass on it.
- The endpoint name (`liteReplayProtection`) and Apple's `apple.com/filenotfound`
  redirects mark it as **anti-abuse / attestation**, i.e. the same class of gate that
  tends to reject non-browser and containerised clients regardless of the app.

Levers, honestly labelled: **untested** — give the surface a real session bus + keyring
(mount `-v /run/user/<uid>:/run/user/<uid>` and export `DBUS_SESSION_BUS_ADDRESS`, which
a container has neither of) and answer `onPermissionRequested`; both are cheap and both
are plausible for an embedded auth flow, but neither was verified against a working
sign-in. **Known working alternative** — the surface keeps its `OPEN IN BROWSER` escape
hatch, and full tracks play in the user's normal browser today (their Apple Music has
always worked there). So when this blocks, the deliverable is the frame plus the honest
handoff, not a claim of in-app playback. If the sign-in ever matters enough, the
realistic route is a QtWebEngine whose bundled Chromium is much newer, not a code change.

## The sign-in that does NOT work, and the one that does (measured 2026-11-20)

**Apple's own sign-in inside an embedded browser is dead on this Qt — do not fight it.**
With the page rendering correctly and a Widevine CDM present, the sign-in modal sits on
a spinner forever. Diagnosed with CDP on the live surface:

- `auth.music.apple.com/auth/v1/web/accountName/validate` and
  `…/liteReplayProtection/initializeSession` come back **blocked by CORS**, and Apple's
  JS then throws `Uncaught TypeError: Cannot read properties of undefined (reading
  'trigger')` — that exception is the endless spinner.
- The same failure happens in a plain Chromium in a container AND in the user's own
  Brave with a fresh scratch profile, so it is Apple's anti-abuse gating, not our
  plumbing. The endpoint's OPTIONS answer is non-deterministic (200/204/301/404/500 for
  identical requests), so a single curl sample proves nothing — an early "host 200 vs
  container 404" reading was pure coincidence.
- The widget's frames are worth measuring when a modal looks blank: healthy is the
  `commerce/authenticate` iframe holding an idmsa frame at **640×420**; a **0×0** frame
  means it never laid out.

**The route that works: BORROW the browser's session.** Apple's session is cookie-based
(`media-user-token`, `mut-refresh`, `commerce-authorization-token` on `.music.apple.com`,
`myacinfo`/`aasp` on `.apple.com`/`.idmsa.apple.com`) — the same per-user borrowing this
app already does for YouTube Music with yt-dlp.

- `bin/apple-session` extracts the Apple cookies with
  `yt-dlp --cookies-from-browser <spec> --cookies <path>` — **yt-dlp exits 1** (no Apple
  Music extractor) but the jar IS written, so the exit code must not be the test; check
  the file instead. **yt-dlp loads `--cookies` when the path already exists and refuses
  an empty one** (`does not look like a Netscape format cookies file`), so write into a
  fresh `mktemp -d` path, never into `mktemp`'s empty file.
- Injection is C++ because **QtWebEngine's QML module exposes NO cookie API** (no
  `cookieStore`, no `setCookie` in `plugins.qmltypes`). Also: `QWebEngineProfile` has no
  `setStorageName` — a named persistent profile must be a **`QQuickWebEngineProfile`**
  (public header `QtWebEngineQuick/qquickwebengineprofile.h`, ctor takes the storage
  name, `cookieStore()` gives the store), created in main.cpp and handed to QML as a
  context property (`AppleWeb.qml`'s `profile:`). Cookies go in with
  `profile->cookieStore()->setCookie(...)`; Qt encrypts them on the way to disk, so
  nothing touches the keyring by hand.
- `--apple-web <music.apple.com url>` opens the surface at startup: it is what makes
  the whole DRM path testable from a shell (and what a "play the full track" desktop
  entry would launch).

**Verified end to end on workstation (Qt 6.11.2, Chromium 140, Brave's CDM 4.10.3112.0):**
the surface's own page reports `signInButton: false`, the account name and the library;
clicking Apple's play button gives a media element advancing 12.5s → 19.5s
(`readyState 4`, `paused: false`), the wire shows `play.music.apple.com/…/webPlayback`,
the encrypted `mzaf_…` asset from `aod-ssl.itunes.apple.com`, and **`widevineCert` +
`acquireWebPlaybackLicense`** on `play.itunes.apple.com`, with no errors; and the host's
PipeWire shows `application.name = "huruwave"`.

### Verifying a QtWebEngine surface with CDP (no user needed)

Probe: `scripts/webengine-cdp-probe.py` (`targets` / `cookies` / `frames` / `eval` /
`click` / `play`) — it is the whole recipe below, packaged.

With `--remote-debugging-port=NNNN` in `QTWEBENGINE_CHROMIUM_FLAGS`, the surface is
drivable from a script — the same recipes in this skill, applied to a web view:
`Network.getCookies` proves which cookies the engine would send (the borrowed session,
incl. HttpOnly); `Page.getFrameTree` + `Page.createIsolatedWorld(...,
"grantUniveralAccess": true)` (that typo IS the API) + `Runtime.evaluate` inspects a
cross-origin iframe's DOM, which is how the 0×0 widget was found; `Log.enable` +
`Runtime.exceptionThrown` is what names the JS error behind a spinner. Install
`websocket-client` into a scratch venv on the host (`podman exec` without `-i` is why a
heredoc-scripted probe silently prints nothing).

**The DevTools port is single-instance.** A second `huruwave` launch can't bind it and
logs `bind() failed: Address already in use` + `Cannot start http server for devtools`,
so a probe then reports "no page targets" while the app is running fine — `pgrep -ax
huruwave` and `ss -ltnp | grep <port>` before blaming the surface. And the port only
exists while a WebEngineView does: a closed panel means no page targets, which is not a
failure.

### Container-only traps that look like product bugs

Both cost real diagnosis time and neither exists on a real image:

- **podman's default 63 MB `/dev/shm`** starves Chromium: Apple's dynamically imported
  modules fail with `net::ERR_INSUFFICIENT_RESOURCES` and the modal never mounts.
  `--shm-size=2g` fixes it. (Check fd limits and memory too — measured 524288 and
  unlimited, so `/dev/shm` was the only starvation.)
- A GUI app in a container needs `--device /dev/dri`, a mount of `/run/user/1000`, the
  host's pulse socket (`PULSE_SERVER=unix:/run/user/1000/pulse/native`), and
  `QTWEBENGINE_CHROMIUM_FLAGS="--no-sandbox"` because it runs as root. Recreating the
  container loses the `dnf install`ed Qt packages — reinstall them with it.

## What this does NOT prove

Nothing in the account-free checks signs in to Apple. Rendering the surface in the
Hyprland session, whether Apple's own web player accepts the sign-in, and whether a
full track then plays are the user's side — never report them as verified from a
green build, a loaded page, or a rendered window.

The honest report of a live-session attempt is the measured half plus the open half:
page loaded, CDM loaded (`--widevine-status` exits 0), Apple's auth frames present,
its cookies being stored (`aasp` under `.idmsa.apple.com` in the profile's
`QtWebEngine/<storageName>/Cookies` SQLite — readable with `sqlite3` or Python's
`sqlite3` while the browser is stopped), and then "the sign-in is yours to confirm".
