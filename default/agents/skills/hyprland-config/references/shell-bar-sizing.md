# Omarchy shell bar: thickness, text, and icon sizing

Everything below was read out of the packaged shell on a 4.x Omarchy hyprland
image and cross-checked against the running compositor. Two files matter:

- `~/.config/omarchy/shell.toml` — the user override layer, read by
  `Commons/Color.qml` (`FileView` with `watchChanges: true`) → `Color.loadUserShell`
  → `Style.applyShellValues`. **Hand edits apply live**, no shell restart.
- `~/.config/omarchy/themes/<active>/shell.toml` — generated per theme from
  `/usr/share/omarchy/default/themed/shell.toml.tpl`; user keys win over theme keys.

## The resolution path (Style.qml)

```
base-size = [font] base-size              (default 12, px)
fontScale = max(1/12, base-size / 12)

font token       = [font] <token> override if present, else round(base-size * mult)
                   body 1.0 · body-small 0.917 · caption 0.833 · subtitle 1.083
                   title 1.167 · heading 1.333 · display 2.0 · display-large 2.333

bar token        = ([bar] <token> override if present, else default)
                   × fontScale, but only while [bar] scale-with-font = true
                   size-horizontal 26 · size-vertical 28 · icon-slot 27
                   icon-canvas 16 · icon-size 12 · icon-font 13 · status-slot 21
```

`notch-height` is the one exception: physical, never font-scaled.

Worked example (this user's box): `base-size = 14`, `[bar] size-horizontal = 30`
→ `fontScale 1.1667` → bar 35 px, `body 14`, `bodySmall 13`, `caption 12`,
`title 15`, `iconFont 15`, `iconSize 14`.

## Who consumes which token

| Token | Used by |
|---|---|
| `font.body` | bar text via `Ui/WidgetButton.qml` (`fontSize: Style.font.body`) and direct `font.pixelSize` in bar widgets (ActiveWindow, Tray, media); also `Ui/Button`, `Launcher`, `menu/Menu`, most panels |
| `font.bodySmall` | Tray labels, panel secondary text, tooltips |
| `font.caption` | Tray/tooltip details, KeyboardLayout |
| `bar.iconFont` | `Ui/BarIconButton.qml` glyph size (the nerd-font icons) |
| `bar.iconSize / iconCanvas / iconSlot / statusSlot` | icon render target and button extents |

## What the user can and cannot change independently

- **Bar thickness alone:** `[bar] size-horizontal` in the user `shell.toml`. Text and
  icons keep their size; the bar just gains air. Nothing else moves.
- **Bar icons alone:** `[bar] icon-font` (glyph), `icon-size`/`icon-canvas`
  (render target), `icon-slot`/`status-slot` (extent). Bar-only, text untouched.
- **Bar text alone: not exposed.** Packaged widgets hardcode `Style.font.body` /
  `bodySmall` / `caption`; there is no `[bar]` font key and no `bar.fontSize` in
  `shell.json`. The only per-widget `fontSize` in the bar is on custom `command`
  modules (`Bar.qml` → `CustomCommandModule`, `setting("fontSize", 12)`).
- **Closest middle ground when the user wants bigger bar text but not bigger app
  text:** `[font] body = N` (absolute px, not scaled). It grows the bar *and* every
  other shell surface using that token (menu, launcher, panels, buttons) — but not
  terminals or GTK apps, because those are driven by other files.
- **The everything-knob:** `omarchy display text size <px|reset>`
  (`/usr/share/omarchy/bin/omarchy-display-text-size`) writes three things in
  lockstep — `[font] base-size` in `shell.toml`, GTK `text-scaling-factor`
  (quantized to a whole point size), and the terminal font pt (`px * 9/12`).
  Editing `base-size` by hand in `shell.toml` gets the shell-only part of that.

## Always pair a text bump with geometry

Bar height follows **`base-size`**, not `body`. Raising only `[font] body` in a bar
sized from a smaller base leaves the text snug in an unchanged bar — increase
`size-horizontal` with it (or raise `base-size`, which moves both at once and also
reflows every shell surface).

`[bar] scale-with-font = false` decouples all bar dimensions from the font: the
`[bar]` numbers then become literal pixels. Useful once fonts are pinned and the
user wants the bar to stop drifting.

## Verify, do not eyeball

The bar is a Hyprland layer surface, so its real height is in the compositor:

```bash
export HYPRLAND_INSTANCE_SIGNATURE=$(ls -t /run/user/$UID/hypr | head -1)
hyprctl layers | grep -A1 omarchy-bar    # xywh: 0 1045 1920 35  -> 35 px, bottom bar
```

That confirms the resolved `size-horizontal × fontScale` on every output without
taking a screenshot of the user's desktop. `hyprctl layers` also names the ordering
of background surfaces (`omarchy-background`, `omarchy-notifications`).

## Do not clone the bar to get a bar-only font

A user copy of the `omarchy.bar` plugin under `~/.config/omarchy/plugins/` could
hardcode a larger `fontSize`, but it forks the bar from upstream and has to be
re-synced on every update — offer it only as a last resort, stated as such. Prefer
the token split above and say plainly which surfaces a token touches.
