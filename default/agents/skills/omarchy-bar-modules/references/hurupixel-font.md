# HuruPixel — the user's own pixel face, and what a panel needs from it

5x9 (7x9 for W/M/Q) blocky display font: one 100-unit cell per grid pixel, 1000
upem, 900 ascent / 100 descent, so a cell is exactly `font-size / 10` px. It signs
the full-screen weather board's wordmark and is generated, never hand-drawn.

## Where it lives

| Path | Role |
|---|---|
| `~/NewsDigest/fonts/build_hurupixel.py` | the generator (fontTools; shared with the news-digest project) |
| `~/.local/share/fonts/HuruPixel-Regular.ttf` | user install — **what `fc-match HuruPixel` prefers**, so a regenerated file takes effect on this host immediately |
| `hurunagus-hyprland/system_files/usr/share/fonts/hurunagus/HuruPixel-Regular.ttf` | repo copy the image bakes to `/usr/share/fonts/hurunagus/` |

`fc-match` resolving to the *user* copy means the read-only image copy never
shadows a test install — but shipping still needs the repo copy updated, and all
copies are kept byte-identical (`md5sum`) so a stale one cannot ship.

## The generator's shape

- `GLYPHS = {char: [9 rows of '#' and '.']}` — each row's length is that glyph's
  own width in cells (variable width is normal: `I` is 3, `M`/`W`/`Q` are 7).
- `CELL = 100`, `PAD = 100` (one cell of side bearing added to the advance).
- Every non-alphanumeric char needs `PUNCT_NAMES[char] = <glyph name>`: the
  emitter chooses the glyph name with `isalpha` / `isdigit` / else, so a new
  symbol without a name raises `KeyError` at build time.
- Contours are derived, not authored — `merge_rects()` merges filled cells into
  maximal rectangles first, because adjacent one-cell squares leave seams and
double-drawn edges in some rasterisers. Describe glyphs as bitmaps only.
- `.notdef` and `space` are **empty** glyphs (advance 400, no outline), so a
  codepoint the face lacks draws *nothing* inside the face rather than a tofu box,
  and the shell may or may not serve it from another family. Never diagnose a
  "missing symbol" by eye — check coverage.

## Build, verify, install

```bash
uv run --with fonttools python3 build_hurupixel.py <outdir>   # -> <outdir>/HuruPixel-Regular.ttf
```

fontTools is not importable from the agent's python; `uv run --with fonttools` is
the generator's own documented invocation. The run prints `N glyphs, M
codepoints` — both must rise by exactly the number of codepoints added.

Add glyphs in this order, and never build straight over the installed file:

1. **Enumerate what the UI draws.** Scan the plugin's QML for codepoints > 127
   instead of guessing (a few lines of Python with `unicodedata.name()` prints
   char, codepoint and count). The two weather panels needed `° % · — … →`, with
   `°` drawn 14 times.
2. **Design on the 9-row grid.** Conventions to match: the hyphen is 5 cells on
   row 4; the em dash is 5 wide and **2 rows** (4-5) so it carries the caps'
   weight; the en dash is 3 wide, 2 rows; `°` is a 3x3 hollow ring at rows 0-2
   (which also gives it a narrow 3-cell advance); `·` is 2x2 at rows 4-5; `…` is
   three 2x2 dots at rows 7-8 on a 7-cell advance; `→` sits in rows 1-6 of a
   7-wide grid.
3. **Check the dict before adding.** Re-adding a char already in `GLYPHS` (or a
   name already in `PUNCT_NAMES`) is legal Python and silently keeps the last
   copy. Grep for the char first, and assert key uniqueness after editing.
4. **Build to a scratch dir, then diff against the installed font:**
   `scripts/inspect-ttf.py --diff <installed> <scratch>` must list the new
   codepoints as `added`, `lost: none`, `changed: none`, exit 0. **A font
   addition must never alter an existing outline** — that check is what proves
   the face was not re-rasterised underneath the running panels. Then read the
   new glyphs' shapes: `scripts/inspect-ttf.py <font> --chars "°%—"` prints
   contour count and bbox (`—` = 1 contour, 500 wide x 200 tall).
5. **Look at it.** Render the real strings through the face and magnify
   nearest-neighbour — `scripts/inspect-ttf.py <font> --png out.png "HURU—WX" 24 6`
   — because bilinear scaling hides exactly the pixel mistakes worth catching.
   This render is also the artifact to show the user when the change is a glyph.
6. **Install:** copy to `~/.local/share/fonts/` (immediate; `fc-cache -f` that
   dir) *and* to the repo path, then confirm with
   `fc-query --format '%{charset}\n' <file>`.
7. **A running Qt app caches its font database per process.** New glyphs appear
   only after `omarchy-restart-shell` — the same restart panel edits need. A stale
   render is not a bad font.

## Panel-side rules that go with the font

- The face is requested per `Text` via `font.family`. In the weather plugins only
  the board's wordmark sets it (`root.wordmarkFamily`, which checks
  `Qt.fontFamilies()` and falls back to `Style.font.family` when the face is
  absent); the popup and every other label use `root.bar.fontFamily`. So a font
  change is visible exactly where a family is set — establish that before
  promising a visual difference.
- **Snap a pixel `pixelSize` to the cell grid** (a multiple of 8 here, since the
  stems are eighths of an em): 24px draws 3px stems where 21-22px draws blurry
  halves. That is also why caption-size panel text stays in the shell font.
- **Set the text; do not paint beside it.** The wordmark's dash was a `Rectangle`
  only because the face lacked a chunky dash. Once the em dash exists, the mark is
  one `Text` (`"HURU\u2014WX"`) with `letterSpacing` instead of a `Row` of three
  items. Prefer the font over geometry for anything the font can carry.
