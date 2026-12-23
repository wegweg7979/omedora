---
name: hyprland-config
description: "Hyprland config and monitor/DPMS power-churn triage."
version: 0.4.0
author: Hermes Agent
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [desktop, hyprland, omarchy, wayland]
    related_skills: [omarchy]
---

# Hyprland Configuration Skill

Configure Hyprland (wayland compositor). Based on the Omarchy Hyprland layout.

## When to Use

Use this skill when the user asks to:
- Configure Hyprland (wayland compositor) settings
- View or edit hyprland.lua, monitors.lua, input.lua, bindings.lua, looknfeel.lua, or autostart.lua
- Set up keybindings, monitors, window rules, or workspace rules
- Debug Hyprland configuration errors with hyprctl
- Diagnose displays that blink, drop signal, or power-cycle (lock/idle/DPMS churn) - see [`references/monitor-dpms-churn.md`](references/monitor-dpms-churn.md)
- Turn floating-window titlebars on or off, or disable any Hyprland plugin that Omarchy's default config loads and re-enables (hyprbars) - see "Omarchy plugins: load order decides whether your override survives"
- Change window or terminal opacity / blur (window rules, terminal alpha), e.g. "make my terminal 80% opaque"
- Explain or fix workspace numbers on the bar, per-monitor workspaces, or workspace pills that act on the wrong screen - see the `omarchy-bar-modules` skill's per-monitor workspaces reference
- Edit a terminal emulator's own config (foot / alacritty / kitty / ghostty) - see [`references/terminal-appearance.md`](references/terminal-appearance.md)
- Make the palette follow the wallpaper (matugen / pywal / wallust style), or answer whether such theming already exists here - see [`references/dynamic-theming.md`](references/dynamic-theming.md)
- Resize the Omarchy bar (thickness, its text or its icons) without changing desktop-wide text size - see [`references/shell-bar-sizing.md`](references/shell-bar-sizing.md)
- Tell whether a daemon has injected a watcher into the compositor's Lua VM, or why a tool you already stopped is still visible on the IPC socket - see "Daemons that inject a Lua watcher into the compositor"
- Understand the Omarchy Hyprland config structure

Use `omarchy` skill for Omarchy-specific commands and workflows.

- Main config: `$XDG_CONFIG_HOME/hypr/hyprland.lua` (default `~/.config/hypr/hyprland.lua`)
- Module files: monitors.lua, input.lua, bindings.lua, looknfeel.lua, autostart.lua in ~/.config/hypr/
- Lua LSP stubs: /usr/share/hypr/stubs/hl.meta.lua

## File structure

The main config is hyprland.lua, which loads Omarchy defaults then requires modules:

- hyprland.lua - main config
- monitors.lua - display config
- input.lua - keyboard/mouse settings
- bindings.lua - keybindings
- looknfeel.lua - appearance (gaps, borders, animations)
- autostart.lua - startup apps

## Lua API

- hl.config({}) - global variables (general, decoration, animations, input)
- hl.monitor({}) - monitor rules
- hl.bind(key, action, opts) - keybinds
- hl.unbind(key) - remove binding
- hl.env(name, value) - env vars
- hl.gesture({}) - touchpad gestures
- hl.window_rule({}) - window rules
- hl.workspace_rule({}) - workspace rules
- hl.layer_rule({}) - layer rules
- hl.on("hyprland.start", fn) - run after start
- hl.dsp - dispatcher namespace (exec_cmd, focus, window, layout, workspace)
- o - Omarchy namespace (o.bind, o.launch_on_start, o.window)

## Syntax

- Config files are Lua
- Sections: name { ... }
- Colors: rgba(r,g,b,a), rgb(r,g,b), or 0xAARRGGBB hex
- Mod keys: SUPER, SHIFT, CTRL, ALT, CAPS, MOD2, MOD3, MOD5
- Config reloads on save; use hyprctl reload

## Examples

### General
```lua
hl.config({
  general = { gaps_in = 5, gaps_out = 20, border_size = 2, layout = "dwindle" },
  decoration = { rounding = 8, shadow = { enabled = true } },
  animations = { enabled = true },
})
```

### Monitors
```lua
hl.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
```

### Keybindings
```lua
hl.bind("SUPER + Q", hl.dsp.exec_cmd("kitty"))
hl.bind("SUPER + C", hl.dsp.window.close())
hl.bind("SUPER + SHIFT + S", hl.dsp.exec_cmd("grim"))
```

### Window rules
```lua
hl.window_rule({ name = "no-gaps", match = { float = false, workspace = "w[tv1]" }, border_size = 0 })
```

### Input
```lua
hl.config({ input = { kb_layout = "us", kb_variant = "intl", numlock_by_default = true } })
```

## Per-monitor workspaces and the focus gotcha (4.5+)

On Omarchy 4.5 every monitor owns a block of ten workspace ids
(`default/hypr/monitor-workspaces.lua`, state in
`~/.local/state/omarchy/monitor-workspaces`), the stock `omarchy.workspaces`
widget lists its own monitor's block, and `Super + 1-0` means slot N of the
focused monitor. Model, diagnosis and the widget swap in depth: the
`omarchy-bar-modules` skill's per-monitor workspaces reference.

Workspace dispatches target the **globally focused** monitor by default, and a
`workspace`/`focusworkspace` dispatch on an id that is *already open on another
monitor* follows it there — so clicking a workspace pill can flip focus to the
other screen even if you focus the clicked monitor first.

- `hl.dsp.focus({ workspace = N })` acts on the currently focused output; if N's
  workspace is open elsewhere it jumps to that monitor. Focusing the monitor first
  (`hl.dsp.focus({ monitor = "<connector>" })`, accepts a name or l/r/+1/-1) is
  necessary but **not sufficient** to stop the jump.
- **Do not pin workspaces to outputs with
  `hl.workspace_rule({ workspace = "N", monitor = "HDMI-A-1" })` on 4.5+.** That
  was the 4.0-era fix for the jump, and it now fights the per-monitor blocks:
  Hyprland keeps the pinned ids alive on those monitors while block tracking
  treats them as another monitor's, so every reconcile renumbers them and the
  bar's workspace list churns (numbers appearing and disappearing). Reach for
  `o.workspaces.focus(slot, monitor)` when a pill must act on a named screen,
  and treat an existing pin block in `monitors.lua` as something to remove.
- Omarchy's `hyprctl dispatch "..."` wraps the arg as Lua (`hl.dispatch(...)`), so raw
  dispatcher names (
  `focusworkspaceoncurrentmonitor`, `workspace 3`) error — you must pass an
  `hl.dsp.*` expression. `focusworkspaceoncurrentmonitor` is **not** exposed in
  `hl.dsp`, so you cannot reach it this way; use workspace rules instead. Quote the whole
  expression: an unquoted `class:^(app)$` is a bash syntax error before hyprctl ever sees it.
  A window selector also accepts `address:0x…` (verified with
  `hl.dsp.window.move({ window = "address:0x…", workspace = N })`) — reach for it when two
  windows share a class and the class alone is ambiguous.
- Workspace rules only move empty/new workspaces; an *occupied* workspace already on
  the wrong monitor stays put after `reload` and the `workspace` dispatch follows it.
  To migrate it: `hyprctl dispatch "hl.dsp.workspace.move({ workspace = '2', monitor =
  'HDMI-A-1' })"` (verified working).
- The stock `omarchy.workspaces` widget is per-monitor on 4.5: it maps its own
  connector to a block read from the state file, so each bar lists its own
  screen. A pre-4.5 clone (`thord.workspaces` here) derives its list from
  `hyprctl workspacerules` plus what is on its monitor — with no rules left it
  lists 1-5 plus every open workspace on
  **every** bar, so both bars show both monitors' ids and keep churning. That is
  a symptom of the version mismatch, not a per-monitor feature; the fix is
  `omarchy plugin enable omarchy.workspaces --after omarchy.menu` plus
  `omarchy plugin disable <clone-id>`. Edit a *user* clone
  (`~/.config/omarchy/plugins/<id>/Workspaces.qml`), never the packaged copy.
  Plugins hot-reload on save; force with `omarchy-shell shell rescanPlugins`.
  On Omarchy, `hyprmoncfg` is a separate tool that manages workspace→monitor
  rules (not installed on this box) — don't double-manage rules if it gets
  added, and on 4.5 its rules are the thing to remove.

## Layout per workspace (4.5+)

4.5 owns the layout per workspace and the bar shows which one each workspace
uses, so a global layout setting is no longer "the default layout":

- `Super + L` cycles the focused workspace through tiling (dwindle), scrolling
  and floating (`Super + Alt + L` backwards), and records the choice per
  workspace id in `~/.local/state/omarchy/workspace-layouts/<id>.lua`; the active
  entry on the bar renders that layout's glyph instead of its digit, and
  clicking it cycles.
- Set the default for workspaces that have no record of their own with
  `omarchy hyprland workspace layout default <dwindle|scrolling|floating>` (it
  writes `…/workspace-layouts/default.lua`). Only when that file is absent does
  4.5 fall back to Hyprland's own `general.layout`.
- **Do not force `general.layout` in `~/.config/hypr/looknfeel.lua` as the way to
  pick the default layout.** It is the 4.0 way, it loses to any per-workspace
  record, and it reads as a leftover: the fresh file is the stock commented
  template plus whatever the user picked through the UI. Removing one means
  restoring that template (`/usr/share/omarchy/config/hypr/looknfeel.lua`, which
  is what the image seeds into `/etc/skel`) rather than deleting the file, then
  `hyprctl reload` and confirm with `hyprctl getoption general.layout -j`.
- Records outlive the workspace they described. A stale `<id>.lua` for an id that
  is not currently in use applies again if that id comes back — and under the
  per-monitor block model an id changes owners when monitors are swapped — so
  read `~/.local/state/omarchy/workspace-layouts/` before blaming the default.

## Omarchy plugins: load order decides whether your override survives

Some window behaviour is a native Hyprland plugin that Omarchy's own config loads and
configures on **every** config pass, not a rule you can add beside it. Floating titlebars
are the example: `/usr/share/omarchy/default/hypr/workspace-modes.lua` loads
`/usr/lib/omarchy-hyprland-titlebars/titlebars.so` (Vaxry's hyprbars) and sets
`plugin.hyprbars.enabled = true` each load, then tags every window `omarchy-titlebar` so
any floating window draws a 30 px bar. There is no `omarchy` command for it and no file
under `~/.local/state/omarchy/toggles/hypr/` — grep the packaged defaults before promising
a toggle exists.

- **The override has to run after `require("default.hypr.toggles")`**, because that require
  is what pulls `workspace-layouts` → `M.apply()` → the plugin's own config. The tail of
  `~/.config/hypr/hyprland.lua` is the place; the same line in `looknfeel.lua` is
  overwritten silently, since modules take effect in the order hyprland.lua requires them.
- The plugin re-arms itself on every load, so your `false` in a later pass is the last word.
  Generic shape: `hl.config({ plugin = { hyprbars = { enabled = false } } })`.
- **Verify with `hyprctl getoption plugin:hyprbars:enabled`** (`bool: false`, `set: true`).
  `hyprctl plugin list` still lists a merely-disabled plugin — presence is not enabled-ness.
- `luac -p ~/.config/hypr/hyprland.lua` before `hyprctl reload`: a syntax error leaves the old
  config running, which reads as "the edit did nothing".
- Do **not** delete or stash the `.so`: `/usr` is read-only on bootc/ostree and the file is
  package-owned.
- The change lands on windows as they map or remap, so a window already floating may keep its
  bar until it is floated again or reopened. Say that instead of killing the user's windows.
- Leave a comment at the edit saying what re-enables it, and back the file up
  (`hyprland.lua.bak.$(date +%s)`) like any other hypr config change.

## Where bindings actually live (read before claiming "nothing is bound")

`~/.config/hypr/bindings.lua` ships as commented examples only, so grepping it proves
nothing. Omarchy's real defaults are one file per topic in
`/usr/share/omarchy/default/hypr/bindings/*.lua` (`dictation.lua`, `media.lua`, ...),
loaded via `require("default.hypr.omarchy")`; a personal file that is all comments is
the normal state. Read the live list instead:

```bash
omarchy menu keybindings --print        # descriptions included
# agent shell: hyprctl needs the compositor env
SIG=$(ls -t /run/user/$UID/hypr | head -1); export HYPRLAND_INSTANCE_SIGNATURE=$SIG XDG_RUNTIME_DIR=/run/user/$UID
hyprctl binds | grep -B6 -i "<description substring>"   # modmask/description per bind
```

Adding a binding the agent can actually prove (no keyboard input available):

```bash
# Which single letters are still free for one modifier mask?
# 64 SUPER · 65 SUPER+SHIFT · 68 SUPER+CTRL · 72 SUPER+ALT · 76 SUPER+CTRL+ALT
hyprctl binds -j | jq -r '.[] | select(.modmask==65 and (.key|length)==1) | .key' | sort | tr '\n' ' '
```

- `o.bind("<KEYS>", "<Description>", "<command>")` takes a **command string**;
  `default/hypr/helpers.lua` expands it with `hl.dsp.exec_cmd(...)`. A plain
  string is the right form for launching an app; the table form
  (`{ launch = 'cmd "$(arg)"' }`) only exists for quoting.
- **The table form is a fixed vocabulary, and each key means something different
  from what it reads like.** `helpers.lua`'s `command_from` maps `{ omarchy = "x" }`
  to `omarchy-launch-x` — NOT the `omarchy x` route — plus `{ menu = id }`,
  `{ panel = plugin.id }` (→ `omarchy-shell shell toggle <id>`), `{ audio = dir }`,
  `{ brightness = dir }`, `{ ipc = "target.method" }`, `{ tui = cmd }`,
  `{ webapp = id }`, `{ focus + launch }`. So binding an `omarchy` *subcommand*
  (`omarchy read --clipboard`, `omarchy theme next`) must be a **plain command
  string**; the table form would look for a `omarchy-launch-read` that does not
  exist and the key dies silently. Read `command_from` before inventing a table.
- **Packaged (default) bindings are a shared namespace with a test that enforces
  it.** Adding one to `default/hypr/bindings/*.lua` in the fork needs
  `test/shell.d/hyprland-binding-conflicts-test.sh` to pass, and that test fails
  on a chord already taken by a *different* module — so list the taken chords
  across the whole tree (`grep -rhoE 'SUPER \+ SHIFT \+ [A-Z0-9]+' default/
  --include="*.lua" | sort -u`), not just the file being edited. On this desktop
  every plain `SUPER+SHIFT+<letter>` was already claimed (C=calendar, M=music,
  W=omawrite…), so fork additions tend to land on `SUPER+ALT+SHIFT+…`.
- **A new bindings file only loads if it is registered.** `default/hypr/omarchy.lua`
  requires each module by name; put fork additions in their own file plus one
  `require_optional.module("default.hypr.bindings.<name>")` line there, rather
  than editing an upstream file (which an upstream sync then collides with).
  `luac -p` both files before committing — a Lua syntax error here means the
  whole default keymap silently fails to load at login.
- **Test the binding the way the bind runs it**, not by running the command in a
  shell — that proves neither the dispatcher form nor the compositor's `PATH`:
  `hyprctl dispatch 'hl.dsp.exec_cmd("<command>")'` → `ok`, then check the app
  actually appeared. Bare `hyprctl dispatch exec <command>` is a Lua parse error
  on 0.56.2 (the arg is wrapped as `return hl.dispatch(...)`), so it proves
  nothing either way.
- Confirm registration and no duplicate: `hyprctl binds -j | jq '.[]
  | select(.description=="<Description>")'` — one entry, the expected modmask.
  `hyprctl reload` applies a bindings-only edit live; the bar and shell keep
  running (unlike `omarchy restart shell`), but it does remap the desktop
  briefly, so say so before doing it to someone who is mid-task.
- Personal app bindings go at the end of `~/.config/hypr/bindings.lua`, after the
  tool-written blocks (`-- flea --default: begin/end`), so regenerating those
  cannot drop yours, each with a one-line comment saying why the key exists.

Dictation is bound by `default/hypr/bindings/dictation.lua` **only when
`omarchy-default-dictation` names an installed backend**: `ALT + SPACE` toggles,
holding `Alt_R` is push-to-talk (`bind_hold` start/stop with `ignore_mods`). With that
in place the backend's own hotkey stays off on purpose — voxtype's
`[hotkey] enabled = false` in `~/.config/voxtype/config.toml` is expected, and the
toggle to bind elsewhere is `omarchy dictation toggle` (or `voxtype record toggle`
directly). `voxtype setup compositor` is the fix if the held ALT modifier leaks into
typed output.

Disabling the backend (user asked for dictation off, keep it reversible):

```bash
systemctl --user disable --now voxtype.service     # daemon + its OSD die, no desktop disruption
cd ~/.config/omarchy/defaults && cp -p dictation dictation.disabled-voxtype.bak && : > dictation
```

An empty/absent `~/.config/omarchy/defaults/dictation` makes `omarchy-default-dictation`
exit 1, which is precisely what `dictation.lua` tests, so the binds stop being created —
no `/usr` change, no image rebuild. The keys stay bound in the **already running**
compositor until the config is loaded again, so ask before reloading (it remaps the
live desktop): `omarchy-restart-hyprctl`, or just let it happen at next login. The
systemd unit the backend installed is `~/.config/systemd/user/voxtype.service`, so
re-enabling is `printf 'voxtype\n' > ~/.config/omarchy/defaults/dictation && systemctl
--user enable --now voxtype.service` plus a model download. `~/.config/voxtype` is
recreated on first run; `~/.local/share/voxtype/models/` holds the ~141 MB whisper model.

## Daemons that inject a Lua watcher into the compositor

Some Hyprland companions (hyprglaze and friends) never poll the IPC socket: at
startup they install a Lua watcher into the compositor's Lua VM with `hyprctl
eval`, and that watcher pushes their state onto socket2 as `custom>>…` events.
Four things follow, all measured on 0.56.2:

- **Stopping the process does NOT remove the watcher.** The daemon's own exit path
  only cleans up its Zig state, so the timer and its heartbeat keep running in the
  compositor. They disappear only when the Lua state is recreated, i.e. on a config
  reload. Counted with the daemon dead: 3 watcher events in 6 s; after `hyprctl
  reload`: 0 in 8 s. So the "off" half of any toggle is **stop + reload** — and a
  second stop with nothing running should skip the reload rather than remap the
  desktop for nothing.
- **Start needs no reload**: a daemon launched after a reload re-installs its own
  watcher (events resume, surface renders).
- **`omarchy-restart-hyprctl` is literally `hyprctl "(--instance 0)" reload`** — the
  `--instance 0` fallback is why it still works from a menu, where
  `HYPRLAND_INSTANCE_SIGNATURE` is not exported. Prefer it over bare `hyprctl reload`
  in anything user-facing; both drop the watcher.
- **Detect the injection instead of guessing:** run
  [`scripts/hypr-ipc-watch.py`](scripts/hypr-ipc-watch.py) (socket2 event counter that
  splits out a given prefix) with the daemon down — a non-zero count means a watcher
  is still installed. It is also the cheapest way to tell whether a state-pushing
  tool is alive at all.

Prerequisites for this class of tool, worth checking before promising it works:
**Hyprland 0.55+ configured with `hyprland.lua`** (they refuse a classic
`hyprland.conf`), and a compositor whose `hyprctl eval` works — `hyprctl eval
'return 42'` → `ok`.

A background-layer daemon added beside Omarchy's own background surface does not
need `omarchy.background` disabled: both sit at layer level 0 and the one mapped
later is the visible one, which `hyprctl layers` shows as the order of the
`namespace:` lines. Stopping it reverts the wallpaper with nothing to restore.

## hyprctl commands

- hyprctl monitors all
- hyprctl clients
- hyprctl dispatch reload
- hyprctl configerrors

### Reading the JSON (identifying a window, cropping a screenshot)

- **`hyprctl clients -j`'s `.monitor` is Hyprland's monitor ID, not an index into the
  `hyprctl monitors` array.** Match it against `.id` (`.[] | select(.id == $id)`) before
  using a client's geometry — e.g. to turn a window rect into a `grim -o <monitor>` crop.
  Against the wrong monitor the crop is offset by that monitor's origin and captures the
  other screen's pixels (or nothing), which reads as a broken script rather than a wrong
  key.
- A client's `at` is in the **global** layout, so subtract the monitor's `x`/`y` before
  cropping a single-monitor capture; the scale for logical→physical comes from
  `hyprctl monitors` (`grim -o` gives physical pixels, `grim -g` takes logical).
- Confirm a mapping the cheap way: `hyprctl clients -j | jq '.[] | select(.title=="<title>") | {class,present_id:.pid,floating,size,monitor}'`.
  A Quickshell app shows as `class: org.quickshell` and tiles like any other window.

## Opacity and blur

Omarchy already sets window opacity: `/usr/share/omarchy/default/hypr/windows.lua` opts
every terminal in with `o.transparent_window({ tag = "terminal" })` (plus a few apps by
class), and `default/hypr/helpers.lua`'s `o.transparent_window(match, opacity)` appends
`opacity = <active> <inactive>` (default `"0.985 0.96"`) together with the tag
`+transparent-window`; apps opt out with `-default-opacity` in
`/usr/share/omarchy/default/hypr/apps/<app>.lua`. Read the deployed `windows.lua` before
quoting a tag name or a number - both change between releases. A live foot window proves
it matched: `hyprctl clients -j` shows `tags: ["terminal*", "transparent-window*"]`.

Two directions, and they are not the same call:

- **Opt an app OUT** of the desktop-wide tag when it should be opaque or carry its own
  number: `o.window("<class>", { tag = "-default-opacity", opacity = "0.8 0.8" })`.
- **Opt an app IN** to Omarchy's standard transparency:
  `o.transparent_window("<class>", "<active> <inactive>")` in
  `~/.config/hypr/looknfeel.lua` — that file ships this call commented out as the
  documented example. It tags the window `+transparent-window`, which is what
  **Appearance → Windows → Window Opacity** then drives, so the app follows the
  desktop-wide control instead of carrying a private number of its own. Adding or
  changing the line needs `hyprctl reload config-only`; commenting it out reverts the
  app to opaque.

Always-on rules when a user asks for a specific opacity:

- **An app's own alpha multiplies with that rule**, so the number they asked for is not what
  they will see: a terminal at `alpha=0.8` renders ~0.79 focused / ~0.77 unfocused. Report
  the effective value and offer the split - set the app alpha, or opt the app out of the tag
  and pin an explicit rule
  (`o.window("foot", { tag = "-default-opacity", opacity = "0.8 0.8" })`) - rather than
  presenting the requested number as the finished result.
- **Blur has two independent sources, and either one can be on while the transparency mode
  is still `transparent`.** The packaged `looknfeel.lua` ships `decoration.blur.enabled =
  false`, but the Glassy bar/dock toggles (`~/.local/state/omarchy/toggles/hypr/bar-glassy.lua`,
  `dock-glassy.lua`) each `require("default.hypr.glass")`, which turns blur on **globally**
  (`size 4, passes 2, xray false, brightness 0.75, vibrancy 0.35, noise 0.01`). Read the live
  state before saying anything about blur: `hyprctl getoption decoration:blur:enabled` plus
  `ls ~/.local/state/omarchy/toggles/hypr/` - and read the JSON's `bool` key, not `int`
  (`{"option":"decoration:blur:enabled","bool":true}`).
- **"Less transparent since the update" is almost never the alpha number.** Confirm the alpha
  is unchanged (user config and theme render), then look at what changed *behind* the window:
  a frosted backdrop reads as less transparent at identical alpha, and `glass.lua`'s
  `brightness 0.75` on top of it reads as milky. `omarchy-hyprland-window-transparency` with no
  argument printing `transparent` is not evidence blur is off. Per-window blur opt-out exists
  (`o.window("foot", { no_blur = true })`, as packaged `apps/battlenet.lua` uses it) but needs a
  reload plus reopened windows, and it must be checked on a new window against the client's own
  blur request (foot's `colors-dark.blur`) rather than assumed to beat it.
- **Read what is already applied before editing:**
  `grep -rn "opacity\|blur" /usr/share/omarchy/default/hypr/ ~/.config/hypr/`.
- **Never kill or relaunch the user's running windows or terminals to apply a change.**
  State that existing windows pick it up when reopened and ask before touching them - a
  reload is not worth a lost shell.
- Terminal-side appearance (alpha, fonts, colors) lives in the terminal's own config, which
  survives `omarchy theme set`; a window rule is global to that window class. Layout, gotchas
  and verified commands: [`references/terminal-appearance.md`](references/terminal-appearance.md).
- **A window rule lands when the window MAPS, not when the config reloads.** After adding or
  changing a rule for an app, that app's windows have to be reopened (or the app restarted)
  before it takes effect — never report success from the reload alone, and never restart the
  user's own windows to prove it.
- **Verify with `hyprctl clients -j`, not with a screenshot.** The `tags` field is the
  compositor's own record that a rule matched (`tags=['transparent-window*']`), and a rule
  that silently failed to apply cannot fake it. Screenshots are a broken instrument here: a
  `gl enable='yes'` surface answers `virsh screenshot`-style capture with `no surface`, and
  pixel-diffing a window before/after reported no change even for a rule that HAD matched —
  so a pixel diff proves nothing in either direction.
- **Do not try to set a window's opacity from the application on this stack.** Three routes,
  all dead, each for its own reason: `QWindow::setOpacity` is a no-op on Wayland (the protocol
  has no per-surface alpha); `hyprctl setprop` / `getprop` are stubbed and answer
  "unknown request"; and `hl.dsp.window.set_prop({ window = …, prop = "alpha", value = … })`
  answers `ok` to a property name that cannot exist (`prop = "not_a_prop"`) and to a field
  that cannot exist (`wibble = 1`) — so its `ok` carries no information whatever, and an app
  written against it would be lying to itself. When an app needs transparency, delete the
  app-side attempt and opt the window in from the compositor config instead.

## Where the palette comes from (and dynamic theming)

Hyprland's border and group colors are NOT set in `~/.config/hypr/looknfeel.lua`: they come from the
active Omarchy theme, whose generated `hyprland.lua` is pulled in by
`require_optional.module("omarchy.current.theme.hyprland")` in
`/usr/share/omarchy/default/hypr/omarchy.lua`. So "change the border color" is a theme edit
(`colors.toml`, rendered through `default/themed/hyprland.lua.tpl`) that survives `omarchy theme set` —
a `looknfeel.lua` override only fights the theme.

Always-on rules when a palette is involved:

- **`colors.toml` in the active theme is the single input** for every themed surface (Hyprland
  borders, bar, notifications, lock screen, terminals). Edit or generate that one file, then
  `omarchy theme refresh` — it re-renders the active theme in place, no theme switch needed.
- **No hook fires when the wallpaper changes.** `omarchy theme bg set|next` only repoints
  `~/.local/state/omarchy/current/background` and tells the shell over IPC, so a
  wallpaper→palette pipeline needs a systemd user **path unit** on that state dir, not an Omarchy
  hook.
- **Never hook or patch a packaged script** (`/usr/share/omarchy/bin/omarchy-theme-bg-next` and
  friends): an edit there is lost on the next image build, and on `fedora-ostree` `/usr` cannot be
  written at all.
- Per-app template overrides for every theme go in `~/.config/omarchy/themed/<config>.tpl`.
- Palette details (the 24 `colors.toml` keys, the matugen role mapping, wallpaper linking, prior
  art and the Fedora/matugen packaging options):
  [`references/dynamic-theming.md`](references/dynamic-theming.md).

## Bar and shell text sizing ("make the bar bigger, not all my text")

Token resolution path, worked numbers and the per-surface usage table:
[`references/shell-bar-sizing.md`](references/shell-bar-sizing.md). The rules that matter
before answering:

- **Bar thickness is `[bar] size-horizontal` in `~/.config/omarchy/shell.toml`, multiplied
  by `fontScale = base-size / 12`** while `[bar] scale-with-font = true` (the default).
  `scale-with-font = false` makes the `[bar]` numbers literal pixels. `size-vertical` is the
  same knob for left/right bars.
- **The bar's text is NOT sized by `size-horizontal`.** Text widgets read the global
  `font.body` / `bodySmall` / `caption` tokens; glyph icons read `bar.icon-font` / `icon-size`.
  There is no bar-only text token and no `bar.fontSize` in `shell.json` — do not offer one.
  Only custom `command` modules accept a per-widget `fontSize`.
- **Three honest options, in increasing blast radius:** `[bar] icon-*` (bar icons only) →
  `[font] body` (bar text plus every shell surface using that token: menu, launcher, panels —
  terminals and GTK apps untouched) → `[font] base-size` (all shell tokens) →
  `omarchy display text size N` (shell + GTK `text-scaling-factor` + terminal pt, in lockstep).
  Name the surfaces a token touches instead of calling it "bar only".
- **Bar height follows `base-size`, not `body`** — a `[font] body` bump alone leaves bigger
  text in an unchanged bar, so pair it with `size-horizontal` (or raise `base-size`).
- **`~/.config/omarchy/shell.toml` is watched** (`Color.qml` `FileView`, `watchChanges: true`),
  so hand edits apply live with no shell restart or reload — say that instead of reaching for
  `omarchy restart shell`.
- **Verify the result with `hyprctl layers | grep -A1 omarchy-bar`** (the `xywh` height is the
  resolved pixels on each output), not with a screenshot of the user's desktop.

## Pinning refresh rates

Refresh is part of the mode string: `mode = "1920x1080@120.00"` in `monitors.lua`.
Read `hyprctl monitors all` -> `availableModes` first: the requested rate must exist on
that panel (e.g. an Acer V227Q tops out at 100Hz while a Philips 27E1N1200A does 120Hz),
and a rate the panel does not advertise silently falls back rather than erroring.
Apply the same way as a move: edit `monitors.lua`, `hyprctl reload`, then confirm the live
rate with `hyprctl monitors` (`1920x1080@120.00000 at 1920x0`) and `hyprctl configerrors`.

## Moving/reordering monitors at runtime

The non-legacy (Lua) parser rejects live `hyprctl keyword monitor ...` AND
`hyprctl keyword eval 'monitor ...'` with "keyword can't work with non-legacy
parsers. Use eval." - a runtime monitor move is a dead end on a Lua config.
The working path is: edit `monitors.lua`, then `hyprctl reload`, then confirm
with `hyprctl monitors all` and `hyprctl configerrors`. `hyprctl reload`
briefly remaps the live desktop, so get permission first (see the always-on
rules under DPMS churn above).

To swap two monitors' physical positions, the wildcard rule
`hl.monitor({ output = "", position = "auto" })` does NOT encode order - it
auto-assigns by connector, so a reload returns to the same wrong layout. Pin
explicit per-output rules for each connector with literal `position` values
(after the wildcard, so they override it), e.g. the left monitor at `0x0`
and the right at `<width>x0`. Explicit rules persist across reboots; the
wildcard does not.

## Diagnosing monitor power / DPMS churn

Displays that blink, drop signal, or appear to power-cycle - especially while the session is locked
or idle - are diagnosed from Hyprland's own log plus the shell journal. Full procedure, counters,
decisive test, and fix order: [`references/monitor-dpms-churn.md`](references/monitor-dpms-churn.md).
Re-runnable timestamped capture (per-connector sysfs state + log-counter deltas + udev DRM events):
[`scripts/monitor-churn-capture.py`](scripts/monitor-churn-capture.py).

Always-on rules for that work:

- `HYPRLAND_INSTANCE_SIGNATURE` is usually unset in the agent's shell even while a session runs:
  `export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/$UID/hypr | head -1)`, then confirm with
  `hyprctl version` — take the signature from the TOP LEVEL of `…/hypr/`; listing one
  level deeper (`…/hypr/*/`) returns `hyprland.log` and hyprctl then cannot connect.
  Without it every `hyprctl` call fails with "HYPRLAND_INSTANCE_SIGNATURE not set".
  It is not in the compositor process's own `/proc/<pid>/environ` either — uwsm finalizes the
  variable out of the session — so mining it from process environments returns nothing; the
  socket directory name is the only reliable source.
- `/run/user/$UID/hypr/<sig>/hyprland.log` has **no timestamps** and is written through a
  fully-buffered pipe: count events in it, take timing from `journalctl --user -t omarchy-shell`,
  and never quote a wall-clock time for one of its lines.
- The Omarchy screen locker is a Quickshell ext-session-lock plugin (not hyprlock) and blanks the
  panels with `hyprctl dispatch dpms disable` 5 s after locking, while
  `misc:mouse_move_enables_dpms` / `misc:key_press_enables_dpms` are true by default - so the
  compositor re-lights DPMS on any input and the lock re-arms the blank timer. That pair is the
  usual mechanism behind "monitors power-cycle on a loop while locked".
- Anything that blanks or locks a live session (`hyprctl dispatch dpms disable`, `hyprctl reload`,
  `omarchy system lock`) interrupts the desktop Hermes is running inside: ask first, and do the
  read-only probing (`/sys/class/drm/*/status`, `udevadm monitor --subsystem-match=drm`, log
  counters) before it.
- Report proven counters separately from the inferred trigger - churn counts show what happened,
  not who started it.
- **Gate on the idle service first:** `omarchy-shell idle status` returns one JSON blob; if
  `enabled:false` / `stayAwake:true`, no timer in the shell is blanking anything and the whole
  lock/idle blank-wake path is out of play. Then a screen that "sleeps" was switched off by an
  action - find that action before measuring anything else.
- **Per-output off and global DPMS are different mechanisms, and only one is persisted.** Global
  blank is `omarchy-brightness-display off|on` -> `hl.dsp.dpms({ action = "disable"|"enable" })`
  (what the locker calls; it hits every output). One output off while it stays plugged in is
  `hyprctl eval 'hl.monitor({ output = "HDMI-A-2", disabled = true })'` - what the bar's monitor
  panel does. `hyprctl eval` changes the live config only, so a later `hyprctl reload` re-reads
  `monitors.lua`, which carries no `disabled` rule, and the display comes back: any reload-driven
  loop re-lights a screen the user switched off.
- **A display switched back on keeps its rule — `disabled = false` is enough.** Verified by
  cycling an output through the bar's monitor panel: after the re-enable `hyprctl monitors all`
  showed the pinned mode *and* position intact (`1920x1080@120.00000 at 1920x0`, exactly what
  `monitors.lua` names). Do not "fix" such a toggle by replaying mode/position/scale; the wrapper's
  claim that the rule survives is accurate.
- **A `disabled: true` read right after a toggle may be the OFF half of the cycle, not a failed
  re-enable.** Take the reading twice, or ask for the sequence (off then on? once or twice?), before
  writing a fix — one snapshot after the action cannot distinguish "the enable did not take" from
  "he has not enabled it yet". Re-read `hyprctl monitors all` immediately before quoting state at
  all: it changes under you while the conversation is still going.
- **Journal greps match the agent's own tool output.** `journalctl --user … | grep -i monitor`
  returns the `bash -c` lines of your own commands (they land in the user journal), which reads as a
  wall of self-inflicted hits. Filter by the owner instead: `journalctl --user -b -o short-iso
  _COMM=Hyprland _COMM=quickshell _COMM=hyprctl` (repeat the match to OR) — and keep `-o short-iso`
  so you know which process spoke. Hyprland's own monitor add/remove lines are below the level the
  journal keeps by default, so the shell's lines are often the only witness to a monitor event.
- **Capture before asking him to reproduce it.** Start
  `journalctl --user -b -f -o short-iso _COMM=Hyprland _COMM=quickshell | tee <scratch>/cap.log`
  as a background process with `notify` patterns for the words that matter (`monitor`, the plugin
  id, an error word). It idles for free and turns "I had some errors" into a quotable line; kill it
  when he says the investigation is done.
- **A first-cycle quickshell warning is bookkeeping, not a fault:**
  `WARN quickshell.hyprland.ipc: Got removal for monitor "X" which was not previously tracked`
  fires when the shell never saw that output *added* — typically a display that was off when the
  shell started or rebuilt its list. It is one-shot: the next clean cycle logs nothing, Hyprland
  logs nothing, `hyprctl configerrors` is empty. Say that instead of patching the panel.
- **`~/.config/hypr/*.lua` ship as commented templates.** Grepping them for `dpms`/`misc` and
  finding nothing proves nothing - the effective values come from `/usr/share/omarchy/default/hypr/`.
  Read the packaged file, or ask the compositor: `hyprctl getoption misc:mouse_move_enables_dpms`.

## Tips

- Split config into files, require them
- Use pcall(require, ...) for missing modules
- Set omarchy_default_bindings = false before loading Omarchy defaults
- Unbind then rebind to change an existing key
- Layouts: dwindle (default), master, scrolling
- Reading `/usr/share/omarchy/` (bin scripts, default configs, packaged shell QML) is safe and the
  fastest way to learn how a command or the lock/idle path actually behaves; never edit it - it is
  package-owned and overwritten on update.
- New Omarchy desktop-customization lessons belong in THIS skill: the `omarchy` skill can be read
  with skill_view but skill_manage refuses it (not in the active profile), so patches against it fail. Bar/widget-specific lessons go to the `omarchy-bar-modules` skill instead.
- Comments you add to a user config file must state only what you verified against the real config
  (read the shipped defaults / man page first). Do not assert runtime behavior such as "blur shows
  through" without checking that it is enabled.