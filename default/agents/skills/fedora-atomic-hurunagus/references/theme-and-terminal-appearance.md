# Stock theme files, terminal appearance, and the glass mode

Read this before changing how a terminal looks, or when a stock value is asked for
and it is not obvious whether the base or the Hurunagus payload owns it.

## The chain (know it before editing any one link)

- `~/.config/foot/foot.ini` is a **$HOME copy** (seeded from omarchy's `config/`, or
  from the Hurunagus payload's `.config/foot/foot.ini`) whose first line is
  `include=~/.local/state/omarchy/current/theme/foot.ini`.
- That site file is **rendered** from `/usr/share/omarchy/default/themed/foot.ini.tpl`
  by `omarchy-theme-set-templates` (one awk pass substituting `{{ token }}` spans
  from the theme's `colors.toml`), staged in `current/next-theme/`, then swapped in.
  It is regenerated on **every theme render** — so a template change reaches every
  existing box at its next theme switch and needs no migration, while a change to
  `config/foot/foot.ini` reaches only a newly seeded `$HOME` (or one where
  `omedora-seed-config` runs; it has a `--plan`).
- foot takes the LAST value of a key across an include plus the including file, so
  both files may carry `alpha=` and the user's own copy wins (it comes after the
  include). Do not reason about "the" alpha without knowing which file the line is in.

## Opacity is two separate knobs — never conflate them

| Knob | Value | When it applies |
|---|---|---|
| `alpha=` in `[colors-dark]` of the config / theme file | whatever the base, payload or user sets | always, and only to windows opened after the change |
| Omarchy's **glassy** mode (`omarchy-theme-set-glass`) | `alpha=0.65` for foot, `opacity = 0.65` for alacritty, `background_opacity 0.65` for kitty, `background-opacity = 0.65` for ghostty | only while `~/.local/state/omarchy/toggles/hypr/window-glassy.lua` exists (query: `omarchy-hyprland-window-transparency`) |

- Glass wraps what it adds in `# omarchy-glass begin` / `# omarchy-glass end` and
  takes the block out again when the mode leaves glassy.
- **A file that already sets the key keeps it: glass only adds a line whose pattern
  is absent.** So a theme or template that sets its own `alpha=` silently disables
  glass's `alpha=0.65` for foot, and the window modes then differ in blur alone.
  That is upstream's documented contract ("a theme that sets its own opacity keeps
  it"), not a bug — but decide it deliberately and say so, because it also means the
  other terminals still go to 0.65 while foot stays put.
- `blur=yes` in the template is only visible while the background is see-through,
  and foot reads it at launch, never on reload.

## Verify a theme/terminal change without touching the live session

Render and glass a sandbox copy: no theme switch, no shell restart, nothing moves on
screen.

```bash
S=$TMPDIR/theme-test; mkdir -p "$S/tree/default/themed" \
  "$S/home/.local/state/omarchy/current/next-theme"
cp <edited>.tpl "$S/tree/default/themed/"
cp ~/.local/state/omarchy/current/theme/colors.toml \
  "$S/home/.local/state/omarchy/current/next-theme/"
env HOME="$S/home" XDG_STATE_HOME="$S/home/.local/state" \
    XDG_CONFIG_HOME="$S/home/.config" OMARCHY_PATH="$S/tree" \
    omarchy-theme-set-templates
```

- `omarchy-theme-set-templates` ends by calling `omarchy-theme-set-glass` on the
  directory it just rendered, so a render already shows the post-glass file.
- For the glassy variant, copy `default/hypr/toggles/window-glassy.lua` into
  `$XDG_STATE_HOME/omarchy/toggles/hypr/` and run
  `omarchy-theme-set-glass "$S/home/.local/state/omarchy/current/next-theme"`.
- Validate with the application's own parser, not by reading the file:
  `foot --check-config -c <rendered foot.ini>`.
- When the claim is "this changes behaviour in a window mode", render the OLD
  template too (`git show HEAD:<path> > "$S/old/tree/default/themed/<file>.tpl"`)
  and compare what each file **ends up with**:
  `grep -o '^alpha=[0-9.]*' <file> | tail -1`, plus the presence of a glass block.
- Nothing here needs the operator at the keyboard: it is all file output. Do not
  trigger a real theme switch or transparency change to test a template.

## Which repo owns the value

- A value every box should have → **omedora** (`config/`, `default/themed/`; `/usr`
  is read-only and `omedora-settings` carries both trees).
- A one-$HOME delta → the **Hurunagus payload**.
- When the base starts carrying what the payload carried, keep the payload's copy
  (replay never deletes, and a box on an older base still needs it) but make it
  **byte-identical** to the base — `cmp` them afterwards. A one-line difference (a
  stray trailing newline is enough) makes every replay back that file up and rewrite
  it, which is exactly the churn that reads as breakage.

## Gates, and what they do not cover

- `test/shell.d/theme-templates-test.sh` renders every built-in template — the
  cheapest gate for a `.tpl` edit; `theme-staging-test.sh` classifies generated
  theme files.
- `test/shell.d/hyprland-window-transparency-test.sh` asserts the glass contract on
  **its own fixture theme**, so it never exercises the shipped template, and its
  `run()` sandboxes `HOME`/`XDG_STATE_HOME`/`OMARCHY_PATH=$ROOT` — running it will not
  flip the live desktop's mode.
- Run the one matching test, not the whole `test/shell.d/` directory (several reach
  the network and one timeout kills the loop with nothing reported).
- **Before blaming an edit for a red gate, reproduce it at HEAD** —
  `git worktree add $TMPDIR/at-head HEAD`, run the same test there, remove the
  worktree. A gate that fails identically on an untouched tree is pre-existing, and
  saying so (with the worktree evidence) is part of the answer, not a tangent.
