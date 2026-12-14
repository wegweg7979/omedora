# Adding a command or a keybind to the omedora fork

Omedora is the upstream-Omarchy fork the image installs. Commands and keybinds are
the two things the user most often asks to add ("put it in omedora"), because they
reach every box through the COPR instead of waiting for an image rebuild.

## Commands (`bin/`)

- **The filename is the route.** `bin/omarchy-<verb>` becomes `omarchy <verb>` and
  appears in `omarchy commands`, `--help` and the keybindings menu. A `bin/` file
  without the `omarchy-` prefix still installs to `/usr/bin`, but the dispatcher
  never lists it — if the user should be able to *find* it as a command, prefix it
  (`bin/say-page` had to be renamed to `bin/omarchy-read` for exactly this).
- **Metadata in the first 80 lines** (the dispatcher only scans that far):
  `# omarchy:summary=…`, `# omarchy:args=…`, `# omarchy:examples=…` (only when the
  args need explaining), `# omarchy:group=<group that already exists>`.
- **Prove the command surface, do not assume it**:
  `OMARCHY_PATH=$PWD ./bin/omarchy commands --check` prints
  `Command metadata check passed (N commands)`, and
  `OMARCHY_PATH=$PWD ./bin/omarchy commands --json | jq '.commands[] | select(.name=="<verb>")'`
  proves the route exists. Running the command from the checkout
  (`OMARCHY_PATH=$PWD ./bin/omarchy <verb> --text-only …`) is the cheap functional
  check before any RPM exists.

## Keybinds (`default/hypr/`)

- **Binding files are explicitly required, not globbed.** Add your file under
  `default/hypr/bindings/` and one line in `default/hypr/omarchy.lua`:
  `require_optional.module("default.hypr.bindings.<file>")`. Inside the file `o` is
  a global from `helpers.lua` — no require needed. Put fork-only binds in their own
  file so an upstream update never collides with them.
- **Table dispatch is not the dispatcher**: `{ panel = "<plugin-id>" }` runs
  `omarchy-shell shell toggle <plugin-id>`; `{ menu = … }`, `{ ipc = … }`,
  `{ audio = … }`, `{ launch = … }`, `{ tui = … }` likewise map to specific
  helpers. **`{ omarchy = "x" }` means `omarchy-launch-x`**, not `omarchy x` — for
  the dispatcher route pass a plain command string: `"omarchy read --clipboard"`.
- **Chords must be unique across the whole default set**, and that is enforced:
  `bash test/shell.d/hyprland-binding-conflicts-test.sh` prints the colliding pair
  (`SUPER + SHIFT + C -> Calendar` / `-> Weather board`). Survey before choosing:
  `grep -rhoE 'SUPER (\+ ALT)? \+ SHIFT \+ [A-Z]' default/ --include="*.lua" | sort -u`.
  In this fork every plain `SUPER + SHIFT + <letter>` is taken; new pairs go on
  `SUPER + ALT + SHIFT + <letter>` (also grep that space first).
- The full-screen boards (weather, fleet) are Quickshell panels summoned by plugin
  id; they are overlays, so do not put them on a chord that also toggles the bar.

## Packaging rules a rebuild will punish you for

- **omedora packages own only new, unowned `/etc` paths** (`%config(noreplace)`).
  Never scriptlet-touch an `/etc` file another package owns (upstream's own rule);
  when a registration line has to go inside such a file — e.g. speech-dispatcher's
  `speechd.conf`, which has no drop-in directory — bake that line in the **image**
  and keep the module/config file itself in the RPM.
- **The COPR workflow does not watch `etc/**`.** It triggers on spec/sources,
  `version`, `bin/**`, `install/**`, `config/**`, `default/**`, `themes/**`,
  `shell/**`, `migrations/**`, `applications/**`. A change confined to an existing
  package's `etc/` will silently ship nothing: ride it with the spec edit or a
  version bump, or add the path to the workflow.
- **Verify the artifact, not the build status.** `dnf5 download --refresh
  --destdir=<scratch> '<name>-<NEVRA>'`, then `bsdtar -tf` / `bsdtar -xOf` to read
  the file out of the RPM. The NEVRA embeds the commit (`…git<sha>`): a NEVRA still
  showing the previous sha means the run or the repo metadata picked the old build,
  which `succeeded` alone cannot tell you. Prefer the explicit NEVRA over a bare
  package name — `dnf5 download <name>` happily grabs a stale candidate.
- **Land work on the stable line properly**: push the work branch, then
  `git push origin HEAD:omedora-4` after proving fast-forward safety with
  `git merge-base --is-ancestor origin/omedora-4 HEAD`. A local `omedora-4` is often
  stale or divergent — push the ref, do not `reset --hard` a branch you did not
  create.
- **Inventory what a push ships**: `git rev-list --left-right --count origin/omedora-4...HEAD`
  and `git log --oneline origin/omedora-4..HEAD` — a work branch usually carries
  more than today's commit, and the user is told what went out.
