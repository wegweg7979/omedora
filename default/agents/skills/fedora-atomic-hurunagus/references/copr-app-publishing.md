# Publishing a standalone app to Fedora COPR

The user's own apps go to their own GitHub repo and their own COPR project
(`<owner>/<app>`), not into the omedora fork. Drive COPR's API v3 with `curl` —
no `copr-cli` install is needed on an immutable host.

## The path for one of the user's own apps, end to end

The shape to reuse for the next app (each rung has its own section below).
Confirmed live on **huruwave** (2026-11) — the first app to ride the whole path
and be played off the booted image:

1. **App repo** — `github.com/<owner>/<app>` carrying `rpm/<app>.spec`.
2. **COPR project + SCM package** — create with `--chroot fedora-<N>-x86_64`,
   `add-package-scm` with `--webhook-rebuild on`. Retention keeps the newest
   build of a published app indefinitely, so the image may depend on the repo
   forever (read the `auto_prune` note, not the flag's name).
3. **Prove the spec in a throwaway container of the user's OWN image** before any
   COPR submit — `%check` must pass with no display, no D-Bus, no scanning.
4. **Image block** in `build_files/build.sh`, in its own `::group::`, install
   UNGUARDED and echo the resolved EVR:
   `copr enable <owner>/<app>` → `dnf5 install -y <app>` → `copr disable <owner>/<app>`.
   **A runtime dependency that is a stock Fedora package is a separate unguarded
   `dnf5 install -y` block, never a second COPR** — huruwave draws its spectrum
   with `cava` straight from the Fedora repo. Nothing new is pulled in at runtime
   for either block: the app's other deps (mpv, yt-dlp) are already in the image.
5. **CI green → verify the PUBLISHED image**, not the build log (rung ladder
   below: run log for the NEVRA, second host's dnf for installability, `podman
   pull` + look inside for what really shipped).
   **A green build does not mean YOUR commit**: a project with no webhook and
   `auto_rebuild: false` builds nothing on push, and a submitted build can succeed
   while producing the PREVIOUS release from COPR's stale source snapshot — the log's
   `git checkout`/`Downloading` lines are the only proof of what went in. See
   `references/copr-stale-source-and-webhook.md` for the diagnosis and the fix.
6. **Rebase, reboot, then RUN the app.** A green build proves the RPM landed;
   only playing music out of it proves it works, and that observation comes from
   the user's own session — ask rather than declaring success from green.

Live census of the shape (2026-11): five own-app COPRs are baked this way —
**airgraph, huruwave, huru-calendar** (plugin payload), **hyprglaze**, and
**flea** (the Omarchy file manager, `wegweg7979/flea`, added 2026-11-21 — see
`references/flea-port.md` for its thin-LTO `%build`, which is the one spec here
whose upstream profile CANNOT finish inside COPR's 5 h build ceiling). In any
built image or on a rebased host, `grep -m1 enabled= /etc/yum.repos.d/_copr*wegweg*`
reads `enabled=0` for all of them and `enabled=1` only for `omedora-4` — the repo
FILE persists by design (`copr disable` does not remove it), so the `enabled=`
line is the only signal that matters.

## Credentials

- The token page is `https://copr.fedorainfracloud.org/api/` (must be logged in;
  an account provisioned minutes ago may lag — confirm the header shows the
  username before assuming a missing button). It shows a whole `[copr-cli]` block.
- Save it to `~/.config/copr`, mode 600. The block's `login` field is the username
  used for basic auth; `username` is the account name.
- **Basic auth is `-u "$login:$token"`.** Using `username:$token` fails with
  `Login invalid/expired. Please visit .../api to get or renew your API token.` —
  a valid token looks dead. Keep the secret out of argv/output: a tiny script
  that `sed`s the fields out of the file is enough.
- **Name the variables so the trap cannot recur:** writing the client with `login`
  and `username` as variable names invites sending the wrong one — the variable
  swap was fixed while the `Authorization` header line still used the old name,
  so the same misleading 401 came back a second time. Use `auth_user` for the
  `login` field and `owner` for the project owner.
- A GET for a project that does not exist returns 404 whether or not auth works,
  so auth cannot be proven from a read. Prove it with a write (project create).

## Project settings you CANNOT change, and what they actually mean

`auto_prune` and `persistent` are **COPR-admin-only** fields. The token
authenticates (`copr-cli whoami` → the username) and the edit still fails:

```
$ copr-cli modify <owner>/<project> --auto-prune off
exit=7
Error: Operation requires API authentication. …
Error: Non-admin cannot disable auto-prunning.
```

No user-facing route exists: `PATCH`/`PUT`/`POST /api_3/project`, and the legacy
`api_2/edit/project` + `api/edit/project`, all answer 404. Do not promise the
user this toggle — only a COPR admin can flip it.

**Do not treat `auto_prune: true` as a fragility.** Retention is documented: COPR
keeps ONE build per package per project indefinitely and deletes only the older
ones after 14 days; on the **Pulp** backend (check `"storage": "pulp"` in the
project JSON) retention is count-based — the 5 most recent successful builds per
package. Either way the newest build of a published app does not age out from
project inactivity, so an image that installs it from the COPR stays buildable.
Assess this from COPR's retention rules, not from the flag's name (a warning
built on the name alone sent the user chasing a non-problem).

## Driving COPR on the immutable host

`copr-cli` is not installed and `dnf5 install` cannot write `/usr`, so make a
scratch venv — it reads the token from `~/.config/copr` automatically:

```bash
python3 -m venv "$SCRATCH/coprvenv" && "$SCRATCH/coprvenv/bin/pip" install --quiet copr-cli
"$SCRATCH/coprvenv/bin/copr-cli" whoami          # proves the token works
```

Reads work over plain REST too: `GET /api_3/project?ownername=<o>&projectname=<p>`
with `Authorization: Bearer <token>` (print only selected keys — the JSON is
large and the token must never reach stdout).

## Endpoints (verified against the live API)

| Method + path | Purpose |
|---|---|
| `POST /api_3/project/add/{owner}` | create; JSON `name`, `chroots`, `description`, `instructions`, `homepage`, `contact`, `enable_net` |
| `POST /api_3/project/edit/{owner}/{project}` | edit metadata |
| `POST /api_3/package/add/{owner}/{project}/{pkg}/scm` | SCM package; JSON **`package_name` (required in the BODY too)**, `clone_url`, `committish`, `spec`, `scm_type: "git"`, `source_build_method: "rpkg"`, `webhook_rebuild: true` |
| `POST /api_3/package/edit/{owner}/{project}/{pkg}/scm` | edit; **POST**, not PUT (PUT answers "The method is not allowed") |
| `POST /api_3/package/build` | trigger; JSON `ownername`, `projectname`, `package_name` |
| `GET /api_3/build/{id}` | `state`, `source_package.url`, `repo_url` |
| `GET /api_3/build/built-packages/{id}` | per-chroot package list |
| `POST /api_3/webhook/generate/{owner}/{project}` | no body; returns `{"id": <project id>, "webhook_secret": "<uuid>"}` — build the URL yourself: `/webhooks/github/<id>/<secret>/<pkgname>/` |

- **`contact` must be an email address or a URL** — a bare username is refused
  with `{"error": "contact: Contact must be email address or URL"}`.
- **`package_name` is required in the SCM-add BODY**, not just in the path:
  omit it and the API answers `package_name: Please enter a valid package name
  in ^[-+_.a-zA-Z0-9]+$` about a perfectly valid name. (The path segment alone is
  not enough — read `copr/v3/proxies/package.py` when in doubt: it sends
  `data = {"package_name": packagename}`.)
- `auto_prune` is refused **at creation** for a non-admin too
  (`Non-admin cannot disable auto-prunning.`) — leave it out of the create body
  rather than retrying forever; see the retention rules above for why it does
  not matter.
- **`enable_net: true` is mandatory for any package whose build downloads** — Go
  modules, or Rust carrying a `git` dependency (cargo fetches crates.io AND the
  pinned fork at once); without it the chroot has no network and the build fails.
  Set it at project creation (`enable_net=True`) and confirm by reading
  `enable_net: true` back out of the project JSON.
- Installable check without touching `/etc/yum.repos.d` (tags, `dnf5` here is
  option-order sensitive):
  `dnf5 --setopt=cachedir=<scratch>/dnfcache --repofrompath=<name>,<repo_url>/fedora-45-x86_64/ --repo=<name> repoquery --available --latest-limit=1 --qf '%{location}\n' <pkg>`.
  `%{location}` prints the src AND the binary RPM — grep for the arch you want
  before curling it, or the URL comes out doubled and 404s.

- `auto_rebuild` is the READ field; the writable field on a package is
  `webhook_rebuild: true`. Set it, or the webhook fires and rebuilds nothing.
- `/api_3/project?ownername=…` needs `projectname` too, or it answers
  "Missing argument projectname" — the endpoint takes both or neither.

- **Reading `~/.config/copr` by hand is a trap, and a working GET proves nothing.**
  An `awk`-based `login:token` split (the shape this file's own docs suggest)
  produced credentials that failed every write with `Login invalid/expired. …`
  while project **reads kept working** — because COPR project metadata is
  public, so a GET succeeds without any auth at all. Parse the file with a real
  INI parser and strip whitespace, or sidestep it entirely:
  `python3 -m venv <scratch>/coprvenv && <venv>/bin/pip install copr-cli` then
  `copr-cli whoami`, which parses the file itself and prints the account name.
  `copr-cli` also covers the whole flow (`create --chroot … --enable-net on`,
  `add-package-scm … --spec rpm/<app>.spec --commit main --method rpkg
  --webhook-rebuild on`, `build-package <project> --name <pkg> --nowait`,
  `watch-build <id>`), so prefer it and keep raw `curl` for the endpoints it
  lacks (webhook generation).
- **`copr-cli` 2.9 (the new CLI) has NO `--homepage`/`--contact` on `create`** — both
  are `unrecognized arguments` (and a failed create leaves no project, so the
  following `add-package-scm` answers `Project <owner>/<project> does not exist`).
  Create with `--chroot fedora-<N>-x86_64 --enable-net on --description --instructions`
  and set the two metadata fields afterwards:
  `POST /api_3/project/edit/<owner>/<project>` with `{"homepage": …, "contact": …}`
  → HTTP 200 (this endpoint works for metadata; `auto_prune`/`persistent` stay
  admin-only). Project-level `enable_net` shows up as `enable_net: true` in the
  project JSON. Read the project id from the webhook-generate response, not a guess.
- **`add-package-scm <project> --name <pkg>` takes the project as a positional**
  (same as `build-package <project> --name <pkg> --nowait`, which replies with the
  build URL and `Created builds: <id>`). `--webhook-rebuild on` is the writable field.
- **Repointing an existing package is `edit-package-scm <owner>/<project> --name
  <pkg>`, and its branch/tag/hash flag is `--commit`, NOT `--committish`** —
  `--committish` answers `unrecognized arguments` (the substring in the API JSON
  is `committish`; the CLI spells it `--commit`). `copr-cli edit-package-scm --help`
  shows the accepted flags. When a tag build must actually carry new commits,
  repoint `--commit v<ver>` on the SCM package before `build` — a bare rebuild of
  the old `committish` emits the last release unchanged.

- **Multi-package specs**: one spec can carry several packages plus a
  metapackage; the main package needs a non-empty `%files` (give it the
  `%doc`/`%license` pair) or the build fails on an empty file list. Verify it the
  way COPR will build it — `dnf5 builddep -y --spec <spec>` installs ONLY the
  declared BuildRequires, so an undeclared-but-transitively-available dependency
  shows up as a failure there instead of silently working in your container.
- **A blank `Signature:` line from `rpm -qip` does not mean unsigned.** With the
  key not imported, that field prints empty while the package really carries
  `Header OpenPGP V4 RSA/SHA256`; read it with
  `rpm -qp --qf '%{rsaheader:pgpsig}'` or `rpm --checksig -v` (`NOKEY` there just
  means this host lacks the public key). Each COPR project gets its own key.
- **The GitHub webhook**: `copr-cli` cannot create it. `POST
  /api_3/webhook/generate/{owner}/{project}` returns `{id, webhook_secret}`;
  build the URL yourself (`/webhooks/github/<id>/<secret>/<pkgname>/`) and
  register it on the PACKAGING repo (`gh api repos/<o>/<r>/hooks --method POST
  -f config[url]=… -f config[content_type]=json -f events[]=create -f
  events[]=push -F active=true`). A `last_response.code == 200` on the first ping
  is the proof it points somewhere real.

## Submitting without a venv (stdlib only)

`POST /api_3/build/create/scm` with `{ownername, projectname, scm_type: "git",
clone_url, committish, spec, source_build_method: "rpkg"}` over stdlib `urllib`,
basic-auth as `login`+`token`, is the whole submission — `scripts/copr-submit.py`
reads `~/.config/copr` itself and never prints the token. Prefer it to a scratch
venv: the pruner can remove one mid-session, and `copr-cli` 2.9's `create` lacks
`--homepage`/`--contact` anyway.

Progress needs NO credentials at all — `/api_3/build/list?ownername=..&projectname=..&limit=..`
is public (`scripts/copr-watch.py` polls it and exits on the first terminal state).
Two shapes to expect there: `ended_on` is an **epoch int**, not a string, and a
project whose JSON reports `scm_repo_url: None` has **no webhook**, so a tag push
triggers nothing — an explicit call is always required.

## SCM package and build

- The SCM `spec` is a path relative to the repo root (`rpm/<app>.spec`).
- **The SCM build does not gate on your `.sources` hash the way a local container
  build does.** At import, `rpkg` downloads `Source0` into COPR's own lookaside
  (`…/repo/pkgs/<owner>/<project>/<pkg>/<pkg>-<ver>.tar.gz/md5/<md5>/…`) and the
  worker then fetches THAT copy — measured on a tag whose tree still carried the
  previous release's hash, which built fine and produced the right NEVRA. So a
  drifted `.sources` is not the thing to debug when an SCM build looks wrong: read
  the import line and the NEVRA (below), and keep `.sources` correct because it is
  what makes the LOCAL/container proof meaningful.
- Trigger and poll `GET /api_3/build/<id>`; a small app's SCM build runs about 6–7
  minutes (`importing → starting → running → succeeded`). A heavy Rust workspace is
  10 minutes to hours depending on its release profile — read the ceiling subsection
  below before promising anyone a duration.
- The spec's `Source0` is usually the tag archive
  (`%{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz`, unpacking to
  `<name>-<version>/`), whose sha256 can only be pinned AFTER the tag exists — a
  second commit. **When upstream publishes release assets, point `Source0` at the
  asset instead** (`%{url}/releases/download/v%{version}/<name>-v%{version}.tar.gz`):
  it is immutable, its hash is knowable immediately, and the packaging repo then
  needs no tag at all — `create_from_scm(committish="main")` builds the pinned
  release. rpkg verifies the `.sources` hash while fetching, so a build whose SRPM
  stage succeeded is proof the hash matched.

### No tag yet — build the SRPM locally and upload it

An SCM/tag build needs the tag to exist on GitHub, and pushing it is the user's
action (they hand over the COPR, not their `git push`). Do not stall the job on
that: build a **source RPM from the working tree** and upload it. COPR needs no
network for an uploaded SRPM (leave `enable_net` off), and `Source0` can keep
pointing at the tag archive that will exist later.

- Stage the tree with `rsync`-minus-`.git`/`build` into `<name>-<ver>/`, then
  `tar -czf <name>-<ver>.tar.gz <name>-<ver>`. **Never `git archive`** for this:
  brand-new packaging files (`pkgbuild/<name>.svg`, the desktop entry) are still
  untracked, get dropped, and the build fails on a missing icon.
- **Do not write `<name>.spec.sources` yet.** Its hash is GitHub's tag archive, which
  cannot be generated before the tag exists; a hash of the local tarball describes a
  different file and either fails or misleadingly "passes" the first tag build.
- Report it as what it is: an RPM built from the working tree, matching an
  UNPUSHED commit, with commit + tag + `bin/spec-sources` left to the user.

### Driving the API from `python-copr` instead of `copr-cli`

`pip install copr` into a scratch venv gives the same API v3 in-process, which is
the shortest path when `copr-cli` is absent on the immutable host:

```python
from copr.v3 import Client
c = Client.create_from_config_file()          # reads ~/.config/copr
c.project_proxy.add("owner", "app", chroots=["fedora-45-x86_64"],
                    description=..., instructions="sudo dnf copr enable owner/app",
                    homepage="https://github.com/owner/app",
                    contact="<email>", enable_net=False)
c.build_proxy.create_from_file("owner", "app", "/path/<name>-<ver>-1.fc45.src.rpm")
```

- **`create_from_file` takes NO `chroots`** (`TypeError: unexpected keyword
  argument 'chroots'`) — an uploaded SRPM goes to every chroot the project has,
  so set the project's chroots first.
- **`project_proxy.add` DOES take `homepage`/`contact`**, so the `copr-cli 2.9`
  two-step (create, then `project/edit`) is not needed on this path.
- Project objects are `Munch`: chroots live under `chroot_repos` (dict of
  chroot → URL), not `chroots`, and there is no `result_urls` — the per-chroot
  download URL comes from `build_chroot_proxy.get_list(build_id)`.
- **The SCM route needs no separate package step**: `build_proxy.create_from_scm(
  owner, project, clone_url=…, committish="main", spec="rpm/<app>.spec",
  scm_type="git", source_build_method="rpkg")` creates the SCM package when it is
  missing AND submits the build. `PackageProxy` has **no `add_scm`** in python-copr
  2.10 (`add`, `edit`, `delete`, `get`, `get_list`, `build` only).
- `Client` has **no `user_proxy`** (`AttributeError`) — there is no whoami on this
  path, so prove the token with the first WRITE (project create), never with a read.
- `c.webhook_proxy.generate(owner, project)` exists and returns
  `{id, webhook_secret}`, so the URL needs no raw `curl` either. Write the `gh api`
  body to a JSON file and pass `--input <file>` so the secret never reaches argv or
  the printed output.
- `build_proxy.get_list(owner, project)` takes **no `limit`** — pass a build id to
  `get` instead; `get_list` exists elsewhere (e.g. `build_chroot_proxy`) and its
  return objects mix `Munch` and plain dicts, so read fields with `obj.get(key)` or
  `getattr` rather than attribute access.
- Poll `build_proxy.get(id).state` (`pending → importing → running → succeeded`;
  ~2 min for a small Qt app from an uploaded SRPM). A fat-LTO Rust app runs for
  HOURS — poll it, never call it failed on elapsed time.
- **Watch a long build through its LIVE LOG, not only the state field.** The
  compressed `builder-live.log.gz` 404s until the build ends, but the UNCOMPRESSED
  `builder-live.log` beside it answers HTTP 200 the whole way and streams as cargo
  works. Get the base URL from the API instead of hand-building the path:
  `c.build_chroot_proxy.get(<build_id>, "<chroot>").result_url` →
  `https://download.copr.fedorainfracloud.org/results/<owner>/<project>/fedora-45-x86_64/<build_id>-<pkgname>/`,
  then `curl -sL "$base/builder-live.log"`.
- **A frozen log is normal, not a wedge.** `cargo` prints `Compiling <crate>` when a
  crate STARTS, so the tail sits byte-identical while the few huge crates compile and
  then through the LTO link — measured: `flea-gui`'s link held the log unchanged for
  over an hour on a COPR builder against ~19 min of silence for the same
  single-threaded link on this box.  Read the direction of travel from the log's SIZE
  across two polls, compare that silence with the same build's LOCAL link time, and
  only call it wedged past a multiple of it — but do not simply out-wait it either:
  COPR kills every build at a **5-hour ceiling**, and a fat-LTO link can spend that
  whole budget doing nothing visible. Fix the profile, not the patience (next
  subsection). `Killed` in the log is the one signal
  that the build is genuinely over (a tight container `--memory` cap produces it; see
  the cgroup evidence in `references/flea-port.md`).

### A heavy Rust workspace can eat COPR's whole ceiling — read the release profile first

COPR ends every build at a **5-hour ceiling**: the build is killed, it does not
finish late. A Rust workspace whose `Cargo.toml` sets
`[profile.release] lto = true, codegen-units = 1` compiles its crate graph in
parallel and then LINKS on one thread with all the bitcode in memory — the LINK,
not the compile, is what blows the budget. Measured on one 637-crate workspace
(Fedora 45, 8 CPUs): graph ~31 min, final link ~19 min at ~185 % CPU, memory peak
past a 12 GiB cgroup (OOM-killed there), and on a COPR builder the same build sat
in `%build` for 2h46m with no further log output and died at the ceiling.

- **Read the profile BEFORE the first submit**: `sed -n '/\[profile/,/^\[/p'
  Cargo.toml`. `lto = true` together with `codegen-units = 1` is the warning sign.
- **The lever is a `%build` env override, not a source patch**:
  `export CARGO_PROFILE_RELEASE_LTO=thin` +
  `export CARGO_PROFILE_RELEASE_CODEGEN_UNITS=16`. Same workspace: **10m49s**
  instead of ~50 min, for binaries ~15–20 % larger (14.0 vs 12.3 MB and 51.6 vs
  42.0 MB for its two binaries). Upstream itself sets exactly these two variables
  for its own test harness (its PKGBUILD `check()`), which is the precedent to
  quote when the divergence is written into the spec header.
- **This user treats a multi-hour build as a defect, not a fact of life.** When a
  heavy build threatens the ceiling, propose the cheaper profile at once with the
  measured numbers instead of waiting out a timeout — they will answer "do it now,
  it's too long".
- **Replacing a build whose spec must change: cancel, delete, push, resubmit.**
  `build_proxy.cancel(<id>)` flips a running build to `canceled` within seconds and
  it produces no artifact, so there is no NVR conflict; `build_proxy.delete(<id>)`
  then removes the record, after which the project's package list is EMPTY and the
  next `create_from_scm(...)` re-creates the SCM package. Never submit the
  replacement while the old build is still running.

### Never leave two builds at one NVR in the project

An uploaded-SRPM build and a later tag build both land on `<ver>-<rel>.<dist>`
(only a spec that embeds the commit in `Release` makes NEVRAs unique), and COPR
keys the stored artifact by that NVR. The two blobs then disagree with the one
repo metadata entry, and dnf refuses the file outright:

```
Inconsistent server data, reported file Content-Length: 197273,
repository metadata states file length: 197044
>>> Not finished - interrupted by error: Cannot download Packages/h/<name>.rpm:
    All mirrors were tried
```

- **Delete the whole PROJECT, not the stale build.** `build_proxy.delete(<id>)`
  drops the build record while the repo keeps serving the other blob's length —
  measured, the identical dnf error survived the delete. `project_proxy.delete(owner,
  project)` then `project_proxy.add(...)` with the same settings and ONE
  `create_from_scm` from the tag is what produced a repo whose metadata and files
  agree again. Verify other projects in the org still download before blaming COPR.
- **The first submit right after a recreate can fail at the SRPM stage** —
  `Attempt to build SRPM have failed`, the build carries no chroots, its
  `source_package` is all `None`, and every source-log URL 404s (those are only
  published once a worker runs). That is transient: re-submit the same
  `create_from_scm(...)`, and delete the failed record so the project has one build.
- Prefer choosing the route ONCE per release: if a tag is going to exist, skip the
  uploaded-SRPM seed entirely and build only from the tag.
- **A release pushed in one sequence spawns one webhook build PER PUSH, all at the
  same NVR.** The tag-archive ritual (push spec bump → push tag → push `.sources`
  pin) fires the webhook three times within a minute when the project has one; the
  builds sit `pending` together and the two whose imported tree still carried the
  previous release's `.sources` hash are the ones to drop. Read the build list
  immediately after the final push, keep ONLY the build created by the pin commit
  (the latest submission), and cancel+delete the others BEFORE any of them
  succeeds — otherwise two artifacts at one NVR hit the inconsistent-length failure
  above. `cancel`/`delete` are POSTs, not DELETE: `POST /api_3/build/cancel/<id>`
  and `POST /api_3/build/delete/<id>` (basic auth as `login`+`token` from
  `~/.config/copr`), both answer 200; verify with the public build list that one
  `pending`/`running` build remains before starting the watcher.
- **A build still RUNNING when the spec must change is the other case** — cancel it
  first (no artifact, so no NVR conflict), delete its record, then push and resubmit;
  that order is in the ceiling subsection above. Deleting the whole PROJECT is for the
  duplicate-artifact case, not for replacing a live build.

### Prove the FILE, not just the metadata

`repoquery` reads metadata and `install --assumeno` resolves deps, so both pass
while the artifact is unusable — that is exactly how a duplicate-NVR repo stayed
invisible. Finish by downloading the package on a host that is not the build box:

```bash
dnf5 -y --refresh --repofrompath=<n>,<repo_url>/fedora-45-x86_64/ --repo=<n> \
  download <app> --destdir "$OUT" && rpm -qlp "$OUT"/*.x86_64.rpm
```

## A Fedora Qt MINOR bump makes every QML app uninstallable — rebuild the fleet

Qt's private-API symbols are versioned per MINOR release (`libQt6Qml.so.6(Qt_6.11_PRIVATE_API)`)
and `qt_add_qml_module`-built apps link them, so an app built in COPR against Qt 6.12
cannot install beside Qt 6.11 — and **dnf does not fail, it settles for the newest
build that still fits** (measured: a green `:lean` build installed `huruwave-0.2.3`
while `0.4.2` was in the repo, because 0.4.x needed `Qt_6.12` and the image carried
6.11.2-3). Green build, month-old app. Nothing in the image build's exit status
shows it; only the installed NEVRA does.

- **Diagnose with requirements, not versions.** On the built image, list what is
  pinned to the OLD minor: `for p in $(rpm -qa); do rpm -qR "$p" | grep -q
  Qt_6.11_PRIVATE_API && echo "$p"; done | sort -u` (the `rpm -qa --qf '[%{NAME}\t%{REQUIRENAME}]'`
  form aborts with "array iterator used with different sized arrays"). For a
  candidate artifact, download it and read `rpm -qpR <rpm> | grep -oE 'Qt_6\.\d+_PRIVATE_API'`.
- **The list splits in two.** Fedora's own packages (qt6-*, kf6-*, kde-*, fcitx5-qt6,
  gstreamer1-plugins-good-qt6, layer-shell-qt) come back with the distro's mass
  rebuild. The user's COPR packages do NOT — each needs its own rebuild in COPR.
- **Rebuild an SCM package in place:** `POST /api_3/package/build` with
  `{ownername, projectname, package_name}` — it reuses the stored clone_url/committish/
  spec/subdirectory, so no re-submission and no risk of building the wrong tree.
  Verify the stored committish is the version you want FIRST: one project had
  `committish: v0.1.7` while the repo served 0.1.18, and a bare rebuild would have
  published an older release. If it is stale, repoint it
  (`POST /api_3/package/edit/{owner}/{project}/{pkg}/scm` with `{"package_name":
  <pkg>, "committish": "v<new>"}` — package_name IS required in the body, same trap
  as add) and then build.
- **An `upload`-type package has no source to rebuild from** (`source_type: upload`),
  so build a fresh SRPM locally and upload it. The multipart shape is NOT a bare
  file: form fields `ownername`, `projectname`, `project_dirname` plus the file
  under field name **`pkgs`** with `Content-Type: application/x-rpm`; a bare upload
  answers `Did not attempt to load JSON data because the request Content-Type was
  not 'application/json'`. Build the SRPM from the released tag archive in a
  container of the user's image (`rpmbuild -bs --define "_topdir /rpmbuild" <spec>`
  with `Source0`'s tarball in `SOURCES/`) — same NVR as before, new ABI.
- **A same-NVR rebuild makes repodata and the file disagree for a few minutes:**
  `dnf download` then dies with `Inconsistent server data, reported file
  Content-Length: 415848, repository metadata states file length: 392891` and even a
  checksum mismatch for the .src.rpm. That is the repodata catching up, not a broken
  build — retry with `--refresh` after a couple of minutes. (Permanent version: two
  builds left at one NVR, see the duplicate-NVR section above.)
- **Order matters: every rebuild must be PUBLISHED before the image build starts.** A
  flagship build launched six minutes before quickshell's rebuild landed, so it met the
  old, old-minor-linked shell — which is exactly what gave the next step something to
  downgrade. Poll the rebuilds to a terminal state, then dispatch the image.
- **NEVER force the Qt move with `dnf5 -y --refresh upgrade 'qt6*' …` — dnf answers it by
  DOWNGRADING an app, and the build stays green.** Measured: with the shell still linked
  to the old minor, the forced move pulled Fedora's ancient `quickshell 0.2.1`, removed
  the real `0.3.2`, and published that as `:latest`. Nothing needs the move anyway: a
  package installed FRESH resolves against the newest Qt by itself (measured in a
  container of the lean base: `dnf5 install huruwave …` → `huruwave-0.4.2` beside
  `qt6-qtbase-6.12.1`).
- **Fix it with a READ-ONLY guard that refuses to publish, placed after the apps install
  and before the COPRs are disabled.** Two conditions, both cheap and both read-only:
  - every installed package that links a Qt private API must link the INSTALLED minor —
    iterate `rpm -qa --qf '%{NAME}\n'`, read `rpm -qR <pkg> | grep -oE 'Qt_6\.[0-9]+_PRIVATE_API'`,
    and fail on a mismatch. Measured: fires on 41 packages when the minor is forced wrong,
    and PASSES on a merely old but consistent image (it tests coherence, not newness);
  - the installed `quickshell` must equal `dnf5 -q repoquery --available --latest-limit=1
    --qf '%{VERSION}' quickshell` — this is what catches the downgrade above, because a
    same-NVR ABI rebuild keeps the version string while a real downgrade does not.
  `exit 1` on either, and print both versions: **a non-zero `dnf5` does not stop `build.sh`**
  (no `set -e`), so a guard that only warns publishes the thing it was meant to stop.
- **Prove the fix in a container of the BASE image, not by reasoning:** enable the repos,
  install the apps, read `rpm -q huruwave qt6-qtbase` → e.g. `huruwave-0.4.2` with
  `qt6-qtbase-6.12.1`. Check both lines this way: the lean base
  (`quay.io/fedora/fedora-bootc:45`) may carry no Qt at all (fresh installs then resolve
  to the newest Qt themselves), while the flagship's `ublue-os/base-main` carries its own
  Qt/KDE set whose move depends on the Fedora rebuilds existing. Test the GUARD the same
  way before trusting it: inside the published (old but consistent) image it must PASS,
  and with the minor forced to a wrong value it must exit 1.

## Releasing: fetch first, and know what a pushed tag commits you to

The tag-archive ritual (`Version:` bump → commit → `git tag` → `bin/spec-sources`
→ commit the hash) has two failure modes that cost a round trip:

- **A local checkout is not the remote.** This repo's README gets edited through
  the GitHub web UI, so `git push origin main` silently becomes a rejected
  non-fast-forward (`hint: … use 'git pull' before pushing again`) and, worse, the
  `git push origin v<ver>` in the same scripted block still SUCCEEDS — you have
  published a tag pointing at a commit that is not on `main`, while COPR's SCM
  package builds the SPEC from `committish: main`. COPR builds from `main` with
  the OLD `Version:` and `Source0` hash then just rebuild the previous release, so
  nothing is damaged but nothing is released either. Always `git fetch origin` and
  compare `git rev-parse HEAD` against `origin/main` BEFORE the tag line, and read
  each push's output instead of the block's exit status.
- **A tag pushed before it was consumed can be moved.** If the tag points at an
  unpushed commit and no build has used it yet, `git rebase origin/main`,
  `git tag -d v<ver>`, re-tag, then `git push --force origin v<ver>` — cheaper and
  cleaner than burning a version number. Say so in the report; it is a forced ref
  update even when harmless.
- Build order that never fails the source-hash check: spec version + `.sources`
  hash both on `main` before any build imports the tree. A build that imports
  between the two commits fails on the hash, which is noise, not a real failure.
- **When the release tag exists, submit it as `create_from_scm(committish="v<ver>",
  spec="rpm/<app>.spec", scm_type="git", source_build_method="rpkg")`** — rpkg then
  verifies `<app>.spec.sources` while fetching, so a green build is proof the RPM
  came from the tagged tree. A bare `Push` from the user authorises the whole
  sequence: commit packaging → push `main` → `git tag -a` → push tag →
  `bin/spec-sources` → commit the hash → push → submit the tag build. Two commits,
  and the tag must exist before the second one can be written.
- **Tag the CODE commit, never the `.sources` pin commit.** The pin's value IS the tag
  archive's hash, so a tag sitting on the pin commit contains its own hash — circular, and
  no archive can ever match it. Order: bump spec → commit → fetch + push `main` →
  `git tag -a v<ver>` on that code commit → push the tag → `bin/spec-sources` → commit the
  pin → push. If a push in the middle was rejected (their web-UI commit landed), rebase and
  re-tag rather than tagging the pin; and when a pin is already PUSHED and wrong, correct it
  with a FORWARD commit — amending a pushed commit makes the next push a divergence and it
  is refused again, which reads as a broken remote.
- **Before submitting from `main`, prove the TAG archive carries the change**, not just the
  working tree: `curl -sSfL <Source0 URL> | tar -xzO <name>-<ver>/src/<file> | grep -c
  '<new symbol>'`. `bin/spec-sources` only proves the tarball unpacks and hash-matches;
  this proves the file inside it is the version being released. Cheap, and it catches a
  tag that was cut before the last feature commit.
- **The concrete submit, as run for one of these app repos:** `git push origin main
  v<ver>` → `bash bin/spec-sources` (fetches the tag archive, rewrites
  `rpm/<app>.spec.sources`) → commit + push the pin → `python3
  scripts/copr-submit.py <project> main rpm/<project>.spec` → watch it with `python3
  scripts/copr-watch.py <owner> <project> <build-id>` as a BACKGROUND job (~6–7 min).
  Read the SCM package's `source_dict` (`copr-cli get-package <owner>/<project> --name
  <pkg>`) before choosing the committish: these app packages build the spec from `main`,
  and the pin commit lands on `main` immediately after the tag, so `main` is what
  resolves the new NEVRA. Do not blanket-switch to a tag committish just because the
  bullet above offers one.

## RPM URL: read the repo metadata, never guess the path

- **`dnf5 repoquery` prints every matching package with NO separator between them**, so
  `--qf '%{name} …'` over `hyprglaze*` returns one run-together blob
  (`hyprglaze-…rpmhyprglaze-debuginfo-…rpm`). Neither `--qf '…\n'` nor a greedy
  `grep -oE 'name-[0-9][^ ]*\.rpm'` fixes it (the greedy pattern swallows the next
  filename). Split first, then match: `sed 's/\.rpm/.rpm\n/g' | grep -E '^<name>-[0-9].*\.rpm$'`.
- **Downloads 301-redirect off `download.copr.fedorainfracloud.org`** to
  `packages.redhat.com/api/pulp-content/public-copr/…` and then to an S3 signed URL on
  the Pulp backend (`storage: pulp`). `curl` needs `-L`; a `curl -I` that shows 301 is a
  file that EXISTS, not a broken URL.
- `.../fedora-<ver>-x86_64/<name>-<ver>-<rel>.rpm` answers 500 — and it does so for a
  package published days ago in the same org, so a 500 from `curl` is never evidence
  your build failed. The RPM lives under `Packages/<first-letter>/`; get the exact href
  from `repodata/repomd.xml` → `primary.xml.gz` → `<location href="Packages/…">` and
  follow redirects (`curl -L`). Cheaper still: let dnf read the metadata —
  `repoquery` to prove it is there, `install --assumeno` to prove the deps resolve.
- **The results directory is neither a repo nor a scrapeable index.** Under
  `copr-be.cloud.fedoraproject.org/results/<owner>/<project>/<chroot>/` the RPMs sit in
  `Packages/<first-letter>/`, and the sibling entries are **per-build directories**
  (`<build_id>-<package>/`) holding logs, the spec and a `success` marker — never an
  `.rpm`. That index is also served with **single-quoted** `href='…'` attributes, so a
  `href="…"` scrape matches nothing and reads exactly like "the package was never built".
  Resolve the URL from repo metadata (`dnf5 repoquery … %{location}`) or ask the API what a
  build produced (`GET /api_3/build/built-packages/{id}`); keep HTML scraping out of the
  loop. Note `GET /api_3/build/{id}` returns just the chroot **names**, and
  `api_3/build/list?build_id=` answers 400 — the id is a path segment, not a query arg.
- **Read the NEVRA to prove WHICH commit built the RPM.** The payload specs embed the git
  commit in the release (`…-1.202611181026gitd0068c9.fc45`), so after a push, matching that
  hash to HEAD is real proof the artifact came from your commit — far stronger than the
  newest build showing green, and it is the same string `rpm -q <pkg>` prints on a host, so
  it tells you which payload change a machine is actually running.

Verify the artifact rather than trusting the build's "succeeded":
`rpm -qip` shows `Release: …fc45`, the license, and the COPR signature
(`RSA/SHA256 … Key ID <key>`); `rpm -qlp` lists the payload.

## GitHub webhook

- **A configured webhook makes `copr-cli build-package` redundant.** The read-only
  `webhook_rebuild` field on the SCM package stays `null` even when a GitHub-side
  webhook exists and fires, so never conclude "tag pushes won't build" from the
  API: pushing a tag to the app repo created builds 11322609/11322613 on its own,
  and a `push` to `main` created another (11322614). Expect a solo build per push
  and read the build list before blaming a build for a broken release.
- URL: `https://copr.fedorainfracloud.org/webhooks/github/<project-id>/<uuid>/<pkgname>/`
- The trailing `<pkgname>` is required when the tag does not carry the package
  name (`v0.1.0`, not `airgraph-0.1.0`). Subscribe to `create` and `push`.
- `gh api repos/<owner>/<repo>/hooks --method POST -f "config[url]=…" -f "config[content_type]=json" -f "events[]=create" -f "events[]=push" -F "active=true"`.
  The first delivery is a ping; `last_response.code == 200` proves the URL.

### An app with nothing to compile

A Quickshell/QML app (or any script-only app) has no `%build`, so its spec is
files and links: `BuildArch: noarch`, `%autosetup` only, and an `%install` that
copies the tree into `%{_datadir}/<app>` and creates what the runtime cannot:

- **The interface-module links go in at install time**, relative, pointing at the
  package that owns the shell's UI kit: `ln -s ../omarchy/shell/Ui
  %{buildroot}%{_datadir}/<app>/Ui`. `/usr` is read-only at runtime, so the app
  cannot make them itself, and an absolute target is what rpmbuild warns about
  ("absolute symlink"). The repo-side launcher must create those links only when
  its own directory is writable and exit with a clear message otherwise.
- **A one-line door on PATH**: `/usr/bin/<app>` is `#!/bin/sh` +
  `exec /usr/share/<app>/bin/<app> "$@"`, so the real launcher still resolves
  its own directory and all its relative helper paths. rpmbuild's shebang
  mangling rewrites it to `/usr/bin/sh` — harmless.
- **`%check` has nothing to compile**, so spend it on `desktop-file-validate`,
  `bash -n` over every shipped helper, and `test -f`/`test -L` on the tree: a
  syntax error otherwise ships as a broken app instead of a red build.
- **`Requires:` the package that owns the UI kit** (on the Fedora rebase,
  `omedora`) plus the runtime tools the helpers call (`quickshell`, `mpv`, `jq`,
  `curl`, `bubblewrap`, `iproute`, `socat`, `python3-dbus`, `python3-gobject`,
  `wl-clipboard`). Requires are not resolved at build time, so this costs nothing
  in COPR.
- Prove the packaged tree before publishing: extract the RPM into a scratch
  prefix, point `<prefix>/usr/share/omarchy/shell` at the real one, run the
  payload's own `bin/<app>` and read its status verb — recipe in the `quickshell`
  skill's `references/panel-plugin-to-app.md`.

## Verify the spec in a throwaway container first

Build from the real tag tarball in a Fedora container, not in the host's dnf:

```bash
podman run --rm -v "$PWD":/src:ro -v "$SCRATCH:/rpmbuild" --security-opt label=disable \
  registry.fedoraproject.org/fedora:45 bash -c '
    set -e
    dnf5 install -y rpm-build rpmdevtools desktop-file-utils gcc-c++ make \
        qt6-qtbase-devel qt6-qtdeclarative-devel
    mkdir -p /rpmbuild/SPECS /rpmbuild/SOURCES
    cp /src/rpm/<app>.spec /rpmbuild/SPECS/
    curl -sL "https://github.com/<owner>/<app>/archive/refs/tags/v<ver>/<app>-<ver>.tar.gz" \
        -o /rpmbuild/SOURCES/<app>-<ver>.tar.gz
    rpmbuild -bb --define "_topdir /rpmbuild" /rpmbuild/SPECS/<app>.spec'
```

- **The container run proves `%check`, so it can be skipped when only the app's sources
  changed**: if the spec is byte-identical to a release this same project already published,
  running the suite on the host under the env `%ctest` pins
  (`QT_QPA_PLATFORM=offscreen ./build/<tests>`) answers the same question, and COPR repeats
  it anyway. Say in the report that the container spec build was skipped and why; run it
  whenever the spec, BuildRequires or `%check` itself moved.
- `mkdir -p` BOTH `SPECS` and `SOURCES`; copying into a missing `SPECS` fails with
  `cp: cannot create regular file '/rpmbuild/SPECS/': Not a directory`.
- `%check` runs `desktop-file-validate` plus `QT_QPA_PLATFORM=offscreen ./bin/test`,
  so the suite must run with no display, no D-Bus and no scanning. A release that
  fails its own tests must not publish.
- A Qt app's spec needs `%global debug_package %{nil}` (qmake release builds no
  debug info, and an empty debuginfo subpackage fails the build) and
  BuildRequires `qt6-qtbase-devel` + `qt6-qtdeclarative-devel` — Qt Quick Controls
  and the Material style live inside `qt6-qtdeclarative` on Fedora 44/45; there is
  no `qt6-qtquickcontrols2` package any more.
- **A CMake app uses the macros, not the repo's `bin/build`:** `%cmake
  -DCMAKE_BUILD_TYPE=Release` + `%cmake_build`, install from
  `%{_vpath_builddir}/<name>`, and `%ctest` in `%check` (it runs inside the cmake
  build dir; `CMakeLists` can pin the display per test with
  `set_tests_properties(<t> PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)`).
- **The icon file name IS the app id.** An app that calls
  `setDesktopFileName("<name>")` + `QIcon::fromTheme("<name>")` gets no icon
  unless the package installs one named exactly `<name>`:`install -D -m 0644
  pkgbuild/<name>.svg %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/<name>.svg`.
  Author a small SVG beside the `.desktop` file — a PNG sitting in the repo root
  is usually a README screenshot (check with `file`), not something to install.
- **Build in the user's own image when it is already on disk** (`podman images |
  grep hurunagus`), not a bare `fedora:<N>`: install `rpm-build cmake gcc-c++ make
  desktop-file-utils qt6-qtbase-devel qt6-qtdeclarative-devel` into a throwaway
  container of that image, then `rpmbuild -ba --define "_topdir /work" <spec>`.
  It needs no pull, and it proves the spec against the exact Qt/userland the image
  ships — including that `%check` really runs (`1/1 Test #1 … Passed`).

## Do not install the RPM on the host

The COPR is the delivery path and the host is immutable. Verify the artifact and
repo metadata, then hand over the `dnf copr enable <owner>/<app>` line. Installing
there layers a package on a bootc image.

## Image integration (the user's side)

In `build_files/build.sh` there are three seams; pick by whether the repo should
stay enabled on the host and whether this is a first install:

- **Ephemeral COPR arrays (what the flagship repo uses):** one name in each of
  `EPHEMERAL_COPRS` and `EPHEMERAL_COPR_PACKAGES`. Both are installed as ONE
  batched `dnf5 install`, with every repo enabled just for the transaction and
  disabled afterwards so nothing on the host ever updates from them. This is the
  "install list" the user means when he says add the app to the image.
  **Publish the app's RPM before the name goes into the arrays.** That install is
  unguarded, so a name whose COPR has no build fails the whole image build minutes
  in, on a package name that looks like a typo. Adding a NEW name also changes the
  base layer's install line, so a plain push build picks it up — the `fresh`
  dispatch caveat below is only for a new VERSION of an app already in the list.

- **Bulk list:** the app name in `EXTRA_PACKAGES` (installed in one
  `install_packages "${PACKAGES[@]}" "${EXTRA_PACKAGES[@]}"` at ~line 230) plus
  `dnf5 -y copr enable <owner>/<app>` next to the other COPRs. Right for a
  package whose repo the host should keep consuming (that is why the Omedora
  COPR is deliberately left enabled).
- **Self-contained block:** for a baked-in app nothing updates from at runtime,
  install it in its own group and turn the repo off again (airgraph, 2026-11):
  ```bash
  dnf5 -y copr enable <owner>/<app>
  dnf5 install -y <app>
  dnf5 -y copr disable <owner>/<app>
  echo "<app> installed: $(rpm -q --qf '%{name}-%{version}-%{release}' <app>)"
  ```
  Leave the install UNGUARDED (no `|| echo warning`): a scheduled image build
  that silently ships without the app is worse than a loud failure.
- **Inserting a block means closing the block you landed in.** Anchoring the insert on
  the previous block's own `echo "::endgroup::"` puts your group INSIDE that block and
  lets its closer terminate yours — the earlier group is then never closed, and a fuzzy
  patch review reads as fine. Emit a closing `::endgroup::` for the block above as well,
  then verify by COUNTING rather than reading the diff: in the same file,
  `grep -c 'echo "::group::'` must equal `grep -c 'echo "::endgroup::"'`.

Never in `omarchy-base.packages` — that file is synced from the fork and would
revert the addition.

- **Shipping a NEW APP VERSION to the image needs a `fresh` dispatch, not a plain
  push.** The app COPRs install in `build.sh`'s `base` phase, which layer-caches on an
  unchanged build, and `phase_fresh` re-resolves only `omedora`/`omedora-settings` — so a
  push build MAY silently ship the previous app version. To force it, dispatch the image
  workflow with `fresh: true` (`gh workflow run build.yml -R <owner>/<image-repo> -f
  fresh=true`), which passes `ALL_BUST` and rebuilds every layer. Never assume either way:
  read `rpm -q <app>` off the built image (rung 3 of the verification ladder below).

- **When the app REPLACES a shell plugin, three more edits ride the same commit**, and
  they are the ones a name-only add forgets: delete the payload plugin directory
  (`system_files/…/config/.config/omarchy/plugins/<id>/`), drop its `bar.layout` entry
  (or `plugins[]` entry) from the payload `shell.json`, and give a no-bar-slot app a
  reach on a fresh machine with a menu row (`"setup.<app>"` in the payload's
  `extensions/omarchy-menu.jsonc` — never a keybind, because the payload must not own
  `~/.config/hypr/bindings.lua`). The payload replay script's header list is its own
  documentation of what it ships; update it too. The plugin→app conversion itself is
  `omarchy-plugin-fedora-port`'s `references/plugin-to-app.md`.

- **`dnf5 copr disable` leaves the repo file behind with `enabled=0`** (it does
  not delete it — that is `copr remove`). Expected, not a leak: reading the file
  in a built image shows `enabled=0` for the app repos and `enabled=1` only for
  the repos the host is meant to consume (omedora-4, ublue akmods, brave).
- **Prove it in the published image, not in the build log**: `podman pull` the
  GHCR image and, inside it, `rpm -q <app>`, `rpm -q --qf '%{rsaheader:pgpsig}'`
  (the COPR key ID), `<app> version`, `ls -l` the unit + any
  `/etc/systemd/user/graphical-session.target.wants/` symlink, the payload files
  and their `sha256sum`, `/etc/skel` seeding, and `grep enabled= /etc/yum.repos.d/*`.
- **A `command -v <app>` inside such an image may print `/usr/sbin/<app>` while
  the RPM says `/usr/bin/<app>`** — `/usr/sbin` is a symlink to `bin` on
  Fedora 45's userland merge, so the PATH lookup resolves through it. Check
  `rpm -ql`, not `command -v`, before suspecting the spec.

## Prove availability BEFORE the build, not from the build's exit code

Query the COPR repo directly, without touching `/etc/yum.repos.d` on the
immutable host:

```bash
dnf5 --setopt=cachedir="$SCRATCH/dnfcache" \
  --repofrompath=<name>,https://download.copr.fedorainfracloud.org/results/<owner>/<project>/fedora-45-x86_64/ \
  --repo=<name> repoquery --available --latest-limit=1 \
  --qf '%{name} %{evr} %{location}\n' <app>
```

`--latest-limit=1` matters: COPR repodata lists EVERY retained build, so a plain
query buries the current one under old versions (a hand-rolled regex over
`primary.xml` is worse — it printed a dozen stale NEVRAs and matched the wrong
one). Then verify the payload by extracting the shipped file from the RPM
(`rpm2cpio <pkg>.rpm | cpio -i --to-stdout --quiet ./usr/bin/<app>`), or the
checker script in the omedora case, and `diff` it against the committed source —
for the omedora payload that is how you prove a fix actually reached the RPM the
image consumes, rather than trusting the green COPR build.
- **A member that is a SYMLINK extracts to nothing**, so a path that IS in the RPM
  reads as `MISSING: <path> is not in <pkg>`: `cpio --to-stdout` has no data for a
  link member. The omedora payload mirrors omarchy's layout (real files in
  `/usr/bin`, `/usr/share/omarchy/bin/*` as symlinks into them — check with
  `rpm -qlvp`), so probe the real file or let
  `scripts/copr-verify-payload.sh` follow one link level (it now does). Two shell
  traps live in that fallback: never `exit` inside an `awk` reading an `rpm -qp`
  dump (`SIGPIPE` + `set -o pipefail` = a 141 failure of the whole substitution),
  and never pipe the probe into `head`/`tail`.

## After the image CI goes green: verify the PUBLISHED image

A green image build only proves the steps ran. Verification is a LADDER — use the
cheapest rung that answers the question:

1. **The run log, for what installed and at which NEVRA.** `gh run view <id> --log
   > <scratch>/run.log`, then grep for the install block's own echo line
   (`grep 'installed: ' run.log`) — it prints the resolved EVR
   (`huruwave installed: huruwave-0.1.0-1.fc45`) beside the dnf download line, so
   one grep proves the step ran, from which repo, at which version. Write the log
   to a FILE first: piping `gh run view --log` straight into `head`/`grep` can die
   on SIGPIPE and read as an empty log.
   With the ephemeral arrays there is no per-app echo line: read the transaction
   itself (`<app> noarch 0:<ver> … copr:copr.fedorainfracloud.org:<owner>:<app>`),
   and read the `COPY system_files` file lines plus the `/etc/skel` seed lines to
   confirm a payload entry landed AND was seeded. One finished log therefore
   answers "installed" and "payload shipped". **The user stops a full-image
   `podman pull` as unnecessary work** — default to this rung and rung 2, and pull
   the multi-GB image only when he asks or a line here looks wrong.
2. **A second host's dnf, for the artifact being installable** (`dnf5 --refresh
   --repofrompath … download`).
3. **`podman pull` + a look inside, for what the published image really ships** —
   the only rung that catches an app COPR left enabled, a payload file that never
   landed, or a unit shipped without its enablement:

```bash
podman pull -q ghcr.io/wegweg7979/hurunagus-hyprland:latest
podman run --rm --entrypoint bash ghcr.io/wegweg7979/hurunagus-hyprland:latest -c '
  rpm -q <app>; command -v <binary> && <binary> version
  ls -l /usr/lib/systemd/user/<unit>.service
  ls -l /etc/systemd/user/graphical-session.target.wants/<unit>.service
  ls /usr/share/hurunagus/config/.config/omarchy/plugins/
  grep -c "<plugin-id>" /usr/share/hurunagus/config/.config/omarchy/shell.json
  ls /etc/skel/.config/omarchy/plugins/
  ls /etc/yum.repos.d/ | grep -i "<app>" || echo "(app COPR left disabled: correct)"'
```

- **`--entrypoint bash` is required**: a bootc image's default command is systemd.
- Check the payload in `/usr/share/hurunagus/config` **and** in `/etc/skel` — a
  fresh install gets the skel copy, an existing box only after a payload replay.
- The app COPR must NOT be in `/etc/yum.repos.d`: the install block disables it
  again, and a leftover would put that third-party repo on every user's host.
- A green `gh run watch` exit can still be the wrong run: pushing twice within one
  build makes the workflow's concurrency group CANCEL the first
  (`Canceling since a higher priority waiting request …`). Read `gh run list` and
  confirm the sha you care about, rather than the newest run's exit code.
- **`gh run watch`/`gh run view` WITHOUT `-R` reads the wrong repo and looks like a
  failed build.** Run from the app's own checkout, `gh run watch <id>` answers
  `failed to get run: HTTP 404: Not Found` in three seconds while the run is
  perfectly healthy — a watcher that dies instantly and reads as a red build.
  Always `-R <owner>/<image-repo>`. (The same call also fails if the id belongs to
  another repo, which is exactly this case, so the error is honest about nothing.)
- **The image workflow's build carries `--cache-to <bare repo ref>`, so a CACHE-push
  failure kills the whole run.** Measured: `Error: failed pushing cache to
  ghcr.io/…: … locating image with ID «sha»: image not known` →
  `error: recipe «build» failed with exit code 125` — after four minutes of a good
  build, and with Tag Image / Push To GHCR / Sign then SKIPPED, so **nothing was
  published at all** and the failure named a cache blob rather than the image. It
  was transient: `gh run rerun <id> -R <repo> --failed` went green in 13m37s with
  the same commit.  Grep the failed log for `cache` before suspecting any app block,
  and re-run rather than editing `build.sh`.
  The recipe's own guard reports this in two shapes, so do not key on an exit code: `error:
  recipe «build» failed with exit code 125` when the export died after the image was tagged
  (the guard sees the tag, warns, and publishing continues), or a bare `+ exit 1` immediately
  after `+ podman image exists <image>:latest` when it died BEFORE the tag existed — nothing
  published, and it looks exactly like a real build failure. Same transient bug, same fix
  (re-run). Grep for `image not known` and `image exists` instead.
  The same bug also has a **mid-build** shape that carries NO cache line at all, so a grep
  for `cache` finds nothing: right after the base-image pull retries on a network `EOF`,
  the build dies at an `ARG` step with `Error: identifier is not a container: preparing
  container for next step: creating build container: <id>: image not known`, then the
  guard's `+ podman image exists <image>:latest` → `+ exit 1`. Nothing published, and it
  reads exactly like a real build failure — re-run and it goes green.
- `podman pull` of a full bootc image can outlast a foreground tool call; run the
  pull-and-look-inside as a tracked background job and read its result when it lands.
- **`scripts/verify-app-release.sh <build-id> <pkg> <version>` automates the ladder —
  but pass the VERSION alone** (`0.1.8`, not `0.1.8-1`). Its rung 3 compares against
  `%{version}`, so `0.1.8-1` FAILS with `the container has '0.1.8'` even though rung 2
  already printed `installed: <pkg>-0.1.8-1.fc45` — a false alarm, not a bad build.

- **Prove the FEATURE, not the version.** The NEVRA proves which release shipped, never
  that the new code did: run the app's own surface inside the container (its `--status`, or
  whatever flag the change added) and read the NEW line — a setting honoured under an env
  seam (`<APP>_<SETTING>=… <app> --status`) proves the branch even with no hardware to
  exercise it. For a Qt app, `strings | grep '<new UI text>'` finds NOTHING when that string
  goes through `qsTr` or `QStringLiteral` (both store UTF-16) — read the UTF-16LE strings
  instead, and this is the whole proof when no container is wanted:

  ```bash
  rpm2cpio <app>-<ver>.rpm | cpio -i --to-stdout --quiet ./usr/bin/<app> > app.bin
  strings -el app.bin | grep -E '<new UI text>|<new family or symbol>'
  ```

  Every string the change added (`Autoplay: on`, a font family, a key-list row) prints from
  the shipped binary, which is stronger than the NEVRA and needs neither a container nor a
  display. Plain `strings`/`grep -a` over the same file finds nothing and reads as "the
  feature did not ship".

### Traps hit while verifying the install in a container

- `dnf5 --repofrompath=x,URL --repo=x` enables **only** x, so a package with a
  real dependency (`Requires: gnome-keyring`) fails with `nothing provides …`.
  Use the repo file the image itself uses — it also imports the GPG key:
  `curl -sSL -o /etc/yum.repos.d/<app>.repo https://copr.fedorainfracloud.org/coprs/<owner>/<project>/repo/fedora-45/<project>-fedora-45.repo`
  (without that key the install ends in `Signature verification failed`).
- Bind-mounting a **symlink** into the container fails
  (`statfs …: no such file or directory`); pass the target file or recreate the
  link with `ln -s` inside.
- **Feed the check to the container on STDIN; never bind-mount a script you just wrote.**
  `podman run --rm -i --entrypoint bash <img> -s < check.sh`. A file written by the agent
  carries no execute bit AND an unlabelled bind mount is refused by SELinux — both answer
  `Permission denied`, so the two causes are easy to conflate (and no `:z` relabelling is
  needed at all once the script arrives on stdin). stdin also keeps a multi-line payload's
  newlines, which a nested `bash -c '…'` loses. Print the result, or write it to a file on
  a mounted dir, rather than piping `podman run` into `head`/`tail` (SIGPIPE can make it
  look as if it produced no output).
