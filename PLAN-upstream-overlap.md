# The 14 overlap files: per-file plan

**Scope:** the only files where our branch (`origin/omedora-4`, tip `b67bd92b8`) and
upstream (`upstream/omedora-4`, tip `6040d2171`) both changed content after the merge
base `76e11b4f4`. Everything else either comes along free with the rebase (upstream's 42
unique commits) or is ours' to keep (our 50).

Read alongside `PLAN-upstream-delta.md` (§4 = the file inventory, §5 = the rebase).

**Diff convention below:** *ours* = `git diff 76e11b4f4 origin/omedora-4 -- <file>`
(what our side did since the base), *theirs* = the same against `upstream/omedora-4`.
All 14 net diffs are in `~/.hermes/cache/scratch/omedora-delta/overlap/ALL.diff`.

---

## Part A — settle these four questions first

Three of the fourteen resolutions are mechanical; the rest fall out of these decisions.

| # | Question | Files affected | Recommended |
| --- | --- | --- | --- |
| **D1** | Adopt upstream's HypXRland / XR packaging wave (`hypxrland*`, `hyprshare`, `hypxrhud`, `hypxrcompose`, `basalt-xreal`, `monado-xreal`, `xreal-ctl`, `omarchy-hyprland-titlebars`)? Our phase 4 pruned all of it; their 42 commits invest in it. | 7, 4, 14, 11, 12, 1 | Keep the prune **unless** you want the XR/vision hardware back — see the note in #7 on what adopting costs. |
| **D2** | Adopt upstream's *no AI coding agent system-wide* policy (their tip: `filter-mise-tools.sh` + `mise-tools-fedora.list`, agent declarations demoted to reference copies)? | 8 (+ their `test/mise-agent-tools-fedora-test.sh`) | **Take theirs** — it is their deliberate Fedora policy and the only one of the two that keeps agent shims out of every user's PATH. |
| **D3** | Take their `omarchy-nvim` bump (`OMARCHY_NVIM_PKGS_COMMIT` → `3ee1cd94`, override layer sets relativenumber/autoformat itself, so our two appends go)? | 5, 13 | **Take theirs**, keep our dual-token gate; verify `options.lua` at `3ee1cd94` first. |
| **D4** | Take upstream's *Install > Service > Notion* row (`02067e4b75`) with its Fedora skip-map (`c93ed40ed`) and allowlist entry (`26d594049`)? | 3, 4, 12 | Yours to call — it is a new menu capability, not a conflict. |

---

## Part B — file by file

### 1. `.github/workflows/test.yml` — net 61 lines
- **ours:** drops the five spec-guard steps whose test files phase 4 deleted
  (`hypxr-spec`, `openclaw-spec`, `basalt-xreal-spec`, `xreal-ctl-spec`,
  `monado-xreal-avoid-power-saver`), with a comment saying why (a step running a missing
  file exits 127 and fails the job); adds *Run shipped agents-skill Fedora guard*;
  drops *Run Fedora mise agent-tools test*.
- **theirs:** keeps the five steps (their specs exist), keeps the mise agent-tools step
  (their `test/mise-agent-tools-fedora-test.sh` exists upstream only).
- **plan:** keep ours while the prune stands — the file must not reference tests we do
  not ship. If **D1** reverses, re-add the five; if **D2** is adopted, adopt their
  `test/mise-agent-tools-fedora-test.sh` and its step **together** (the step is dead
  without the file).

### 2. `bin/omarchy-update` — net 29 lines
- **ours** (`3d0515658` phase 1): top-of-file immutable dispatch —
  `case ... fedora-ostree) exec .../omarchy-ostree/update "$@"`.
- **theirs** (`3e634acf9`, verified absent at base and on our side): restarts a stale
  shell before migrating (`if omarchy-migrate --pending; then omarchy-restart-shell || true; fi`),
  because migrations call the shell over IPC.
- **plan:** **take both.** Their block goes back between `omarchy-update-system-pkgs`
  and `omarchy-migrate`; our dispatch stays at the top. No mechanism overlap.
  (Their other lifecycle fix, `81d0bc90d` *keep a Hyprland the update replaced from
  reloading the new config*, is not this file and arrives free with the rebase.)

### 3. `default/omarchy/omarchy-menu.jsonc` — net 253 lines
- **ours:** re-gates rows through `omarchy-pkg-installable` (the Fedora/immutable-aware
  reader), and prunes rows whose commands the port removed — hibernate, plymouth unlock,
  hybrid-gpu, Dell touchpad haptics, Windows VM, Direct Boot / Reset Computer, the
  pacman-channel family, the Xbox/gaming/RetroArch family, OpenClaw, Preinstalls,
  1Password / Dropbox / NordVPN / Tailscale / ONCE, `omarchy-refresh-plymouth`,
  `install.package` + `remove.package` on `fedora-ostree`, the CJK input engines, plus a
  Docker guard on the Docker DB row and the AUR row gated out of `fedora-ostree`.
- **theirs:** the same *category* of work, four hides implemented separately —
  Amp Desktop (`31ff59f64`; ours did it in `38c5912ff`), the Nerd Fonts Fedora does not
  package (`2724d3a12`), installers Fedora has no source for (`279918066` — the subject
  our `e92ac88a3` duplicates), Superwhisper (`378f170ea`) — plus their newly added
  Notion row (`02067e4b75`) and Slack-from-Flathub (`663f2258e`).
- **plan:** **take our file as the base** — it is the superset; every one of their four
  hides has an equivalent `omarchy-pkg-installable` guard on our side. Then re-apply only
  what our side lacks: the **Notion row** if **D4** is yes, gated as
  `omarchy-pkg-installable notion-desktop` (their row text), and re-check the Slack row
  (present on both sides; ours moved it). Confirm afterwards that every Fedora-visible
  row's guard resolves through the helper — the `MenuModel.js` shadow (file 10) is what
  makes those guards cheap.

### 4. `install/packages/fedora.toml` — net 71 lines
- **ours:** `[gnome-themes-extra]` skip → `dnf` = `adw-gtk3-theme` (so
  `omarchy-theme-set-gnome` names a dark theme whose variant resolves; ships gtk-3.0 and
  gtk-4.0 sheets); `[omarchy-hyprland-titlebars]` dnf → **skip** with the reason that a
  Hyprland plugin needs an exact-EVR Requires and a rebuild with every `hyprland.spec`;
  **adds** five CJK skip entries (`fcitx5-mozc`, `-hangul`, `-chewing`,
  `-chinese-addons`, `-table-extra`) because `migrations/1791367434.sh` adds those names
  by hand and a skip entry makes that `add` a clean exit-0 no-op instead of aborting the
  migration queue.
- **theirs:** `[omarchy-hyprland-titlebars]` = `dnf` (`0e4a22fa7`, they package it) and a
  new `[notion-desktop]` skip entry (`c93ed40ed`).
- **plan:** keep our `gnome-themes-extra` → `adw-gtk3-theme` (their side never touched
  it) and our five CJK entries unconditionally — they protect a migration. The titlebars
  entry follows **D1**: our skip (prune) or their dnf mapping *and* the spec + the EVR
  rebuild obligation our own reason text describes. `[notion-desktop]` follows **D4**.

### 5. `install/user/nvim-fedora.sh` — net 36 lines
- **ours** (`41d93c637`): the belt-and-suspenders gate becomes dual-token
  (`!= fedora && != fedora-ostree`), and it appends `vim.opt.relativenumber = false`
  and `vim.g.autoformat = false` to `options.lua` — needed because our pinned copy
  (`OMARCHY_NVIM_PKGS_COMMIT=60551aad`) does not set them.
- **theirs** (`f7bf3f3ef`): bumps the pin to
  `3ee1cd94953d30ee441329190d41fd69662576e1` and drops the appends, because the newer
  omarchy override layer sets both itself.
- **plan:** **D3** — take their body (newer pin, no duplicated lines) and re-apply our
  dual-token gate: their gate is `fedora`-only, a regression for `fedora-ostree`.
  Before dropping the appends, confirm at `3ee1cd94` that
  `lua/config/options.lua` really sets relativenumber + autoformat.

### 6. `omedora/architecture.md` — net 28 lines
- **ours:** base-pin block says `2026-11-04` / `76e11b4f4c03`; two table rows edited —
  adds `omarchy-pkg-installable` and extends the `MenuModel.js` guard row to
  "mutable and immutable both".
- **theirs** (`6d08f2ec8`): the base-pin block says `2026-11-22` / `ac2690cd7be4`.
- **plan:** **merge both, textually.** Take their pin line (it records the real base
  after this rebase) and keep our two table edits.

### 7. `omedora/packaging/copr/build-repo.sh` — net 64 lines
- **ours** (`fb5bb5a1e` phase 4): the `SPECS` list drops openclaw + hyprpad and the whole
  XR/vision stack (`hypxrpaper`, `hypxrva`, `hypxrhud`, `hypxrcompose`,
  `hypxrvoice*`, `wivrn-hypxr`, `basalt-xreal`, `monado-xreal`, `xreal-ctl`,
  `hypxrland-legacy-config`, `hypxrland`, `hypxrland-stack`, `titlebars-hypxr`,
  `hyprshare`, `hypxrland-omedora`) with `PRUNED` comments.
- **theirs:** keeps all of those and adds `omarchy-hyprland-titlebars` +
  `hypxrland-omedora`/`hyprshare` (`375c492af`, `0e4a22fa7`).
- **plan:** **D1.** Keep ours if the prune stands (their new specs would sit unbuilt).
  If you reverse it, take theirs wholesale — their list is the superset — and budget for
  what our own comment spells out: the exact-EVR pin against `hyprland.spec` and a
  rebuild of the titlebars plugin with every Hyprland release. Note our prune also
  removed the *spec files and sources*, not just the list entries, so a reversal means
  restoring their files, not uncommenting lines.

### 8. `omedora/packaging/copr/omedora-settings.spec` — net 57 lines
- **ours:** drops `%{_userunitdir}/omarchy-recover-internal-monitor.service` from
  `%files` (the pruned unit — verified: absent from our tree, present upstream) and
  installs `etc/mise/conf.d/{omarchy.toml,omarchy-tools.toml,omarchy-agent-accounts.toml}`
  straight into `/etc/mise/conf.d/`, adding `%config(noreplace)` for the accounts file.
- **theirs** (`6040d2171` tip, `0d9d26c8e`, `0e911a332`): runs `filter-mise-tools.sh`
  over `etc/mise/conf.d/omarchy-tools.toml` with `mise-tools-fedora.list`, so no AI
  coding agent is declared system-wide, and ships the dropped declarations as
  `%{_datadir}/omarchy/etc-overrides/mise/conf.d/omarchy-agent-tools.toml` reference
  copies; agent-accounts also ships as an etc-override; lists /etc grants by name.
- **plan:** **D2** — take their `%install`/`%files` for the mise block; it is the
  deliberate policy and it also brings `filter-mise-tools.sh` (a file we do not have).
  Then re-apply **our** removal of `omarchy-recover-internal-monitor.service` if that
  unit stays pruned (`e6cd77eb7`). Decide one home for
  `omarchy-agent-accounts.toml`: at `/etc` as `%config(noreplace)` (ours) or as an
  etc-override reference copy (theirs) — do not ship both.

### 9. `omedora/packaging/copr/quickshell.spec` — net 94 lines
- **ours** (`09f9be29d` + the 0.3.2 release move): `Source0` is the release tag
  (`refs/tags/v%{version}`), `%global tag_commit 4f508be5`, `-DGIT_REVISION=%{tag_commit}`,
  `-DDISTRIBUTOR="omedora COPR (wegweg7979/omedora-4)"`.
- **theirs** (`6c2554a2c`): commit-pinned `%global commit 2b4501a2826`,
  `Version 0.3.2^20261017.git2b4501a28` (seven commits past 0.3.2 — session-lock and
  screencopy crash fixes), and `Patch0: quickshell-load-qtquick-611.patch` (Omarchy's
  load patch, required because Qt 6.12 adds a `QtQuick` Color singleton that shadows the
  shell's own; `shell.qml`'s `//@ pragma OmarchyLoadPatch` expects it),
  `-DDISTRIBUTOR="omedora COPR (agaspar/omedora-4)"`.
- **plan:** **take theirs' body** (newer shell + the load patch is load-bearing), then
  **re-apply our COPR identity line** — `09f9be29d` exists precisely to keep the fork's
  DISTRIBUTOR/changelog namespace. Carry their `.sources` + patch file with it.

### 10. `shell/plugins/menu/MenuModel.js` — net 68 lines
- **ours** (`56bd9fd35`, `2fe7877b0`): adds `installableNames()`, a second batch call
  that shadows `omarchy-pkg-installable` from `pkg.py installable-list`, dispatching to
  `fedora/pkg.py` or `omarchy-ostree/pkg.py` by host kind, only when a guard asks for it;
  widens the Fedora branch to `fedora || fedora-ostree`.
- **theirs** (`279918066`): their own installer-hide; the rest of the file's uniqueness
  is in shared commits we already have (search tolerance, guards through the Fedora map).
- **plan:** **keep ours** — mechanically the superset, and it is the immutable-correct
  one (their shim is `fedora`-only and has no installable reader). Their contribution to
  the file is row-level and lives in the `.jsonc` (file 3). Then update this file's
  description in `test/byte-identity-test.sh`'s `CARRIED` map to mention the installable
  shadow (file 12).

### 11. `test/archism-gating-test.sh` — net 151 lines
- **ours** (`8644cb13f`, `770a412b3`): pins the pruned families **absent**
  (`omarchy-refresh-pacman`, `omarchy-refresh-plymouth`, `omarchy-plymouth-set`,
  `omarchy-plymouth-reset`, `omarchy-install-service-sunshine`), on the reasoning that an
  upstream merge bringing one back would ship an ungated Arch-ism; stubs
  `omarchy-hw-fingerprint` present so the install arms are actually reached; asserts
  `omarchy-channel-set` explains itself on Fedora instead of silently succeeding; proves
  `omarchy-pkg-add`'s pacman body still follows the gate.
- **theirs** (`fbf28723f`): stubs the fingerprint reader — same idea, narrower.
- **plan:** **keep ours.** The absent-pin is the guard our port wants and theirs has no
  equivalent. (Nothing here depends on **D1**: what ours pins absent is our prune.)

### 12. `test/byte-identity-test.sh` — net 197 lines
- **ours:** a much larger `ALLOW` set — the shipped agents skill
  (`default/agents/skills/omarchy/SKILL.md`), the `bin/omarchy-system-*` alias claims,
  `bin/omarchy-theme-set-gnome`, the pruned `test/cli` assertions, the retired
  translation sync — plus new `CARRIED` entries (`omarchy-launch-about`,
  `omarchy-branding-about-animation`, `.github/workflows/i18n-sync.yml`) and the updated
  `MenuModel.js` description; it drops the notion row from the menu `ALLOW`.
- **theirs** (`46804714e` re-derives for the 4.5 base; `26d594049`, `663f2258e` add the
  Fedora-gated Notion/Claude/Slack/Nerd-Fonts/Amp/Superwhisper rows).
- **plan:** **never hand-merge this file.** The values are the *exact upstream text a
  modification replaces*; a bad merge silently weakens the audit. After the rebase, run
  the audit on the merged tree and paste what it reports, then re-word the `MenuModel.js`
  `CARRIED` text for the installable shadow. Their notion row entry follows **D4**.

### 13. `test/nvim-fedora-test.sh` — net 43 lines
- **ours** (`1d1ae6e75`): asserts `options.lua` is *exactly* the omarchy override layer
  and then that our two appends are present; rewrites the `awk` that locates the Fedora
  branch to arm on any `if` naming `"fedora"` and disarm at `else`, so the *dual-token*
  branch condition is still detected.
- **theirs:** the assertions that match a no-appends `options.lua` (with `f7bf3f3ef`).
- **plan:** keep **our awk** (the dual-token form is ours and stays), take **their
  options assertions** if **D3** is yes — and the two must change together with file 5,
  or the suite fails either way. If you keep the appends instead, keep our assertions.

### 14. `test/upgrade-to-4-test.sh` — net 58 lines
- **ours** (`b9c991aac`): moves the hash-matched "retire" fixture from
  `etc/fastfetch/config.jsonc` (the port made that file brand-aware, so its hash left the
  upgrader's known-default table) to `default/applications/mimeapps.list`; drops
  `omarchy-hyprland-titlebars-hypxr` and `hyprshare` from `on_demand_specs`.
- **theirs** (`45fa41918`): adds those two to `on_demand_specs`.
- **plan:** **D1.** Prune stands → keep ours. Wave adopted → take their `on_demand_specs`
  and, in the same change, keep the test's cross-check of `v4_kept_packages` against
  `build-repo.sh`'s spec set consistent (the two lists are asserted against each other;
  change both or neither).

---

## Part C — resolution order and verification

1. `git rebase --onto upstream/omedora-4 76e11b4f4 rebase-4.5` (see delta report §5).
   Expect stops **only** in these 14; the 318 duplicated patches drop as empty.
2. Resolve in this order, because later files depend on earlier decisions:
   **2 → 6 → 11 → 10** (nothing depends on policy) →
   **3, 4, 12** (D1/D4 + the allowlist re-derivation) →
   **7, 14** (D1) → **5, 13** (D3) → **8** (D2) → **9** (identity) → **1** (last: it
   only lists test files that now exist or not).
3. Re-derive `test/byte-identity-test.sh` (file 12) from the merged tree and run it.
4. Run the rest of the L1 job locally (plain bash, no VM): `test/distro-test.sh`,
   `test/pkg-map-test.sh`, `test/pkg-helper-test.sh`, `test/archism-gating-test.sh`,
   `test/upgrade-to-4-test.sh`, `test/nvim-fedora-test.sh`, `test/coexistence-plan-test.sh`,
   `test/finalize-defaults-test.sh`, `test/update-flow-test.sh`, `test/dnf-release-guard-test.sh`,
   `test/agents-skill-fedora-test.sh` — all 43 top-level `test/*.sh` are what
   `.github/workflows/test.yml`'s `shell-unit` job runs.
5. Only after that: COPR build list (`build-repo.sh`) and the spec set in `omedora/packages.md`
   / `omedora/testing.md` must agree, since `test/upgrade-to-4-test.sh` asserts them
   against each other.
6. Push (yours), then re-pin: `omedora/architecture.md`'s base-pin block, and the
   `omedora-base-*` tag.

**Nothing in this plan has been executed.** No commit, merge, rebase or push was made;
the two plan documents and a read-only `upstream` remote are the only changes to this
clone.
