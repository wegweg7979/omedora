# Apps on these images: CMake + Qt Quick + RPM + COPR

The user's apps (hurutube, huruwave, airgraph, hurureplay) live in `~/Work/<name>`
and are C++17 / Qt Quick. On Omarchy-proper that would be qmake6 + PKGBUILD
(`omarchy-app` skill); on these Fedora bootc hosts it is **CMake + an RPM from the
app's own COPR**, installed into the image by `build_files/build.sh`. Read
`~/Work/hurutube` before scaffolding — it is the fullest example.

## Project shape

```text
CMakeLists.txt          Qt6 Core Gui Qml Quick QuickControls2 Test
bin/build               cmake -S/-B + cmake --build, into build/<name>
bin/test                builds, then QT_QPA_PLATFORM=offscreen ctest --no-tests=error
src/main.cpp            mode selection, app object, context properties
src/<subject>.{h,cpp}   the work, as a QObject; static lib so tests link it
src/theme.{h,cpp}       colors.toml + Hyprland rounding
src/Main.qml + components
src/resources.qrc       or qt_add_qml_module RESOURCES
tests/<name>_tests.cpp  QtTest
rpm/<name>.spec  pkgbuild/<name>.desktop  pkgbuild/<name>.svg
README.md  LICENSE  docs/<screenshot>.png  .gitignore (build/)
```

- Every `src/*.cpp` except `main.cpp` goes into a STATIC core lib, so the tests
  link the same code the window runs; then `qt_add_executable` +
  `qt_add_qml_module(URI <name> VERSION 1.0 RESOURCE_PREFIX /qt/qml
  OUTPUT_DIRECTORY <builddir>/qml/<name> QML_FILES …)`. `OUTPUT_DIRECTORY` must
  not be the build root — the executable lands there and the link fails.
- `bin/build` / `bin/test` must be `chmod +x`: a freshly written script is not
  executable, and `"$root/bin/build"` then dies with Permission denied
  (`bash bin/build` works meanwhile).

## Modes: choose the application class from argv

Decide before constructing anything. GUI modes need `QGuiApplication`; every
headless mode (`--check`, `--json`, `--replay`, `--help`) must build a
`QCoreApplication`, or with no display it aborts before printing a word — which
is exactly the ssh/cron/container case those modes exist for.

Give the headless modes a scripted contract: exit 0 = nothing to do, 1 = action
needed, 2 = the thing the app needs is absent, plus a `--json` variant carrying
the same facts. Timers, boards and agents consume the exit code, not prose.

## Packaging (Fedora RPM, not PKGBUILD)

`rpm/<name>.spec` builds from the GitHub tag; model it on hurutube's:
`%global debug_package %{nil}`; BuildRequires `cmake gcc-c++ make
desktop-file-utils qt6-qtbase-devel qt6-qtdeclarative-devel`; Requires
`qt6-qtbase qt6-qtdeclarative qt6-qtwayland` (Qt Quick Controls ships inside
`qt6-qtdeclarative`; there is no qt6-qtquickcontrols2 any more); install the
binary to `%{_bindir}`, the icon to `%{_datadir}/icons/hicolor/scalable/apps`,
the launcher to `%{_datadir}/applications`; `%check` runs
`desktop-file-validate` and `%ctest`.

- `.desktop`: absolute `Exec=` (`/usr/bin/<name>`) and `StartupWMClass=<name>`.
- Icon convention: rounded square in one palette colour with a dark glyph, same
  geometry as hurutube/huruwave/airgraph so the set reads as one family.
- Presence on a machine requires the COPR package: add it to the
  `EPHEMERAL_COPRS` / `EPHEMERAL_COPR_PACKAGES` arrays in `build_files/build.sh`
  (enabled only for that install transaction, then disabled again).

## A login/autostart entry on this image

`~/.config/autostart/<name>.desktop` (or `/etc/xdg/autostart/` from an RPM) is
turned into `app-<id>@autostart.service` by `systemd-xdg-autostart-generator`;
there is no `enable` step. Two rules:

- **`Exec=` must be an absolute path.** The generator resolves it against its
own minimal `PATH` and silently skips what it cannot find
  (`Exec binary '<name>' does not exist`, no unit, nothing on the desktop). A
  user install at `~/.local/bin/<name>` needs that path spelled out.
- **Do the login check headless, then start the window.** A GUI application on
  this image registers an xdg-desktop-portal app id and loads QML (~10 s under
  systemd); the same check through a `QCoreApplication` is ~0.3 s. Run the
  headless check, and only when it says work is due re-exec the binary detached
  (`QProcess::startDetached(argv[0])`) so the window is a separate process. That
  keeps the login path free of portals and QML, and avoids the second-instance
  "Connection already associated with an application ID" warning.

Verify with `systemctl --user daemon-reload`, then
`ls /run/user/1000/systemd/generator.late | grep <name>`,
`systemctl --user cat app-<id>@autostart.service`, and a start that must end
`Result=success`. The generator's refusals go to the journal, not the desktop.

## Testing a tool that rewrites $HOME

Never run it against the real home to see what happens.

1. Give the app `--payload-dir` / `--home`-style overrides **and carry them into
every child process** (`HOME`, plus any variable the helper script reads). A tool
whose measurement and whose write see different paths is both a bug and a
testing trap.
2. Build a fake home: copy the real source tree in, add sibling `*.pre-<tag>-<stamp>`
files if the UI lists them, and prepend a `PATH` directory holding a working copy
of the script the app shells out to.
3. Exercise the loop headlessly: check → replay → check → edit one file →
replay → the backup exists and the second check is clean. `--no-theme`-style
flags keep the real session out of it.
4. Screenshots come from the same binary: a dev-only `--shot FILE` flag that
grabs `QQuickWindow::grabWindow()` after the scan, run with
`QT_QPA_PLATFORM=offscreen` and `QT_FORCE_STDERR_LOGGING=1` so QML warnings land
in the terminal. Feed it fake, non-personal data, then inspect the PNG instead of
opening a window on the user's desktop.

## Never walk $HOME

Recursing over `$HOME` is a trap here: `~/.local` is ~188 GB and a recursive scan
cost ~10 s of CPU per run, while `~/GoogleDrive` and `~/iCloudDrive` are rclone
FUSE mounts that stall. Derive the directories the work owns (walk the small
payload tree once) and list only those, non-recursively.

## Qt Quick traps that cost time

- `loadFromModule("app", "Main")` takes the type name WITHOUT `.qml`; the
  extension fails with "contains no inline component named qml".
- A card sized from its `ColumnLayout` collapses to header height when the column
  holds a `Flickable` or `ListView` — those report no implicit height. Give the
  card a fixed `Layout.preferredHeight`.
- A `ColumnLayout` of long wrapping `Text` refuses to shrink below its implicit
  height and pushes the rest of the window (the footer) off the edge. Put tall
  side content in a `Flickable` with `contentHeight: column.implicitHeight`.
- A `Q_PROPERTY` read by a binding but declared without `NOTIFY` logs "depends on
  non-bindable properties" and never re-evaluates: add `CONSTANT` when the value
  is decided once, in the constructor.
- Material style draws `Button` as bare text on this image; `highlighted` gives no
  fill. Draw the primary action as a Rectangle + MouseArea instead of trusting
  the style to show a button.
- A `QProcess` still running when its owner is destroyed prints "Destroyed while
  process is still running" and orphans the child: kill and `waitForFinished`
  in the destructor.
