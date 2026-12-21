# Shipping a change to the machines (repo → COPR → image)

Which repo a change lives in decides the whole sequence. The rule that costs a
rebuild when ignored: **the base ships through a COPR and the image build
resolves it fresh every time** — `build_files/build.sh` runs `dnf5 -y copr enable
wegweg7979/omedora-4` then `dnf5 install -y omedora omedora-settings` with no
version pinning. Push the image repo before the COPR build has finished and the
new image bakes the PREVIOUS package.

What the payload can and cannot carry is a different question; that is the
`omarchy-bar-modules` skill's `references/shipping-to-the-image.md`.

## Order

1. **Base change → omedora** (`~/omedora-inspect`, branch `omedora-4`). Push it.
   `.github/workflows/copr-build.yml` triggers on that branch for `config/**`,
   `default/**`, `bin/**`, `install/**`, `shell/**`, `themes/**`,
   `migrations/**`, `applications/**` and the spec files — a payload change under
   any of those IS a package change, so the push itself submits the build. It
   submits **two** self-sourced packages, `omedora` and `omedora-settings`. The
   Actions job is submit-only: it exits in about a minute and the real build runs
   on Fedora's infra.
2. **Wait for COPR `succeeded` on both builds** before touching the image repo.
3. **Verify the artifact, not the build status** (below) — the NEVRA embeds the
   git sha, and the files can be read straight out of the published RPM.
4. **Image change → hurunagus-hyprland** (`~/hurunagus-hyprland`, branch `main`).
   A push to `main` triggers `build.yml` ("Build container image");
   `build-disk.yml` is a separate `workflow_dispatch` for an ISO, and `build-lean.yml`
   is `workflow_dispatch` only too, so this push publishes `:latest` and nothing else
   (§"Which line does a push build?"). **Never rebase a
   box from here** — that is his action. Do not plan a boot-test on a second
   machine into the sequence as if it were required: he does not test every image
   that way, so ask instead of assuming it.
5. Watch the image run and confirm the NEVRA it actually installed, rather than
   reporting the trigger as the outcome.

## Which line does a push build? `:latest` yes, `:lean` no

A push to `main` publishes `:latest` only. `build-lean.yml` is `workflow_dispatch` **only** —
its own header says a push never publishes `:lean`, because moving what boxes auto-update from
is meant to be a deliberate act. So read `rpm-ostree status --booted` first; it decides the
sequence:

- **box on `:latest`** — push, watch the run.
- **box on `:lean`** — push (that run only clocks `:latest`), then
  `gh workflow run build-lean.yml` and watch **both** runs; ids and their shas come from
  `gh api repos/<owner>/<repo>/actions/runs?per_page=3`. Reporting the push's green run as
  "shipped" while the box's own line is untouched is the failure this section prevents, and it
  looks identical to success.

Prove the change from the PUBLISHED artifact, never from a run's conclusion: `podman pull` the
new digest, then inside `podman run --rm --entrypoint /bin/sh <img> -c '…'` read `rpm -q <pkg>`
plus `systemctl is-enabled <unit>` — an installed daemon whose unit answers `disabled` is the
half-shipped shape, and package presets never fire inside a build container. In the run log,
grep the package's own install line and `check-capabilities: all N features have their
backend`. Match `skopeo inspect --no-tags docker://<img>`'s `org.opencontainers.image.version`
(`latest.<date>-<sha>`) against your commit sha: the only proof the image you read is the one
you shipped.

## Watching a COPR build with no token

`api_3/build/list` answers anonymously for a public project — no `copr-cli`, no
token, no auth file:

```bash
curl -sS "https://copr.fedorainfracloud.org/api_3/build/list?ownername=wegweg7979&projectname=omedora-4&limit=4" \
| python3 -c 'import json,sys; [print(b["id"], b["state"], b["source_package"]["version"]) for b in json.load(sys.stdin)["items"]]'
```

`state` is the verdict (`running` → `importing`/`starting` → `succeeded`), and
`source_package.version` is the NEVRA,
`<ver>-<rel>.<YYYYMMDDHHMM>git<sha>` — **read the sha, not the date**: it is the
only proof of which tree was built. (`/api_3/build?build_id=` does not exist; use
this list endpoint or the build page HTML.) Poll in a bounded loop — a noarch
pair finishes in a few minutes — and treat anything other than `succeeded` as a
stop, not a reason to push the image anyway.

## Verify the published RPM's contents

The COPR download host answers **301** on repodata, so a plain `curl` writes an
empty file and the parse fails on `NoneType`: use `curl -L`. Then repomd →
primary → the package href, and read the file out of the RPM — `bsdtar` reads
rpms directly, `rpm2cpio | cpio -i --to-stdout ./<path>` is the fallback:

```bash
B=https://download.copr.fedorainfracloud.org/results/wegweg7979/omedora-4/fedora-45-x86_64
curl -sSL -o repomd.xml "$B/repodata/repomd.xml"          # -L matters
# parse <data type="primary"> href, gunzip it, take the newest <name>'s <location href>
curl -sSL -o pkg.rpm "$B/Packages/o/omedora-settings-<NEVRA>.noarch.rpm"
bsdtar -xOf pkg.rpm usr/share/omarchy/config/foot/foot.ini | tail -5
```

That is the difference between "the build succeeded" and "the change is in the
thing that ships", and it is cheap enough to do every time. `rpm -qp --qf
'%{NAME}-%{VERSION}-%{RELEASE}\n' pkg.rpm` names the artifact you are holding.

## `gh` picks the wrong repo in these checkouts

`~/omedora-inspect` has two remotes (`origin` = the user's fork, `upstream` =
AndrewGaspar/omedora), and `gh run view`/`gh run watch` resolve the repository
from the remotes rather than the cwd — so `gh run watch <id>` can 404 against
`repos/AndrewGaspar/omedora/actions/runs/<id>`, and `gh run list` shows the
upstream's runs instead of the user's. **Always pass `-R wegweg7979/omedora`**
(and `-R wegweg7979/hurunagus-hyprland`); `gh api
repos/<owner>/<repo>/actions/runs` sidesteps the resolution entirely.

## Watching the image build

It runs for roughly half an hour — do not sit on it. Start a bounded background
watcher (`terminal(background=true, notify=true)`) that polls `gh run view -R …
<id> --json status,conclusion`, greps the run log for the NEVRA the build
installed (`Installing.*omedora`, `omedora-settings-<ver>`), and appends to a log
under the scratch dir. Report the trigger with its run id now, and the verdict
when the job ends; skip `heartbeat` for a job that terminates on its own.

## Before pushing: show what the push carries

`git log --oneline origin/<branch>..HEAD` first — a working tree is often ahead by
more than the change just made (skill-sync docs commits ride along in the omedora
tree), and the user should hear that before it leaves the machine. Keep the local
commit messages in the house style: a lowercase imperative subject, a body that
says WHY, then the verification that was actually run.
