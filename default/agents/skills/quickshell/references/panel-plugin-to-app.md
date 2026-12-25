# Turning a Quickshell panel plugin into a standalone app

An Omarchy panel plugin already IS a Quickshell config plus helper scripts. When
the user wants it as a *normal app* (own window, launcher entry, no bar item),
the cheapest correct route is a config root that owns one toplevel window — not a
qmake6/Qt Quick rewrite (that route is the `omarchy-app` skill), which would
throw away `qs.Ui`, `qs.Commons`, the painting code and every helper script.

## 1. The config root

`shell.qml` beside the plugin's entry-point QML:

```qml
import QtQuick
import Quickshell
import Quickshell.Hyprland
import Quickshell.Io

ShellRoot {
  id: app

  IpcHandler {
    target: "<app>"

    // A second launch asks the running window to come forward.
    function raise(): void {
      Hyprland.dispatch("focuswindow title:^(<Window Title>)$")
    }

    function quit(): void { panel.dismiss() }

    // One JSON line, so the app can be checked and driven with no screen.
    function status(): string {
      return JSON.stringify({
        window: panel.opened,
        visible: panel.window.visible,
        mapped: panel.window.backingWindowVisible,
        mode: panel.mode,
        listed: panel.displayStations.length
      })
    }
  }

  Panel { id: panel; Component.onCompleted: panel.open("{}") }
}
```

- Component names resolve from the directory of the file that uses them, so a
  panel QML next to `shell.qml` needs no import.
- Expose the window from the panel (`property alias window: <FloatingWindow id>`)
  instead of duplicating its id in the host, so `status()` reports real
  `visible`/`backingWindowVisible` rather than what we assume is on screen.

## 2. `qs.*` resolves against the CONFIG ROOT

`import qs.Commons` / `import qs.Ui` map to `<config root>/Commons` and
`<config root>/Ui` — not to `/usr/share/omarchy`. An out-of-tree config must
carry them at its own root:

```bash
ln -sfn /usr/share/omarchy/shell/Commons Commons
ln -sfn /usr/share/omarchy/shell/Ui Ui
```

- Gitignore both (links into the installed package, not vendored code), recreate
  them in the launcher on every start, honour `OMARCHY_SHELL_DIR` so CI and shell
  checkouts work, and exit with a clear message when one is missing instead of
  starting a window of unresolved types.
- Linking beats copying: the app then follows the theme, spacing and widget set
  the running desktop ships.
- `import qs.Commons` brings singletons in by their own names (`Style`, `Color`,
  `Border`); a `Commons.`-prefixed access needs `import qs.Commons as Commons`.
  A missing alias reads as `ReferenceError: Commons is not defined` while the
  rest of the file loads, so check the import line before blaming the config.

## 3. Delete the plugin host hooks

- `manifest.json` (plugin descriptor) → a small `app.json`
  (`name`/`version`/`homepage`). Then `grep -rn 'manifest.json' .`: helper
  scripts read `.version` from it for their HTTP User-Agent, and a deleted
  manifest makes those helpers fail **silently** — nonzero exit, empty list, no
  QML error, nothing in the log. Symptom: the window opens and stays empty.
- The bar-widget entry point (`BarWidget.qml`) and anything only it used.
- The window-rule helper (a `hl.window_rule({...})` script) and the
  `registerWindowSetup()` / `windowSetupProcess` / reload-timer chain that called
  it: an app owns its window and has no host shell to hand it to.
- Bar rows in the in-app help overlay, bar tooltips and handlers.
- The `service` entry point (`Service.qml`) once the app serves its own IPC
  target — see below.

## 3b. When the plugin was a service, not a panel

A `service` plugin is the harder half: `omarchy-shell <target> <fn>` used to
reach it, and things other than the user call that.

- **Keep the target name and the function names** in the app's `IpcHandler`
  (`open`/`showPage`/`hide`/`toggle`/`status`), so docs and muscle memory still
  work; only the process serving them changed.
- **Grep for the old door everywhere, including inside the plugin's own
  helpers**: `grep -rn 'omarchy-shell <target>' .` finds `lib/*.sh` calls that
  jump pages or reopen the window after a job. Repoint each at the launcher
  (`"${BIN%/*}/<app>" showPage <page>`), not at `quickshell ipc` directly — the
  launcher is what knows how to start the app when it is not running yet.
- **"Is it open" changes meaning.** A probe of `hyprctl layers` for the old layer
  namespace (or of the shell's plugin registry) becomes
  `quickshell list --all | grep -F "Config path: $app_dir/shell.qml"`.
- **The self-update has to leave the plugin model.** A version read from
  `manifest.json` plus `omarchy-plugin-update <id>` becomes `app.json` plus
  `git -C "$app_dir" pull --ff-only`, with an explicit "installed from the
  image" error when the tree has no `.git` — otherwise the update path looks
  healthy while acting on a directory that is no longer there.
- **Settings stored in the host have no home left.** Bar-widget settings kept as
  keys of the plugin's `shell.json` layout entry, a badge count, a gear's
  tooltip: delete the setters, the state fields and the page group that edited
  them in the same commit. A page that keeps offering them writes into a layout
  entry that is not there.

## 4. Lifecycle: quit, don't hide

```qml
function dismiss() { close(); Qt.quit() }

FloatingWindow {
  onClosed: root.dismiss()   // compositor close (Super+Q, alt-F4) ends the app
}
```

A converted panel that only sets `visible = false` leaves an invisible process
behind — audio still playing, no window to stop it. Clear `opened` *before*
`visible = false` inside `close()`, or `onVisibleChanged` re-enters `dismiss()`.

## 5. It is a normal toplevel — do not re-float it

`FloatingWindow` is exported through `Quickshell._Window` and arrives with a bare
`import Quickshell`. It is a plain xdg-toplevel — class `org.quickshell`, no
layer shell — so with the plugin's rule deleted Hyprland tiles it like any app,
which is exactly "normal app" behaviour. The `.desktop` entry needs
`StartupWMClass=org.quickshell`.

Leftover trap: a rule the plugin registered in the **running** compositor
(`hl.window_rule` with `initial_title = ^<Title>$`) still matches the new window
and floats it at the old size. That is a leftover, not the app's behaviour, and
it dies with the next Hyprland reload. Prove tiling with a differently-titled
copy of the config in the scratch dir instead of adding a rule to "fix" it.

## 6. Single instance

```bash
instance=$(quickshell list --all 2>/dev/null | awk -v p="$app_dir/shell.qml" '
  /^Instance / { sub(":", "", $2); id = $2 }
  index($0, "Config path: " p) { print id }' | head -1)
[[ -n ${instance:-} ]] && exec quickshell ipc -i "$instance" call <app> raise
exec quickshell -p "$app_dir"
```

`quickshell ipc -p <dir|shell.qml>` also selects the instance by config path. An
unknown IPC target prints `Target not found.` and **still exits 0**, so prove a
real target alongside a bogus one before trusting a silent success.

**Two copies of one app coexist silently.** The instance key is the config path,
so a dev checkout and an installed copy (or a packaged copy extracted into a
scratch prefix) are different apps that report the same title: each launcher
finds only its own, and `quit`/`raise` from the other path exits 0 having done
nothing. Symptom: two identically titled windows tiled side by side, or a
`quit` that "worked" while the window stays up. Before calling the app up or
down, list what is actually running —
`quickshell list --all | grep -A1 'Config path'` — and quit each copy through its
own launcher.

## 7. Install without root

bootc/immutable hosts cannot write `/usr`: `bin/install` links `bin/<app>` into
`~/.local/bin`, writes the `.desktop` and icon under `$XDG_DATA_HOME`, refreshes
the desktop/icon caches, and writes `Exec=` with the installed absolute path so
it does not depend on the GUI session's `PATH`.

**A runtime-written entry will fight yours.** If the plugin installed itself
(Omarchy has no install hook, so plugins do it from `Service.qml`), that
`Component.onCompleted` runs again on every shell start and overwrites
`~/.local/share/applications/<app>.desktop` with the old `Exec=omarchy-shell …`
and its marker line. Install the app's entry *and* say the plugin is still
enabled: on a bootc host the plugin usually comes from the image payload, so the
entry reverts after each payload replay until the payload directory and the
`shell.json` reference are removed in the image — not by hand on one machine.
`<app>` on `PATH` is unaffected, which is the workaround to name.

### Retiring the plugin on the machine

Once the app works, turn the plugin off rather than leaving two windows on the
same key:

```bash
omarchy plugin disable <id>        # -> omarchy-shell shell setPluginEnabled <id> false
```

- It goes through the **running shell**, so `shell.json` is edited live: the bar
  stays up, the widget just disappears, and **no shell restart** (or the seven
  seconds of no bar) happens. The plugin directory stays on disk — disable is
  not remove, so nothing is destroyed and re-enabling is one command.
- The plugin's own teardown is marker-scoped: a `Service.qml` that deletes
  `~/.local/share/applications/<app>.desktop` does so only when the file carries
  its marker (`X-OmaControl-Managed=true` and the like), so the app's installed
  entry survives. Check instead of assuming:
  `grep -E '^(Exec|Icon)=' ~/.local/share/applications/<app>.desktop`.
- Prove it three ways: `omarchy plugin list --json` → that id `enabled:false`;
  the item gone from `jq '.bar.layout' ~/.config/omarchy/shell.json`;
  `omarchy-shell <target> status` → `Target not found.`; and the app still starts
  from its keybind/launcher afterwards.
- On a bootc host with the plugin in the image payload, the next replay re-adds
  it: re-running the disable is the stopgap until the payload directory and the
  `bar.layout` entry are removed in the image.

## 8. Converting the plugin's test suite

These suites are structural — they grep QML source and build fixtures around the
bar widget and the window rule:

- delete the window-rule/geometry test and its line in `tests/run`;
- drop the bar-widget fixture copy (`BarWidget.qml` → `RadioBar.qml`), the
  bar-only test functions, and bar assertions inside shared tests;
- repoint metadata assertions from `manifest.json` to the app descriptor;
- resolve `qmltestrunner` from `PATH`, then `/usr/lib64/qt6/bin`, then
  `/usr/lib/qt6/bin` — Arch's path is hardcoded in these suites and does not
  exist on Fedora, so the suite dies on its first QML test. Put that lookup in
  ONE module (e.g. `tests/qml-runner.mjs`) and import it; hand-adding a copy per
  test file is how a half-converted suite keeps a hardcoded path. A `node --check`
  pass does not validate imports — a helper inserted after a QML `import` line
  inside a template string parses fine and is undefined at runtime.

Two more traps that only show up off Arch, both of which read as a *broken
helper* rather than a test-environment difference:

- **Qt logs `console.log` at DEBUG level.** Every native helper test that reads
  its result from console output prints nothing and fails on a missing marker,
  while the run itself looks healthy (`Configuration Loaded` and no errors).
  Export `QT_FORCE_STDERR_LOGGING=1` and extend `QT_LOGGING_RULES` with
  `qml.debug=true` in the suite's entry points (`tests/run` and any wrapper that
  spawns Quickshell). Do NOT add a skip-when-no-output guard: it converts the
  exact regression those tests exist for into a green run.
- **A deep `TMPDIR` breaks fixtures that bind unix sockets** inside their temp
dir (`AF_UNIX path too long`), which surfaces as a fixture that never says
  `ready` and one unrelated-looking assertion failure. Run the suite with the
  default `/tmp`; note it in the README's development section.

## 9. Verify without a screenshot

`quickshell ipc -p <dir> call <app> status` (one JSON line) plus
`hyprctl clients -j | jq '.[] | select(.title=="<Title>")'`, run with the session
env (`XDG_RUNTIME_DIR`, `WAYLAND_DISPLAY`, `HYPRLAND_INSTANCE_SIGNATURE` taken
from a running client's `/proc/<pid>/environ`). That catches the failure this
class actually has: a window that maps and shows nothing because a helper died.
On the user's own desktop, ask what he sees instead of grabbing the screen.

Two checks worth having before the window exists at all:

- **Load the config headless first**:
  `QT_QPA_PLATFORM=offscreen QT_FORCE_STDERR_LOGGING=1 timeout 15 quickshell -p
  <dir>` prints `Configuration Loaded` plus every QML warning and exits without
  a surface. `Ignoring unresolvable import <dir>/Commons` there means the `qs.*`
  links are missing (the launcher makes them); create them first, or that wall
  of warnings hides the one real error.
- **Cropping a screenshot of the window is where multi-monitor goes wrong.**
  `hyprctl clients` reports `.monitor` as Hyprland's monitor **id**, not an index
  into the `hyprctl monitors` array — the two disagree, and matching by index
  captures the neighbouring screen (which reads as "the wrong app is open").
  `.at` is in the global layout, so crop `grim -o <name>` with
  `(at - monitor.origin) * scale`, falling back to `at` itself when the
  subtraction goes negative.
- **Prove a keybinding without pressing it.** `o.bind(key, desc, "cmd")` wraps a
  command string in `hl.dsp.exec_cmd`, so dispatch exactly that:
  `hyprctl dispatch 'hl.dsp.exec_cmd("<app>")'`. A bare
  `hyprctl dispatch exec <cmd>` is a syntax error on a Lua-config Hyprland
  (`expected a dispatcher (e.g. hl.dsp.window.close())`). Then `hyprctl reload`
  (re-reads the file without restarting the session) and confirm one entry on
  the chord: `hyprctl binds -j | jq '.[]|select(.description=="<desc>")'` →
  `modmask=65 key=D` means SUPER+SHIFT+D. Dispatch-based proof also covers the
  `PATH` question, since Hyprland's own env is what runs the bind.

The strongest pre-package check needs no display at all: extract the built RPM's
payload into a scratch prefix, point `<prefix>/usr/share/omarchy/shell` at the
real one, run the payload's own `bin/<app>` and read `status`. That proves the
installed layout (relative links, helper paths, `app.json`) before an image
exists.

## 10. Packaging the app for an image

A Quickshell app has nothing to compile, so its package is files plus links:
`BuildArch: noarch`, no `%build`, and the `qs.*` links created in `%install` as
**relative** links (`ln -s ../omarchy/shell/Ui`, not an absolute target, which
rpmbuild warns about) because `/usr` is read-only at runtime and the launcher
cannot create them there. Improve the launcher for that case: create the links
only when the config root is writable, and exit with a clear message otherwise.
Ship `/usr/bin/<app>` as a three-line door (`exec /usr/share/<app>/bin/<app>`)
so the real launcher still resolves its own directory. `%check` has nothing to
run, so spend it on `desktop-file-validate` plus `bash -n` over every shipped
helper — a syntax error otherwise ships as a broken player rather than a red
build. Require the shell package that owns `qs.Ui`/`qs.Commons` (on Fedora's
Omarchy rebase that is `omedora`). The COPR/image half of this is the
`fedora-atomic-hurunagus` skill's `references/copr-app-publishing.md`.
One consequence to state when it lands: the user's `~/.local/bin/<app>` checkout
symlink is ahead of `/usr/bin`, so it shadows the packaged app and `rpm -q`
will disagree with what actually runs until it is removed.
