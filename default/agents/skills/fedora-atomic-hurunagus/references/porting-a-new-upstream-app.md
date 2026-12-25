# Porting a newer Omarchy app onto the Omedora 4.5 line

Worked example: **Game Vibes** (Omarchy 4.6's arcade + Studio server) onto the 4.5 payload.
Use this when the user says "real omarchy has X, i want it in hurunagus" and X shipped after our pin.

## 1. Read the app off upstream, not off the press release

Our repo branch is `port/upstream-20261122` on top of `origin/omedora-4`; the pin is
`omedora-base-*` in `omedora/architecture.md`. Pull the app's real files at the release tag:

```bash
git clone -q --depth 1 --branch v4.6.0 --filter=blob:none --sparse \
  https://github.com/omacom/omarchy.git om46   # repo is omacom/omarchy (basecamp/ redirects)
cd om46 && git sparse-checkout set bin default/games applications/icons icons \
  default/hypr/apps default/agents/skills test/shell.d default/i18n
```

Find the app by name first (`gh api 'repos/omacom/omarchy/git/trees/quattro?recursive=1' --jq '.tree[].path'`
| grep -i <name>) — the file set (bin commands, `default/<app>/`, `.desktop`, icon, hypr
rule, agent skill, test) tells you which breakpoints to check.

## 2. What lands where in omedora

`omedora/packaging/copr/omedora-settings.spec` already copies `bin/*`, `default/**` and
`applications/**` wholesale (and installs `applications/*.desktop` into `/etc/skel` plus
`omarchy-refresh-applications` for existing users). So an app port is a **file copy into
`~/omedora-inspect`, no spec edit** — unless the app needs a new RPM.

Commands are discovered by scanning `bin/omarchy-*` metadata headers, and the hypr config
globs `default/hypr/apps/*.lua` (`default/hypr/apps.lua` → `require_all.files`), so both are
additive with no registry edit. The group must already exist in `bin/omarchy`'s
`GROUP_DESCRIPTIONS` (`games` did).

## 3. Divergences to expect on Fedora

- **Window class carries the browser brand.** A Chromium `--app` window is
  `<brand>-<host>__<path>-Default`: upstream hardcodes `chrome-127.0.0.1__game-vibes-Default`
  in the server, the hypr rule and `StartupWMClass`. Brave Origin is the default browser here,
  so match the family: `^(chrome|chromium|brave|microsoft-edge|vivaldi|opera|helium)-…$`.
  Miss this and fullscreen/focus silently no-op (`hyprctl activewindow -j` never matches).
- **4.6-only helpers must degrade, not crash.** `runOmarchy()` in `vibes-server.mjs` returns
  `''` for a missing `$OMARCHY_PATH/bin/<cmd>`, so `omarchy-models` / `omarchy-models-warmup`
  (4.6) leaving the local/network model lists empty is correct behaviour, not a bug.
- **Lua API moves.** 4.6's `default/hypr/apps/games.lua` uses `o.has_tag` + per-tag
  `idle_inhibit`/input flipping; 4.5 has `tag = "+name"` rules but not `o.has_tag` — skip that
  file and keep only the plain class rule, or `hyprctl configerrors` goes non-empty.
- **i18n keys:** a new string (`games.vibesRepoPlaceholder`, …) exists only in the newer
  `default/i18n/*/cli.json`. `omarchy-i18n` prints the key itself when it is missing, which
  shows in a `gum` prompt. Merge the missing keys into every locale (load both JSONs, add only
  what is absent, sort, `ensure_ascii=False`, 2-space indent — the diff stays additive-only).
- Skipped without a word of warning: theme-icon templates (`icons/*/<app>.svg.tpl`) when the
  4.5 theme system has no slot for them — the PNG app icon is what the launcher uses.

## 4. Prove it runs before any image build

Mirror the live payload into a scratch tree of **symlinks**, then overlay the ported files —
no copy of the ~100 MB payload, and the tree tracks the running image:

```bash
cp -as /usr/share/omarchy /tmp/stage          # dirs real, files symlinks
cp -a repo/default/games/. /tmp/stage/default/games/
OMARCHY_PATH=/tmp/stage node /tmp/stage/default/games/vibes-server.mjs --ready-file <fifo>
```

Then load the `bootUrl` it prints in the agent browser. Traps, all measured:

- **The boot nonce is single-use** — a `curl` health check on the boot URL redeems it and the
  browser then gets `Forbidden: launch Game Vibes through omarchy-games-vibes-launch`.
  `curl -o /dev/null` counts as a redemption. Load it in the browser first, or restart the server.
- **The server idle-exits after 30 s** with no Studio window connected (`armIdleExit(30000)`
  at boot, then 4 s after the last window closes). Start it and load the page in the next tool
  call, or pass the private `--no-idle-exit` flag when driving it headless.
- **`/ipc/open` answers 409 when no window is connected**, by design, so the launcher opens a
  fresh window — a "second window opened" is not proof the hand-off is broken.
- Software-GL browsers render three.js games (Checkmate) as a blank canvas; verify those by
  fetching the game page *and* `three.min.js` from the games origin (both 200) instead of by eye.

## 5. Carry the app's own test, and gate what the base lacks

Upstream's `test/shell.d/<app>-test.sh` runs against the ported copy as-is when it mocks its
own helpers. Only 4.6-only commands need a guard:

```bash
if [[ -x $ROOT/bin/omarchy-agent-make ]]; then … else skip "… (command not in this payload)"; fi
```

`test/all` runs `test/cli` + `test/shell` (which globs `test/shell.d/*-test.sh`), so a new
test file is picked up automatically. **Do not indent heredoc bodies** when wrapping a block in
`if` — the `SH` delimiter must stay at column 0.

## 6. Byte-identity, and what the next rebase owes

`test/byte-identity-test.sh` diffs files that exist at the pin. Brand-new files are ignored, so
this port needs no `ALLOW`/`CARRIED` entries **now**; once the pin moves past 4.6 those files
become upstream files and every modified line (`WINDOW_CLASS`, the hypr rule string,
`StartupWMClass`, the test's skip guard) needs one. Say so in the commit body and CHANGELOG.

## 7. Ship it, then make it usable before the rebase

- Commit on the working branch and push it (standing permission). A push to **`omedora-4`** is
  what fires `copr-build.yml`; a push to a port branch builds nothing. Landing the branch on
  `omedora-4` also publishes whatever else sits on it — hand that push to the user.
- Payload → COPR → **image rebuild → rebase** (user's step) is the only way it reaches `/usr`.
  Meanwhile a `$HOME` trial works and is worth building: a mirror tree at
  `~/.local/share/hurunagus/omarchy-shadow` (`cp -as /usr/share/omarchy` + symlinks to the
  ported files), the app's bin scripts reached through `~/.local/bin` shims that
  **hand off to `/usr/bin/<cmd>` as soon as the image ships the real one**, the `.desktop` in
  `~/.local/share/applications` (a bare `Exec=` resolves — the compositor's PATH carries
  `~/.local/bin`), the icon in `~/.local/share/icons/hicolor/512x512/apps`, and the fullscreen
  rule appended to `~/.config/hypr/looknfeel.lua` behind `hyprctl reload` +
  `hyprctl configerrors`. `omarchy <group> <verb>` will NOT list a shadowed command (the
  dispatcher scans `/usr/share/omarchy/bin`, not `$OMARCHY_PATH`); invoke the command directly.
- Cleanup, once the image carries it: delete the shadow tree, the payload copy, the shims, the
  local `.desktop` and the looknfeel block (the payload ships its own).

## 8. Game Vibes with the user's own agent (hermes), not the Studio's

The Studio can only drive `agy`/`claude`/`codex`/`opencode`/`pi`, and the box's default agent is
`hermes` — so the Studio silently falls back to `AGENTS[0]` (Antigravity), which asks for a Google
login on a machine where nothing is signed in. That is expected, not a port bug. The working flow
without any login:

- `~/.hermes/skills/omarchy-make-game` → symlink to the skill dir (`omarchy-provision-user` re-points
  it to `/usr/share/omarchy/...` with `ln -sfn` after the rebase, so a shadow-path link is safe).
- `huru-vibes-new <name>` (`~/.local/bin`) copies the skill's `template.html` to
  `~/Games/vibes/<name>/index.html` and ensures `~/Games/vibes/three.min.js`. The agent then edits
  that file in place instead of scaffolding it by hand.
- Hot-reload is real and verified: `fs.watch(VIBES_DIR, { recursive: true })` broadcasts `games`
  for a new slug and `reload` for edits in a known one — the arcade's "N GAMES READY" count went
  5→6 with no page reload. The beginner's trap: the arcade is a `<canvas>`, so check it by
  screenshot, not by reading DOM tiles.
- The agent's self-check needs `omarchy agent look page` — a 4.6 command, so carry
  `bin/omarchy-agent-look-page` with the port and widen its browser search to the Chromium family
  (`type -P google-chrome-stable` alone fails on a Brave-Origin box). Locally the dispatcher still
  won't route `omarchy agent look page` (it scans `/usr/share/omarchy/bin`), so call
  `omarchy-agent-look-page` directly until the image ships it.

### Adding your own agent to the Studio (ACP)

When the user's agent is not one of upstream's five, add it instead of falling back: the Studio's
per-turn child fits any agent that streams events, and Hermes ships `hermes acp`, an Agent Client
Protocol server over stdio. What it takes, all of it verified:

- `SUPPORTED_AGENTS` entry (`{ id, label, bin }`) — the picker, `VALID_AGENT_IDS`, the default-agent
  selection and the "no agent" card all read that one list.
- The child needs `stdio[0] = 'pipe'` (the others get `'ignore'`), and the handshake is
  `initialize` → `session/new` (or `session/load` to keep working on a game) → `session/prompt`,
  written as one JSON object per line. Keep the ids explicit (1..4): the replies are matched by id.
- Map `session/update` notifications: `agent_message_chunk` → `emitDelta`,
  `agent_thought_chunk` → `emitThinking`, `tool_call` / `tool_call_update` → `activity(id, label,
  {state})`. `formatToolStatus` wants a bare tool name (`read_file`, not `read_file: index.html`),
  so split the title on `:` and pass `locations[0].path` as the path.
- **`session/load` returns NO sessionId** (the client supplied it) while `session/new` does; a
  failed load answers `null`. Treating the load reply as "no id" silently creates a second session
  and the agent loses the game's context — the bug this port first shipped with. History replay
  arrives as `session/update` during the load, so suppress updates until the load reply lands.
- ACP asks for edit approval with a server→client `session/request_permission` request. There is
  no approval UI in the Studio, so answer the `allow*` option, same trust as the other agents'
  bypass flags. Kill the child after the `session/prompt` reply so the Studio's `close` handler
  finishes the turn (and its hot-reload/adoption logic runs).
- Model selection has no ACP setter (the option list is advertised but `session/set_config_option`
  only types `edit_approval_policy`), so leave the Studio's model menu empty for that agent and
  say model choice is the agent's own config.
- Prove it by driving two turns and reading `.msg-reply` in the page: the second reply must quote
  the first turn's change. `hermes sessions list` also shows whether a second session was created.
