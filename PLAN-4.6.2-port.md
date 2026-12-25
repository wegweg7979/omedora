# Omedora 4.6.2 port — what moved, what was resolved, what is left

Base: **Omarchy v4.6.2** (`ce72105dc`), pin `omedora-base-20261222-omarchy4-ce72105d`.
Previous base: v4.6.0 (`1b37ae97a`). This port takes **both** point releases at
once — 4.6.1 (9 Dec, 37 commits) and 4.6.2 (22 Dec, 140 commits) — because 4.6.1
is only three commits ahead in the omedora layer and 4.6.2 rewrites the same
areas.

## Method

The fork's tree was replayed onto the tag one path at a time
(`git diff <base> fork -- <path>` → `git apply -3`), so a fatal path cannot abort
the batch and every failure is a named merge site. Result: **943 of 952 changed
paths applied cleanly**, 9 failed, 5 of those left conflict markers.

Upstream files the fork pruned stay pruned (192 paths re-asserted). Files
upstream **retired** in these releases were dropped even where the fork had
touched them, because their helpers are gone:

| retired upstream | why it cannot be carried |
|---|---|
| `migrations/1795726341.sh`, `1795775500.sh` | the Wi-Fi powersave helpers they source (`install/hardware/{asus/fix-asus-zenbook-a16-wifi,intel/fix-ax211-wifi-powersave}.sh`) no longer exist; `omarchy-network-wifi-powersave` + the battery-only policy replace them (migration `1796310905`) |
| `install/hardware/apple/fix-t2.sh` | Apple/T2 hardware path, pruned by the fork already |
| `shell/plugins/bar/widgets/SystemUpdate.qml` | replaced by `shell/plugins/services/system-update/{Service,BarWidget}.qml` — same `omarchy.system-update` id, now a service-backed widget (so the update check runs once per session, not once per monitor) |
| `test/shell.d/intel-ax211-wifi-powersave-test.sh` | tests the retired helper |
| `bin/omarchy-remove-service-1password` | pruned by the fork (menu rows are gone too) |

## The five hand merges

1. **`bin/omarchy-restart-terminal`** — upstream's `--require-handler` ghostty
   guard + the fork's wezterm hook.
2. **`default/omarchy/omarchy-menu.jsonc`** — upstream added three lines
   (`important` doc row, the `ollama-vulkan` Apple-Silicon branch,
   `"important":true` on Update); the fork's 35 pruned rows and its Fedora `when`
   gates are intact. Row count unchanged at 457, upstream added no new rows.
3. **`install/hardware/all.sh`** — upstream's 4.6.2 hardware list under the fork's
   `all-fedora.sh` gate; the pruned Apple line dropped.
4. **`migrations/1795945139.sh`** (fstab noatime) — upstream's hardened
   stage/verify body, the fork's Fedora gate on top.
5. **`shell/plugins/panels/bluetooth/Panel.qml`** — upstream's 4.6.1 backported
   cursor model (`cursor` object, `selectCursor`/`hoverRow`, discovery grouping,
   `focusSection`/`selectedIndex` derived from it) with the fork's friendly-name
   editor re-implemented on it: `renameAddress`/`renameText`/`renamePrefillPending`,
   `deviceForAddress`, `openRenamePrompt`/`commitRename`/`cancelRename`/
   `syncRenameTarget`, the pencil button and the editor row, the `blocked:` key
   catcher, and `r` as the keyboard route. **Divergence, deliberate:** upstream's
   horizontal action focus is a single boolean (the forget button), so the pencil
   has no cursor slot — it is reached by hover, click, or `r`.

## Migrations

34 migrations are new across the two releases. **17 are gated** for `fedora*`
(the seven upstream's own 4.6.1 rebase gated, plus ten more this line must not
run): `1792977340 1793143637 1795943076 1796092766 1796196139 1796274360
1796347250 1796559010 1796567651 1796583325 1796591343 1796627673 1796950673
1797244131 1797234598 1797278469 1797807424`. The gate uses the fork's
`fedora*` glob, not upstream's `== "fedora"`, because this line's distro token is
`fedora-ostree`.

Two of them need naming because they would have aborted the queue:
`1797234598`/`1797244131` locate `intel-lpmd` with `pacman -Q` (no pacman here),
and `1796196139` adds the Intel VAAPI driver packages by generation — the image
already bakes `libva-intel-media-driver` **and** `intel-vaapi-driver`.

The remaining 17 run: memory/session tuning (`1797103172`, `1797245132`,
`1797109732` self-gates on mkinitcpio), udev/NetworkManager rules, BlueZ and
hardware-guarded leaves that early-exit on non-matching machines.

## Packaging

`omedora-settings.spec` now ships the /etc drop-ins 4.6.2 introduces and the
Fedora path keeps:

- `/etc/udev/rules.d/{71-omarchy-accel-uaccess, 99-omarchy-wifi-powersave}.rules`
  — the accel rule is what migration `1796372352` waits for (it exits 75 forever
  without it)
- `/etc/NetworkManager/dispatcher.d/{90-omarchy-resync-time,
  90-omarchy-wifi-powersave, 95-omarchy-captive-dns}`
- `/etc/sudoers.d/omarchy-network-speedtest`

Kept as reference copies (hardware the fleet does not have): the Motorcomm YT6801
power rule and the CIX Sky1 SoundWire profile.

## Dispatch fixes found while sweeping

- `bin/omarchy-pkg-add-curated` and `bin/omarchy-refresh-pacman` matched only the
  `fedora` token, so on `fedora-ostree` they fell through to the Arch body
  (polkit policy / `pacman`). Both now match `fedora | fedora-ostree`.
- `bin/omarchy-update` still execs `omarchy-ostree/update` before it sources
  `omarchy-update-keyring-wkd-sync`, so the new Arch-only keyring helper is never
  reached on this line.

## Not done here

- No image build, no rebase, no COPR publish from this branch (see the repo's own
  shipping order).
- The Bluetooth panel's merged delegate is font/syntax-checked but has not been
  opened on a real screen; it needs one look at the panel with a remembered
  device (rename via pencil and via `r`).
