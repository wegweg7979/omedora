# Omedora 4.6.3 port — what moved, what was resolved, what is left

Base: **Omarchy v4.6.3** (`470ba00c`), pin `omedora-base-20261224-omarchy4-470ba00c`,
upstream tip `5eada4804` (Dec 24). Previous base: v4.6.2 (`ce72105d`),
published fork tip `b41656e04` (the 10-commit 4.6.2 train).

## Method

Re-port, not merge. Upstream's tip was fetched into
`refs/upstream/omedora-4`; the fork delta was defined as
`9cf54d39 -> fe3c37c6f` (the 4.6.2 port commit's tree) and replayed
path-by-path onto the new body. 385 shared paths differed:
5749 of 6139 common blobs were already identical.

- 119 paths took the fork blob wholesale (upstream never moved them,
  or the fork added them).
- 266 went through a 3-way merge (`git merge-file`, base `9cf54d39`,
  upstream tip, fork). 255 conflicted: 204 token-only
  (upstream `== "fedora"` vs fork `== fedora*` — fork side, the glob is
  load-bearing for the `fedora-ostree` token), 26 fork-superset,
  1 upstream-superset, 18 judged fork-side, 6 judged upstream-side
  (their fork deltas are re-applied by later phases or superseded).
- Cherry-picking the 10 genuine fork commits was tested and rejected:
  `fe3c37c6f` alone conflicts on 283 files (it was written against the
  4.6.1/4.6.2 base); only 3 of 10 apply clean.

186 fork-only files were copied byte-for-byte in phase 1 (immutable
layer, `omarchy-read`, 136-file agents-skills payload, SDDM/plymouth
identity, theme stills, fork specs, docs, tests). Deliberately NOT
carried: `bin/omarchy-screensaver` (upstream replaced the TTE shell
screensaver with the native Rust binary; nothing resolves its route).

## Phases

1. **Immutable layer + fork payload** (`394aeab8f`) — copy, don't cherry-pick.
2. **Dispatch sweep** (`217b061c7`) — the replay above; distro-token arms,
   migration gates, fastfetch fork lines.
3. **Migration gates** (`3bee33701`) — widened upstream's 2 new exact-token
   gates (`1798060649`, `1798071784`) to `fedora*`; gated 6 Arch-only
   migrations; restored 3 lost dispatch arms; extended 8 silent
   `== "fedora"` comparisons. All 215 gated migrations evaluated under
   arch/fedora/fedora-ostree (zero disagreements); the 34 ungated
   `pkg-add` migrations probed (all baked/skip-mapped/hardware-gated).
4. **Prune re-asserted** (`fde792e46`) — 77 files deleted (83-set; 6 already
   gone upstream); 16 `run_logged` lines, 17 menu rows, 1 spec `%files`
   line removed. Kept deliberately (old-fork inert patterns):
   `default/hypr/nvidia.lua`, `omarchy-hw-nvidia` probes in
   `omarchy-models`, epic's gpu-lib32 call.
5. **Packaging/identity** (`3d34fbc50`) — SPECS pruned (openclaw, hyprpad,
   XR/XREAL/WiVRn stack; fork's themes-hurunagus + speedtest restored,
   54 specs in published order); aquamarine teardown patch restored
   (Release 2); omedora-settings network/udev installs, edge-tts module
   and speedtest sudoers restored; omedora Requires backgrounds + payload
   exclusion restored; hyprtoolkit/hyprland-guiutils Release floors
   restored to the published fork's (0.7.0-2 / 0.2.2-4); `[ollama-vulkan]`
   restored to fedora.toml; Wi-Fi power-save taken at the pin body
   (upstream 4.6.3 #24370/#24397 removed BE211/QCC2072 for hard freezes /
   silent TX stalls — the fork's 4.6.2 body predated both fixes).
   Byte-identity audit against the real pin: **green, 458 files, 0 violations**.
6. **Gates honesty** (`ff8f38e7a`) — baseline-vs-branch comparison
   (302 files each; 15 failing on both, pre-existing). Fixed the 2 new
   failures (factory-reset env pins), the archism sunshine guard, the
   nvim awk pattern, the fastfetch retire hash, `v4_kept_packages`,
   5 restored migration gates + 1 REVIEWED_WAITS entry; dropped the
   six pruned-wave CI spec-guard steps. `distro-test.sh` fails
   identically on baseline and branch on this host (pre-existing).

## What upstream 4.6.3 brings that we took

- Omarchy 4.6.3 base (`470ba00c`) incl. the BE211/QCC2072 power-save
  removals and their two migrations (gated `fedora*` here).
- Hyprland 0.57.2 stack specs identical to the published fork's
  (aquamarine 0.16.0, hyprutils 0.14.4, hyprtoolkit 0.7.0 — no wave to take;
  upstream's +15 specs are the pruned XR stack).
- Managed-updater dnf transaction, AUR-probe skip, and the 4.6.1/4.6.2
  migration gates upstream applied itself.
- 5 upstream-only differing files kept upstream's: hermes cli/remove,
  `hermes.lua`, `launcher.hides`, app-search test.

## Decisions recorded

- No `:rc` image/channel (user, 2026-12-25); omacontrol's picker stays
  Arch-only (separate commit `dc49ec1` in omacontrol-fedora).
- XR/openclaw/hyprpad stay pruned (spec files remain in-tree unbuilt).
- Wi-Fi power-save follows upstream 4.6.3, not the fork's 4.6.2 body.

## Left (user-gated steps, in order)

1. Push side branch `port/upstream-20261225` for history (fires only the
   inherited i18n job; safe).
2. Land on `omedora-4` (force-with-lease after tagging `b41656e04`).
3. Dispatch the COPR wave explicitly (force-push submits ~nothing):
   bottom of the Hyprland stack first, then the upper wave, then the
   fork extras; watch to `succeeded`, retry failures once.
4. Verify artifacts (NEVRA carries the new sha; binary RPM contents).
5. Push the image repo only after the wave is green; confirm the baked
   NEVRA in the image log; `:lean` needs an explicit dispatch.
6. Rebase + boot test (user's call; not assumed).
