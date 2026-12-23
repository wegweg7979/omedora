# Re-porting the omedora fork onto a rewritten upstream

Upstream `AndrewGaspar/omedora:omedora-4` **rewrites its own history** on Omarchy
release bumps (the fetch prints `+ <old>...<new> omedora-4 -> upstream/omedora-4 (forced
update)`), so the fork can never fast-forward and a merge is the wrong tool. This is
the measured procedure for re-porting the fork's deltas onto the new line; the
in-repo `PLAN-*.md` at the omedora fork root are the written record of the previous
campaigns and should be read before starting a new one.

## -1. Never signal the live session (read before any command)

- **No session-ending command on the user's host, ever**: `omarchy logout|reboot|shutdown`, `omarchy-system <action>`, `uwsm stop`, `systemctl --user stop wayland-*`. `bin/omarchy` resolves a direct route by scanning `bin/`, so a carried `bin/omarchy-system-<action>` WINS over `omarchy-system <action> --execute` — stubbing `omarchy-system` in PATH is not protection, the legacy script runs a real `uwsm stop` and the desktop drops to the login manager. Probe dispatch and help paths only (`--help`, `omarchy commands --json`, stub first on PATH).
- **A compositor that "crashed" at that moment may only have died on exit.** Before blaming a bug, read the backtrace for `__cxa_finalize` / `_dl_fini` / `aquamarine` destructor frames and `journalctl --user` for `uwsm: Stopping compositor` — both say something asked it to stop.
- **Run the L1 suite in CI or a nested container**, never against the live compositor, and never a repo test that shells out to a session action.
- **This rule is not rebase-scoped.** The dangerous probe happens in the middle of ordinary test/phase work (dispatching a command to see how it resolves), not while reading the port plan, so re-read this header before any command that touches `omarchy`, `omarchy-system`, `uwsm` or `systemctl --user`.

## 0. Protect what works, before touching anything

- **Pin the booted deployment first.** "This build performs magically, don't let it
get deleted" is a deployment pin, not a registry tag. `rpm-ostree` has **no `pin`
subcommand any more** (modern versions answer `error: Unknown command 'pin'` and
print the command list) — use the ostree one, as root: `ostree admin pin booted`,
undo with `ostree admin pin -u booted`. Verify by reading `Pinned: yes` under the
booted entry in `rpm-ostree status` and in `ostree admin status`; a pinned
deployment survives rebases and stage cleans.
- **Root actions go to the user, not through the agent.** This box requires an
interactive password for root commands and there is no passwordless rule; a
non-interactive attempt failing is the expected answer, so print the command and
let the user run it rather than trying to work around the prompt.
- **A registry tag is not the protection.** GHCR keeps manifests by digest unless
someone deletes them or a retention policy is set, and this host has no registry
login (`podman login --get-login ghcr.io` errors) while the keyring `gh` token's
scopes are `gist, read:org, repo, workflow` — no `write:packages`. Say that plainly
rather than promising a tag.
- **Tag the fork tip** so the known-good line has a code anchor:
`git tag -a <line>-final <sha> -m "..."` then `git push origin <tag>`; confirm with
`git ls-remote --tags origin <tag>` (it prints the annotated tag object, not the
commit — the tag exists when a line comes back). Tag pushes do not fire the COPR
workflow: `copr-build.yml` triggers on `push` to `branches: [omedora-4]` with spec
/ version path filters, never on tags.

## 1. Measure before deciding anything

- **Patch-id accounting, not commit counts.** `git rev-list --left-right --count
upstream/omedora-4...HEAD` inverts after a rewrite and overstates the work
(hundreds of "ahead" commits are byte-identical patches under new hashes). Use
`git cherry -v upstream/omedora-4 HEAD`: lines starting `+` are genuinely ours,
lines starting `-` already exist upstream.
- **Conflict cost without touching the worktree:**
`git merge-tree --write-tree --name-only --no-messages HEAD upstream/omedora-4`
returns rc 1 and one path per conflicted file when the merge conflicts. Cluster
those paths by top-level directory to see whether the damage is in `manual/`-style
docs or in `bin/`, `migrations/`, `install/`. Hundreds of conflicted paths —
especially anything in `bin/` and `migrations/` — retire the merge option for good.
- **The real delta is the file set, not the commit range.** Diff both trees by
path set: files present only in ours, files only upstream, files both sides
touched since the merge base. Group our-only paths by directory; that grouping is
the port plan (test suites, the skills payload, theme stills, `bin/` helpers,
packaging).
- **Read spec versions per side instead of trusting the changelog:**
`git show <ref>:omedora/packaging/copr/hyprland.spec | grep ^Version:` for each
compositor-library spec; count specs on both sides (`git ls-tree -r --name-only
<ref> | grep -c '\.spec$'`) and comm the basenames to see what the new line
packages that we do not.

## 2. Strategy: thin delta, phased

Branch from the upstream tip and re-apply the fork as a delta — do **not** merge
and do not cherry-pick the range. Keep the phase shape that has worked:
phase 1 immutable layer (ostree), phase 2 distro dispatch third token,
phase 3 migration gates, phase 4 re-assert the prune, phase 5 packaging follows
upstream as-is plus tidy-ups, phase 6 fork-only payload. Each phase is its own
commit so a bad phase can be dropped without unwinding the rest.

## 3. What is fork-exclusive and must be re-carried

Grep for the token before assuming a feature still needs porting —
`git grep -l fedora-ostree upstream/<line> | wc -l` returning 0 while the fork has
dozens is the proof the immutable layer is still ours: the distro detector's third
token, `bin/omarchy-ostree/{pkg.py,update,update-available}`, runtime migration and
finalize gates, the fork's custom theme stills, and `default/agents/skills` (the
local agent-skill payload, which upstream does not carry).

**Carry a retired helper only when nothing else resolves its route.** Several fork
files exist only because an older upstream lacked an equivalent
(`omarchy-system-{logout,reboot,shutdown}`, `omarchy-pkg-installable`,
`omarchy-boot-direct`, `omarchy-launch-config-editor`, `omarchy-installed-service-*`).
Once the new line ships `omarchy-system`, a carried `bin/omarchy-system-<action>` is
not inert: the dispatcher resolves a direct route by scanning `bin/`, so the legacy
file wins over `omarchy-system <action> --execute`, and the legacy logout runs a real
`uwsm stop`. Before carrying any such file, grep for a reference
(`grep -rn '<name>' --include=*.sh --include=*.lua --include=*.qml --include=*.json`);
zero references means leave it out, and re-check the route with `bin/omarchy <action>
--help` against a stub, never the live action.

## 4. Release-bump facts that change the port every time

- **Theme stills leave the git tree.** Recent Omarchy lines move theme backgrounds
into a packaged `omarchy-themes-backgrounds` RPM installed under
`/usr/share/omarchy/themes` (where `omarchy-theme-set` looks). The fork's
`themes/<name>/backgrounds/*` therefore has to be installed to that packaged path —
keep it in `omedora.spec` `%files`, or cut a small noarch
`omarchy-themes-<family>` package. Same bytes either way; a wallpaper set is tens
of megabytes and rides every image pull, so say the size out loud and offer to trim
duplicates.
- **A pruned feature can come back upstream.** When the new line packages
twenty-odd specs for a stack the fork deliberately pruned, that is a decision
table entry (keep the prune / adopt), not a merge conflict.
- **Compositor bumps cascade through the whole COPR wave** (hyprland, aquamarine,
hyprutils, hypxrland, titlebars, share picker): the local specs are the authority
on versions, and the fork's vendored/snapshot pins usually need re-deriving, not
just a version bump.
- **Payload/shell clones are version-coupled.** Bar widgets and panel plugins built
against the old shell's plugin registry / `shell.json` need a re-test against the
new shell before any image ships them — measure the shell churn
(`git diff --shortstat <old>..<new> -- shell`) and name it as a risk.

## 5. Answering "did we push X?"

Three independent reads, all cheap: the branch tip equals the remote ref
(`git rev-list --left-right --count origin/main...HEAD` → `0 0`) and the commit
subject matches; the `build.yml` run for that sha says `conclusion: success`
(`gh run list -R <owner>/<repo> --json databaseId,headSha,status,conclusion`); and
the registry tag carries that sha in its version label
(`skopeo inspect --no-tags docker://ghcr.io/<owner>/<repo>:latest` →
`org.opencontainers.image.version` like `latest.<date>-<shortsha>`). Pushed and
built is not the same as deployed — say which of the three the box is on.

## 6. Carrying a phase onto the new tree (mechanics)

- **Diff against the previous line, not the merge base.** Per file:
`git diff upstream/<old-line> <fork-tip> -- <file>`, then
`git apply -3 --whitespace=nowarn`. The hunk lands on the new line's rewritten
body, so upstream's fresh logic survives and only the fork's own lines move.
Diffing from the merge base instead drags the old line's body back in and
silently reverts the release's work.
- **A clean apply is not proof of correctness.** After applying, read
`git diff upstream/<new-line> -- <changed files>` and confirm every remaining
hunk is the intended one (dispatch arm, gate, map entry). If upstream
independently made the same change (a pin bump, a restart-before-migrate call),
the hunk becomes a no-op and the file ends byte-identical — that is success, and
the phase commit should say so rather than claiming a change it did not make.
- **`error: <file>: does not match index` means that hunk is already partly there.**
Re-running a delta after a batch in-tree rewrite (a token conversion across many
files) cannot 3-way apply; read the file's current state and apply that one hunk
by hand instead of re-running the whole patch.
- **Sweep for dispatch points the phase list missed.** The previous campaign's
commit file list is a starting point, not the whole set. Enumerate every file
with an arm — `grep -rlE '^[[:space:]]*fedora\)' bin install etc` — and filter
the ones that never mention `fedora-ostree`. For each, check the previous line's
fork tip: armed there means this phase missed it (carry it now); never armed there
means it is pruned or unreachable on the image (leave it, and say why).

## 7. Migration gates and the pkg-add abort trap

- **Gates are exact compares upstream.** `[[ "$(omarchy-distro)" == "fedora" ]]`
never matches on the image (`fedora-ostree`), so Arch-only work runs: pacman,
mkinitcpio, limine, bootctl, snapper, `/usr` writes. Rewrite the compare to a
pattern and keep each file's polarity (`== "fedora"` → `== fedora*`). Leave
`|| exit 0` bodies alone — those are Fedora-ONLY migrations and must keep running
on the image.
- **Prove the gates; do not eyeball them.** Put a stub `omarchy-distro` that
echoes `$OMARCHY_DISTRO` first on PATH and evaluate each gate line followed by
`echo REACHED` under both tokens: skip-gates must reach on `arch` and not on
`fedora-ostree`; Fedora-only gates the reverse. A handful of files showing the
inverted form is correct, not a bug.
- **One failing `omarchy-pkg-add` aborts the whole queue.** The immutable helper
exits 1 for an unmapped dnf package (message: bake it into the image) and 0 for a
`source = "skip"` map entry, so an unguarded migration that adds a package can
stop every later migration. Sweep each migration's add targets before committing:
`OMARCHY_PATH=<tree> OMARCHY_PKG_DRY_RUN=1 python3 bin/omarchy-ostree/pkg.py add
<pkg>` — rc 0 means satisfied (baked rpm, flatpak, skip), rc 1 means it aborts.
- **Satisfy a package with a map entry before gating the migration around it**,
and only gate what genuinely cannot be baked. A package the new line puts in its
base list is satisfied once that image boots — that is not a defect, so say so
rather than adding a skip entry for it.
- **Restore-and-gate beats delete.** A deleted upstream migration never gets its
"done" marker, so host state diverges from upstream forever and the next rebase
re-litigates it. Restore the file, add the gate plus a comment naming what to bake
before the gate can go, and let it record as done.
- **Distro tests must pin the ostree seam.** A fixture asserting `ID=fedora` →
`fedora` passes in a mutable CI container and fails ON the ostree host, because
`/run/ostree-booted` exists. Set `OMARCHY_OSTREE_MARKER` explicitly in every such
assertion (a nonexistent path for mutable, a fixture file for ostree) and assert
both outcomes; otherwise the suite's result depends on which machine runs it.
- **`install/config/*.sh` leaves carry the same exact compare** (docker, locale,
enable-services, firewall, theme-system were all still `== "fedora"` after the
migrations sweep). Grep the whole tree for the token, not just `migrations/`.
- **A test that `source`s an install leaf tests whichever body the HOST resolves.**
Once the gate is corrected, such a test silently switches to the Fedora branch on
this box and starts failing. Pin the token the file means to exercise
(`export OMARCHY_DISTRO=arch` for an Arch-body test) and say so in a comment.

## 8. Phase 4: the prune and its reference repair

- **Deleting an upstream file is a reference-repair job, not just `git rm`.** Build
the list of deleted basenames, grep the tree for each, and fix every *executable*
reference before committing: `run_logged` lines in `install/hardware/all*.sh` and
`install/user/all.sh`, the case list in `install/helpers/logging.sh`, menu rows,
**`%files` in the specs** (a spec listing a removed unit or script fails the RPM
build), the first-run `enable-user-units.sh` list, and the upgraders' enable calls.
Prose — AGENTS.md, docs, CHANGELOG, repo-metadata file lists — can keep the name.
- **Menu rows: drop only rows whose `action`/`when` names a pruned command.** Do
not try to remove "empty groups" by key prefix: `omarchy-menu.jsonc` keys are a
flat dotted namespace with no parent/child relation, so a prefix-based emptiness
pass deletes hundreds of unrelated entries. Re-parse the file after editing.
- **Check who sources a config before deleting it.** A hardware Lua config can be
sourced unconditionally by the compositor's config (the NVIDIA one is), so
deleting it breaks config-load tests on a machine that will never match it.
- **A pruned command prunes its tests — section by section.** Delete a whole test
file only when it tests nothing else; otherwise cut the section. Follow shared
fixtures: a removed setup block leaves variables unset and every later section
dies with `unbound variable`.
- **Baseline the suite before judging the damage.**
`git worktree add <scratch> <previous commit>` and run the same suite there, then
compare the failing-file *sets* (`comm`), not assertion counts. The branch usually
carries its own pre-existing failures; "same set before and after" is the proof of
no regression, and "N failures" alone proves nothing.
- **The AI CLI row is not part of the AI prune.** Drop the desktop/commercial
apps and their installers (ChatGPT Desktop, OpenClaw and friends), but keep
`omarchy-install-ai-cli`, `bin/fedora/install-ai-cli` and
`install/packages/fedora-ai-cli.list` whole: agents install per-user through mise
(opencode, claude, codex, copilot, crush…), nothing is baked and nothing is
declared system-wide, so pruning them costs a menu row and saves no bytes. When in
doubt ask — the fork's owner has a standing preference for keeping opencode.

## 9. Phase 5: packaging the new line

- **Take the new line's specs as written.** The fork's own spec edits are usually
version bumps the upstream wave has since passed (compositor, aquamarine,
hyprutils, quickshell). Diff `git diff <old-line> <fork-tip> --
omedora/packaging/copr/<spec>` first and drop every hunk whose only content is a
Version/Release bump — re-applying it reverts the release.
- **Ship only stills the new line does not already package.** Read the upstream
data package's tree (`api.github.com/repos/<org>/<pkg>/git/trees/<tag>?recursive=1`)
and compare `(theme, basename-without-extension)` against the fork's files: the
same stem in another format (.png vs .webp) is the same picture. Dedupe by stem
before quoting anything, then report the class and the size the user asked about
(stills, not "files under themes/") — a count collected loosely and then used to
justify a 90 MB package is how a wrong number reaches the user.
- **A data-only split must be excluded from the runtime RPM.** After `cp -a
themes %{buildroot}…`, delete what the split package owns (`find … -depth -type d
-name backgrounds -exec rm -rf {} +`); otherwise the runtime carries the bytes and
the new package duplicates them.
- **Mirror the Arch dependency when upstream moves data into a package.** The new
data package is a dependency of the omarchy package on Arch but is usually missing
from the Fedora base list and from the spec's Requires — the image then ships
themes with no wallpapers at all. Add the Requires and state the mechanism.
- **Build the RPM locally to prove it; `rpmspec -P` only proves it parses.**
`rpmbuild` is not on the atomic host, so run it in a container:
`podman run --rm -v <scratch>:/src:z fedora:45`, `dnf -q install -y rpm-build`,
`git archive --format=tar.gz --prefix=<name>-<version>/ -o <scratch>/omedora-self.tar.gz HEAD`,
then `rpmbuild -bb --define "_topdir /tmp/rpmbuild"` and read `rpm -qlp` on the
result. The file list is the evidence, both for "the files are where
`omarchy-theme-set` reads" and for "the runtime no longer carries them".
- **`bogus date in %changelog` is a real error**, not cosmetic: `rpmbuild` warns
when the weekday does not match the date. Compute the day (or drop the weekday
convention the file already uses) instead of typing a day name.
- **Self-source specs are marker-based.** `Source0: omedora-self.tar.gz` makes
`.copr/srpm.sh` and `build-local.sh` run `git archive HEAD` with prefix
`omedora-<that spec's own Version>/` and stamp Release with commit date+sha. That
is how files living in the repo get packaged without committing a tarball; the
spec's `%setup -n` must match that prefix, and its Version need not match
`omedora.spec`'s.
- **Fork-only specs belong under `omedora/packaging/copr/`** — the one tree the
COPR workflow's path filter, `build-repo.sh` and the SRPM tooling all watch — and
must be added to `build-repo.sh`'s `SPECS` array. A spec in a root-level
`packaging/copr/` is invisible to all three, and that root tree does not survive a
re-port at all.

## 10. Publishing: the COPR wave after a force-push

- **Fork identity lives in files upstream also ships**, so a path-level diff calls
them "theirs to take". Before publishing, check the ones that do work: the owner
default in `bin/omedora-copr` (it must answer `<fork-owner>/omedora-4`; upstream's
owner registers nothing and the job dies on the first package), the comment in
`.github/workflows/copr-build.yml`, `quickshell.spec`'s `-DDISTRIBUTOR`, the tests
bound to the owner (`copr-chroot-probe`, `coexistence-plan`), and the fork banner.
Grep for the owner string and expect hits in all of them.
- **A force-push reaches the workflow with an unreachable `before`.** The package
list is `git diff --name-only <before> HEAD -- omedora/packaging/copr/*.spec`; on a
rewritten branch `before` is orphaned, the script falls back to `HEAD~1`, and only
the last commit's specs are submitted. Trigger the wave explicitly:
`gh workflow run copr-build.yml -R <owner>/omedora --ref <branch> -f packages="<names>"`
(an empty input is not "all specs").
- **Build in dependency waves, then retry once.** COPR starts a submission's
packages in parallel, so dependents fail on an unsatisfied `pkgconfig(...)` version
that reads like a real error. Submit the bottom of the stack first (glaze,
hyprland-protocols, hyprwayland-scanner, hyprwire, hyprutils, hyprgraphics,
hyprcursor, hyprlang, aquamarine), wait for `succeeded`, then the upper wave
(hyprland, hyprtoolkit, guiutils, titlebars, apps, themes packages). Re-submitting
the two or three that failed is usually all that is needed.
- **spectool fetches URL sources only.** A bare `Source1: <filename>` is staged from
the repo, so a release asset that is not committed silently disappears and the SRPM
step fails before any build starts. Use the full release URL and keep the `.sources`
pin keyed by the asset's basename.
- **Read the release assets instead of guessing the name.** GitHub may publish
`pkg_<ver>_linux_amd64.tar.gz` where the spec assumed hyphens, and the archive may
unpack flat instead of into a directory. `curl -sS
https://api.github.com/repos/<org>/<pkg>/releases | jq` lists them; download once,
`sha256sum`, `tar tzf` for the layout, then pin that hash.
- **Reproduce a failing build locally rather than guessing.** `.copr/srpm.sh <spec>
<outdir>` inside a `fedora:45` container (`dnf -q install -y rpm-build rpmdevtools
git curl`, repo mounted `:z`) runs the same spectool → pin-verify → rpmbuild
sequence and prints the exact failure. The API's build list is anonymous, but failed
builds come back with `result_url: null`, so their logs are behind the COPR login.
- **Verify from the outside:** `api_3/build/list?ownername=<owner>&projectname=<proj>&limit=N`
  carries `state` and `source_package.version` per build; filter by `submitted_on` to
  see only the current wave, otherwise older successes of the same package name read
  as this wave's results.
- **Push the rewritten branch with a lease, after tagging the old tip.**
  `git tag -a <line>-pre-<version> <old-sha> && git push origin <tag>` then
  `git push origin HEAD:<branch> --force-with-lease=<branch>:<old-sha>`; the lease turns
  a remote that moved under you into a refusal instead of a clobber, and the tag is what
  makes the previous line recoverable (`git checkout <tag> -- <path>`).
- **Dependency waves, concretely:** the bottom of the Hyprland stack submits alone
  (glaze, hyprland-protocols, hyprwayland-scanner, hyprwire, hyprutils, hyprgraphics,
  hyprcursor, hyprlang, aquamarine) — wait for `succeeded` on all of them, then submit
  the upper wave. A dependent that failed on `pkgconfig(x) >= y` passes on the retry;
  do not touch its spec for that reason.
- **One package can sit `running` for an hour and still be healthy.** voxtype compiles
  whisper.cpp tiers; the aggregate reads `53/54` while that one works. Poll the
  per-package latest build state and wait rather than re-submitting or cancelling — a
  duplicate submission competes for the same workers.
- **The image installs the fork's data packages explicitly.** `omarchy-themes-<family>`
  and the speed-test client are in no base list, so `build_files/build.sh` adds them
  beside `dnf5 install -y omedora omedora-settings`; that build can only succeed after
  the wave publishes those NEVRAs, so push the image branch once the wave is green,
  never alongside it.

## 11. The audits a re-port must satisfy

- **byte-identity is additive-only per file**, so a prune trips it on every deleted
file and every edited catalog. Do not allowlist hundreds of individual lines: add
two documented classes — `PRUNED` (an explicit list of files removed on purpose,
where the whole-file deletion is the review) and `FORK_DIVERGENCE` (path glob →
reason, with the audit still reporting the deleted-line count) — and keep both
explicit enough that one more divergence still fails.
- **Pin the distro in the test harness.** Upstream CI runs the unit suites where
`omarchy-distro` falls back to `arch`; on a fedora-ostree host the same scripts take
the immutable arm and every Arch-path assertion fails for the wrong reason.
`export OMARCHY_DISTRO="${OMARCHY_DISTRO:-arch}"` in `test/all` and
`test/shell.d/base-test.sh` (tests that want the Fedora path export it themselves)
fixes a whole cluster in one change.
- **A gate detector that matches the literal token goes blind after the rewrite.**
`migration-gating` looked for `"fedora" ]] && exit 0`, so every `fedora*` gate read
as ungated and any migration that can `exit 75` failed the audit; accept the pattern
(`[[:space:]]*"?fedora\*"?[[:space:]]*\]\] && exit 0`). Use `[[:space:]]`, not
`[ \t]` — `grep -E` does not expand `\t`.
- **A menu-row prune cascades into catalogs and audits.** Drop the ids from
`default/i18n/en/menu.json` (other languages keep orphans; only English is
checked), drop the dead `cli` keys from every `default/i18n/*/cli.json`, drop the
ids from `menu-guard-fedora-test.sh`'s `ROWS`, and drop the now-unreachable
`SAME_ON_FEDORA` / `PARTIAL_SKIPS` entries from `menu-pkg-audit-test.sh` (its stale
check fails until you do). The i18n extract scan's zero-literal gate also needs a
documented baseline when upstream itself ships unextracted strings.
- **Judge the residue against a pristine worktree, not a count.** Run the failing
files in `git worktree add <scratch> upstream/<line>` under the same env; what fails
there too is upstream debt, and naming it that way is the honest report.
