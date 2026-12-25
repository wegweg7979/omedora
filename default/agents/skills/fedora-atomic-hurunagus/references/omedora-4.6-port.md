# Publishing the omedora 4.6 port (mechanics learned the hard way)

State when this was written: `omedora-4` (fork) is the Omarchy v4.6.0 port
(`7ec4cb763` base), force-pushed over the 4.5 line; the old tip is kept as tag
`omedora-4-pre-4.6`. Plan and per-phase detail live in `PLAN-4.6-delta.md` in
the repo.

## COPR submission is path- and commit-diff driven

`.github/workflows/copr-build.yml` builds only the specs that differ between
`github.event.before` and the pushed sha. After a **force-push** `before` is
unreachable, so the workflow falls back to `HEAD~1` and submits almost nothing
(the self-source `omedora`/`omedora-settings` plus whatever the last commit
touched). The lower Hyprland stack then never rebuilds and everything above it
fails on `pkgconfig(...)` versions.

- New versions therefore need an explicit dispatch:
  `gh workflow run copr-build.yml -R wegweg7979/omedora --ref omedora-4 -f packages="aquamarine hyprutils ..."`
  — a blank `packages` does NOT mean "all specs" despite the input description.
- Build in dependency waves. Submitting a whole wave at once races the
  libraries: `aquamarine 0.16.0` and `hyprgraphics 0.7.0` failed while
  `hyprutils 0.14.4` was still building, and both succeeded on a plain retry
  once it was in the repo. Wave order that worked: glaze, hyprland-protocols,
  hyprwire, hyprwayland-scanner, hyprlang, hyprcursor, hyprutils → then
  hyprgraphics, aquamarine → then hyprland/hyprtoolkit/titlebars/apps.
- Build logs are not readable anonymously (`result_url` is null for failed
  builds; the web paths 404). Reproduce locally instead: `.copr/srpm.sh
  <spec> <outdir>` inside `fedora:45` covers SRPM-stage failures, and
  `rpmspec -P` catches parse errors.

## Two spec traps

- **`Source1` must be a URL, not a bare filename.** `spectool` only fetches URL
  sources; a bare name is staged from the repo and fails at SRPM time. Hit on
  `omarchy-speedtest`: GitHub publishes
  `omarchy-speedtest_0.2.4_linux_amd64.tar.gz` (underscores) and the bundle
  unpacks the binary flat at the archive root.
- **A data package must not duplicate another package's file paths.** 4.6 moved
  every theme still into `omarchy-themes-backgrounds`; the fork's own stills
  ship as `omarchy-themes-hurunagus` (13 files, noarch, self-source) and
  `omedora.spec` now deletes `themes/*/backgrounds` after `cp -a themes`. Also:
  upstream never wired `omarchy-themes-backgrounds` as a Requires on Fedora, so
  without it every theme has no wallpaper at all.

## 4.6 defaults that dropped behaviour our users depend on

The re-port inherits 4.6's *choices*, not just its files, and some of those choices
remove something an app on this image relied on. Restore such a default as an
**additive per-app file** — `default/hypr/apps/<app>.lua` plus one name in
`default/hypr/apps.lua`'s `modules` list — never by editing the upstream list
back: that keeps the diff additive (zero deletions, so the byte-identity audit
has nothing to allowlist) and it uses upstream's own per-app shape.

- No spec edit is needed for a new file there: `omedora-settings.spec` does
  `cp -a default` and `%files` carries `%{_datadir}/omarchy/default/`
  recursively, so anything under `default/` ships on the next RPM rebuild.
- Prove syntax with `luac -p` on both files (there is no lua linter in the loop).
- If the audit script cannot be executed (the lifecycle guard refuses to scan it),
  check its actual criterion by hand instead of skipping the gate:
  `git diff <pin-tag> -- <modified file> | grep -c '^-[^-]'` must be 0.
- The rule reaches machines only through `omedora-settings` RPM → image → rebase.
  A `$HOME` config edit is the immediate patch on the box in front of the user;
  say which is which, and that the `$HOME` copy becomes redundant.
- Diagnosing "this worked before the update": the previous deployment's copy of a
  default is readable without root at
  `/sysroot/ostree/deploy/default/deploy/<old>.0/usr/share/omarchy/…` — diffing
  that against the live file names the exact upstream change.

## Test suite on an ostree host

Upstream's CI runs the unit suites on `ubuntu-latest`, where `omarchy-distro`
falls back to `arch`, so the suite exercises the Arch bodies. On a Fedora-ostree
host the same scripts take the immutable arm and the Arch-path tests fail for
the wrong reason — `test/all` and `test/shell.d/base-test.sh` now pin
`OMARCHY_DISTRO=${OMARCHY_DISTRO:-arch}`. That alone fixed 18 of 30 failures.

`test/byte-identity-test.sh` demands additive-only changes to files upstream
also ships. A re-port produces ~150 of them; instead of allowlisting hundreds of
lines the audit now has two documented classes: `PRUNED` (explicit list of files
the fork removes) and `FORK_DIVERGENCE` (path/glob → reason). Five failures
remain and are upstream's own broken tests — verified by running them in a
pristine `upstream/omedora-4` worktree.

## The fork identity is a grep, not a diff

`bin/omedora-copr`'s owner default decides which COPR the workflow submits to.
On a re-port both sides "have" that file, so it looks like upstream's to take —
but upstream's default is `agaspar/omedora-4` and the push then fails with
`FAILED to register`. Carry the fork's owner (`wegweg7979`) plus the files tied
to it (workflow comment, quickshell's `-DDISTRIBUTOR`, `test/copr-chroot-probe-test.sh`,
`test/coexistence-plan-test.sh`, `icon.txt`).
