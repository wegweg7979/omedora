# Shipping into the Hurunagus image

What a config payload entry can and cannot deliver, decided per item. The
payload itself, its replay contract and the `--plan` verification live in
SKILL.md; this is the pile of small decisions underneath.

## Enablement is not the same for both plugin kinds

- **A bar widget's layout entry IS its enablement.** `PluginRegistry.isEnabled()`
  reads the layout section for `bar-widget` kinds — there is no enabled list — so
  shipping a clone means the plugin directory *and* the id in the payload's
  `shell.json` together. A stock widget replaced this way then reports `disabled`
  in `omarchy plugin list` purely because it is no longer listed anywhere: that
  is the swap working, not a broken rebase.
- **A third-party panel needs an explicit `config.plugins[]` entry.** For
  `panel`/`overlay`/`menu` kinds `isEnabled()` does not look at the layout: it
  checks `disabledPlugins[]` (written by `omarchy plugin disable`, deleted by
  `enable`) — but that check only short-circuits a *first-party* manifest. A
  third-party non-bar plugin falls through to `findEntryLocation()`, which
  searches `bar.layout` and, failing that, the top-level `plugins[]` array:
  `{"id": "<pluginId>"}`. A panel has no bar slot by definition, so that entry
  is the only thing that can turn it on, and it is exactly what `omarchy plugin
  enable <id>` writes. Ship the directory without it and the panel is enabled
  NOWHERE — `omarchy plugin list` says `disabled` and `omarchy-shell shell
  toggle <id>` silently does nothing. `enable` still adds no layout entry, so a
  board never disturbs the bar.

Both halves fail the same way on screen and differently underneath: the bar
widget by *absence from the layout*, the third-party panel by *absence from
`plugins[]`* — and `omarchy plugin list` reports either as a plain `disabled`,
never as an error. So when a plugin list shows the right thing enabled and the
widget is still missing, check the OTHER half's mechanism before the widget.

## A rebase does not apply the payload to an existing `$HOME`

The image bakes the payload into `/usr/share/hurunagus/config` and seeds
`/etc/skel` from it at build time. Neither one touches a live user's `~/.config`:
the replay is a separate, user-run step (`omarchy-hurunagus-configs`). So a box
that has just rebased onto an image containing a new widget still draws the old
bar, and "the new widgets aren't there even after a reboot" is this — not a
broken payload, and not something a rebuild fixes. Run the replay.

Two things to expect once it has been:

- **The running shell keeps the pre-replay state until it restarts.** It reads
  `shell.json` at startup, so the new layout appears only after
  `omarchy-restart-shell`. Check the shell's start time against the file's mtime
  before blaming the payload.
- **A replayed `shell.json` drifts from the payload again on first write.** The
  shell normalises the file (sorted keys, an empty `bar.layout.tray`), so the
  next `--plan` reports a `backup` for that file alone. Benign, and not evidence
  the payload is stale.

## Vendoring a third-party plugin

A vendored plugin is a fork you now maintain — treat it as one:

- **Ship only what its own checkout tracks.** `git -C <dir> ls-files` to list
  them, and exclude `.git`. A plugin directory collects junk (`*.bak` of a file
  the author was editing, editor swap files), and the payload replays whatever is
  in the tree.
- **Confirm `git status` is clean first.** Otherwise you are shipping someone's
  uncommitted local edit and cannot tell it from upstream later.
- **Record the upstream HEAD in the commit message.** A vendored clone cannot be
  merged forward, only re-vendored, so the message is the only place that says
  which revision this is. Say it is unmodified if it is.
- **Keep the clone's `moduleName`/`ipcTarget` at the stock values.** That is the
  clone contract — it is what keeps the pill's popout handoff and the bar's
  identity lookup working — and third-party clones do the same thing (a cloned
  workspaces widget keeps `moduleName: "omarchy.workspaces"`). A payload grep for
  the stock id will hit these files; that is deliberate, not a stale reference.
- **Ship runtime files only.** A plugin that is also an app carries a full
  project tree: drop `README.md`, `preview.png`, `CLAUDE.md`, `docs/`, `.github/`,
  `.claude/`. The payload replays whatever is in the tree, so documentation and
  agent scaffolding would land in every user's `~/.config/omarchy/plugins/<id>/`.
  Keep `LICENSE`, and keep any asset the plugin's own code opens — a
  `Service.qml` that installs `~/.local/share/applications/<app>.desktop` needs
  that `.desktop` and its `icon.png` shipped beside it.
- **Never ship the plugin's own `.gitignore`.** Inside the payload it governs the
  IMAGE repo's index for that directory, so later additions there are silently
  ignored and `git status` stays clean while the payload grows.
- **Copy with `rsync -a`, not plain `cp`.** The plugin's `bin/*` and helpers must
  keep their execute bit; a payload copy that loses it makes every `Process` that
  runs them exit 127, with the plugin otherwise looking perfect.
- **Prove the create path, not just the no-op.** On a box that already runs the
  plugin every file reads `identical`, which only proves byte-equality with what
  is running. Re-run the same plan against an empty home to prove a fresh
  machine gets it:
  `HOME=$(mktemp -d) HURUNAGUS_CONFIGS_DIR=$PWD/system_files/usr/share/hurunagus/config omarchy-hurunagus-configs --plan --no-theme`
  → `create N, back up 0, leave 0 unchanged`, N = the plugin's file count, plus a
  `create` for the payload's `shell.json`. The helper walks the payload
  (`find … -type f -o -type l`), so a new plugin directory needs no registration
  — only its entry in the helper's `#` inventory comment, in the same commit.

## A keybinding cannot be shipped. A menu row can.

This is the one that looks like it should work and does not:

- `default/hypr/bindings/` is globbed by an aggregate using
  `require_all.files()`, so a file dropped there looks wired up — but **nothing
  requires that aggregate**. Only `default.hypr.apps` is loaded, and that is via
  `windows.lua`. A binding added to the bindings directory is never read.
- The only authoring surface is `~/.config/hypr/bindings.lua`; `setup.keybindings`
  in the menu just opens that file in the config editor.
- So shipping a binding means the payload owning a personal-overrides file. That
  is not inconsistent on its own — the payload already owns `shell.json`, which
  the user also tunes — but this file additionally carries blocks written by
  other tools (`flea --default`, `flea --picker`), so two writers would fight
  over it and a replay would clobber edits neither writer knows about.

**Ship reachability instead:** a row in `extensions/omarchy-menu.jsonc` under
`trigger.*`, with `"action": "omarchy-shell shell summon <pluginId>"` — the same
shape the stock menu uses for its summon/panel rows (`trigger.clipboard-history`,
`trigger.tests.*`). A feature with no bar slot has no click target, so the menu
row IS its entry point on a fresh machine. Then **say in the report that no
binding ships**, in one line under its own heading: it is a decision the user may
disagree with, and revisiting it is one line either way.

## A font is an asset, cached at build time

- `system_files/usr/share/fonts/<name>/<File>.ttf`, plus `fc-cache -f <dir>` in
  `build.sh`, then **fail the build if the file is missing** — the repo's own
  convention is "an image that silently ships without X is worse than a red
  build".
- Prefer this over building the font during the image build (`build.sh` never
  builds from source; anything compiled lives in a COPR with a `.spec`) and over
  packaging a few KB that are ours.
- Make the consumer degrade rather than break — see the font-family guard in
  `references/full-screen-panels.md`.
- A generated asset shipped without its generator can drift from it. Commit the
  generator beside the binary or note in the commit where the generator lives.

## Getting it built (read the whole trigger block)

The image workflow triggers on **`push` to `main`** (with `paths-ignore` for
README-only changes), on pull requests to `main`, on a weekly schedule, and on
`workflow_dispatch` — so pushing a payload change does start a build, and a run
appears in `gh run list` within seconds.

Read the entire `on:` block before telling the user what a push will do. Grepping
it with a small `-A` window shows only the first triggers and hides the rest
(the `push:` entry sits below `pull_request:` and `schedule:`), which is how a
confident, wrong "pushing does not build" gets said out loud. Confirm with
`gh run list` after pushing rather than reasoning from the file.

To see what a box is really running, rather than inferring it from a rebase:
`rpm-ostree status` prints the booted deployment as
`Version: latest.<YYYYMMDD>-<sha>` — the commit it was built from — with the
previous deployment listed beneath it. "Did the rebase land?" is one command.
