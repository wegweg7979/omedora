---
name: omarchy-bar-modules
description: Adding Omarchy bar widgets, modules, or menu rows.
version: 1.0.0
author: Hermes Agent
license: MIT
metadata:
  hermes:
    tags: [omarchy, quickshell, hyprland, status-bar, qml]
    related_skills: [omarchy, hyprland-config]
---

# Omarchy Shell: Bar Modules and Widgets

## When to Use

- Adding, changing, or removing a widget or control on the Omarchy bar.
- Writing a bar-widget plugin (`manifest.json` + entry-point QML).
- Adding a row or dynamic provider to the Omarchy menu.
- Debugging why a bar control does not appear (battery-gated widgets, hidden
  `command` modules, QML errors).
- Changing the bar/widget defaults of the omedora (Fedora) fork.

For adding a control to the Omarchy status bar (Quickshell under
`/usr/share/omarchy/shell` or an omedora fork), writing a bar widget plugin, or
adding a row to the Omarchy menu. The `omarchy` skill is the general end-user
guide; this one holds the implementation detail it does not carry.

## Cheap path: a `command` module in shell.json

```json
{ "id": "vpn", "type": "command", "exec": "~/script --status",
  "interval": 5, "tooltip": "VPN", "onClick": "~/script --next",
  "onRightClick": "~/script --menu" }
```

- Lives under `bar.layout.<left|center|right>` in `~/.config/omarchy/shell.json`;
  that file hot-reloads on save. `exec` runs via `bash -lc` (`$HOME` expands).
- Output: plain text, or Waybar JSON `{"text":"…","tooltip":"…","class":"active"}`.
  `class: "active"` paints the glyph in `bar.urgent`.
- Printing an empty `text` (no `keepSpace`) hides the module — the only way a
  command module can choose not to appear on a given machine.
- PITFALL: every command module logs `TypeError: Cannot assign to read-only
  property "moduleName"` (`Bar.qml` `injectProps()` assigns injected props onto
  `CustomCommandModule`, whose `moduleName`/`settings` are readonly). Harmless,
  but it fires on every shell.json save — ship a QML widget when the result is
  meant to be permanent.
- Read errors with `journalctl -t omarchy-shell --since "-60s"`. The shell is
  NOT a systemd unit; the journal identifier is `omarchy-shell`.

## Pitfall: a widget that renders itself invisible

Some first-party widgets size their visibility off their own content, so a
failed data fetch reads as "the widget was removed": `omarchy.weather`'s
BarWidget is `visible: panelLoader.item && panelLoader.item.label !== ""`. When
`~/.local/state/omarchy/settings/weather.json` carries coordinates
(`hasConfiguredCoordinates`), **only** the open-meteo daily fetch sets that
label; wttr.in can no longer fill it, so if the open-meteo request fails the
pill disappears while the layout stays correct (`omarchy plugin list` shows it
enabled, `omarchy-shell shell listPlugins` has no per-widget label to read, and
the journal stays clean — Process stderr is not logged).

Diagnose by replaying the widget's own request instead of reading QML: grep the
panel for its `curl` command, run it verbatim, and check the HTTP code. Known
trigger: open-meteo's edge answers **403 to a `curl/*` User-Agent on
`&timezone=auto`** (verified: same URL 200 with a browser UA, a custom UA, or no
UA, 403 with `curl/8.5.0`; UA-less without `timezone=auto` also 200).

Immediate fix from `$HOME` only (no image rebuild): drop the coordinates,
keeping the place name — `omarchy-weather-location --set "Newark on Trent"`
writes `{"name": ...}` alone, which flips the label source back to wttr.in.
`--clear` (deletes the file) also works but hands the place to IP auto-detect, so
it follows a VPN. The lasting fix is upstream's: drop the
`if (!root.hasConfiguredCoordinates)` guard around the wttr.in label assignment
so either provider can fill an empty icon (open-meteo still wins once it
answers) — that is upstream Omarchy code, so stage it in the omedora tree, never
in `/usr`.

A hurunagus host also carries a local delta on top: an identifying `-A` on both
Open-Meteo calls in the panel (`dailyForecastProc`, `geocodeProc`), because the
edge rejects curl's own UA on `timezone=auto` outright. That delta is what keeps
Open-Meteo data (day/night glyph, the panel's 3-day strip) alive on those
machines until upstream sends a UA of its own — a rebase that drops it loses
those two and leaves the pill riding on wttr alone, which the fallback fix no
longer hides but does keep visible.

Expect the failure to look sudden and unrelated to any local change: the fetch
failure paths keep `report`, `dailyForecastReport` and `label`, retrying without
clearing them, so a shell that fetched once keeps a stale icon through failed
refreshes and the pill only disappears on the next shell start (an image update
plus reboot, a theme/migration restart). Check the shell's start time before
blaming whatever was last edited.

**A provider fallback is not a fix for the blocked provider.** Once either
source can fill the icon the pill stops vanishing — but if the rejected provider
keeps rejecting, the widget is riding on the OTHER one alone, with zero real
redundancy, and the day/night glyph plus the open-meteo forecast stay lost. So
after carrying the fallback, re-test BOTH provider URLs from the shell's own
curl invocation and say which sources are actually live, rather than calling the
issue closed. Only the second fix — an identifying `-A` user-agent on the
open-meteo calls, which open-meteo's docs ask for — restores two working
sources.

## Bar widget plugin

Third-party: `~/.config/omarchy/plugins/<id>/{manifest.json, <Entry>.qml}`.
Manifest needs `schemaVersion`, `id`, `name`, `version`, `author`,
`kinds: ["bar-widget"]`, `entryPoints.barWidget`, and `barWidget`
(`displayName`, `description`, `category`, `allowMultiple`, optional
`defaultSection`, `defaults`, `schema`). Then `omarchy-shell -q shell
rescanPlugins`, `omarchy plugin list`, `omarchy plugin enable <id>` (writes the
layout entry at `defaultSection`).

**A popup widget is ONE plugin — the bar entry point may itself be the popup.** No
separate `panel`-kind plugin is needed: first-party `omarchy.audio` declares
`kinds: ["bar-widget"]` with `entryPoints.barWidget = "panels/audio/Panel.qml"`, and the
payload's `thord.powerprofile/PowerProfile.qml` is the third-party template to copy —
a `Panel { moduleName; ipcTarget }` root holding the `BarIconButton` (glyph in `text` as
a `\uXXXX` escape, `slotSize: Style.bar.iconSlot * 2` when a label is shown,
`onPressed` → `root.toggle()`, right/middle click to cycle through values) plus an inner
`KeyboardPanel { owner: root; open: root.opened }` whose content is the popup, with a
`PanelKeyCatcher` for arrows/Enter/Escape. `Panel` supplies `opened`,
`open()/close()/toggle()` and the `IpcHandler`, so `omarchy-shell <ipcTarget> open`
drives the same popup from a script. A widget whose backing app is absent hides itself
with `visible: configured` + `implicitWidth/Height: 0`. Refresh in `onOpenedChanged`
(plus a slow Timer while visible for the glyph) and set the displayed value
optimistically, so the icon turns over on click rather than a poll later.

**A widget that needs a first-party service is a service fork, not a widget clone.**
The bar hands third-party widgets a *scoped* shell, and `firstPartyServiceFor`
through it only answers for services the plugin owns: ownership is
`resolveEnabledId(id) === "<plugin>"`, true only when the manifest carries
`omarchy.clonedFrom` to that id, and the fallback (`hasCurrentBarCapabilities()`)
is `manifestHasKind(manifest, "bar")` — true for the bar *option*, never for a
`bar-widget`. A widget that calls `firstPartyServiceFor("omarchy.media")` and gates
on `hasMedia` therefore renders nothing at all: the journal stays clean and
`omarchy plugin list` reports it enabled, which reads exactly like "the widget was
removed". Read the widget's QML before cloning it — if it reaches a service, clone
the service too: `kinds: ["service","bar-widget"]`,
`entryPoints: {"service": ..., "barWidget": ...}`, plus `omarchy.clonedFrom:
"<source id>"` so the audio panel, OSD and shell media shortcuts resolve to the
clone. A widget-only clone is safe only for widgets that never touch a service.

For a payload-shipped widget the layout entry in the payload's `shell.json` IS the
enablement — ship the plugin dir and that line together, aligned with where
`omarchy plugin enable` would insert it. When the widget edits another app's settings,
prefer writing THAT app's own config file and letting it hot-reload over restarting its
units; the worked-out contract (config path, key precedence, which keys have an upstream
writer, how lenient the parser is) is the "Settings surface" section of this agent's
fedora-atomic-hurunagus skill.

**The three QML mistakes a live shell catches and the static gates do not.**
`omarchy plugin validate` exits 0 and `qmllint-qt6` stays silent on all three;
the journal reports them by file and line right after `omarchy-restart-shell`,
and each is invisible until the popup is actually opened:

- `ScrollView is not a type` — the popup content needs
  `import QtQuick.Controls`; `qs.Ui`/`qs.Commons` do not re-export it. Copy the
  whole import block from `panels/monitor/Panel.qml` instead of guessing.
- `Cannot specify left, right, horizontalCenter, fill or centerIn anchors for
  items inside Row. Row will not function.` — a label with a trailing
  `ToggleSwitch`/`PanelActionButton` anchored to the right edge. The row still
  renders its items, badly, so the section reads as *empty* rather than broken.
  Use the hero pattern: an `Item` whose children are anchored to its edges.
- a `Column` inside the `ScrollView` sized `width: parent.width` — that is the
  flickable's *content* width, so it collapses to the column's own implicit
  width and every label truncates (`f…`, `S…`) with a wrapped hint going one
  word per line. Size it `width: scrollArea.availableWidth` (id the ScrollView).
- `Member "<x>" not found on type "double"` — an inline `component` whose `id`
  collides with a built-in property of its own base type: `id: scale` on an
  `Item` (also `rotation`, `opacity`, `state`, `x`, `parent`…). Inside a nested
  delegate the *property* shadows the *id*, so `scale.maxValue` reads the
  delegate's own `scale`, a number. qmllint DOES flag this one — grep its output
  for `missing-property` instead of filtering only for import noise. Rename the
  id (`gauge`) rather than qualifying, since the shadowing returns in every
  scope the component is nested in.

Same class, no lint help: **a JS parser must not use a falsy test for a
reading.** `if (!series) return null` threw away every real zero — clear-sky UV
0, 0.0 mm of rain, a 0% chance — as "missing", which reads on screen as a blank
cell that looks like a fetch failure. Test `=== null / undefined / ""`
individually, and unit-test the parsers against a real response in `node`
before wiring them into QML: `require()` the plugin's `.js` file and assert on
it, which is far cheaper than a shell restart per fix.

First-party (in an omarchy/omedora source tree):
`shell/plugins/panels/<name>/{Panel.qml, manifest.json}` with id
`omarchy.<name>` plus placement in the default `config/omarchy/shell.json`.

Native-looking pieces:

- `qs.Ui.Panel` — adds `open()/close()/toggle()` and the `IpcHandler` for
  `ipcTarget`; panels must expose `open(payloadJson)`/`close()`.
- The bar injects `bar`, `moduleName`, `settings`; `setting(key, fallback)`
  reads the widget's own shell.json entry.
- `qs.Ui.KeyboardPanel { anchorItem; owner; bar; open; focusTarget }` for the
  popup, `qs.Ui.PanelKeyCatcher` for keyboard (`moveRequested`,
  `activateRequested`, `closeRequested`, `tabRequested`). Layer namespace is
  `omarchy-keyboard-panel` — what the acceptance tests assert on.
- `Panel.barForeground` and `bar.fontFamily` work for first-party (Bar root) and
  third-party (PluginBarApi) alike.
- Data: `Process` + `StdioCollector`; poll with a `Timer` (`running:
  root.opened` while open, plus a slow one to keep the bar glyph current).

## A settings window plugin: bar widget + service + bash modules

A plugin that opens a *window* — a bar gear, a sidebar of pages, one JSON
document per page — is three layers, and confusing them is what makes a change
look like it did nothing:

- `Panel.qml` is the bar button only. `moduleName` must equal the manifest `id`;
  `omarchy plugin enable <id>` adds the layout entry the bar draws the gear from.
- `Service.qml` (`kinds: ["bar-widget","service"]`) owns the window, loads it on
  first use, and carries the `IpcHandler` the CLI drives. The window is not a
  `panel` entry point because `summon` on a bar-widget+panel plugin routes to the
  widget.
- `sections/<Page>Section.qml` never shells out; `lib/<topic>.sh` never knows
  what anything looks like. Each module answers subcommands (`state`, `poll`,
  `list`, `info <name>`, the actions) and prints one JSON document, and the page
  polls what it reports instead of standing in the state document.

Pitfalls, each measured:

- **Renaming a plugin id is a multi-file edit.** The id is the bar layout key, so
  it lives in `manifest.json`, `Panel.qml`'s `moduleName`, the plugin's own
  settings page, and every `lib/*.sh` that reads or rewrites `bar.layout`
  (`select(.id == "<id>")` for the gear's per-widget switches). A partial rename
  loads fine and silently reads nothing — every gear default comes back as if
  unset. Grep the whole tree for the old id before believing the rename landed.
- **A plugin copied into `~/.config/omarchy/plugins/` after start-up is not
  loaded by `rescanPlugins`.** The shell logs `quickshell.qmlscanner: Module
  path "<dir>" is outside of the config folder` and the plugin stays inert while
  `omarchy plugin list` reports it enabled. Only `omarchy-restart-shell` scans
  it. Editing a plugin that is already loaded does hot-reload — the restart is
  for a *new* plugin dir, not for every save.
- **`visible:` does not guard a binding.** `description: x.stagedVersion` beside
  `visible: x !== null` still evaluates and throws `TypeError: Cannot read
  property 'stagedVersion' of null` on every poll — row hidden, journal noisy.
  Normalise once on the page (`readonly property var imageUpdate: ok ? x : ({})`)
  and have the row read that.
- **An apostrophe inside a single-quoted jq program ends the program.** A comment
  such as `# the Flatpak's remote` inside `jq -Rc -s '…'` closes the quote, and
  bash reports `syntax error near unexpected token` several lines later, pointing
  at the wrong place. Keep jq-program comments apostrophe-free.
- **Verify from the installed copy, with counts.** `~/.config/omarchy/plugins/
  <id>/bin/<cli> <topic> list | jq length` against the machine's own numbers: a
  page reading 2 280 rows where the host has 2 170 rpms + 79 flatpaks + 31 mise
  tools is a bug findable without opening the window, and the inventory
  (`state`) must equal the table (`list`) or the card and the list disagree.

Porting such a plugin to a distro it was not written for — rpm/Flatpak/mise
instead of pacman, a staged image instead of a sync database, and what each Arch
concept becomes — is
[`references/plugin-distro-portability.md`](references/plugin-distro-portability.md).

## A full-screen panel plugin (a board, not a pill)

A standalone full-screen view is its own plugin (`"kinds": ["panel"]`), its root
a plain `Item` the shell hands `shell` + `manifest`, and it owns its window:
`opened` / `open(payloadJson)` / `close()`, with user dismissal routed through
`shell.hide(manifest.id)`. **A panel that is meant to be the whole app quits
instead of hiding:** replace that dismissal path with `Qt.quit()` and give the
window `onClosed`, or the conversion leaves an invisible process behind with the
audio still playing — the fork recipe (config root, `qs.*` import links,
single-instance launch, test-suite pruning, then packaging the app as a noarch RPM
for the image) lives in the `quickshell` skill as
`references/panel-plugin-to-app.md`. Use `qs.Ui.OverlayWindow { shown: root.opened }` so it
lands full-screen on the **focused** monitor (a bare `PanelWindow` maps once per
monitor), bind it with `o.bind(...)` + `hyprctl reload`/`configerrors`, and never
leave it open when reporting — exclusive keyboard focus locks the user out until
it is dismissed. **Find the board behind a nickname by architecture, not by
filename** — the user calls `user.weatherboard` *"huru wx"*, while the
"HURU-NEWS" digest is a separate HTML page, so the word "dashboard" says
nothing about which medium it is; read
`~/.config/omarchy/plugins/*/manifest.json` before assuming a form. Read
[`references/full-screen-panels.md`](references/full-screen-panels.md) before
building one: the host contract, the one-data-layer-two-views split, and the
block-character chart sizing rule all live there.

## Workspace widgets are a subsystem, not a label list

A workspace switcher on the bar is coupled to how the compositor numbers
workspaces, and Omarchy 4.5 changed that numbering. Before editing one, or
explaining numbers that come and go, read
[`references/workspaces.md`](references/workspaces.md): the per-monitor block
model, what the stock `omarchy.workspaces` widget renders, the `omarchy plugin
enable/disable` swap, and why pinning workspaces with `hl.workspace_rule` makes
the bar churn.

## Menu rows and providers

`~/.config/omarchy/extensions/omarchy-menu.jsonc` (user) or
`default/omarchy/omarchy-menu.jsonc` (source). Dotted ids imply hierarchy;
`provider: "<name>"` makes a submenu dynamic from the provider declared in
`shell/plugins/menu/Menu.qml` (rows are `label\tvalue\tcurrent`; the action
comes from the provider's `actionFor`).

`power-profiles` ships declared but referenced by no stock row, so one line adds
a working CPU power-profile picker to the menu:

```jsonc
"system.power-profile": {"icon":"\uf0e7","label":"Power profile","provider":"power-profiles"},
```

`omarchy menu summon <dotted.id|alias>` opens at a route; `omarchy menu refresh`
re-parses the JSONC without a shell restart.

## Why battery-less machines had no power-profile control

`omarchy.power` gates its whole panel on `visible: batteryPresent`, and the
`omarchy.battery` service only restores profiles on AC/battery transitions — so
a desktop/VM (`omarchy-hw-laptop` exits 1, no UPower battery) has neither, even
though `omarchy-powerprofiles-list/set` (`performance`/`balanced`/`power-saver`,
via the ppd/tuned-ppd PowerProfiles D-Bus API) works. Check `omarchy-hw-laptop;
echo $?` and `powerprofilesctl get` before blaming the shell.

## Verify on the live session

```bash
# Wayland env lives on the shell process, not on the agent's shell
tr '\0' '\n' < /proc/$(pgrep -f 'quickshell -n -p' | head -1)/environ |
  grep -E 'WAYLAND_DISPLAY|HYPRLAND_INSTANCE_SIGNATURE|XDG_RUNTIME_DIR'
# /run/user/<uid>/hypr/ also holds hyprland.log: take the signature directory
# that contains .socket.sock (ls -d /run/user/$UID/hypr/*/.socket.sock), not the
# newest entry by name, and export HYPRLAND_INSTANCE_SIGNATURE from it or
# hyprctl cannot connect.
grim -o HDMI-A-1 shot.png     # or grim -g "x,y WxH" for a bar strip
hyprctl layers                # which layer surfaces are mapped
omarchy-shell <ipcTarget> open   # direct verb; `shell call` needs 3 args
```

Inspect the pixels only when nobody in the conversation can see the screen — a
remote box, an image build, a headless VM: load the PNG with vision and ask about
clipping, tofu boxes, spacing, and which row is highlighted. On the user's OWN
desktop, verification is tool output (`hyprctl`, `omarchy plugin list`,
`journalctl -t omarchy-shell`): do not screenshot a screen the user is looking at,
and do not crop and re-crop it to read a label they can read themselves. Report
the state change instead.

**Measuring a bar widget from pixels, when the box IS remote.** Two diffs answer
"did it render" and "is it laid out" with nobody looking at a screen:

- *Does the glyph exist?* `omarchy plugin disable <id>` →
  `omarchy-restart-shell` → `grim -g "<bar strip>"` → enable → restart → grim
  again. The bbox of the difference is the glyph's slot (measured: 19x17 px for
  one icon, nothing else in the bar moving — which also proves the bar reflowed
  rather than shifted).
- *Is the popup laid out?* Shoot it open and closed and diff: the change is
  confined to the card (19.5 % of a 1920x1080 screen for a 380-unit card) and the
  bbox gives its size — 570x773 px = 380 dialog units at the shell's 1.5 scale,
  so a card far narrower than the dialog width means the content column
  collapsed.
- *Read the text at full resolution* rather than asking a vision model about a
  whole screen: crop the card bbox with PIL and OCR it, `tesseract <crop> -
  --psm 6` (upscale 2x first, `-colorspace Gray -normalize`). That is what
  confirms a truncation fix — the OCR reads `fluid` where it read `f...`.

`omarchy plugin list --json` reports `"active": false` for EVERY enabled bar
widget, first-party ones included: it is not a failed-to-load signal. `enabled`
plus a changed bar strip is the evidence.

**Check the bar is visible before believing a widget is missing.** A panel is
drawn ABOVE the bar and is opaque, so an open one — a full-screen board, a popup
— hides the whole strip: an owner reporting "the widget isn't in the bar" while a
panel is open is describing a screen with no bar on it. `hyprctl layers` counts
the mapped surfaces, so look for the panel's namespace and close it
(`omarchy-shell shell hide <pluginId>`) before touching the widget.

**Silence is not success — calibrate the probe.** A loaded panel owns its
`ipcTarget`, so `omarchy-shell <target> <method>` proves its Panel.qml was
instantiated. But an unknown target prints `Target not found.` and exits 1 while
a real one exits 0 with no output at all, so put a deliberately bogus target in
the SAME command to establish the failure text every time; without that, a silent
success and a silent failure are indistinguishable.

`omarchy-restart-shell` is safe to run over ssh: it re-derives the Hyprland
signature from `/run/user/<uid>/hypr/`, spawns the shell through Hyprland so it
inherits the session environment, waits for `shell ping` on a 60s deadline, and
refuses outright while the session is locked — so an exit 1 there means "locked",
not "broken".

## Showing a value beside a bar glyph (icon + text)

`BarIconButton` (qs.Ui) takes `labelText` for a label drawn next to the glyph;
the documented example is the battery percentage and `panels/power/Panel.qml` is
the reference: `labelText` = the value, **plus `slotSize: Style.bar.iconSlot * 2`
to make room**. The button's width is its `fixedWidth`, which BarIconButton sets
to `slotSize` and then centers glyph+label inside — so a label on an un-widened
slot overhangs its neighbours rather than widening the widget.

Changing one widget's rendering is a clone: `omarchy plugin clone omarchy.weather`
gives `~/.config/omarchy/plugins/<user>.weather`, disables the packaged widget and
enables the clone *at the packaged widget's exact position* in the layout (no
reordering to fix up). The clone is a FROZEN copy of the whole plugin: upstream
panel changes and any local carry (the Open-Meteo UA, the wttr fallback) do NOT
reach it, so copy those into the clone's own files and expect hand-syncing; a
change meant to last belongs in omedora (image) instead.

Verifying a bar-widget edit without looking at the screen: `omarchy plugin
validate <dir>`, `qmllint-qt6 <file>` (only `unresolved-type`/
`missing-property`/`inheritance-cycle` noise is expected — those types come from
the shell's import path; parse errors would say so), then **`omarchy-restart-shell`**.
A file edit alone does NOT re-instantiate a running widget: the plugin watcher
rescans the registry (and `omarchy-shell -q shell rescanPlugins` refreshes it),
but the bar keeps the instance it already built, so the new QML shows up only
after a shell restart — a widget that "didn't change" is usually this, not a
broken edit. Clone edits therefore cost one restart, and it is safe to spend.

Do not plan a debug probe with `console.log`: plugin QML console output reaches
neither `log.qslog` (binary trace, read with `strings`/`grep -a`) nor
`journalctl -t omarchy-shell` — a probe Timer that never appears in either log
proves nothing about whether it ran. Verify from behaviour (does the pill show
the value?) and the syntax gates instead.

Read either log with a pattern, never whole: a qslog holds an entire session as
one-line records, so pulling one in its entirety dumps hundreds of kilobytes into
the transcript — match it instead (`grep -a -o '<pattern>' <path to the qslog>`),
and keep an unconstrained `journalctl --since` window inside the same command as
the pattern it needs. Window AND pattern together, every time.

## Pitfall: glyph stripping

The `patch` fuzzy matcher can silently drop a private-use codepoint from a line
it rewrites (seen: a Nerd Font glyph in a comment in `omarchy-menu.jsonc` came
back empty). Anchor patches tightly, write new glyphs as `\uXXXX` escapes (valid
in JSON and QML strings), and if one is lost, restore the exact bytes with
Python from the packaged copy under `/usr/share/omarchy/`.

## A panel set in a custom face owns that face's glyph coverage

The user's own **HuruPixel** pixel face signs the board's wordmark
(`root.wordmarkFamily`), and the panels draw symbols the face may not carry. A
missing codepoint is not a tofu box here: this generator's `.notdef` is an EMPTY
glyph, so the character draws as nothing inside the face, or gets served by the
shell font and breaks the pixel look mid-string.

- **Enumerate before designing.** Scan the plugin's QML for codepoints > 127 and
  check each against the font rather than guessing which symbols matter — the two
  weather panels needed `° % · — … →`, and `°` alone is drawn 14 times.
- **Fix coverage in the FONT, not beside the text.** A one-cell dash in a 9-row
  pixel face is a hairline next to the caps, which is why the wordmark painted its
  dash as a `Rectangle`; giving the face an em dash on the same cell grid (five
  cells wide, **two** tall) lets the mark be one `Text` again.
- **Snap a pixel `pixelSize` to the cell grid** (a multiple of 8 here — stems are
  eighths of an em), or the stems rasterise at uneven widths.
- Do not paint what the font can set, and do not set what the font lacks: both
  look identical on screen and both are one line to avoid.

Anatomy, the generator's bitmap format, and the build/install/verify recipe:
[`references/hurupixel-font.md`](references/hurupixel-font.md). Probe coverage,
outline regressions and renders with
[`scripts/inspect-ttf.py`](scripts/inspect-ttf.py) — it reads the raw tables, so
it works where fontTools cannot be imported.

## Overriding a first-party widget that hardcodes a behavior

Three rules:

- **Read the knob first.** If the widget already reads a layout key, the whole
  change is `omarchy bar set <id> <key> <value> --json` — `setting(key, fallback)`
  reads that entry, and nothing moves on disk but `shell.json`. Pass `--json` for
  booleans and numbers: without it the value is stored as a string, and
  `"false"` is truthy in QML, so the gate keeps running.
- **Overlay one file.** When the behavior is hardcoded, drop a copy of the
  packaged file at the *same* path under the payload, e.g.
  `system_files/usr/share/omaria/shell/plugins/<widget>/<Widget>.qml`. The
  build copies `system_files/` to `/` *after* `dnf install omaria`, so the
  payload file wins; `/usr` is read-only at runtime, so an in-place edit
  survives nothing. The repo already ships this kind of overlay
  (`system_files/usr/share/omaria/icon.png`), so it is the established seam.
- **Keep the patch one behavior.** Change the behavior and leave the rest of
  the file verbatim, so the next omarchy bump can be re-diffed against it
  instead of silently diverging. `rpm -V omaria` lists the shadowed path as
  modified — expected, and the cue that an upstream edit now has to be carried
  by hand.

Replays never touch `/usr`, so the overlay survives `omarchy-hurunagus-configs`
and reboots until a new image replaces it.

## Changing the distro: omedora vs the Hurunagus payload

Two repos, two jobs — pick deliberately, because they are not interchangeable:

- **omedora** (`~/omedora-inspect`, github wegweg7979/omedora) is the Fedora
  rebase of Omarchy and installs `/usr/share/omarchy`. Its
  `config/omarchy/shell.json` and `default/omarchy/omarchy-menu.jsonc` are
  rebased against upstream and churn constantly (upstream ships new bar
  widgets by editing exactly those lines), so anything added there is a
  recurring conflict. Read `AGENTS.md` → `agents/skills/shell-dev.md` before
  touching `shell/`. Gates: `test/shell.d/manifest-entrypoints-test.sh` and
  `bar-widget-contract-test.sh` enumerate every manifest automatically (a new
  widget is covered without editing them); `config-test.sh` asserts every
  default bar widget id resolves to a manifest; `test/acceptance.d/panels-test.sh`
  has hand-maintained panel lists.

  Running those gates from a checkout: `panels-test.sh` drives the *installed*
  shell in the live session, so a checkout-only edit cannot make it pass and it
  fails (15s timeouts on layer surfaces) on a pristine tree too — `git stash`
  and rerun before blaming the change. Cheap, relevant, and self-contained for a
  shell/panels edit: `weather-test.sh` (or the matching `*-model`/widget test),
  `qml-text-format-test.sh`, `config-test.sh`, `bar-test.sh`,
  `manifest-entrypoints-test.sh`, `bar-widget-contract-test.sh`. Do not loop all
  of `test/shell.d/` in one agent call — several tests reach the network and
  hang, and a single timeout kills the whole loop with nothing reported.
  QML under `shell/` needs
  `omarchy-restart-shell` in a running session.
- **hurunagus-hyprland** (`~/hurunagus-hyprland`, github wegweg7979/hurunagus-hyprland)
  is the bootc image. `/usr/share/hurunagus/config` is its "Hurunagus deltas
  only" payload: `omarchy-hurunagus-configs` replays it into `$HOME` (missing →
  write, identical → no-op, differs → back up to `.pre-hurunagus-<ts>` then
  write) and the build seeds `/etc/skel` from the same tree. It ships the bar
  config (`.config/omarchy/shell.json`), `shell.toml`, branding, backgrounds,
  `foot.ini` and its own vendored `thord.powerprofile`. **A user-facing bar
  widget belongs here**, as a delta — no package change, no upstream conflict
  surface. Change the payload's `shell.json`, not `config/omarchy/shell.json` in
  omedora.

Two rules that keep that payload honest:

- **A payload is frozen while upstream keeps moving.** Omarchy's migrations
  rewrite the `$HOME` copy only, so an upgraded box keeps working while the
  payload silently falls behind, and the next replay writes the OLD shape back
  over a working file. On every upstream MAJOR bump, rebuild the payload's
  `shell.json` from the new `$OMARCHY_PATH/config/omarchy/shell.json` with the
  deltas re-applied, and re-check every other payload file against its new
  default. Schema moves are invisible otherwise — the bar's one `center` list +
  `centerAnchor` became `centerBegin`/`center`/`centerEnd`/`tray`, and a payload
  that predated the per-monitor block model shipped a workspace widget keying
  off `hl.workspace_rule`, i.e. the churn the new base had already replaced (see
  `references/workspaces.md`). Widget options count as payload content too: a
  per-machine switch set with `omarchy bar set` is a `shell.json` field, and the
  replay writes the file whole, so a field the payload lacks is dropped.
- **Replay only ever writes; it never deletes.** Dropping a file or a plugin
  from the payload reaches new users only, and changes nothing on machines that
  already have it — say so when dropping one, and change those boxes
  deliberately (by hand, with a backup). Mirror of the image-side rule that a
  rebase never re-seeds `/etc/skel` into an existing `$HOME`. Keep the helper's
  own `#` inventory comment (which payload entries exist and what each changes)
  in step with the payload in the same commit: it is the only statement of what
  the deltas ARE, so a stale line reads as intentional.

How to verify a payload change without an image rebuild:

```bash
P=$PWD/system_files/usr/share/hurunagus/config
HURUNAGUS_CONFIGS_DIR="$P" omarchy-hurunagus-configs --plan --no-theme
```

Aim for `create N, back up 0, leave M unchanged` against a machine that already
has the config: any `backup` line means the payload disagrees with the live
arrangement (often widget *order* — `omarchy plugin enable` inserts at
`barWidget.defaultSection`, so align the payload to where enable puts it, or the
next replay silently reshuffles the bar).

Read the per-file classification, not just the totals. When the change *adds*
files the dev host already carries, `identical` on every one of them is the proof
that the payload bytes match the copy that was verified running — the strongest
pre-build check available for a vendored plugin, since it compares content rather
than trusting the copy command.

What the payload can and cannot carry — a bar widget's layout entry *is* its
enablement while a third-party **panel must be named in `config.plugins[]`** or
it is enabled nowhere, vendoring a third-party plugin that is a git checkout, why
a keybinding cannot be shipped and becomes a menu row instead, and a font as a
build-time-cached asset — is
[`references/shipping-to-the-image.md`](references/shipping-to-the-image.md).

Testing a payload widget — or a changed image command — on a live remote box needs
no rebuild: the running shell's PATH puts `~/.local/bin` AHEAD of `/usr/bin`, so
`scp` the plugin dir to `~/.config/omarchy/plugins/<id>/` and the app's CLI to
`~/.local/bin/`, then `omarchy plugin enable <id> && omarchy-restart-shell`. That
tests both halves before an image exists. Remove the `~/.local/bin` copies
afterwards: they shadow the image's command of the same name, and keep shadowing
it after the image lands.

Only upstream-Omarchy-bound fixes (and genuine Fedora porting work) need the
omedora tree; if a widget is meant for Omarchy proper, the package tree is the
since Hurunagus-only delivery never reaches omedora users elsewhere.

## Adding a control row to an existing bar widget

When you extend an existing bar widget with a new user-selectable value (for
example, adding a **SPEED** row to the Hyprglaze popup), the CLI is the source
of truth and the widget merely renders it.

1. **CLI verbs.** Add `set <control> <value>` (writes the value into the active
effect's section of `hyprglaze.toml`) and `get [--json]` (dumps per-effect
state — effect, shader, theme, section, speed, music). The widget's
`statusProc` parses whatever `get` emits; the widget must not expose state
outside that path.

**PITFALL — a widget's list-fetchers hit TWO different binaries: pick the right
one per verb.** In `Hyprglaze.qml` the list `Process`es name their binary via
`root.cmd` vs `root.daemon`. Flags that exist on the daemon itself
(`--list-effects`, `--list-themes`) take `root.daemon` (`hyprglaze`); a
**subcommand** that exists only on the wrapper (`shaders --json`, i.e.
`omarchy-hyprglaze shaders --json`) takes `root.cmd`. Copying the
`root.daemon` pattern onto a wrapper-only verb makes the fetch exit 1 and the
dropdown render "empty", yet `validate` exits 0, `qmllint` stays silent, and
the journal is clean — so it reads exactly like a dead picker. Before trusting
a dropdown, replay the exact command the `Process` builds and check the exit
code (`hyprglaze shaders --json` → "unknown argument"; `omarchy-hyprglaze
shaders --json` → the row list); a verb that is genuinely on the daemon also
works from a bare shell, but one gated on Hyprland state needs the session env
(see "Verify on the live session").
2. **Write the conf.** Add the field to the conf's string/array keys and the TOML
merge so `hyprglaze-conf` persists it. A value of `default` or empty means
"use the effect's own built-in value" — there is no delete-everything; the
field is dropped, not zeroed.
3. **Widget property + setter.** Add a `property <type> <name>` plus a
`function set<Name>(v)`; the popup binds its controls to each effect's value.
4. **Settle in `statusProc`.** A control's settled value lands in the object
`statusProc` returns. Do not route a control through an old promise/resolution
path that races with the daemon.
5. **Interpret the scalar before choosing the range.** A single 0–8 knob is
honest for amorphous/coral, but swarm/fire treat speed as px/s, so the same
knob freezes those effects below 8. Per-effect meaning is part of the
control, not an accident of the range.
6. **Validate then restart.** `omarchy plugin validate <dir>` and `qmllint-qt6
<file>` catch the QML-only errors (`ScrollView is not a type`,
`Cannot specify anchors inside Row`, `Column inside ScrollView` width collapse,
`Member not found` on `double`). The bar keeps the instance it already built,
so `omarchy-restart-shell` is required after any QML change — a widget that
"didn't change" is usually this, not a broken edit.
7. **Ask, don't screenshot**, while the user is at the keyboard — his eyes beat
   the journal. Report real tool output.

8. **CLI `set <control> <value>` parsing.** A `case "$key" in` branch that is
   meant to match a value must `shift` once to drop the key before testing
   `$1`. Without that shift, `$1` is still the key itself, so `set effect
   buddy` resolves the *name* `effect` and matches no clear-value arm — the
   value never reaches the conf, and the bar picker looks dead while the
   config is never written. Always `shift` (then `value="$1"`) or test
   `"$2"` explicitly before the inner `case`.

9. **CLI `shaders --json` emits one wrapped array.** A bar-widget opcode must
   parse it with a single `JSON.parse(String(text))` and iterate the result.
   Do not parse line-by-line: inside a wrapped array each line is not itself a
   JSON document, so `JSON.parse` on one line throws. Line-by-line parsing is
   only correct when the CLI emits separate JSON objects, one per line.

10. **A shell function that shares a name with a binary hides that binary**
    inside a command substitution. If a state command dies on
    "invalid JSON text passed to --argjson" after a name-clash (a `monitors`
    function versus the `monitors` binary), the variable is carrying the
    function's shape, not the command's. Run `type <name>` before editing the
    pipeline that consumes it.

11. **Every list-`Process` the widget owns must be kicked off.** Adding a picker
    `Process` (e.g. `shaderProc` for the shader list) but starting only
    `effectsProc`/`themesProc` in `loadLists()` leaves the new process's
    `running` false forever, so its array stays `[]` and the dropdown is empty —
    even after you fixed the binary source. When you add a list-fetch `Process`,
    add its `if (!<proc>.running && <array>.length === 0) <proc>.running = true`
    line in the SAME `loadLists()` (or `onOpenedChanged`) call, then open the
    popup to confirm the list populated; replaying the CLI alone does not prove
    the widget started its process.

12. **A shader/effect that "won't change" on screen is usually a daemon that
    isn't running — check the render path before the picker.** If
    `omarchy-hyprglaze status --json` reports `instances: []` and `layer: false`,
    no hyprglaze instance is rendering anything, so no config write can ever
    show. Verify an instance is active (`systemctl --user is-active
    'hyprglaze@*'`, `hyprctl layers` shows the surface) and that the running
    daemon logs `effect reloaded:`/`shader reloaded:` on each change before
    debugging the config or the widget. Diagnose "nothing changed" in this
    order: daemon up → hot-reload logged → value written → picker wired.
    Status is Hyprland-gated, so run it with the session env (see "Verify on
    the live session"), not from a bare agent shell where it can fail for the
    wrong reason.
