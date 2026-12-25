# PLAN — omedora 4.6 delta (4.5-final → Omarchy v4.6.0)

Status: **in progress.** Branch `port/upstream-20261205`, cut from
`upstream/omedora-4` (`7ec4cb763`, tag `omedora-base-20261204-omarchy4-1b37ae97`).
Code anchor for the old line: tag `4.5-final` (`eedab63a0`), pushed to origin.

## Measured baseline

| | value |
|---|---|
| merge base with the 4.5 line | `958254e92` (2026-10-27) — upstream rewrote its history, so no fast-forward |
| our commits since base | 502 (401 already upstream by patch-id, **101 genuinely ours**) |
| a plain merge | **903 conflicting paths** (manual 399, default 164, bin 107, test 80, migrations 61, omedora 38, install 31, shell 11) |
| files only in our 4.5 tree | 629 (184 `test/shell.d`, 112 `default/agents/skills`, 82 theme stills, 15 fork-only `bin/`) |
| files only upstream | 1369 |
| 4.6 shell churn vs 4.5 | 194 files, +17,465 −3,431 |
| COPR specs | ours 47 → upstream 73 |

**Decision: re-port as a thin delta. Do not merge.** Same conclusion as 4.5.

## What 4.6 changes that we must follow

- Omarchy v4.6.0 base; Hyprland 0.56.2 → **0.57.2**, aquamarine 0.15.1 → 0.16.0,
  hyprutils 0.14.4, quickshell `2b4501a` (Qt 6.11 load patch).
- **Theme stills left the git tree** → `omarchy-themes-backgrounds` RPM installs to
  `/usr/share/omarchy/themes` (data-only noarch, mirrors our own packaging shape).
- Upstream now packages the whole XR stack (hypxrland*, monado-xreal, basalt-xreal,
  xreal-ctl, wivrn, hypxr{hud,compose,paper,va,voice}), plus cliamp, folio, omaview,
  plain, qtengine, omarchy-screensaver, four `omarchy-themes-*` packages.
- Fedora agent policy (`e3bb7d1be`): no AI coding agent declared system-wide —
  `filter-mise-tools.sh` + `mise-tools-fedora.list` strip agent tools from the shipped
  mise config, the `omarchy-agent-accounts.toml` wrappers are dropped, migration
  `1795404424` cleans existing hosts. **Adopted** (user decision); the local skills
  payload stays.
- Their Fedora re-derivations we must reconcile: hybrid-GPU command rename, locale
  region codes, empty mise tools file, "upgrade managed RPMs instead of a no-op
  install", byte-identity allowlist re-keyed to v4.6.0.

## Decisions (user, 2026-12-05)

- **D1** Keep the XR prune — upstream's XR investment is not adopted. (Intel iGPU desktops.)
- **D2** Adopt upstream's no-system-wide-agent policy; keep our skills payload on top.
- **D3** Adopt upstream's `omarchy-themes-*` packaging and fold our stills into a
  **separate noarch package** (`omarchy-themes-hurunagus`) rather than bloating the
  `omedora` RPM with ~93 MB.
- **D4** Tag `4.5-final` cut and pushed before starting.

## Phases

### Phase 1 — the immutable layer (done)
Carried as-is: `bin/omarchy-ostree/{update,update-available,pkg.py}`,
`bin/omarchy-system-{logout,reboot,shutdown}` (upstream retired them),
`test/shell.d/ostree-update-available-test.sh`.
Merged by hand onto 4.6: `bin/omarchy-distro` (+ `fedora-ostree` token and the
`OMARCHY_OSTREE_MARKER` seam), `bin/omarchy-update` (+ dispatch arm; 4.6 already
carries our restart-shell-before-migrate hunk), `bin/omarchy-update-available`
(+ arm routing to the ostree checker), `bin/omarchy-version`,
`bin/omarchy-version-channel` (4.6's improved pacman greps kept, only the token added).
Verified: `bash -n` on every touched script, `compile()` on `pkg.py`, the distro token
in all four cases, the 10/10 fixture suite, and a live read-only checker run (reports
up to date against the booted digest).

### Phase 2 — dispatch + Fedora gates in the helper family
Re-derive the 4.5-era gating onto 4.6's versions of: `omarchy-pkg-{add,drop,install,
missing,present,remove}`, `omarchy-pkg-aur-add`, `omarchy-apply-lock`,
`omarchy-locale-generate`, `omarchy-migrate`, `omarchy-provision-user`,
`omarchy-remove-security-{fido2,fingerprint}`, `omarchy-system-lock`,
`omarchy-update-system-pkgs`, `etc/fastfetch/config.jsonc`,
`install/user/{mise-work,nvim-fedora,xcompose}.sh`.
Watch: their hybrid-GPU rename, locale region codes, managed-RPM upgrade change.

### Phase 3 — migration gates
4.6 rewrote 283 files under `migrations/`. Every migration that assumes pacman,
snapper, or a writable `/usr` gets the `fedora-ostree` gate again; the two Arch-era
migrations that abort the run need re-checking against the new set.

### Phase 4 — re-assert the prune
XR (now upstream-packaged), brand-specific hardware probes, gaming, commercial
services, non-Hermes agents. Last pass touched 162 files; expect the set to shrink
because 4.6 packaged more of it.

### Phase 4 — re-assert the prune (done)
132 files dropped (gaming 20, services 11 + 4 launchers, ai-desktop 7, brand hw
34, XR 41 + session/desktop/spec extras) and 27 touched: menu rows (35), the
OpenClaw migration guard, the recover-internal-monitor unit and its three lists,
build-repo.sh spec order, CI spec guards, 17 `run_logged` lines and 13 logging
cases. **The AI CLI row is kept whole** — opencode and friends install per-user
through mise (user decision), so only the desktop AI pieces went.
`default/hypr/nvidia.lua` is kept: the Hyprland config sources it
unconditionally. Full shell suite vs a baseline worktree of phase 3: 30 failing
files before, 30 after, same set — the residue is 4.6-versus-port debt for phase 7.

### Phase 7 — tests (done)
`test/all` and `base-test.sh` now pin `OMARCHY_DISTRO=arch`, which is what
upstream's ubuntu-latest CI exercises; 18 of the 30 failures were Arch-path
tests that were silently taking the fedora-ostree arm here. Of the rest: the
carried `omarchy-system-{logout,reboot,shutdown}` were **deleted** (they
hijacked `omarchy logout` away from 4.6's `omarchy-system logout --execute` —
and, during this port, they logged the user out of his own session), plus small
test updates for the fork's inline skill descriptions, the pruned hardware
leaves, Arch-only pacman tooling, 4.6's screensaver contract, and the i18n
catalogs (35 orphan menu ids, 12 dead cli keys, "Omedora" label).

Result: **30 failing files → 5**, and those 5 are upstream 4.6's own broken
tests, reproduced on a pristine `upstream/omedora-4` worktree: lock-poster,
menu-search (ranking order), tailscale-receive (notify args),
update-apple-graphics (asserts `pacman`, the script calls omarchy-update-pacman),
update-stay-awake-security (wants a user namespace this host refuses).

### Phase 5 — packaging
Start from upstream's 73 specs, re-apply our two tidy-ups and `omarchy-speedtest`,
then add `omarchy-themes-hurunagus` (82 stills, 92.8 MB, noarch, installs to
`/usr/share/omarchy/themes/<theme>/backgrounds`).

### Phase 6 — fork-only payload
`default/agents/skills` (112 files), `PLAN-*.md`, docs.

### Phase 7 — tests
Re-derive the 184 `test/shell.d` files against 4.6's suite, refresh the byte-identity
allowlist, run the suite.

## Acceptance for the whole port

- `bash -n` / `compile()` clean on every touched script.
- `test/` suite green for the tiers that do not need containers.
- COPR builds `succeeded` for every spec the image installs before the image repo moves.
- The hurunagus payload's bar plugins re-tested against 4.6's shell before an image
  ships them (4.6 moved 194 shell files).
