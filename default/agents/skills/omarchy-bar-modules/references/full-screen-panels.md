# Full-screen panel plugins (a board, not a pill)

A standalone full-screen view is its own plugin — `"kinds": ["panel"]` with
`entryPoints.panel` — not a second thing bolted onto a bar widget. Its root is a
plain `Item` (no `bar`): the shell hands it `shell` and `manifest`, and it owns
its own window. The user's boards are the worked examples, all in
`~/.config/omarchy/plugins/`: `user.weatherboard` (the full-screen retro weather
board he calls **"huru wx"**) beside `user.weather` (its bar pill + popup), plus
`huru.calendar` and `huru.hyprglaze`.

**Resolve a board by architecture, not by nickname.** The user names his boards
himself, and the word "dashboard" does not say which medium it is: "huru wx" is
a QML panel plugin, while the "HURU-NEWS" digest is an HTML page under
`~/NewsDigest/`. No file is called "huru wx" — read
`~/.config/omarchy/plugins/*/manifest.json` (`name`/`description`, e.g.
"Full-screen retro weather board") and the top-level `plugins[]` in
`~/.config/omarchy/shell.json` to find what a nickname points at before assuming
a form.

## The contract the host drives

- `property bool opened`, `function open(payloadJson)`, `function close()`.
  `shell.isPluginOpen()` reads `loader.item.opened`, so a panel that never sets
  it never toggles — `toggle` will summon forever. User-initiated dismissal goes
  through `shell.hide(manifest.id)`, which is what clears the host's open set;
  the host's own hide lands back in `close()`. Guard `dismiss()` with
  `if (shell && typeof shell.hide === "function")` and fall back to `close()`.
- **Enablement is per kind, and a third-party panel needs a `plugins[]` entry.**
  `PluginRegistry.isEnabled()` answers three different ways: a bar widget is on
  when its id sits in the bar layout; a first-party plugin is on unless
  `disabledPlugins[]` names it; a third-party non-bar plugin falls through to
  `findEntryLocation()`, which finds a plugin **only** in `bar.layout` or in the
  top-level `plugins[]` array. A panel has no bar slot by definition, so
  `plugins[]` is the one thing that can turn it on:
  `{"id": "<pluginId>"}` — exactly what `omarchy plugin enable <id>` writes.
  Ship the plugin directory without that entry and the panel is enabled nowhere:
  `omarchy plugin list` reports it disabled and `shell toggle <id>` silently does
  nothing. `omarchy plugin enable` writes no bar layout entry, so a board never
  disturbs the bar. Since `keepLoaded` is unset, the loader builds the panel on
  summon and destroys it on close: fetch on `open()`, refresh while `opened`.
- Summon/toggle from a script or a binding:
  `omarchy-shell shell summon|toggle <pluginId>`. The same command is what an
  `omarchy-menu.jsonc` row would use.

## The window

`qs.Ui.OverlayWindow { shown: root.opened }` is the one to use, as
`shell/plugins/panels/wifiqr/Panel.qml` does. It gives a full-screen surface at
`WlrLayer.Overlay` with exclusive keyboard focus, **pinned to the focused
monitor**, mapped only while shown and gated on the output's real scale (so a
fractional-scale monitor does not open stretched).

- A hand-rolled `PanelWindow` without a `screen:` binding maps **once per
  monitor** — the difference between one board and one per screen. If you do
  roll your own, note the shell's own panels derive their screen from their
  anchor (`KeyboardPanel`'s `screen: anchorWindow.screen`), and
  `Hyprland.focusedMonitor` is how `OverlayWindow` picks one.
- Esc is yours: a focused child with `Keys.onEscapePressed`. Give the user a
  second way out (a click affordance in the header) before adding one that
  swallows clicks.
- **Never leave one open when you report.** Exclusive keyboard focus means the
  user cannot type into anything else until it is dismissed. Hide it
  (`omarchy-shell shell hide <id>`) and prove it closed:
  `hyprctl layers | grep -c <namespace>`. The same trap applies to a full-screen
  capture: use `omarchy capture screenshot`, never an interactive tool.

## Binding it

**A binding is local by nature — none of it ships.** Omarchy has no drop-in for
user bindings: `default/hypr/bindings/` is globbed by an aggregate using
`require_all.files()`, which looks like an extension point, but nothing requires
that aggregate (only `default.hypr.apps` is loaded, via `windows.lua`), and
`setup.keybindings` in the menu merely opens `~/.config/hypr/bindings.lua` in the
config editor. So a file added to the bindings directory is never read, and
owning that user file from an image payload means fighting the tools that also
write it. **In an image, ship a menu row that summons the panel instead** — see
`references/shipping-to-the-image.md`. The binding below is the user's own.

`o.bind("SUPER + ALT + W", "Weather board", "omarchy-shell shell toggle
<pluginId>")` in `~/.config/hypr/bindings.lua`, then `hyprctl reload` and check
`hyprctl configerrors` is empty. Confirm it is live with `hyprctl binds` (it
reports modmask: super+alt = 72, super+shift = 65) and with
`omarchy menu keybindings --print` for the description. Check the combo is free
first — grepping the printed list for `+ W` found three stock takers in one go.

## One data layer, two views

A popup and a board want the same numbers. Put the parsers in a `.js` file beside
the plugin's frozen `Model.js` — a self-contained `WeatherModel.js` — and copy it
into each plugin directory, because plugins cannot import each other's files.
Keep the copy verbatim so the two views cannot drift.

The layer is not always a `.js` model. When the numbers come from the *host*
rather than an API the panel calls itself, the layer is a script that emits
JSON, and the panel reads it on `open()` the same way the weather board curls
open-meteo on open. A fleet board's layer is `~/.hermes/scripts/fleet-probe.py`
— parallel ssh over the digest's `hosts[]`, one JSON snapshot — and it sits
outside the plugin directory so the digest and the board read the same bytes
(its own notes, and the probe's pitfalls, live in the `morning-news-digest`
skill).

- Add the glyph table to it (`iconForCode` / `iconForOpenMeteoCode`), transcribed
  as `\uXXXX` escapes so private-use codepoints survive every copy and edit;
  read the codepoints out of the packaged file programmatically rather than
  trusting a display. Then assert it against upstream's: loop every code ×
  day/night and compare (200 comparisons, zero mismatches, one `node` run).
- Unit-test the parsers in `node` against a real captured response
  (`require()` the file, assert on the output) — orders of magnitude cheaper than
  a shell restart per fix, and it catches the zero-as-missing class of bug.

## Block-character charts that fill their width

One `Text` per column only touches its neighbours when
`fontSize = cellWidth / advanceRatio`, so measure the ratio once:

```qml
TextMetrics { id: m; font.family: Style.font.family; font.pixelSize: 100; text: "\u2588" }
readonly property real advanceRatio: { var r = m.advanceWidth / 100
  return (isFinite(r) && r > 0.2 && r < 1.5) ? r : 0.6 }
```

Then size each row's type to `min(cellWidth / advanceRatio, rowHeight / 1.32)`
and place every cell at `index * cellWidth` with `horizontalAlignment: Center`,
`verticalAlignment: Bottom`. Cells narrower than their slot read as deliberate
segments; capping at `rowHeight / 1.32` is what keeps a tall band from clipping.

**Stacking block rows vertically to build a tall chart does not work** — the
font's line spacing tears the columns into dashes. A tall chart is rectangles;
the block ramp is for a single-row sparkline or a dense decorative band.

## Measure the layout, never assume it

A board that overflows looks like a *design* choice until you measure it. Three
panels each held a fixed-fraction graphic plus a fixed list of read-outs, and all
three spilled past their frame borders (94px, 40px, 28px) on a 1080p screen at
`base-size = 18`. Nothing warns about this: a `Column` does not clip, so the
text just draws over the border and the next band.

- **`Style.space(px)` scales with the font**: `effectiveSpacingScale =
  spacingScale * fontScale`, and `fontScale = fontBaseSize / 12`. At the common
  `base-size = 18` every `space()` you write is 1.5× — check `shell.toml` before
  budgeting vertical space.
- **Probe the live geometry.** Quickshell's `console.log` does not reach the
  journal or the qslog in this build. Have the panel write its own numbers to a
  file from a one-shot `Timer { running: <opened> }` and a
  `Process { command: ["sh", "-c", "printf '%s\\n' \"$1\" > \"$2\"", "sh", geo, path] }`
  — the JSON goes in as one argv element, so no stdin is needed. Log each
  `Column.height` against its `implicitHeight`, plus every band, dial and font
  size. **Remove the probe before you report.**
- **Fix overflow structurally, not numerically.** Give a panel's flexible
graphic `height: column.height - stats.height - spacings` so it yields instead of
pushing. Never rely on a fraction being small enough — that is what broke here.
  Pair the read-outs two to a row (`pairsOf(list)` + a `StatPair` row): half the
  height, and it is what made the three panels fit. Leave a gap between the pair
  halves (`(row.width - spacing) / 2`) or the first column's right-aligned value
  abuts the second column's label.

## Shipping one in an image payload

A payload that copies a plugin into `~/.config/omarchy/plugins/` gets half the job
done. The other half is state, and it differs by kind:

- **bar widget** — being in `bar.layout` *is* being enabled; no other entry needed.
  Swapping a stock widget for a clone means editing the layout id, nothing else.
- **panel / overlay** — must be named in the top-level `plugins[]` array of the
  same `shell.json`. The plugin directory alone leaves it permanently disabled.
- **clones** keep the stock `moduleName` / `ipcTarget` (that is what makes a
  widget clone take over its original's slot and popout handoff), and they
  re-register under their own id, so nothing else has to change.

A `shell.json` the shell has rewritten is normalised: keys sorted, an empty
`bar.layout.tray` added. A payload copy will therefore always differ from a live
file after the first settings change, and get backed up on every replay — benign,
but do not chase byte-equality with it.

## Rotation turns about the centre by default

A tick-arc built from rotated items (`rotation: -90 + i/n * 180`) rotates about
each item's **centre**, so placing the tick at the top of a dial box puts it at
`height/2` from the centre, not at `height`. A 228-wide dial gave an effective
radius of ~38 with the "horizon" line cutting through the middle of the box.
Set `transformOrigin: Item.Bottom` on every rotating item and place the tick at
`y: 0`; the dial's own `height` is then the radius, measured from the horizon.
Label the arc's ends with the real sunrise/sunset times rather than `E`/`W` —
same pixels, actual information.

## A block row must reach its cell width

The ribbon only reads as a solid chart when `fontSize >= cellWidth /
advanceRatio`. If the band is too short for that, the font gets capped and the
columns read as a dotted line — which is what made a board look broken next to a
popup that rendered correctly (76px cells, 45px glyphs, 31px gaps). Two ways out,
both used here: give the row the **remainder** of the band
(`height: band - otherRows - ticks`) rather than a fraction, and for a short
subordinate band repeat the glyph per cell —
`cell.repeat(cellWidth / (fontSize * ratio))` — so it is textured rather than
spotted.

The ramps themselves: one row of `\u2581\u2582\u2583\u2584\u2585\u2586\u2587\u2588`
is eight levels; `\u2591\u2592\u2593\u2588` reads as a probability/shading band.
Watch the zero case — a 0% cell should be a gap, not the palest glyph, or "no
rain" paints a band across the whole row.

## Setting a custom display face

A wordmark or heading in a face that is not the shell font (the board's HURU-WX
is the user's own `HuruPixel`, the face behind the news page's masthead) needs
three things, and each of them fails quietly:

- **Guard the family, do not just name it.** `font.family: "SomeFace"` falls
  back to whatever Qt picks when the family is absent, which looks exactly like
  the font having rendered. Check first:
  `readonly property string face: { var f = Qt.fontFamilies(); for (var i = 0; i
  < f.length; i++) if (String(f[i]).toLowerCase() === "hurupixel") return
  "HuruPixel"; return Style.font.family }`.
- **Snap the size to the face's own grid.** A pixel face is quantised, so a size
  that is not an integer multiple of its cell/stem renders blurry halves (the
  board's is eighths of an em, so 24px draws clean 3px stems and 21px does not).
  Never inherit a token like `Style.font.caption` — 15px at `base-size = 18` —
  into a pixel face; that is also why panel titles stayed in the shell font.
- **A mapped codepoint is not a drawn glyph.** `fc-query -f '%{charset}' <font>`
  gives coverage, but a hand-built font maps codepoints to empty or hairline
  glyphs. Prove it with PIL before designing around it:
  `ImageFont.truetype(...).getmask(ch)`, count the non-zero pixels, read
  `getbbox()` — the board's hyphen measured as a 16x4 bar at 32px beside 29px
  caps, i.e. present but wrong, which is why the dash is a `Rectangle` on the
  letters' grid instead of a character. Then render the composed result to a PNG
  and LOOK at it before porting geometry into QML: one `vision_analyze` on a
  specimen sheet beats a shell restart per guess, and `ImageFont.getmetrics()`
  gives the real ascent/descent instead of an assumed line-height ratio.
