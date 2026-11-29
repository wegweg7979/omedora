# Omedora: upstream `omedora-4` delta report

**Date:** 2026-11-25
**Fork branch:** `wegweg7979/omedora:omedora-4` (local tip `b67bd92b8`; `omedora-4` is 1 commit ahead of `origin/omedora-4` — `3a7daba90`, unpushed)
**Upstream:** `AndrewGaspar/omedora:omedora-4` (tip `6040d2171`, 2026-11-22 20:40 -0700)
**Merge base:** `76e11b4f4`, 2026-11-04 03:01 -0500 — *"Backport the remaining quattro fixes, docs and translations to v4-5-0 (#17529)"*

GitHub says *368 ahead / 360 behind*. Both numbers reproduce exactly with
`git rev-list --left-right --count upstream/omedora-4...origin/omedora-4` → `360  368`.

---

## 1. Headline: 318 of those 368 commits are already upstream

Upstream **rewrote its `omedora-4` line on 2026-11-22**. The same work is present on
both sides under different hashes. Measured by patch-id (`git cherry`, which ignores
hashes, parents and dates):

| | count | meaning |
| --- | --- | --- |
| our "ahead" | **318** | the identical patch already exists in upstream |
| | **50** | genuinely ours (no upstream equivalent) |
| our "behind" | **318** | the identical patch already exists in our branch |
| | **42** | genuinely upstream-new (we do not have it) |

Evidence of the rewrite, not of divergence: 319 commit *subjects* appear on both sides,
and the shared patches carry upstream's Nov 22 dates on their side and our Nov 4 dates on
ours — e.g. `release: omedora v0.3.0-beta.1 (Omarchy 4.5.0)` is `2026-11-04 15:03 -0700`
in our branch and `2026-11-22 20:27 -0700` upstream. Same for
`test(fedora): pin the Fedora 45 GA Cloud Base image`, `settings: record 4.5.0's
WirePlumber camera drop-in as not installed`, `docs(omedora): re-pin the 4.5 line to
Omarchy v4.5.0`, `release: omedora v0.3.0-beta.1`, and so on.

**Consequence:** a plain `git merge upstream/omedora-4` would try to replay those 318
patches a second time. The real work to reconcile is 50 commits + 42 commits, not 728.

---

## 2. The 50 commits that are genuinely ours

Authors: `wegweg7979` 27, `Huru` 22, `Andrew Gaspar` 1.

**The port itself (phases 1–6, Fri Nov 11):**
- `3d0515658` phase 1: carry the immutable layer onto 4.5.0
- `41d93c637` phase 2: extend the distro dispatch to fedora-ostree
- `ee6841ca3` phase 3: make every migration's distro gate match fedora-ostree
- `fb5bb5a1e` phase 4: re-assert the prune on the 4.5 tree
- `170ea80e4` phase 5: packaging follows upstream 4.5 as-is, plus two tidy-ups
- `bebbb9b5` phase 6: carry the fork-only payload (themes, docs)
- `5ff1090eb` docs: the 4.5 delta plan and phase results
- `09f9be29d` fix: restore the fork's COPR identity on the 4.5 branch

**Fixes to what the prune left dangling:**
- `e6cd77eb7` carry the pruned unit's removal into the packaging and first-run list
- `07b123205` drop the nvidia require the prune left dangling
- `2c37019e0` close the three 4.5 additions that referenced pruned commands
- `3d3e8a85b` drop the second dead OpenClaw row
- `56ea396e7` the ostree pkg helper must honour skip entries on add
- `b94ec80fd` about: tidy the fastfetch panel and fix the Update line
- `0b69f5916` guard the two Arch-era migrations that abort the run on Fedora
- `a3e94dc5c` trust staged=false instead of falling back to timestamps

**Menu / shell / branding behaviour:**
- `56bd9fd35` `omarchy-pkg-installable` — hide rows that cannot be fulfilled here
- `29adb1145` trim(port): no CJK input engines, and the Docker DB row needs the docker command
- `96b0011ab`, `b82497700` branding(about): animate the coloured logo / measure the logo on its text
- `793fd284d`, `9e39177c7` fix(shell/weather): wttr.in fill, Open-Meteo client identity
- `bd8c8fe2c`, `842205680`, `0e4f45888`, `cd280ceac` theme-set-gnome: adw-gtk3 resolution
- `d7141f656` fix(cli): one owner per the bare omarchy system-action routes

**Tests / CI:**
- `17730129a`, `b68aaf62a`, `1d1ae6e75`, `b9c991aac`, `8644cb13f`, `770a412b3`,
  `7f2466148`, `3ac934681`, `64d6a6b073`, `44f931b9f`, `c1d7a1f2c`, `ebc172655`,
  `8280cfa3a`, `4c279a301`, `66671aa52`
- `7f2466148` ci: drop the five spec-guard steps whose test files the prune deleted
- `66671aa52` test(byte-identity): record the retired translation sync

**Our docs / skills:**
- `48cc46406` skill(agents): make the shipped omarchy skill tell the truth on Fedora
- `322e38e8e`, `d0068c9f7`, `748963f27`, `b67bd92b8` docs(agents/skills): sync local skills
  (the `default/agents/skills/**` tree — fedora-atomic-hurunagus, hyprland-config,
  hyprland-plugins, machine-health-check, omarchy-bar-modules, quickshell, wifi-survey)

## 3. The 42 commits that are genuinely upstream's

Authors: `Andrew Gaspar` 32, `David Heinemeier Hansson` 8, `Ryan Hughes` 1, `ThePrimeagen` 1.
Grouped by what they do:

**The HypXRland / XR + Hypr packaging wave (the bulk — 51 new files under `omedora/packaging/`):**
- `5e8e06b001` hypxrland: update to the Nov 5 snapshot (curved XR monitors)
- `49f63ce3f` hypxrland: refresh to 0af4a4fa2 (stereo subsurface crop)
- `807e602ba` hypxrland: refresh to 7ac272db9 (plugin-path redirect)
- `faa69545b` hypxrland: add hypxrland-devel for plugins
- `375c492af` hypxrland plugins: titlebars and hyprshare built for HypXRland
- `0e4a22fa7` omarchy-hyprland-titlebars: package the floating-workspace titlebars
- `4a4ed3846` hyprshare v5 and the portal's ScreencastControl1
- `8e6348cc2` hyprshare: build with the OpenXR headers
- `068785880` monado-xreal: refresh to HypXRland's Monado pin 6a22af15e
- `49f2277d5` xdg-desktop-portal-hyprland: build the HypXR share-switch fixes
- `832a11be4` hyprpad: refresh to upstream 9e21289ef · `d7979b1c5` hyprutils 0.14.2 ·
  `cfcf97230` hyprland-protocols 0.8.0 (CMake) · `2ebc07efa` aquamarine 0.15.1 ·
  `c1ead6537` hyprtoolkit 0.6.0 + hyprland-guiutils rebuild
- `6c2554a2c` quickshell: follow Omarchy to `2b4501a` with its Qt 6.11 load patch
- `5b6d80945` packaging: ship the Lua 5.5.0 tarball instead of fetching from lua.org
- `f7bf3f3ef` nvim: bootstrap Omarchy's omarchy-nvim 2026.9.21 config on Fedora

**Spec bumps:** `897539123` mise 2026.11.9 · `3752e0219` mise 2026.11.12 ·
`046fca11f` starship 1.27.0 · `d856bb2ac` omasnap 1.25.0 · `4f8cfc2d7` omawrite 0.7.2 ·
`3fa43407c` owe 0.2.14 · `ce2f602ae` herdr 0.9.5

**Fedora policy / packaging:** `6040d2171` (tip) *Fedora: declare no AI coding agent
system-wide* — `filter-mise-tools.sh` + `mise-tools-fedora.list`, agent declarations
demoted to reference copies · `0d9d26c8e` ship 4.5's mise and XKB drop-ins, list /etc
grants by name · `0e911a332` dnf guard against unsafe Fedora release changes

**Install > Service > Notion:** `02067e4b75` add Notion to Install > Service (4.5) ·
`c93ed40ed` fedora: skip-map notion-desktop · `26d594049` byte-identity: allowlist the
Fedora-gated Notion menu row

**Menu / shell UI:** `279918066` port(menu): hide installers Fedora has no source for ·
`fbf28723f` test(fedora): stub the fingerprint reader in the archism gating test ·
`898df3706` keep the agents widget from landing on the bar twice ·
`c180b8bbb` show the clipboard panel's empty and no-match messages ·
`841361e6c` keep long clipboard no-match messages inside the card ·
`55aff3825` show the emoji picker's no-match message ·
`02f7151cf` hide the clipboard preview divider when nothing is listed

**Update lifecycle:** `3e634acf9` restart a stale shell before running migrations ·
`81d0bc90d` keep a Hyprland the update replaced from reloading the new config

**Base pin:** `6d08f2ec8` docs: rotate the base pin to v4.5.0's final tag commit
`ac2690cd` (their `omedora/architecture.md` now pins `ac2690cd7be4`, ours still
`76e11b4f4c03`)

---

## 4. What actually differs on disk between the two tips

`git diff upstream/omedora-4 origin/omedora-4` → **592 files, +13,822 / −15,069**
(168 added on our side only, 178 deleted, 246 modified).

### 168 files only in ours — all added after the base
| area | files |
| --- | --- |
| `themes/**` | 87 (fork-only theme payload) |
| `default/agents/**` | 68 (the shipped skills tree, incl. all `references/`) |
| `bin/**` | 7 (`omarchy-ostree/{update,update-available,pkg.py}`, `omarchy-pkg-installable`, `omarchy-system-{logout,reboot,shutdown}`) |
| `test/**`, `docs/**` | 2 + 2 |
| root | `PLAN-4.5-delta.md`, `PLAN-immutable-adaptation.md` |

### 178 files only upstream
- **119 existed at the base and our branch dropped them** — the deliberate prune:
  `install/hardware` 18, `install/user` 4, `bin/omarchy-system-factory-reset{,-finish}`,
  `bin/omarchy-snapshot`, `bin/omarchy-windows-vm`, `bin/omarchy-dev-*`,
  `bin/omarchy-hw-*`, `default/{systemd,hypr,applications}`,
  `test/shell.d` 3, 3 `migrations/*.sh`, `.github/workflows/i18n-sync.yml`, …
- **59 are new upstream (post-base)** — 51 of them under `omedora/packaging/` (the XR
  specs: `basalt-xreal`, `hyprshare`, `hypxrcompose`, `hypxrhud`, `hypxrland*`,
  `hypxrland-stack.spec`, patches, `filter-mise-tools.sh`), plus new
  `test/{xreal-ctl,openclaw,basalt-xreal,hypxr,mise-agent-tools-fedora,monado-xreal-avoid-power-saver}-*.sh`
  and 2 migrations.

### 246 files with content differing on both sides
Attributed to the commits that touched them:

| attribution | files |
| --- | --- |
| only our 50 unique commits | 129 |
| only their 42 unique commits | 103 |
| **both sides** (the merge-conflict surface) | **14** |

The 14: `.github/workflows/test.yml`, `bin/omarchy-update`,
`default/omarchy/omarchy-menu.jsonc`, `install/packages/fedora.toml`,
`install/user/nvim-fedora.sh`, `omedora/architecture.md`,
`omedora/packaging/copr/build-repo.sh`, `omedora/packaging/copr/omedora-settings.spec`,
`omedora/packaging/copr/quickshell.spec`, `shell/plugins/menu/MenuModel.js`,
`test/archism-gating-test.sh`, `test/byte-identity-test.sh`, `test/nvim-fedora-test.sh`,
`test/upgrade-to-4-test.sh`. **Resolutions: `PLAN-upstream-overlap.md`.**

One subject was implemented twice, independently, with different patches:
`port(menu): hide installers Fedora has no source for` — ours `e92ac88a3`
(Andrew Gaspar, Nov 4), theirs `279918066`.

---

## 5. Mechanics: how to take upstream without replaying 318 patches

```sh
cd ~/omedora-inspect            # or the real clone, on a scratch branch
git fetch upstream omedora-4
git switch -c rebase-4.5 origin/omedora-4
git rebase --onto upstream/omedora-4 76e11b4f4 rebase-4.5
```

The 318 duplicated patches land empty and drop (git drops commits that become empty by
default); expect the rebase to stop only on the 14 overlaps. Then:

1. Resolve the 14 per `PLAN-upstream-overlap.md` (four strategic decisions first).
2. Re-derive `test/byte-identity-test.sh`'s allowlists from the merged tree — never
   hand-merge them. Upstream re-derived theirs in `46804714e`; ours is a superset.
3. Re-run the L1 suite locally (all are plain bash, no VM needed):
   `test/byte-identity-test.sh`, `test/archism-gating-test.sh`,
   `test/upgrade-to-4-test.sh`, `test/nvim-fedora-test.sh`, `test/pkg-map-test.sh`,
   `test/pkg-helper-test.sh`, `test/distro-test.sh`, plus the rest of the 43 top-level
   `test/*.sh` that `.github/workflows/test.yml` lists in the `shell-unit` job.
4. Only then push. Upstream's tip `6040d2171` (`filter-mise-tools.sh`) and the XR specs
   mean the COPR build list changes — decide D1/D2 in the overlap plan before building.

**Do not `git merge`** — it replays the 318; and do not `git rebase` without the
`--onto` base, which would try to replay all 368.

---

## 6. How these numbers were produced (reproducible)

```sh
git remote add upstream https://github.com/AndrewGaspar/omedora.git
git fetch upstream omedora-4 --no-tags
B=$(git merge-base upstream/omedora-4 origin/omedora-4)   # 76e11b4f4
git rev-list --left-right --count upstream/omedora-4...origin/omedora-4   # 360  368
git cherry -v upstream/omedora-4 origin/omedora-4 | grep -c '^+'          # 50 ours-only
git cherry -v origin/omedora-4 upstream/omedora-4 | grep -c '^+'          # 42 theirs-only
git diff --shortstat upstream/omedora-4 origin/omedora-4                  # 592 files
comm -23 <(git ls-tree -r --name-only origin/omedora-4|sort) \
         <(git ls-tree -r --name-only upstream/omedora-4|sort)            # ours-only paths
git diff -U3 $B origin/omedora-4 -- <file>    # what our side did to a file
git diff -U3 $B upstream/omedora-4 -- <file>  # what upstream did to that file
```

Working data (per-file diffs for the 14, tree lists, commit lists):
`~/.hermes/cache/scratch/omedora-delta/` — `ALL.diff` holds the 14 net diffs (1,238 lines).

*A local `upstream` remote was added to this clone for the fetch. Nothing was pushed,
merged, rebased or committed.*
