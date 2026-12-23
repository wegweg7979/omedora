# Shipping a huru Qt app: Fedora atomic → GitHub → COPR

For a C++/Qt Quick app built on this Fedora/bootc host. The Arch path in the
`omarchy-app` skill (qmake6, PKGBUILD, `makepkg -fsi`) does **not** apply here:
there is no package manager to install into, `/usr` is read-only, and the app
either lives in `$HOME` or arrives as an RPM. Reference trees under `~/Work`:
`hurureplay`, `hururebase`, `hurutube`, `huruwave`, `airgraph` — copy the shape,
not the features.

## Tree shape (CMake, not .pro)

```text
CMakeLists.txt          core static lib + executable + qt_add_qml_module
tests/<name>_tests.cpp  Qt Test, links the same core lib
src/main.cpp            arg parsing + app class choice + engine load
src/<domain>.{h,cpp}    QObject backend: all state and processes
src/theme.{h,cpp}       live Omarchy accent + Hyprland rounding
src/Main.qml            window; components beside it
bin/build  bin/test  bin/spec-sources  bin/copr-setup
pkgbuild/<name>.desktop  pkgbuild/<name>.svg
rpm/<name>.spec
README.md  LICENSE  .gitignore
```

- `qt_add_qml_module(... OUTPUT_DIRECTORY ${CMAKE_CURRENT_BINARY_DIR}/qml/<name>)`
  — never the build root: that is where the executable lands and the link fails.
- Load with `engine.loadFromModule("<name>", "Main")`; passing `"Main.qml"`
  fails with `contains no inline component named "qml"`.
- QML files must be listed in `QML_FILES` with a flat `QT_RESOURCE_ALIAS` so
  relative `source:` keeps working and the QML is compiled into the binary.

## Version: read it from the spec, never type it twice

```cmake
file(STRINGS "${CMAKE_SOURCE_DIR}/rpm/<name>.spec" spec_version REGEX "^Version:")
string(REGEX REPLACE "^Version:[ \\t]+" "" <NAME>_VERSION "${spec_version}")
```

and `target_compile_definitions(<name> PRIVATE <NAME>_VERSION="${<NAME>_VERSION}")`
**after** `qt_add_executable` — on a target that does not exist yet CMake stops
with "Cannot specify compile definitions for target … which is not built by this
project". A literal in `main.cpp` drifts: a published package whose `--version`
reports the previous release is the symptom.

## Make `%check` mean something in mock

- `set_tests_properties(<name>_tests PROPERTIES ENVIRONMENT
  "QT_QPA_PLATFORM=offscreen")`. mock has no platform plugin, and the failure
  reads only `Subprocess aborted` — nothing points at the display.
- A test that needs a pty (`script(1)`) needs `BuildRequires: util-linux` and a
  `QSKIP` when it is absent, plus `Requires: util-linux` if the app shells out
  to it at runtime. A minimal buildroot does not carry util-linux.
- Keep tests dependent on nothing but `Core`+`Test`: parses, validation, state
  round-trips in `QTemporaryDir`, and one real subprocess round-trip at most.

## Publish

1. `gh repo create wegweg7979/<name> --public --description … --source .
   --remote origin --push`, then `git branch -m main` + push, then
   `gh repo edit --default-branch main` (the switch is rejected with 422 until
   the branch exists, so push `main` first), then delete `master`.
2. `git tag v<version>` and `gh release create v<version> --notes …`.
3. `bin/spec-sources` writes `rpm/<name>.spec.sources` from the tag archive
   hash. It is for local/`rpmlint`-style rebuilds only: a tag can never contain
   its own archive hash, so an SCM COPR package cannot be pinned to it — ship a
   source RPM.

   **GitHub prefixes the tag archive with the REPOSITORY name, not the package
   name.** For a repo `<name>-fedora` shipping package `<name>`, the URL is
   `…/archive/refs/tags/v<ver>/<name>-fedora-<ver>.tar.gz`, and `%autosetup`
   needs `-n <name>-fedora-%{version}` — otherwise `%prep` dies with
   `<dir>/bin/spec-sources: Not found in archive` (or a missing `%{name}` dir)
   and the tag has to be force-moved after the fix. Spell the prefix out in
   `Source0`, in `%autosetup`, and in the tar check `bin/spec-sources` does on
   the downloaded archive.
4. `bin/copr-setup`: fetch the tag tarball, `rpmbuild -bs` (rpm-build is absent
   on an atomic host and layering it is forbidden — the script builds inside a
   `fedora:45` podman container with `-v …:z`), then
   `copr-cli create <project> --chroot fedora-45-x86_64 --description …
   --instructions … --enable-net on` (`--homepage`/`--contact` do not exist in
   copr-cli), then `copr-cli build <project> <srpm>`.
5. Verify the artifact, not the build state: `curl -L` the project's
   `repodata/repomd.xml`, follow the `primary` href, gunzip it, take the package
   href, download it, `rpm -qpl` (binary, `.desktop`, icon, `/etc/xdg/autostart`
   when the app installs one), then `rpm2cpio … | cpio -idm` and run
   `usr/bin/<name> --version` to prove the binary matches the package.

## Replacing a payload plugin with the packaged app

When an in-image shell plugin becomes a packaged app, the image carries the
plugin twice (payload directory + a `shell.json` reference) and nothing removes
it on its own. Do it in this order:

1. **Publish first.** The image resolves the package at build time from the COPR
   `build.sh` names, so a project that does not exist yet fails the build with a
   plain dnf error. `copr-cli create <project> --chroot fedora-45-x86_64
   --description …` then `copr-cli build <project> <srpm>` is enough for a
   `noarch` QML app; verify with the repomd route above.
2. **Prove the repo serves it before pushing the image:** in a throwaway
   `fedora:<ver>` container, run the two commands `build.sh` runs —
   `dnf5 -y copr enable wegweg7979/<project>` then
   `dnf5 repoquery --available <pkg>` — and `rpm -q` every `Requires` of the
   spec on the running host. Both are minutes, a failed image build is not.
3. **Payload:** `git rm -r …/config/.config/omarchy/plugins/<id>`, and drop the
   id from the payload `shell.json` — a bar widget also has a `bar.layout` slot
   plus its settings keys, a panel/service may sit in `plugins[]`. Deleting the
   directory alone leaves the reference and a bar slot pointing at nothing.
4. **`build_files/build.sh` has two lists.** A project in `EPHEMERAL_COPRS`
   without the package in `EPHEMERAL_COPR_PACKAGES` installs nothing, silently.
5. **Reachability:** an app has no bar slot, so add a row to
   `extensions/omarchy-menu.jsonc` (`"setup.<app>": {…, "action": "<app>"}` —
   the dotted id infers the group). Do **not** add the keybind to the payload:
   `~/.config/hypr/bindings.lua` is the user's and flea writes it too, so hosts
   keep their own chord.
6. **Update the payload script's header** (`omarchy-hurunagus-configs`): it is
   the authoritative list of what the payload replays, and a stale line there
   sends the next reader hunting a directory that no longer exists.
7. **Host stopgap until the image lands:** `omarchy plugin disable <id>` (a
   replay re-adds it), and say that `~/.local/bin/<app>` from a checkout
   shadows the packaged `/usr/bin/<app>`.

The image push is the build trigger: commit locally, report the commit and how
far `main` is ahead of `origin/main`, and wait to be asked.

## Reading a failed COPR build

`…/<build-id>-<name>/build.log` frequently 404s; `build.log.gz` and
`builder-live.log.gz` in the same directory are the real logs. `builder-live`
carries `%check`/compiler output; `build.log.gz` carries the mock invocation. The
same information is in `https://copr.fedorainfracloud.org/api_3/build/list?…`
for state and `api_3/build-chroot/list?build_id=` for the result URL.

## Getting it usable on the host right away

- `~/.local/bin/<name>`, `~/.local/share/applications/<name>.desktop`,
  `~/.local/share/icons/hicolor/scalable/apps/<name>.svg`, then
  `update-desktop-database` and `gtk-update-icon-cache`. A user install shadows
  `/usr/bin` on PATH, which is fine — say so rather than letting a later
  `dnf install` look broken.
- Login trigger (an app that only wants to speak up sometimes):
  `~/.config/autostart/<name>.desktop` with **absolute** `Exec=`. systemd's
  xdg-autostart generator resolves `Exec` against its own minimal PATH and
  silently skips a bare name; `journalctl --user | grep xdg-autostart` says
  "executable specified in Exec= does not exist". `systemctl --user
  daemon-reload` then `systemctl --user is-active app-<name>@autostart.service`
  proves the unit exists.
- A login-time check should run headless first: `--autostart` runs the same code
  as `--check` under `QCoreApplication` and only re-execs the window
  (`QProcess::startDetached`) when there is something to say. That keeps the
  happy path at ~0.3 s instead of paying for a GUI app and an
  xdg-desktop-portal registration on every login.

## Driving a prompt-on-`/dev/tty` CLI from the window

Tools like `hurubase` prompt on `/dev/tty`, so a plain `QProcess` gets "no
terminal available":

- Run through `script -q -f -e -c '<shell-quoted argv>' /dev/null`. The child
  gets a pty, its questions reach the console, and writing to the QProcess's
  stdin answers them.
- Strip `\r` (pty line discipline) and ANSI escapes before display; a pty also
  turns colour back on in tools that only colourise a tty.
- Detect the pending question from the unterminated line —
  `(^|\n)([^\n]*?)\[y/N\]\s*$` — and show it with Yes/No; the answer is `y\n`
  or `\n`. Never answer on the user's behalf.
- Never carry a password: `sudo -n true` decides. If it works, run in-window;
  if not, hand the same argv to `foot` (`QProcess::startDetached("foot", {"sudo",
  …})`) and say which will happen in the UI.
- Test the whole path with a fake tool and a fake `sudo` earlier on `PATH`
  ("#!/bin/sh\nshift\nexec \"$@\""): that exercises pty, prompt detection, the
  answer and the exit code without root or a real rebase.

## Window layout traps (multi-pane windows)

These cost real renders; check them before declaring a window done.

- **A card whose text lives in a `Flickable` has no implicit height.** The
  Flickable reports none, so a card sized by its content collapses to its
  header and hides its own body — it looks like the log never arrived. Give
  that card an explicit height.
- **Wrap a vertical stack of tall cards in a `Flickable`, not a bare
  `ColumnLayout`.** A column's implicit minimum is the sum of its children, so
  in a short window it overflows and pushes the footer off the bottom edge
  instead of shrinking.
- **Give the side column a `Layout.maximumWidth`.** Its wrapped sentences
  produce a huge implicit width that squeezes the main pane to nothing — the
  classic "left panel collapsed to 20 px" render.
- **Compare non-Latin-1 literals with `QStringLiteral`.** `QLatin1String("✓")`
  never matches the decoded character, so a marker check silently falls through
  to its default branch (every plan line reads as "info").
- **A `Q_PROPERTY` used in a binding needs `NOTIFY` or `CONSTANT`.** A value
  resolved once in the constructor (the pixel font family) is `CONSTANT`;
  otherwise Qt logs "depends on non-bindable properties" for every binding.
- **Don't bind a `TextField`'s `text:` to shared state.** The binding breaks on
  the first keystroke, after which programmatic updates (a picked target, a
  restored value) stop showing; set the text imperatively where it changes.
- **A Material `Button` is flat text under the default style.** For a primary
  action draw the shape yourself (Rectangle + MouseArea + Text) or the main
  button has no visible body.
- Format ISO timestamps for display (`Qt.formatDateTime(new Date(iso),
  "d MMM HH:mm")`); an `ISODate` string in a window reads like a log line.
- Verify every fix from an offscreen render (`QT_QPA_PLATFORM=offscreen`, a
  `--shot FILE` dev switch that grabs the window after the async scan), not by
  reasoning about the QML: two of these were invisible in code and obvious in a
  screenshot.
- **A `HoverHandler`'s `hovered` belongs to the handler, and an id declared
  later in the same component often does not resolve from an earlier binding**
  (`row.hover.hovered` → "Cannot read property 'hovered' of undefined"). Give the
  component root `property bool hovered` and set it from `onHoveredChanged`.
- **Kill child processes in the backend's destructor.** Closing the window
  mid-scan otherwise logs "QProcess: Destroyed while process … is still
  running" and orphans the child; `kill()` + `waitForFinished(1000)` for each
  held QProcess.
- **Never scan `$HOME` recursively for app state — list only the directories the
  app owns.** A payload comparison that walked the payload's roots instead cost
  10 s per refresh (that took the whole of `~/.local`, 188 GB, on this host);
  listing the ~20 directories the payload actually writes into answers the same
  question in 0.3 s.

