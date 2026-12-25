# COPR release waves

Specs in `omedora/packaging/copr/*.spec` are built by `.github/workflows/copr-build.yml`
into the fork's COPR project (`wegweg7979/omedora-4`); the image then installs the RPMs from
there. Everything below is about getting a whole payload built without guesswork.

## Submitting: dispatch takes an explicit list

- The ONLY reliable way to submit a set is the `workflow_dispatch` input `packages`.
  Leaving it empty falls through to the `github.event.before` diff, and after a force-push
  `before` is unreachable, so it degrades to `HEAD~1` and submits almost nothing.
  Symptom: "I dispatched the build" but the COPR project shows no new builds.
- `gh workflow run copr-build.yml -R wegweg7979/omedora --ref omedora-4 -f packages="pkg1 pkg2 ..."`
- A push to `omedora-4` only submits specs whose content changed in that push; new upstream
  versions that arrived via a re-port will NOT be picked up by an ordinary push.

## Build in dependency order, not as one batch

- COPR submits every name at once and does not wait for a BuildRequires that another build
  in the same wave is still producing. One batch makes the middle of the stack fail on
  `pkgconfig(...) >= x` that a sibling is seconds away from generating.
- Order: bottom of the Hyprland stack first (aquamarine, hyprutils, hyprgraphics, hyprcursor,
  hyprlang, hyprwayland-scanner, hyprwire, hyprland-protocols, glaze), verify each is
  `succeeded`, then hyprland + hyprtoolkit + hyprland-guiutils + plugins, then apps and themes.
- A failure inside a wave is usually a race, not a broken spec. Verify the dependency shows
  `succeeded`, re-dispatch only the failed names, and look again before touching a spec.
  Rewrite a spec only when a retry with satisfied deps fails too.

## Reading state without credentials

- `curl -sS "https://copr.fedorainfracloud.org/api_3/build/list?ownername=wegweg7979&projectname=omedora-4&limit=80"`
- One package accumulates several builds. Current state = highest `id`, not the first row.
  Failed attempts alongside one succeeded run means the package is available.
- Per-chroot progress: `api_3/build-chroot/list?build_id=<id>` — both chroots run in parallel,
  and one finishing first does not mean the build is done.
- Long is not stuck: compare against the same package's earlier durations
  (`ended_on - started_on`) before calling a running build hung. Source-heavy packages
  (voxtype / whisper.cpp) legitimately take 60-90 min here.

## A failed rebuild does not remove the package

COPR keeps serving the RPM from the last successful build of that NEVRA. Before declaring
an image blocked, fetch the repo metadata and grep:

    https://download.copr.fedorainfracloud.org/results/wegweg7979/omedora-4/fedora-45-x86_64/repodata/repomd.xml
    -> primary.xml.gz -> grep '<pkg>-[0-9].*x86_64.rpm'

If the RPM is listed, `dnf5 install <pkg>` in the image resolves fine and the rebuild can be
retried whenever; it is not a release blocker.

## Verify the image actually took the package

- `gh run view <run-id> --log | grep '<package>'` -> the resolved NEVRA line
  (`<pkg> x86_64 0:<ver> copr:...:omedora-4 <size>`) plus the `[n/N] <pkg>` download line.
  A green build only proves dnf resolved the whole list; grep the specific package whenever
  a migration or a feature depended on it.
- `skopeo inspect --no-tags docker://ghcr.io/wegweg7979/hurunagus-hyprland:latest` -> Created,
  Digest and the `org.opencontainers.image.version` label (`latest.YYYYMMDD-<sha>`), which is
  what the host reports as `Version` in `rpm-ostree status`.
