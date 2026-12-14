---
name: quickshell
description: "Build custom desktop shells on Linux with QtQuick/QML: bars, widgets, lockscreens, display managers. Qt6-based, hot-reloading, Wayland+X11 with Hyprland/I3/Sway integrations. Fedora via omedora COPR."
version: 0.1.0
author: Hermes Agent
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [quickshell, qtquick, qml, desktop-shell, hyprland, wayland, x11, omedora, fedora, status-bar, widget, lockscreen, display-manager]
    related_skills: [fedora-atomic-hurunagus, hyprland-config]
---

# Quickshell Skill

This skill covers building custom desktop shells with **Quickshell**, a QtQuick-based toolkit for composing desktop components (status bars, widgets, lockscreens, display managers) using QML.

## When to Use

Use this skill when the user asks to:
- Build or run a Quickshell desktop configuration (shell, bar, widget, lockscreen)
- Configure a Quickshell config for **Hyprland**, Sway, or X11
- Install/use Quickshell on Fedora (omeda COPR `quickshell` package)
- Debug a Quickshell QML config (hot-reload, IPC, logging, QML debugger)
- Build or extend an Omarchy **panel plugin** (a full-screen board summoned by a
  keybind) — see the panel-plugin section below
- Turn an existing Omarchy plugin — panel, bar widget or `service` — into a
  **standalone app** (own window, own launcher, no bar item) — see "Turning a
  panel plugin into a standalone app"
- Write QML for a status bar, system tray, MPRIS media player, or lockscreen

## Quick Reference

| Concept | Detail |
|---|---|
| Framework | QtQuick 6 (QML) — declarative UI description language |
| Config format | QML files; hot-reloads on change |
| Display servers | Wayland + X11 |
| Compositor integrations | Hyprland, I3, Sway (window mgmt, screen recording via Wayland) |
| Audio | PipeWire |
| Media | MPRIS (media players) |
| System tray | StatusNotifierItem |
| Bluetooth | BlueZ |
| Auth / lockscreen | PAM, Greetd (display manager) |
| Battery | UPower |
| Power profiles | Power Profiles Daemon |
| Install (Fedora) | `dnf copr enable errornointernet/quickshell`, then `dnf install quickshell` (or `-git` for master) |

### CLI

- `quickshell` / alias `qs` — run a config
- `-c, --config NAME` — run named config under `$XDG_CONFIG_HOME/quickshell/<NAME>/shell.qml`
- `-p, --path PATH` — run a QML file or config folder (env `QS_CONFIG_PATH`)
- `-d, --daemonize` — detach from the terminal (run as background service)
- `-n, --no-duplicate` — exit if another instance of the same config is running
- `-v` / `-vv` — INFO/DEBUG verbosity
- `--debug PORT` + `--waitfordebug` — QML debugger; useful for inspecting the live UI
- Subcommands: `log`, `list`, `kill`, `ipc`, `msg` (deprecated; moved to `ipc call`)

### Config layout

```
$XDG_CONFIG_HOME/quickshell/<config-name>/shell.qml   # or shell.qml for 'default'
$HOME/.config/quickshell/shell.qml                    # default config (no subdir)
$HOME/myshell/shell.qml                               # run with: qs -p ~/myshell
```

## Core Concepts

### QML structure

Every QML file starts with imports. Root object is typically `Item` or a Quickshell shell type. Key QML facts:

- `id` assigns a name to an object (scope binding).
- Property bindings: `width: 100`, `height: width` — reactive updates.
- Property definitions: `property int myProp: 5;`
- `Object {}` assigns an object to a property.
- Signals: `signal foo(bar: int)` + handlers `onFoo: ...`.
- Attached signal handlers: `Component.onCompleted: ...`.
- Lambdas for inline functions; JS in expressions is standard.

### Layout (QML differs from CSS)

- `Row`, `Column`, `Grid` arrange children; `Flow` wraps.
- `spacing` controls gaps; `alignment`/`add` control placement.
- `layout` property and `Layout` attached properties.
- `width`/`height`/`x`/`y` are explicit; use `Layout.fillWidth`, `Layout.preferredWidth`, `Layout.minimumWidth` for responsive sizing.
- `parent`/`children`/`childAtIndex` for tree traversal.
- Use `Rectangle`, `Text`, `BorderImage`, `Svg`, `Item` (invisible container), `Flickable`/`ScrollView` for scrolling.

### Hot reload

- Modify QML and the shell reloads automatically (if running under a terminal / not daemonized). Changes are applied without restarting.
- Edit JS files referenced via `import "file.js" as NS` — also hot-reloads.

### IPC / inter-process communication

- `qs ipc` — communicate with other Quickshell instances.
- `qs ipc call <name> <msg>` to send messages.
- `qs ipc subscribe <topic>` / `qs ipc unsubscribe <topic>` for pub/sub.
- Useful for synchronizing multiple shell instances or notifying external apps.

## Omarchy panel plugins (full-screen boards summoned by a keybind)

A **panel** plugin is a full-screen overlay the shell maps over one monitor and
summons with a keybind — the shape of the weather board (`user.weatherboard`,
`SUPER+ALT+W`) and the fleet board (`huru.fleet`, `SUPER+ALT+M`). It is a
different kind from a bar widget (which lives in the bar, `kinds:["bar-widget"]`):
a panel is its own QML entry point loaded on demand. For bar widgets see
`omarchy-bar-modules`.

**Files** — one directory per plugin, `~/.config/omarchy/plugins/<id>/`:

- `manifest.json`: `{"schemaVersion":1,"id":"<ns>.<name>","name":"…",
  "version":"1.0.0","author":"…","kinds":["panel"],
  "entryPoints":{"panel":"Panel.qml"}}`. A panel needs only `kinds:["panel"]`
  and `entryPoints.panel`; no `activation`/`keepLoaded` key is required.
- `Panel.qml` — the board.

**Enabling is a separate step.** A third-party plugin is enabled only when its id
appears in `~/.config/omarchy/shell.json` — a top-level `plugins:[{"id":"<id>"}]`
entry for a panel (the bar layout for a widget). Dropping the directory in does
nothing on its own. First-party `omarchy.*` plugins are implicitly enabled.

**The host contract** — a plain `Item` root (not the bar-widget `Panel` base),
which must expose `opened`, `open(payloadJson)` and `close()`:

```qml
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland
import qs.Commons
import qs.Commons as Commons
import qs.Ui

Item {
  id: root
  property var shell        // set by the loader; shell.hide(id) dismisses
  property var manifest      // set by the loader
  property bool opened: false

  function open(payloadJson) { opened = true; refresh() }
  function close() { opened = false }
  function dismiss() {
    if (shell && typeof shell.hide === "function") shell.hide(manifest.id)
    else close()
  }

  OverlayWindow {
    shown: root.opened
    WlrLayershell.namespace: "my-board"
    Item { focus: true; anchors.fill: parent; Keys.onEscapePressed: root.dismiss() /* board */ }
  }
}
```

**Keybind** — add one line to `~/.config/hypr/bindings.lua`:
`o.bind("SUPER + ALT + M", "Fleet board", "omarchy-shell shell toggle <id>")`.
Drive the shell with the session env (`XDG_RUNTIME_DIR`, `WAYLAND_DISPLAY`) so
the IPC reaches the running instance.

**Theming** — palette from the active theme only, so a theme switch re-tints the
board. `Commons.Color` exposes exactly `foreground, background, accent, urgent,
muted` — there is **no ok/warn role**; use `accent` for fine, `urgent` for warn,
`Qt.darker(foreground, 1.45|1.75)` for dim inks, `Qt.darker(background, 1.12)`
for the board surface. Type/spacing: `Style.space(px)`, `Style.spacing.hairline`,
`Style.font.{caption,bodySmall,body,subtitle,heading,display,displayLarge}`,
`Style.font.family` (the fontconfig `monospace` alias). The user's own pixel face
is not installed everywhere — probe `Qt.fontFamilies()` for it and fall back to
`Style.font.family`. `Commons.I18n.formatLocale` feeds `Qt.locale(...)` for
day/month names.

**Verify, then look.** `qmllint` is at `/usr/lib64/qt6/bin/qmllint`; run
`qmllint -I /usr/share/omarchy/shell Panel.qml` — it parses and catches syntax and
semantic errors even though `qs.Commons`/`Quickshell` imports do not resolve
(those "was not found" lines are expected noise). Then summon and screenshot.

See `references/omarchy-panel-plugin.md` for a working skeleton and the reusable
console components (framed panels, stat lines, gauges, table rows with bar cells),
and the shell source to read for the full contract:
`/usr/share/omarchy/shell/shell.qml` (panel loader + IPC),
`/usr/share/omarchy/shell/services/PluginRegistry.qml` (`isEnabled`),
`/usr/share/omarchy/shell/Commons/{Style,Color}.qml` (tokens).

**Pitfalls**

- **The panel `Loader` is active only while `shell.openPanelIds[id]` is true**, and
  the host delivers `open()`/`close()` via `deliverIfLoaded`. The root must own
  `opened` and drive `OverlayWindow.shown` from it; you cannot render before
  `open()` is called.
- **A broken panel never breaks the bar.** A load error logs
  `panel plugin <id> failed to load: …` and hides the panel; a runtime throw logs
  `plugin <id> open() threw: …`. So a bad Panel.qml is log-and-reload, not an
  outage — check `journalctl --user -b | grep 'panel\|threw'` and re-summon.
- **A frame's `Column` does not clip.** Content a few pixels taller than its band
  silently overflows onto the panel below it. Band heights depend on the theme's
  `font.base-size` and `[spacing] scale`, so size bands from a computed fluid
  height — `height - header - ribbon - gap*(nChildren-1)`, giving the remainder to
  the last band — with slack **and** set `clip: true` on the framed `Rectangle`.
- **`omarchy-shell shell listPlugins` has no "open" field.** Its `active` is
  `false` for panels even while they are shown; never use it to decide whether a
  board opened — take a screenshot.
- **`OverlayWindow` follows the focused monitor**, chosen from the pointer
  position at open time, so moving the mouse can land the board on the "other"
  screen. Pin the window's `screen` when a fixed output is wanted.
- **`grim` writes every output into one image.** On a multi-monitor box, inspect
  the whole capture — concluding "it didn't open" after looking at one half is the
  classic false negative.
- **A code edit may not reach an already-loaded panel.** Editing the plugin
  triggers the shell's plugin watcher, but a non-`keepLoaded` panel can keep
  rendering its old build until it is rebuilt; `omarchy-shell shell rescanPlugins`
  forces a plugin reload, and `summon` (not `toggle`) is the idempotent way to
  open a board whose state you don't know — `toggle` on an already-open panel
  hides it.

## Turning a panel plugin into a standalone app

When a plugin should stop being a bar item and become an app (own window, own
launcher entry), keep it a Quickshell config and give it a **config root**:
`shell.qml` with `ShellRoot` + an `IpcHandler` (`raise`/`quit`/`status`) + the
panel opened in `Component.onCompleted`. Full recipe with code, launcher and
test-suite conversion: [`references/panel-plugin-to-app.md`](references/panel-plugin-to-app.md).
Rules that decide the shape:

- **`qs.Commons` / `qs.Ui` resolve against the config root, not
  `/usr/share/omarchy`.** Symlink the installed `shell/Commons` and `shell/Ui`
  into the repo, gitignore them, recreate them in the launcher (honouring
  `OMARCHY_SHELL_DIR`). Copying freezes the app off-theme; the symlink keeps it
  on the live theme.
- **Quit, don't hide.** `dismiss()` ends in `Qt.quit()` and the window carries
  `onClosed: dismiss()`; a funnel that only hides leaves an invisible process
  with audio still playing.
- **`FloatingWindow` is a plain xdg-toplevel** (class `org.quickshell`, bare
  `import Quickshell`) and Hyprland tiles it like any app. Do not re-add a
  float/center rule to make it look like the panel it came from; a window that
  arrives floating is usually the plugin's rule still live in the running
  compositor.
- **Grep helpers before deleting `manifest.json`** — scripts read `.version`
  from it for their User-Agent and fail silently without it (empty lists, clean
  log). Replace with a small `app.json`.
- **Install under `$HOME` only** on a bootc/immutable host; `.desktop` `Exec=`
  should be the installed absolute path, and `StartupWMClass=org.quickshell`
  makes the launcher and taskbar match the window.
- **One-instance via `quickshell list --all` + `quickshell ipc call <app> raise`**
  (dispatch `focuswindow title:^(…)$`). Unknown IPC targets exit 0, so pair the
  real call with a bogus target when proving it works. Instances are keyed by
  **config path**, so a dev checkout and an installed copy are two separate
  apps with the same title: each launcher reaches only its own, and a `quit`
  from the other path leaves the window up while printing success. Two tiled
  same-title windows is the tell. Recipe plus the keybind check:
  `references/panel-plugin-to-app.md` §6 and §9.
- **Never name an IPC function `show`.** `quickshell ipc` parses a trailing
  `show` as its own subcommand: `call <target> show` prints the target's
  function list and **exits 0**, so a launcher that raised nothing reads as a
  success. Call `open`/`raise` instead, and treat a function listing on stdout
  as the failure it is.
- **A converted overlay has to hand over the keyboard.** The plugin relied on
  `WlrLayershell.keyboardFocus: Exclusive`; a toplevel gets focus from the
  compositor, and the nav `FocusScope` inside it still needs it —
  `Qt.callLater(function() { keyScope.forceActiveFocus() })` after showing, or
  the arrows and `/` go nowhere. The scrim and click-outside-to-close go with
  the layer surface: they express "overlay", not "window".
- **Check whether the plugin also ships in the image payload.** On a bootc host
  the payload copy and its `shell.json` entry return after every replay, and a
  plugin `Service.qml` rewrites `~/.local/share/applications/<app>.desktop` at
  every shell start — so the installed app's entry silently reverts. Name that
  when installing, and leave the payload edit for the image build.
- **Retiring the plugin is its own step, and a safe one.** `omarchy plugin
  disable <id>` edits `shell.json` through the running shell
  (`shell setPluginEnabled`), so the bar stays up and only the item disappears;
  the plugin directory stays on disk, nothing is deleted. Its own teardown is
  marker-scoped, so the app's installed launcher entry (no marker line) survives.
  Confirm all three: `omarchy plugin list --json` → `enabled:false`,
  `omarchy-shell <target> status` → `Target not found.`, and the `.desktop` still
  naming the app. Recipe: the reference's §7, "Retiring the plugin".
- **A `service` plugin needs its target taken back**, not just a window: every
  in-tree `omarchy-shell <target> …` call has to be repointed at the launcher,
  and the plugin's own updater has to become `git pull` in the checkout. See the
  reference's "When the plugin was a service".
- **Verify through the app's own IPC `status()`, not pixels**, plus
  `hyprctl clients` — a window that maps but renders nothing is the failure mode
  here, and it is usually a helper that exited early.

## Scroll behaviour: why a list will not move

Qt Quick `Flickable` — and therefore `ListView`/`GridView`/`ScrollView` — handles
mouse-wheel events natively, so a plain list scrolls with no extra code. Two
things stop it, and both appear in shell code:

- **`interactive: false`** — `QQuickFlickable::wheelEvent` returns early when the
  Flickable is not interactive, so wheel *and* touchpad input is dropped
  entirely. A non-interactive grid is paged on purpose: move with arrows (which
  turn pages at the edges) and PageUp/PageDown. Fixing it means `interactive:
  true`; adding a `WheelHandler` also works, since it sees the event first.
- **`WheelHandler { acceptedDevices: PointerDevice.TouchPad }`** is deliberate —
  mouse wheel is left to the Flickable. Do not widen it to mouse; that
  double-scrolls.

Touchpad needs the handler because `pixelDelta.y` carries the fine-grained
motion; `event.angleDelta.y / 120 * step` is the mouse-wheel fallback. Omarchy
wraps the pair in `Commons/Util.qml`: `wheelScroll(flick, event, step)` +
`clampContentY`.

Beware the ambiguous name — "the app launcher won't scroll" maps to three
surfaces with three different answers: `SUPER+SPACE` Omarchy menu
(`shell/plugins/menu/Menu.qml`, ListView + WheelHandler, scrolls),
`SUPER+ALT+SPACE` dock apps grid (`shell/plugins/dock/AppGrid.qml`, GridView,
scrolls), and the fullscreen `omarchy launcher` grid
(`shell/plugins/launcher/Launcher.qml`, `interactive: false`, paged by design).
Ask which key was pressed before explaining, then answer one line per surface.

## Diagnosing "this stopped working after the update"

Read the shell that is installed. Grep the packaged QML under
`/usr/share/omarchy/shell/plugins/<plugin>/` for the mechanism (`WheelHandler`,
`interactive`, `ListView`, `GridView`, `Keys.`), state what the code does, and
stop: a handful of file reads, then a short answer. Do not spend the turn on
git archaeology to explain local behaviour.

Upstream git tags are not the payload. On the omedora rebase `omarchy version`
prints "rebased on Omarchy <ver>" and the package can ship shell plugins that
are absent from the public mirror, so a 404 or an empty tree there proves
nothing about the running shell. `rpm -qf <path>` names the layer a file came
from when the provenance matters.

## Guidelines

### Do
- Start small: one bar, then add widgets before a full shell.
- Use official examples and existing user configs as references ( configs vary widely and many are outdated).
- Reference the [QML Language Reference](https://quickshell.org/docs/guide/qml-language) and [QtQuick type index](https://quickshell.org/docs/guide/qml-language).
- Use `qs -v` to see internals while debugging.

### Don't
- Don't expect CSS-like layout; QML uses a scene-graph model (Item tree + layout + `anchors`/`width`/`height`).
- Don't ship configs without testing for both Wayland and X11 if targeting both.
- Don't rely on AUR/Home-brew fastest updates; Qt upgrades can break Quickshell (AUR warning path exists).

## References

- [quickshell.org (docs)](https://quickshell.org/)
- [About Quickshell](https://quickshell.org/about/) — integrations list, is-it-for-me
- [Usage Guide](https://quickshell.org/docs/guide/) — install, guided intro, QML overview, size/position
- [QML Language Reference](https://quickshell.org/docs/guide/qml-language) — syntax, bindings, signals
- [Official Examples](https://git.outfoxxed.me/quickshell/quickshell-examples) — code samples
- [Debian man page](https://manpages.debian.org/unstable/quickshell/quickshell.1.en.html) — quick reference
- [GitHub source](https://github.com/PlusieursFr0mage/quickshell) — reference implementation (separate from omedora's build)
- `templates/minimal-bar/` — copy-paste minimal bar config (`shell.qml`) to run with `qs -c mybar`
- `references/omarchy-panel-plugin.md` — Omarchy panel-plugin skeleton + reusable console components
- `references/panel-plugin-to-app.md` — forking a panel plugin into a standalone app (config root, `qs.*` links, quit-on-close, single instance, launcher)
