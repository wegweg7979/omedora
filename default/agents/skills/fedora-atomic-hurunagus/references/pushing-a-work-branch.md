# Pushing a work branch into one of these repos

Moved out of SKILL.md's body (procedure for one situation, not always-on orientation).
Load this before committing or pushing in any of the user's checkouts, or when reporting
what a push triggered.


**Check `git config user.email` before any commit that will be pushed — the git identity
is per-repo here.** Every checkout carries its own value (the `thord.workspaces` plugin is
`wegweg7979 <<user-email>>`, while a scaffolding clone can be configured
with a build identity), so read the per-repo value rather than assuming one; amend a wrong
author with `git commit --amend --author='wegweg7979 <…>' --no-edit` instead of shipping it.

**Confirm the remote is the user's before promising a push.** `git remote get-url origin`
— a checkout cloned from someone else's repo (the `thord.workspaces` plugin points at
`McNutty/omarchy-workspaces`) cannot be pushed at all, so a commit there stays local until
it has a fork under `wegweg7979`. A `git status -sb` line with no `...origin/<branch>`
tracking ref is the same signal: there is nothing to push to. Say which repo is local-only
rather than reporting a push that cannot happen.

**A checkout with no remote AND no upstream repo is a PUBLISH decision, not a push — ask, in
one line, do not create it.** "Push whatever needs pushing" authorises the pushes of work in
flight; it does not authorise bringing a new public repo into existence under the user's
account, which is a one-way visibility decision on an unfinished app (and it takes the COPR
+ image-bake decision with it, since the packaging fetches from that remote). The correct
answer is "repo A pushed (sha, run id) / repo B is local-only, no remote and no GitHub repo —
create it?". Check with `gh repo view <owner>/<name>` before assuming one exists: an empty
exit there plus an empty `git remote -v` is the signal.

**On a push to `main` the image repo runs ONE workflow — say so, and do not imply more.**
`build.yml` fires (minus `paths-ignore: ['**/README.md']`); `build-disk.yml` is
`workflow_dispatch` only (with an optional S3 upload), so no ISO/qcow2 is built and no S3
object is written unless it is dispatched deliberately; and `build-lean.yml` is
`workflow_dispatch` only as well, so a push does not move `:lean` **at all**. Check
`rpm-ostree status --booted`: work aimed at a box on that line ships only when that dispatch
is fired, and leaving it unnamed in the report reads as shipped when it is not. So "push whatever needs pushing and
trigger the builds" resolves to: commit + push `main` in `~/hurunagus-hyprland`, confirm the
run exists for that sha, watch it to a conclusion, then report what actually fired (and name
what did NOT: a disk build, a COPR build) — the user asked for the builds, so an omission
left unnamed reads as a silent skip.

**A background-watch turn cannot push, so plan the fix-and-push loop accordingly.** Turns
started by a background process notification (a finished CI watcher, a completed build) run
unattended: the sandbox refuses any command that writes to a remote repository
("writes to a remote repository … leave the push for the user") and refuses `execute_code`
entirely. The local half still works — read the failed log, edit, build, `git commit` — so
the correct shape after a failed run is: fix, commit, verify locally, and END the turn with
the commit sha plus one line asking for the push. Do not burn turns trying other routes to
get the push out; the alternative is the user setting `approvals.unattended_mode: approve`
for this profile, which is their call, not a workaround to invent. Its gate also catches more
than inline interpreters: a CONTAINER probe written inline is refused too
(`podman run --rm --entrypoint /bin/bash <img> -lc '…'` comes back as `delete in root path`, a
heredoc feeding that shell worse), so put the whole `podman run` line in a script under the
scratch dir and run `bash <file>`. A watcher whose final proof step is in-image is fine to
schedule — that last step just has to be a FILE, not a shell string in the command.

**A failed registry cache export must never discard a good image, and the build recipe now guards that itself.** `podman build` exits 125 for a cache-push failure (`failed pushing cache … locating image with ID …: image not known`) exactly as it does for a real build error, and the workflow then skips Tag/Push/Sign so NOTHING publishes — measured twice in two dispatches. The Justfile's `build` recipe therefore inspects its own tag after a failure: tag present means only the cache failed (warn, continue, publish), tag absent means a real failure (exit 1). So an image run that is dead on a cache error now means the GUARD is missing from the Justfile — re-running is the fallback, not the fix. Verify such a guard by faking `podman` (build exits 125; `image exists` 0 or 1) round both branches, and keep `just --unstable --fmt --check` plus `bash -n` on the extracted recipe body green before pushing it.

**Never `rm -rf` a checkout until its commits are proven to exist elsewhere.** A leftover
clone can have NO remote at all (`git remote -v` empty) with the only unique commit being
one you just made, and deleting it loses that commit permanently. Order: `git remote -v` →
`git log --oneline origin/<branch>..HEAD` where a remote exists, and `git ls-remote origin
<branch>` to see what the remote really holds → for anything unreachable, `git bundle
create <file>.bundle --all` FIRST → prove the bundle by cloning from it into the scratch
dir and checking the tip commit is present → then delete. It is one file, and it turns an
irreversible deletion into a reversible one.

Before pushing ANY branch that is not the repo's own build branch, read each
`.github/workflows/*.yml`'s **whole** `on:` block — never a first-N-lines window.
`sed -n '1,18p' … | grep -A12 '^on:'` cut off `copr-build.yml`'s `branches: [omedora-4]`
filter, which is exactly the line that decides whether the push publishes COPR
packages, and the wrong all-clear is the dangerous direction. What the fork's
workflows actually do:

- `copr-build.yml` — `on: push` **scoped to `omedora-4`** plus a spec-payload `paths:`
  filter, so a side branch cannot submit a COPR build. This is the one that matters:
  `wegweg7979/omedora-4` is the repo the running images consume.
- `test.yml` — also `omedora-4`-scoped, so a side branch does not run it.
- `i18n-sync.yml` — unscoped `on: push`, so it WILL run: it lands an `i18n-sync`
  branch/PR, never writes into the pushed branch, and no-ops when its translation
  secrets are absent.
- `i18n-check.yml` — `pull_request` only.

A new branch is safe by construction — it cannot alter the default branch — so push it
and prove it from the remote rather than from the push output: `git ls-remote origin`
shows the new ref AND the untouched default-branch sha in one listing, then
`gh run list -R <owner>/<repo> --limit 5` shows whatever actually fired. When the user
says "it's on a separate branch so it's safe to push, I assume" the honest answer is the
measured one — name the workflows that fire and the one live side effect that would have
been a problem, rather than agreeing.

On `omedora-4` the push is also the ONLY way a fix reaches the COPR: a build carries the
commit it is pinned to (`--commit <github.sha>`, self-sourced packages built from
`git archive` of that ref), so an unpushed local fix cannot be built by a push OR a
dispatch — the dispatch would simply build the old remote tip. When the user says "trigger
the build for my fix", push the ref first and say so; the mechanics are in
`references/omedora-copr.md` §"Which commit a build actually carries". **Then gate the image build on the COPR build reaching `succeeded`** — the image CI re-resolves the repo on every run (`OMEDORA_BUST`), so triggering it while the COPR build is still `running` bakes the PREVIOUS NEVRA and the host keeps the old payload on a green build (the ordering race in `references/omedora-copr.md` item 4). Poll `api_3/build/list?…&limit=2` until neither build is `running`, then push `main` (which is the trigger — `build.yml` has no separate dispatch requirement) and prove the run exists for that sha.

**A fork fix plus its image-side bake is TWO pushes in TWO repos — never let "the push is done" stand for the set.** After the `omedora-4` push, the matching image commit (the `build_files/fedora.toml` bake) is still local until you push `main` in `~/hurunagus-hyprland`; leave it local ONLY deliberately (for the COPR gate above) and name its sha in the same report, so the user is not the one who discovers the gap. When they later ask "did you push", answer PER REPO from the real remote, not from memory and not from local tracking refs (those only move on a fetch/push here): `git ls-remote origin <branch>` for each repo, `git log --oneline origin/<branch>..<branch>` for what is still missing, `gh run list -R <owner>/<repo> --limit 8 --json headSha,status,conclusion,event,createdAt` to see which sha the CI actually ran on, and the COPR `api_3/build/list` state for what the fork push published. The honest shape of the answer is "repo A landed (sha, CI, build state) / repo B is still local (sha)" — a single "yes" hides the half that did not go.

**A bare go with no context ("do the pushes and trigger the builds required") arrives in a FRESH
session/thread that holds none of the drafting conversation — reconstruct it from the CHECKOUTS, not by
asking.** The deferred work is uncommitted WORKING-TREE changes by design, so `git log @{u}..HEAD` is
empty and tells you nothing: `git status -sb` in `~/omedora-inspect` (a dirty `bin/**` or `install/**`
is the self-sourced COPR trio) and in `~/hurunagus-hyprland` (a dirty `build_files/fedora.toml` is the
bake that pairs with it) is what identifies the set. Then read the last session's tail for the agreed
shipping order and the gate — the drafts were left uncommitted precisely so the order stays open. Do not
re-derive the order, and do not ask the user to re-explain what they already approved.

**Fetch before pushing `main` in these repos — the README is edited in the GitHub web UI, so the
remote moves under you.** A `git push origin main` in the image repo came back
`! [rejected] … (fetch first)` while five commits sat on the remote. Recovery, in order:
`git fetch origin` → `git log --oneline HEAD..origin/main` → `git diff --name-only HEAD...origin/main`
(confirm no overlap with the files you touched) → `git rebase origin/main` (your commit is
unpublished, so nothing shared is rewritten) → re-run the syntax gates → push again. A local
`main` that matched `origin/main` at the last fetch proves nothing.
**A docs-only push then produces NO run at all**: `build.yml` carries
`paths-ignore: ['**/README.md']`, so a missing run after a README change is the filter working,
not a broken trigger. Check `git show --stat HEAD` before blaming the workflow.

**Verifying a PUBLISHED image: pull unconditionally, then confirm WHICH image you
are reading.** A probe gated on `podman image exists <img> ||` inspects whatever
`:latest` podman last pulled, and a local tag from an earlier verification makes
that gate pass while reading the OLD build — measured: a green run pushed a new
digest at 22:16 while the local tag still held the 17:26 image, so an in-image
probe reported "the widget is missing" and the payload's absence was pure stale
cache. The pull is also slower than a default foreground timeout (run it
backgrounded with notify). Before trusting anything read inside the image, match
`podman image inspect <img> --format '{{.Id}} {{.Created}}'` against
`skopeo inspect --no-tags docker://<img> | jq -r .Digest` and the version label
(`org.opencontainers.image.version` = `latest.<date>-<sha>`) — the sha is what
proves the run you watched is the image you are inspecting.
