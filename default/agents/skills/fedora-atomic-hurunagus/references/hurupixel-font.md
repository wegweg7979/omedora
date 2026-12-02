# HuruPixel — the user's own pixel face (and where the weather panels use it)

The user's blocky 5x9 display font, used for the HURU-WX wordmark and the weather
panels' chart glyphs. It is HIS font on HIS panels: when he says "we don't have the
dash" or "huruwx should be in the hurunagus font", this is the thing to open.

## The generator is the source of truth, and it is NOT in the image repo

`~/NewsDigest/fonts/build_hurupixel.py` — a single 200-line script that emits a real
TrueType with fontTools (fontforge is not on this image and rpms are never layered
onto it). fontTools is NOT installed system-wide; run it the way its docstring says,
ephemerally:

```bash
uv run --with fonttools python3 ~/NewsDigest/fonts/build_hurupixel.py <outdir>
```

In an agent shell use the absolute shim path (`~/.local/share/mise/shims/uv`) — a
fresh interpreter (e.g. `execute_code`) has no mise shims on PATH and fails with
`FileNotFoundError: 'uv'`.

Design constants: `CELL = 100` units per pixel cell, `PAD = 100` side bearing,
`ROWS = 9`, `UPEM = 1000`, ascent 900 / descent 100. Glyph bitmaps are lists of
`'#'`/`'.'` rows (row 0 is the TOP; the converter flips to y-up), widths vary per
glyph and the advance is `len(row)*CELL + PAD`. Adjacent filled cells are merged
into maximal rectangles before contours — do NOT hand-emit overlapping squares,
rasterisers leave seams. Glyph names come from `PUNCT_NAMES` (any non-alpha,
non-digit char MUST have an entry or `main()` raises `KeyError`), `DIGIT_NAMES`, and
upright/lowercase share one bitmap.

**`.notdef` is an empty glyph**, so a character the face lacks has nothing to fall
back to *within* the font. Qt still falls back to another family for missing glyphs,
which is why a gap shows up as "rendered in the wrong face" rather than as a box.

## Adding a glyph

1. Add it to `GLYPHS` (or build it mechanically — the blocks/shades are generated
   in a loop rather than spelled out).
2. Add its name to `PUNCT_NAMES`.
3. Build to a SCRATCH dir, then verify against the installed font before installing:
   parse both `cmap`s and `glyf` boxes and assert (a) the new codepoints are present,
   (b) **nothing was lost**, (c) **no existing glyph's outline changed**. Renders via
   PIL (`ImageFont.truetype(path, size)`, then ASCII-art the ink) are the proof for
   shapes; a `getbbox()` of `None` means the glyph draws nothing.
4. Keep the three copies in sync — the user font, the repo copy and the image copy:
   - `~/.local/share/fonts/HuruPixel-Regular.ttf` (what `fc-match HuruPixel` resolves:
     fontconfig prefers the user dir, so a rebuilt font takes effect on the box
     WITHOUT a rebase — the read-only `/usr/share/fonts/hurunagus/` copy does not
     shadow it)
   - `~/hurunagus-hyprland/system_files/usr/share/fonts/hurunagus/HuruPixel-Regular.ttf`
     (ships in the image)
   - `/usr/share/fonts/hurunagus/HuruPixel-Regular.ttf` (baked; root-owned, 1970 mtime)
   Then `fc-cache -f ~/.local/share/fonts`. **Qt caches the font database per
   process**: the running shell keeps the old face until `omarchy-restart-shell`.

## What it carries (as of the weather work)

`! , - . / 0-9 : A-Z _ a-z`, the em/en dash, `°`, `%`, `·`, `…`, `→`, all eight
lower blocks `▁▂▃▄▅▆▇█`, and the three shades `░▒▓`. Deliberately NOT added: the
Nerd Font weather pictograms (`U+E302`, `U+E30D`, `U+E33D`, …, from the panels'
`Model.js` icon tables) — those are detailed private-use art and stay in the shell
face.

- **Dashes:** the face carried only a hyphen, a one-cell hairline. The em dash is
two cells tall at full cap width so it reads beside chunky caps — that is what let
`HURU—WX` be a single `Text` again instead of three items with a painted
`Rectangle` between them.
- **The ramps are the panels' alphabet** (`WeatherModel.js`): `BLOCK_RAMP` is
`▁..█` for temperatures, `SHADE_RAMP` is `░▒▓█` for probabilities/sums. So the
blocks must ascend 1..8 cells up from the baseline (one row of headroom under the
cap line) and the shades must dither the SAME eight cells — a light zigzag, a
checker, and the zigzag's exact inverse, each row carrying ink, or a 2-row cycle
leaves the lightest shade a cell off the baseline and the probability row reads
ragged.

## How the panels ask for it

`readonly property string pixelFamily` in both `user.weather/Panel.qml` and
`user.weatherboard/Panel.qml`: it scans `Qt.fontFamilies()` for `hurupixel` and falls
back to the shell font (`root.bar.fontFamily` / `Style.font.family`) when absent — so
the widget degrades on a machine without the font instead of rendering whatever Qt
picks. The chart Texts, their hidden `\u2588` measure Texts, and the `blockMetrics`
`TextMetrics` all use it.

- Sizing divides a cell by `blockAdvanceRatio` (0.6) — **HuruPixel and
  JetBrainsMono Nerd Font have the same 0.6em block advance**, so switching the chart
  family does not change the cells.
- The **board** divides its band height by `blockHeightRatio` (measured from
  `blockMetrics.tightBoundingRect`): 0.80 for HuruPixel's eight-cell block vs 1.32 for
  the shell font's. A hardcoded 1.32 leaves HuruPixel's bars floating short in a band
  built for the other face — that is why it is measured.
- The popup sizes its spark rows from the measure Text's `implicitHeight`, so it
  self-adjusts and needs no ratio.
