---
name: fedora-atomic-hurunagus
description: "Build Fedora atomic desktops: ublue, bluebuild, hyprland"
version: 0.1.0
author: Hermes Agent
license: MIT
platforms: [linux]
metadata:
  hermes:
    tags: [fedora, atomic, bootc, rpm-ostree, ublue, bluebuild, hyprland, just, github-actions]
    related_skills: [hyprland-config]
---

# Fedora Atomic Desktop Builder Skill

This skill covers the user's (wegweg7979 / hurunagus) workflow:

1. Building declarative, atomic, immutable Fedora desktop images
2. Configuring Hyprland with Omarchy or DMS
3. Automating builds with Just + GitHub Actions
4. Producing bootable disk images with bootc-image-builder

Unattended-update policy (the base's own reboot timer, and how a drop-in changes
it) plus how to prove a shipped unit/drop-in is really inside the published
image: `references/update-policy-and-image-verification.md`.

Desktop speech / TTS (which engines are real on Fedora, exact sample-generation
commands, how it wires into speech-dispatcher): `references/speech-tts.md`.
Cloud drives (rclone Google Drive + iCloud Drive mounts, the TWO independent
iCloud credentials and their monthly health watchdog):
`references/rclone-cloud-mounts.md` + `scripts/icloud-health.sh`.

**Two Containerfiles, two build scripts.** `Containerfile` runs
`build_files/build.sh`; `Containerfile.lean` runs `build_files/lean/build.sh`. A
build-time step (venv, download, config registration) added to one reaches one
image line only — the other still copies `system_files/`, so it ships the payload
with nothing behind it and the build is green. Mirror the step in both and say so
in a comment. Same trap for packages: one the flagship gets transitively (orca
pulling speech-dispatcher, say) is absent on lean, so name it in
`build_files/lean/packages/*.txt` and guard any edit to a file it owns — a missing
config is a warning, never a failed build. Verify a build by grepping its log for
the step's own output, not by its green tick.

Adding a command or a keybind to the omedora fork (filename = route, metadata block,
`o.bind` table vs string, chord-conflict test, and the /etc-ownership and COPR-trigger
rules): `references/omedora-commands-and-keybinds.md`.

## Before a rebase: pin and tag

- `rpm-ostree` has no `pin` — pin with `ostree admin pin booted` as root (`-u` undo), check `Pinned: yes`.
- Tag the tip first; tag pushes fire no workflows.
- Re-port: `references/upstream-fork-rebase.md`.

## Apps on the image (Qt Quick, COPR, autostart)

Third-party desktop integrations (phone sync, tray/indicator apps) have their own
cookbook — package split, firewalld service, XDG-autostart on the Hyprland
session, and the headless container smoke test: see
[`references/desktop-integrations.md`](references/desktop-integrations.md). Two
rules it generalizes: resolve a package by the BINARY you want
(`dnf5 repoquery --whatprovides "*/<binary>"`), because Fedora's names do not
follow upstream's (KDE 26 ships `kde-connect` + `kdeconnectd`, so a glob on
`kdeconnect*` finds only the daemon) — and measure + smoke-test a package
addition against the PUBLISHED image in podman (`dnf5 install --assumeno`, then
run the daemon) before spending a build.

The user's own apps on these hosts are C++/Qt Quick built with **CMake** — not
qmake/PKGBUILD, which is the Arch/Omarchy variant described in the
`omarchy-app` skill — packaged as an RPM and baked into the image through
`build_files/build.sh`'s ephemeral-COPR list. The project shape, the spec
conventions, the login/autostart entry (`systemd-xdg-autostart-generator`), the
Qt Quick traps worth knowing, and the recipe for testing a tool that rewrites
`$HOME` are in `references/qt-apps-on-the-image.md`.

## Update safety and version numbers

**"An update is available" is the `staged` field, never a timestamp comparison.**
`rpm-ostree status --json` lists deployments; a pending update is the one with
`.staged == true` (booted false, staged true). A non-booted sibling being *newer
in time* proves nothing: a rebuilt image keeps the older commit time, so a
rebuild lands as a rollback candidate with a later timestamp while nothing is
staged (measured on a hurunagus host: booted ts 1796181761, sibling 1796242672,
both `staged:false`, `omarchy-update-available` correctly says up to date).
Rule: if any deployment carries a `staged` key, that key is authoritative;
compare timestamps only when the field is absent from every deployment, and then
only `max(timestamp) > booted.timestamp`. `omarchy-update-available` on
`fedora-ostree` already implements exactly this and signals through
`~/.local/state/omarchy/updates/` (a placeholder line `omarchy-ostree-image`, exit
0 when staged, 1 when up to date) — read that contract rather than re-deriving
one, or a settings window and the bar will disagree about whether the box is
behind.

A `--allow-downgrade` demand from `rpm-ostree upgrade` is a commit-timestamp inversion,
not a version comparison: plain (non-rechunked) builds inherit the base image's ostree
commit stamp and can look older than the deployment they replace. Read
`references/versioning-and-update-safety.md` before diagnosing a bad upgrade or before
touching the version label, tag scheme or rechunk policy.

**"Which upgrade changed behaviour X?" is answered with `rpm-ostree db diff` between two
deployment checksums** (from `rpm-ostree status --json`, never the `sha256:` container
digest), plus `journalctl --list-boots` → `-b <n> -k | grep 'Linux version'` to attach each
change to the boot that ran it. `rpm -qa --last` times inside one deployment are layer
order, not history. Attribution table for graphics/decode symptoms:
`references/fleet-hardware-and-codecs.md`.

## When to Use

Use this skill when the user asks to:
- Build a Fedora atomic/immutable desktop image with ublue or bluebuild
- Configure Hyprland with Omarchy or DMS
- Set up `ujust`/`just` build automation and GitHub Actions CI
- Land a change on the machines: which repo to push first, the COPR build that has
  to succeed before the image, watching both, and proving the published artifact
  carries the change — [`references/shipping-a-change.md`](references/shipping-a-change.md)

Terminal or theme appearance — which file owns a stock value, the theme-include
chain, Omarchy's glassy mode, and how to verify a `.tpl` or terminal-config change
without touching the live session:
[`references/theme-and-terminal-appearance.md`](references/theme-and-terminal-appearance.md).
- Replace the Arch/pacman Omarchy updater on Fedora (see `references/omarchy-update.sh`)
- Capture the user's own desktop config off a running box and ship it as a user-invoked reapply command ("like `omarchy-reinstall-configs` but for hurunagus settings") — see `references/user-config-delta-capture.md`
- Rebrand a forked third-party app (`wegweg7979/<app>`) and bake it into the image — see `references/rebranding-a-forked-app.md`
- Make a doc or agent skill the image SHIPS to coding agents correct for the immutable Fedora base ("the omarchy skill should ship modified for hurunagus") — see `references/agent-skill-payload.md`
- Rebase an atomic Fedora image to a new build

## References

**Body vs references (keep this ratio).** This body carries only the always-on orientation, workflow and rules; topic depth lives in `references/`. When a body section grows past ~2-3 KB — or whenever you learn something long while working — move the whole section into the matching reference (or a new `references/<topic>.md`), leave a one-line `→ Moved to …` stub in its place, and add/extend the bullet here. Never leave long material in the body and never drop it.

- `references/local-ai-models-port.md` — **load for Flowtunes ("the omarchy AI music app"), Fantasi, or "add omarchy-local-ai"**: the engine's shape (pure-Python noarch, catalog read from its own install dir, models as rootless podman Quadlet units from `ghcr.io/omacom/omarchy-local-ai/<runtime>` with Mesa inside the image), the read-only `validate`/`list` proof before any spec or build, the noarch-spec + `fedora.toml` skip-flip + per-app Qt spec pattern, and the **hardware gate that packaging cannot fix** — the catalog maps only Strix Point/Halo, Arc (by PCI id), NVIDIA and the xe driver, so i915 iGPUs (Iris Xe/HD/UHD) report "no GPU" and every recipe is unavailable, while the one CPU music model is `experimental` and therefore invisible to Flowtunes.
- `references/porting-a-new-upstream-app.md` — load for "real omarchy has X, i want it in hurunagus": pulling an app off a newer tag, Fedora divergences (browser-brand `--app` class, 4.6-only helpers, `o.has_tag`), proving it on a symlink-mirrored payload before any build, and the `~/.local` shadow install that hands off to `/usr`.
- `references/browser-default-and-webapps.md` — **load when any Omarchy web app (Game Vibes included) says "web apps need a Chromium-based browser" or opens nothing**: the resolver chain (hyprland-mimeapps router → mimeapps.list browser → Chrome/Chromium fallback), the 4.6 rebase regression where the router leaked into `~/.config/mimeapps.list` so the answer became Fedora's firefox entry, the one-line user fix, the additive image fix + `CARRIED` entry, and why a flatpak Chromium can never be the webapp browser.
- `references/pitfalls.md` — **load before touching tests, migrations, kernels, packages or the distro token**: the long half of the pitfalls summary (items 9-15) with exact commands, measured numbers and reasoning; SKILL.md keeps the one-line rules 1-8 plus an index.
- `references/omarchy-update.sh` — custom `omarchy-update` script (the RUNNER) for Fedora/rpm-ostree (runs `ujust update` instead of the Arch pacman flow)
- `references/update-notification.md` — reworking the bar's update NOTIFICATION (the CHECKER: `omarchy-update-available` / `fedora/update-available`) for immutable bootc — staged-deployment / skopeo digest checks vs the mutable dnf check Also absorbs SKILL.md's *Omarchy updater override* section.
- `references/copr-app-publishing.md` — publishing a standalone app (the user's own repo, not the omedora fork) to its own COPR: API-v3 auth, project/SCM/package/build endpoints, the webhook, the RPM URL from repodata, the no-tag route (upload a locally built SRPM) and driving the whole API through `python-copr`, the spec's container-build verification, and the **duplicate-NVR trap** (an uploaded SRPM plus a tag build at one NVR makes dnf refuse the repo — delete the project, not the build, and prove the artifact with `dnf5 download`, not just repoquery). Opens with the **six-rung end-to-end path** for one of the user's own apps (repo → COPR → container-proven spec → unguarded image block → published-image verify → rebase and RUN it) and the live census of the four baked app COPRs. Also carries the **live-log recipe for watching a long build** (`build_chroot_proxy.get(id, chroot).result_url` + `/builder-live.log` — the uncompressed one; the `.gz` 404s until the build ends), the measured fact that a fat-LTO Rust app goes silent in the log for tens of minutes at the link (not a wedge — but it can eat COPR's **5-hour ceiling**, which the reference fixes with a `%build` thin-LTO override and the exact numbers),  and the **cancel → delete → push → resubmit** order for replacing a running build without leaving two artifacts at one NVR. Scripts: `scripts/copr-submit.py` (stdlib SCM submit, `login`+`token`, no venv needed), `scripts/copr-watch.py` (watches a build off the PUBLIC build list, no credentials), `scripts/verify-app-release.sh` (provenance → upgrade inside a container of the user's image → version asserted).
- `references/copr-stale-source-and-webhook.md` — **load when a COPR release "succeeded" but the repo still serves the OLD version, or when a push/tag built nothing**: a project with no GitHub webhook + `auto_rebuild: false` builds nothing on push, and even a hand-submitted build can come back green while producing the previous release from COPR's stale source snapshot (read the build's `builder-live.log.gz` for `git checkout` / `Downloading` — the only proof of what went in, since the API's package read hides clone_url/committish), plus the fix: re-point the SCM source (`package/edit/…/scm` with clone_url/committish/spec/rpkg/`webhook_rebuild`), rebuild, and register the webhook with the ping-200 proof (secret via `--input` file, masked in reports).
- `references/rebranding-a-forked-app.md` — **load before planning any "rebrand/app-ify this fork" task**: the read-only recon (fork-vs-upstream compare, upstream `distro/fedora/*.spec` as a spec to derive from, upstream COPR as proof the path works), the two option-killing traps (baked third-party OAuth credentials are NOT licensed for forks; never rename the app's config/data/state namespace when the user's db/keyring already live there), the token census + rename tiers, the app-naming convention (flat `Name=/Exec=/Icon=<app>.desktop`, airgraph precedent), the delivery options with their real Qt-ABI cost, the daemon/autostart/menu seams, and the Dux Labs stack anatomy (Go daemon + `go:embed` QML + dlopen'd `libdux-qt-base.so.0` Quickshell fork + `dux-repo` specs).
- `references/omedora-copr.md` — what the `agaspar/omedora-4` COPR owns (Hyprland binaries vs vendorable Omarchy configs vs droppable XR stack) and how to answer "can I remove the 3rd-party repo?" Defines the split: settings bake into `system_files/`, Hyprland binaries cannot be dropped without sourcing from a COPR you control. Also absorbs SKILL.md's *COPR ownership* and *COPR build gotchas* sections, and carries **which commit a build can actually carry** (only one that exists on the remote) plus how to read a submission and poll build state without copr-cli. Probe: `bash scripts/copr-verify-payload.sh`.
- `references/bazzite-base.md` — **load before basing any image on Bazzite, or when a build dies on `conflicts with xorg-x11-server-Xwayland` / `bluez` / `wireplumber`**: what `bazzite:latest` actually is (KDE/kinoite-derived, plasmalogin not SDDM, the ogc kernel + 28 kmod-*, its uupd update path, no `flatpak-system-install.service`), the **terra overlay trap** (terra rebuilds carry `Conflicts:` against the Fedora package they replace; the arch-qualified capability `xorg-x11-server-Xwayland(x86-64)` that `hyprland-no-session` needs exists only in Fedora's build, so Omedora cannot resolve until Xwayland is swapped back with `--allowerasing` — wireplumber/bluez are duplicates and belong in `EXCLUDED_PACKAGES` instead), the `plasma.desktop` session trap and why `gnome.desktop` is NOT one, the **`--assumeno` container pre-flight** that catches every install conflict before a ~10-minute build, the measured -77/+461 package delta vs the base, and the version-control/CI items left to the user (repo does not exist; `disk_config` kickstarts must be re-pointed; `SB_SIGNING_KEY` + `SIGNING_SECRET`; `IMAGE_NAME` lowercase).
- `references/installer-iso-variants.md` — **load before touching the installer ISO or the installer repo (`hurunagus-installer`)**: why Anaconda cannot pick a bootc image in its UI (so a variant = a boot entry), the F45 `bootc` kickstart command and the `ostreecontainer` conflict rule (per parsed document, so a separate `inst.ks=` file is fine and an `%include` is not), why BIB's `anaconda-iso` cannot complete an OFFLINE install (its base `%post --erroronfail` switch needs the network), the two places the boot menu lives (BIOS on the ISO9660, EFI inside `images/efiboot.img` — the copy firmware reads), the rootless xorriso repack recipe (`-boot_image any replay` + `-update`/`-map`/`-append_partition` + `mcopy` on the FAT), why `mkksiso` cannot add entries, the volume-id-never-hardcoded rule, the fixture-ISO/ksvalidator/shellcheck proof recipes, and the hurubase menu rows + wrapper (payload-delivered, `Menu.qml` cannot take new providers, the missing polkit agent).
- `references/boot-testing-images-headless.md` — **load before boot-testing any ISO/qcow2/raw this project builds**: the proof ladder (structure → headless menu + entry→kickstart wiring → hand the interactive install to the user), the direct `qemu-system-x86_64 -qmp` rig with its exact BIOS and OVMF-EFI flags, the driver `scripts/qemu-drive.py` (screenshot / key / chord / type / click over QMP), the two in-guest proofs worth more than a screenshot (`cat /proc/cmdline` from Anaconda's tty2 shows WHICH kickstart the chosen entry passed; `grep -i bootc /tmp/anaconda.log` shows that release's Anaconda accepted the command), and the QMP traps (absolute `screendump` paths, no `hold_time` in QEMU 11, `virtio-tablet-pci` with 0..32767 axes, a COPY of `OVMF_VARS.fd`). Also the libvirt route for the user's own test VM (`virsh screenshot` + vision, `send-key` chords, `domstats --cpu-total`, `domblkinfo`, and why a closed TCP port is not evidence of a hang).
- `references/project-map.md` — **load this first on any hurunagus/omedora task**: what omedora vs hurunagus vs hurubase mean, the disk layout of the four working checkouts, the `/usr`-is-read-only editing rule, the ssh-alias host inventory (workstation = this host, monitor layout, the remote-reboot block), the `wegweg7979/omedora-4` COPR ownership/dispatch rules, and hurubase's address-as-interface + controlling-terminal requirement.
- `references/omedora-immutable-port.md` — porting the Omedora/Omarchy command SUITE itself to immutable bootc: the `fedora-ostree` third-distro-token design, the `${VAR+x}`-vs-`:-` empty-flag trap, the ostree dev-host test trap, thematically pruning the menu when deleting commands, and the CLI metadata gate churn after deletions Also absorbs SKILL.md's *omedora fork == immutable* section.
- `references/rebase-and-first-boot-verification.md` — **load when verifying what a rebased host actually did, or before shipping a unit/script that must run at first login**: booted-vs-staged deployment reading, the skel-adoption signature of a rebase that landed without a desktop, the first-run/migration marker table (and why "the other hosts ran it fine" is usually false), the root-owned `$HOME` failure that masquerades as "migrations never ran", health signals that are noise, plus §7: user units that provision at first login (why a per-user `curl | bash` installer can never run in the build, `systemctl --global enable` verified offline in the image, the user-scope `network-online.target` no-op, and the throwaway-container recipe that runs the unit's ExecStart headless as a fresh user).
- `references/huruwave-and-cava.md` — **load before touching the user's own media player (`~/Work/huruwave`) or any audio-reactive UI**: why cava (no library, no DSP, ~90 KB, monitor source -> printed bar heights), the working config fields and frame format, the resolve-the-monitor-yourself rule (cava's default source is the MICROPHONE), app-owned config + lifecycle + mandatory synthetic fallback, the `QProcess::Crashed`-on-SIGTERM trap, and how to verify an audio-reactive feature honestly (paused-vs-playing pixel measurement as the control, a fake analyser to isolate the data path, the two colour-mask traps, and why a parallel cava probe and a stale second instance both lie).
- `references/huruwave-apple-drm.md` — **load before promising DRM playback (Apple Music full tracks) in any of the user's players, or when asked "how do I fix Widevine on my own system"**: why mpv can never use a CDM (it needs an EME/CDM *host*, so the fix is an engine swap to Chromium/QtWebEngine, not a package), where a CDM may legitimately come from (each browser's own component updater; there is no `widevine` package in Fedora or negativo17), the finder rules (`HURUWAVE_WIDEVINE` wins, highest `QVersionNumber` wins, a version dir without the module does not count), the ordering trap (`--widevine-path` must be set before `QGuiApplication`, since QtWebEngine reads it at `initialize()`), the option-OFF/spec-ON packaging split and the **+304 MiB `qt6-qtwebengine` the app's own Requires drags into every image** (the image itself needs no edit; the CDM never ships), the analyser-ownership move to QML and the one-Escape-handler rule, and the account-free verification recipe (container of the user's own image + EME probe read back through a QML property, with the no-flag run as the control, plus `dnf5 builddep --spec` and a real `rpmbuild -bb`), the **container-on-the-live-session recipe** (`--device /dev/dri`, `--shm-size=2g`, compositor + audio + CDM + profile mounts, and why a recreated container losing its `dnf install`s reads as a code regression), and the **CDP recipe for a page inside the embedded engine** (frame tree via isolated worlds, exception capture over the JS console, the `offsetParent` false negative, and the plain-Chromium A/B that clears the app), and the **measured, UNRESOLVED Apple sign-in blocker** — Apple's own auth endpoints (`auth/v1/web/accountName/validate`, `liteReplayProtection/initializeSession`) come back CORS-blocked from `music.apple.com`, Apple's JS then throws `reading 'trigger'` and the widget spins forever, and the identical pair reproduces in a fresh-scratch-profile Brave on the host, so the in-app sign-in is unproven and the brows... [truncated]
- `references/hurutube-yt-player.md` — **load before touching the user's own YouTube player (`~/Work/hurutube`) or building any other player on the mpv-over-IPC + inner-API stack**: Shorts are separable *structurally* (the WEB search reply keeps them in `shortsLockupViewModel`, measured 12 videos vs 30 Shorts on one query) so never filter by duration; the inner `browse` endpoint returns no contents to an anonymous client, so channel/playlist listings go through `yt-dlp --flat-playlist`; the pre-resolve fast path (`yt-dlp -g` → `loadfile <video> replace -1 {"audio-file": …}`) takes Enter-to-picture from ~18 s to 0.7–1.8 s, and its options object **rejects time values as numbers** with `invalid parameter` (the loadfile then silently does nothing); `--watch-later=no` is not an mpv option (mpv exits 1 with no socket, and `--really-quiet` hides it — capture the engine's stderr); SIGTERM never runs Qt destructors so the engine is orphaned holding the socket (signal handler + a startup sweep scoped to *this* socket path, never `pkill -x mpv`, because the user's own huruwave engine runs for days); the QML defects that were real (`visible:false` still occupies layout, `Shortcut.autoRepeat` defaults true, focus must move to the list after a search, a stretched Material `TextField` clips its floating label); and the verification recipe (AO=null seam, `wtype`, `hwdec-current`+`video-params`+advancing `time-pos` as the hardware proof, the app's own status line as the diagnosis). Also carries the cookie policy (anonymous first, cookies as a retry) with its correction: **signed-in cookies returning zero formats is a yt-dlp-VERSION symptom, not a cookies problem** — the n-challenge lever lives in the `cliamp-ytmusic` skill.
- `references/flea-port.md` — **load when porting, packaging or bumping Flea (the Omarchy-first file manager)**: the measured upstream anatomy (two Rust binaries + Python D-Bus helpers + a retained Quickshell QML entry + the `shelf` bar plugin; 637 crates, ONE git dep = the `gpui-omarchy` fork pinned by rev), the Fedora/omedora mapping table (`omarchy` is Provided by omedora, rust 1.100 in F45, `bsdtar` is a SEPARATE package from libarchive here, no `gvfs-dnssd`), the one code-level Arch assumption (`pacman -Qi/-Qqo` in `src/update.rs` + `crates/flea-gui/.../provenance.rs` feeding Settings→About, deferred on purpose), the delivery shape (flea-rpm repo + COPR `enable_net` + unguarded image bake, no rebrand), the phase plan incl. why the package must never set itself as the desktop default, and the **thin-LTO `%build` divergence that keeps its COPR build inside the ceiling** — do not "restore" upstream's fat-LTO profile.
- `references/justfile-recipes.md` — key Just build recipes
- `references/installer-iso-variant-selection.md` — **load before promising a "choose which distro at install time" installer, or changing how `disk_config/*.toml` boot/ISO behaviour works**: Anaconda has no UI for the bootc image (kickstart only), what BIB's `anaconda-iso` actually generates (ONE boot entry, `/osbuild.ks` at the ISO root, payload at `/container`, boot config in TWO places incl. a FAT `efiboot.img`), how to read all of it out of `output/manifest-iso.json` without building, the F45 `bootc` kickstart command and its conflict with BIB's auto-added `ostreecontainer`, mkksiso's add-a-file-but-not-an-entry limit, image-builder `generic-iso`'s native `iso.yaml` menu, the anonymous-pull probe for the variant images, the priced option table (repacked menu / per-variant ISOs / live picker / first-boot rebase), and the repo traps (Justfile legacy `iso` vs CI `anaconda-iso`; Network module off while `%post` switches to the registry).
- `references/byte-identity-audit.md` — **load before touching an upstream-owned omedora file, or when asking "is the port still additive-only?"**: the audit SKIPS with an `ok` when the pin tag is absent (the tag lives in the PARENT repo, so a normal clone AND the L1 CI job both skip it — a green run proves nothing), the read-only `git fetch --depth=1` that makes it real, why `OMEDORA_BASE_TAG=HEAD` is the fast loop and what it cannot tell you (it diffs your change against your own last commit), the measured state (128 files with undocumented deletions: 118 pruned command families + 10 edited in place), and the ALLOW-vs-CARRIED authoring rules with the exact-line and quoting traps. Also covers retiring an upstream FILE as a documented divergence.
- `references/gtk-dark-theming-fedora.md` — **load when the user reports light dialog boxes / light GTK apps on a hurunagus box**: omedora's `omarchy-theme-set-gnome` sets dconf `gtk-theme=Adwaita-dark`, which GTK 3.24 cannot resolve as a theme name (it derives `Adwaita-dark-dark` and silently falls back to LIGHT Adwaita) while GTK4/libadwaita stays dark; dconf's key overrides the `gtk-3.0/settings.ini` value, reading `gtk-theme-name` off `Gtk.Settings` proves nothing, and the same name leaks into Flatpaks via xdg-desktop-portal-gtk and into Qt via `QT_QPA_PLATFORMTHEME=gtk3`. Carries the offscreen-pixel verification probe, the `theme-set.d` hook that re-asserts `Adwaita` + `prefer-dark` after every theme switch (theme hooks run AFTER `omarchy-theme-set-gnome`), and the repo-side fix for a future image build. Also **cause #2, the flatpak-only variant**: when EVERY SANDBOXED app is light while native GTK apps are dark, the image simply has no Settings portal (lean lacked `xdg-desktop-portal-gtk`, so `org.freedesktop.portal.Settings` is UnknownMethod and libadwaita/Electron apps never learn `color-scheme`) — one 469 KiB package, with the gdbus one-liner that tells the two causes apart.
- `references/agents-skills-shipping.md` — **load before editing anything under an omedora checkout's `default/agents/skills/`**: those files ship via the `omedora-settings` RPM and `omarchy-provision-user` symlinks them into six agent skill dirs on every hurunagus host, so the skill text is what agents actually follow; the byte-identity additive-only rule for upstream files (and how to generate the `ALLOW` blob from `git diff` when the pin tag is absent and the audit self-skips), why a wrong upstream line must be replaced in place rather than corrected in an appended section, the three per-distro commands an Arch-only skill always gets wrong, and the static L1 gate + explicit CI step pattern that stops a rebase from reverting it.
- `references/github-actions.md` — GitHub Actions CI/CD workflow patterns: the image repos' two-workflow split, plus CI for a repo that is NOT an image build (lint + test jobs, action SHA pinning, running shellcheck locally before CI sees it) Also absorbs SKILL.md's *GitHub Actions patterns* section.
- `references/kernel-swap-and-omarchy-kernel.md` — swapping a custom kernel into an atomic image (the proven silverblue custom-kernel module mechanics to port into build.sh) + building the Omarchy `linux-omarchy` kernel for Fedora (Arch-only source, no existing Fedora RPM, COPR spec/plan) + **the keep-or-drop decision, measured: what stock Fedora's kernel already sets (HZ 1000, sched_ext, BFQ, no BORE), `preempt=full` as a BOOT ARG delivered via `/usr/lib/bootc/kargs.d/*.toml` rather than a fork, why x86_64-v3 on the kernel is noise, the real price of forking Fedora's spec (you become the kernel distributor), and the one `dracut -f` that must stay when the swap goes or the plymouth splash regresses** + where the user's repos live on disk.
- `references/secure-boot-signing.md` — **load before signing a custom kernel, promising Secure Boot support, or verifying a signed kernel**: what the chain actually requires on this image family (measured: shim is MS-signed and embeds `fedoraca`, Fedora's grub is dual-signed incl. a `fedoraca` signature, grub carries the `shim_lock` verifier, the CachyOS vmlinuz had no signature table, modules are already signed by the kernel's build-time key), the own-key + committed-cert + enroll-helper design, the traps (a build secret is invisible to the layer cache so signing needs its own layer; secrets vs build args; `podman run --secret` syntax differs from build's; SELinux blocks `$HOME` bind mounts), the per-machine MOK enrollment order, **the VM firmware pairing rules (plain OVMF has no SB support at all, so `mokutil` answers "This system does not support Secure Boot" — a firmware fact, never a helper bug; a secboot CODE paired with a keyless varstore hangs the kernel handoff; `virsh define` does not touch a RUNNING domain)**, and the OVMF mini-rig that proves accept/refuse without hardware. Probes: `scripts/sb-rig-mk-esp.sh`, `scripts/sb-rig-run-vm.sh`.
- `references/user-config-delta-capture.md` — capturing the user's OWN look-and-feel/shell changes off a live box into a reapplyable image payload: baselines to diff against, the classification traps (upstream version drift, theme-generated files in `~/.config`, "absent from `/etc/skel`" ≠ "not a setting"), the agreed delivery shape, and **keeping the payload current across upstream major bumps** (migrations rewrite only the `$HOME` copy; replay only ever writes and never deletes). Probe: `scripts/config-delta.py`. Also absorbs SKILL.md's *Harvesting the user's own config onto the image* and *Hurunagus look-and-feel payload* sections.
- `references/virtualization-host.md` — **load before promising a VM a LAN IP, when asked "is the RPM better than the flatpak?", or before proving an Arch/Omarchy-only app in a throwaway VM (that file carries the Omarchy VM-image route: preinstalled qcow2, no ISO install, rootless, SSH handed in through the firmware tables)**: the ordered diagnosis (host on Wi-Fi explains almost all of it — three-address framing means no bridge and no macvtap, ever; then session-mode libvirt being rootless), the macvtap recipe with its host↔guest caveat, the measured flatpak-QEMU facts (KVM + host-passthrough inside the sandbox, `/dev/vhost-net` usable, SLIRP cannot take `vhost=on`, extension AppStream version disagrees with the binary), which F45 package ships which modular daemon socket (`rpm2cpio` is the only reliable way to read them), why the default NAT network must be baked from `default.xml` + the autostart symlink, the gid and marker-guard traps in `add-default-user-groups.sh`, the measured 266-vs-276 MiB bake sizes, and the post-deploy checks that prove it.
- `references/btrfs-maintenance.md` — scheduled btrfs maintenance IN the image: why `btrfsmaintenance`'s stock defaults silently no-op on a composefs root, the `/etc/default/` override seam, how the job timers' schedules get generated (and how to switch a job off), and the post-deploy checks. Never ship the package without the override file.
- `references/build-times-and-layer-cache.md` — where a 20-30 minute image build's minutes actually go (the per-step timing command, ublue vs bluebuild anatomy), why `just ostree-rechunk` is ~10 minutes of optional work, the volatility-staged Containerfile + phased `build.sh` pattern with per-stage ARG cache-busts, the CI-cache caveat, and the checks that prove a restructure without a full build. Also absorbs SKILL.md's *Build time: measure, then stage the layers* section.
- `references/omedora-4.6-port.md` — **load when porting or publishing the omedora 4.6 line, or when a 4.6 default silently dropped behaviour one of the image's apps relied on**: COPR submission being commit-diff driven (a force-push submits almost nothing), the dependency-wave build order, the `Source1`-must-be-a-URL and duplicate-path spec traps, the `OMARCHY_DISTRO=arch` pins for the suite on an ostree host, the fork-identity grep, and the additive per-app restore (`default/hypr/apps/<app>.lua` + one module line, no spec edit) with the previous-deployment diff that names what upstream changed.
- `references/omedora-upstream-sync.md` — keeping the fork current: the read-only survey procedure, the measurement traps (a display-captured `git diff --name-only` listing TRUNCATES and silently undercounts — the both-sides figure is 828, not 357; never fan parallel git calls at one clone, they race on `index.lock`), the merge-vs-re-port decision rule with the measured 4.5 numbers (179 conflicts / 2-of-9 clean cherry-picks), the per-phase re-port procedure, per-file porting rules, the **dispatch sweep** (every `case … fedora)` arm that falls through to pacman, every `== "fedora"` check that silently skips Fedora-isms, with route-vs-refuse verdicts), the resume point of the `omedora-4.5` branch, and the side-branch push check (which workflows fire on a branch that is not `omedora-4`, and which of them have live side effects). Probes: `scripts/upstream-delta-report.py`, `scripts/distro-dispatch-sweep.py`.
- `references/hurubase.md` — the `hurubase` cross-DE/DM rebase helper as a shipped tool: the interactive checklist, `/var/lib/hurubase/state`, the prompt / `HURUBASE_ANSWERS` mechanics, and the mock+real test seam.
- `references/rclone-cloud-mounts.md` — cloud drives in Nautilus: why GNOME Online Accounts can no longer do Google Drive (no `gvfsd-google`, no `libgdata` in F45) and never could do iCloud, the plain-Fedora `rclone` package + image block, the extract-the-RPM-and-run-it proof (remote + `Type=notify` mount verified before any image build), the verified systemd user units and `gtk-3.0/bookmarks` sidebar pin, the shared-Google-client_id retirement and the iCloud trust-token login, and how to diagnose a past "rclone didn't work" attempt from shell history. Load this when the user asks to mount cloud storage on the desktop.
- `references/icloud-suite-port.md` — porting **icloud-for-omarchy** (the Rust/GTK4/Qt6 iCloud suite: Drive sync, Photos app, shared sign-in) to Fedora: why it beats the rclone mounts it sits beside, the phase-0 container compile proof and the crate-name trap, the Arch→Fedora dependency adaptations (`org.freedesktop.secrets` → `gnome-keyring`; system SQLite, not the bundled amalgamation), the measured no-op of `%global debug_package %{nil}` on Rust, the four-package spec layout, the `dnf5 builddep` verification recipe, and the COPR settings incl. `enable_net: true`. Load this when touching the iCloud suite, its packaging repo or its COPR.
- `references/zig-app-packaging.md` — **load before porting/packaging any Zig app** (hyprglaze and friends): the verified Fedora 45 container build recipe, the `zig 0.16-vs-0.17` toolchain gap that forces shipping the compiler, the devel-package equivalences (`libglvnd-devel` also covers EGL+GLESv2, no `mesa-libGLES-devel` in F45, `stb-devel` path, `hyprland-bin` vs the nonexistent `hyprland` package), `%{_userunitdir}` for user units, and the Lua-watcher / omarchy.background-layer integration checks. Also carries the app's **enable/disable contract** (the injected Lua watcher is dropped only by a config reload, and the wallpaper revert is pixel-exact because the daemon draws *over* Omarchy's own background surface) and its **settings surface** — one optional TOML that hot-reloads, whose `effect`/`music` keys have no upstream writer. Load it before building anything that toggles or configures such an app. Probe: `scripts/hyprland-ipc-events.py`.
- `references/huru-calendar.md` — the user's iCloud calendar stack (`~/huru-calendar`, fork of Dux Calendar) as **headless Go daemon + Omarchy bar widget**, not a repackaged app: why the engine is reused and the UI replaced, the verified IPC/JSON surface (incl. `subscribe` topics and `tasks.*` for iCloud Reminders), the rebrand conventions that must NOT change (`dankcal` namespace, `DANKCAL_*`, module path), the OAuth-credentials licence trap that forces blanking them, the word-boundary rewrite rule for `dcal` → `hcal`, the podman verification recipe, and the remaining spec/COPR/plugin/image phases.
- `references/cloud-storage-mounts.md` — **load before promising a cloud drive in the file manager** ("can I mount Google Drive / iCloud in Nautilus?"): the probe that shows which cloud backends this gvfs/GOA build actually ships (Google Drive is NOT one of them — no `gvfsd-google`, no `libgdata` in any repo; iCloud never had a provider and has no file-level WebDAV), rclone as the delivery route (Fedora-repo package, backends verified by extracting the RPM, `drive` + `iclouddrive` confirmed present), the per-user systemd-unit + Nautilus-bookmark shape, the hard secrets rule for `rclone.conf`, the failure modes visible in the user's own shell history, and the `git log -S` false positive that hides where a removed package really lived.
- `references/agent-skill-payload.md` — **load before editing any doc or agent skill the image delivers** (`/usr/share/omarchy/default/agents/skills/*`): the provenance chain (omedora `default/agents/skills/<name>/` → the `omedora-settings` RPM → `omarchy-provision-user` symlinks into ~/.agents, ~/.claude, ~/.codex, ~/.pi/agent, ~/.gemini/config and ~/.hermes/skills, so this agent's own `omarchy` skill IS the installed copy), the single edit location, the two constraints that shape the edit (the same RPM also serves mutable Fedora hosts, so write an `omarchy-distro` delta; byte-identity is additive-only with per-file ALLOW entries), the live route probes that beat reading the fork's intent (`OMARCHY_PKG_DRY_RUN=1 omarchy-pkg-add <pkg>`, `omarchy commands --json`, `omarchy-distro`, `rpm -q`), the claim classes the fork's shipped skill gets wrong on the immutable base, and the COPR-gated delivery cost.
- `references/arch-only-app-portability.md` — **load before answering "how hard is this port?" for an Arch/Omarchy-only app** (OmaTools-style: a `.pkg.tar.zst`, a PKGBUILD, no Fedora packaging upstream): the five-step read-only triage (distro coupling lives in the BUILD GLUE, not the source — measured 4 `pacman` sites; price every dep with one `dnf5 repoquery` loop against the repos this host already has, with the F45 name mappings nobody should re-derive; the CARRIED-libraries licence rule that decides COPR-vs-own-repo for a bundled FFmpeg; verifying the desktop-integration seam (the Omarchy bar plugin's `shell.json`/`plugins/` path) on the user's real desktop; and the ambient requirements — PKGBUILD-derived version, unconditional Intel+AMD driver deps, unsigned package, no upstream spec).
- `references/package-trimming.md` — **load before dropping anything from the bake set**, and for any "what does this box actually use / why is it so big" inventory: the seam decision (`EXCLUDED_PACKAGES` vs a `fedora.toml` `skip` entry, and why the wrong one aborts the migration queue), verifying against the RESOLVER output instead of the list text, keeping the vendored `build_files/fedora.toml` byte-identical, gating the menu row and appending into the SAME byte-identity ALLOW blob, size / `--whatrecommends` evidence for candidates, the `install_weak_deps=False` hammer with its `iw` and `glibc-langpack-en` caveats, what a trim does NOT do (no live uninstall), and the keep-list (`herdr`, fcitx5 core, podman). Also carries the **lean-line pricing ladder** — `fedora-bootc:45` (542 pkgs) vs `base-main` (1,376) vs the built flagship (2,253 / 8.73 GB), the block-by-block container measurement recipe, per-app deltas, and `omedora`'s hard `Requires` floor.
- `references/lean-line.md` — **load for the `:lean` bootc-base image (or any "fedora + hyprland from scratch" ask)**: where the files live, the built numbers (1,447 pkgs / 5.79 GB vs 2,253 / 8.73 GB), what the bare base does NOT carry (name these explicitly), the three orphan-removal traps, the BIB `--rootfs`/config gotchas, and the session test that a container pass cannot replace. Working disk config: `templates/bib-smoke-config.toml`. Also carries the two checks that close every image change — reading a staged rebase's `upgraded/downgraded` diff (lagging-mirror artefact vs a real regression) and proving a package or payload file is inside the PUBLISHED image with `podman run --rm --entrypoint` on a delta pull.
- `references/fleet-hardware-and-codecs.md` — **load before cutting firmware, promising hardware decode, answering "does X work on that box", or explaining "a recent upgrade improved/broke video decode or GPU+CPU usage"** (its closing section is the deployment-diff attribution procedure: ostree checksums not container digests, per-boot kernel mapping, why `rpm -qa --last` times prove nothing, why a whole-system symptom is the compositor/backend and never mesa on an Intel box, and the live `hyprctl` + log probes): the per-box census (CPU / GPU PCI id / VA driver / radios, incl. the Haswell pair and the mini's Realtek dongle), the read-don't-infer commands (`vainfo`, `ethtool -i`, `dnf5 repoquery --whatprovides '*/i965_drv_video.so'`), the two Intel VA generations with their REAL package names (`intel-vaapi-driver`, not the retired `libva-intel-driver`; `igt-gpu-tools` is what ships `intel_gpu_top`), the 11 decode profiles a Haswell actually exposes and the codecs it cannot do, and which firmware the bootc base carries vs which arrives only as a weak dep.
- `references/pushing-a-work-branch.md` — **load before committing or pushing in any of the user's checkouts, or when saying what a push triggered**: per-repo git identity, remote-is-mine and local-only-vs-publish decisions, one workflow per push to `main`, force-push/squash etiquette and how to report a run id.
- `references/adding-a-package.md` — **load when the task is "add X to the image", when pricing that change, or when deciding whether a `|| true` is sanctioned**: the never-layer rule in full, what genuinely needs no image (flatpaks, `~/.local/bin`, `/etc` drop-ins, per-user installers as first-login units), `build.sh` vs `fedora.toml` vs COPR, the item-by-item plan the user expects, and the sanctioned tolerances (cliamp, `install-system-flatpaks.sh`, `enable_unit`).
- `references/driving-the-live-desktop.md` — **load before launching, screenshotting or proving any GUI app on these boxes, locally or over ssh**: the env the compositor exports, reading it off `/run/user/<uid>/` on a fleet box, `systemd-run --user` for a real session bus + audio, `hyprctl -j clients` as the window proof, and the rules that keep the user's live desktop untouched.


## The user's repos

| Repo | Purpose |
|------|---------|
| hurunagus-silverblue | Fedora Silverblue + Niri + DMS (BlueBuild template). **Carries the reusable kernel-swap module** (`modules/custom-kernel/`) — the proven pattern for swapping kernels into an atomic image. |
| hurunagus-ublue | Fedora U_blue + Niri + DMS (ublue-os/image-template) |
| hurunagus-hyprland | THE active Hyprland + Omarchy bootc image. TWO clones exist on disk: the working copy is `~/hurunagus-hyprland` (remote `github.com/wegweg7979/hurunagus-hyprland.git`); `~/Documents/GitHub/hurunagus-hyprland` is an OLDER clone of remote `hurunagus-hyprland2.git` with a dirty tree — do not edit it by accident. Confirm with `git -C <dir> remote -v` and let the user name the folder before starting; API/URL queries against `...hurunagus-hyprland2` return empty. Fastest confirmation of all: match `git -C <dir> log -1 --format=%h` against the running host's booted deployment tag (`rpm-ostree status` reports `latest.<date>-<sha>`) — the checkout whose HEAD sha equals that tag built this box. This repo intentionally has NO agent-instructions file (the original scaffolding note was deleted as out of date): conventions live in THIS skill, not in the repo. |
| hurunagus-hyprland-dms | Hyprland + DMS + Lua dynamic modules |
| hurunagus-umbriel | Hyprland variant (Just-based) |
| hurunagus-dank | Shell scripts repo |
| hurunagus-installer | **The installer ISO for the whole family** (new, 2026-11): one anaconda-iso whose boot menu installs any variant in `variants.conf` — `offline` one embeds the image, `pull` ones install from ghcr with the `bootc` kickstart command. Live at `github.com/wegweg7979/hurunagus-installer` (`main`; the local checkout `~/hurunagus-installer` tracks it). Supersedes the per-variant ISO jobs (flagship `build-disk.yml`'s `anaconda-iso` matrix entry, `hurunagus-ublue`'s ISO job, `hurunagus-silverblue`'s broken `build-iso.yaml` — it mounts a `config.toml` that is not in the repo) once an ISO has been boot-tested. See `references/installer-iso-variants.md`. |
| omarchybazzite | The Bazzite-based clone of hurunagus-hyprland: same payload, `FROM ghcr.io/ublue-os/bazzite:latest` instead of `base-main`. Local checkout `~/OmarchyBazzite`; pushed to github.com/wegweg7979/omarchybazzite with both CI secrets set from local key material (see `references/bazzite-base.md`). |

## Build infrastructure: ublue vs bluebuild

### ublue-os/image-template

- **Structure:** `Containerfile` + `Justfile` + `image-template.env`
- **Containerfile:** Uses multi-stage build with `FROM scratch AS ctx` to mount `build_files/` and `system_files/` into the image context. Runs `build.sh` as the main build script.
- **Justfile:** Contains recipes for building images, disk images, ISOs, and VMs. Key recipes:
  - `build` - builds the container image with proper OCI labels
  - `build-qcow2` / `build-raw` / `build-iso` - builds disk images via bootc-image-builder
  - `rebuild-qcow2` / `rebuild-raw` / `rebuild-iso` - rebuilds disk images
  - `run-vm-qcow2` / `run-vm-raw` / `run-vm-iso` - runs VMs in podman
  - `ostree-rechunk` / `rechunk` - creates smaller delta updates
  - `tag-images` - tags the image with multiple tags
  - `lint` / `format` - shellcheck and shfmt for bash scripts
- **image-template.env:** Defines environment variables used by the Justfile:
  - `IMAGE_NAME`, `REPO_ORGANIZATION`, `IMAGE_DESC`, `IMAGE_KEYWORDS`, `IMAGE_LOGO_URL`, `DEFAULT_TAG`, `BIB_IMAGE`
- **disk_config/:** Contains TOML configs for bootc-image-builder:
  - `disk.toml` - for qcow2/raw disk images
  - `iso-gnome.toml` - for ISO builds
  - `iso-kde.toml` - for KDE ISOs
- **Build process:**
  1. `just build` - podman builds the container image from Containerfile
  2. `just _build-bib` - podman runs bootc-image-builder with the image and disk config
  3. Output goes to `output/` directory

### blue-build/template

- **Structure:** `recipe.yml` + `modules/` + `files/` + `recipes/`
- **recipe.yml:** YAML-based build definition:
  - `base-image: ghcr.io/ublue-os/silverblue-main` - the base image
  - `image-version` - Fedora version (e.g., 44)
  - `modules:` - ordered modules that modify the image:
    - `type: fonts` - installs custom fonts (google-fonts, etc.)
    - `type: gnome-extensions` - installs GNOME extensions
    - `type: files` - copies files into the image root
    - `type: dnf` - installs RPM packages from repos/coprs
    - `type: gschema-overrides` - applies GSettings overrides
    - `type: default-flatpaks` - installs Flatpak packages (system and user)
    - `type: signing` - sets up signature policies for signed images
    - `type: script` - runs custom scripts during build
    - `type: os-release` - customizes /usr/lib/os-release
- **modules/:** Directory for custom modules (empty by default, uses built-in modules)
- **files/:** Contains files to copy into the image:
  - `files/system/etc/` - system config files
  - `files/system/usr/` - system files
- **recipes/:** Contains recipe.yml template
- **Rebase commands:**
  ```bash
  rpm-ostree rebase ostree-unverified-registry:ghcr.io/blue-build/template:latest
  systemctl reboot
  rpm-ostree rebase ostree-image-signed:docker://ghcr.io/blue-build/template:latest
  systemctl reboot
  ```

## Build time: measure, then stage the layers

→ Moved to `references/build-times-and-layer-cache.md` — where the 20-30 min build actually goes, the volatility-staged Containerfile + phased `build.sh` pattern, and the checks that prove a restructure without a full build. Load that file when working on this.

## bootc-image-builder (BIB)

- **What it does:** Converts a container image into a bootable disk image (qcow2, raw, iso, vmdk)
- **Usage in user repos:**
  - `just _build-bib <target_image> <tag> <type> <config>`
  - Runs as `podman run --rm --privileged --net=host` with:
    - Config mounted as `/config.toml`
    - Output mounted as `/output`
    - Host storage mounted: `-v /var/lib/containers/storage:/var/lib/containers/storage`
  - Args: `--type <type> --use-librepo=True --rootfs=btrfs`
- **disk_config/ files:**
  - `disk.toml` - qcow2/raw disk image config (mountpoint, minsize, kickstart)
  - `iso-gnome.toml` - ISO config
  - `iso-kde.toml` - KDE ISO config
- **Rebuilding:** Use `just rebuild-qcow2` etc. which combines `build` and `_build-bib`

**The variant-choosing installer EXISTS (one ISO, one boot-menu entry per variant, repo `hurunagus-installer`) — and CI and the Justfile still build different ISO types.** Anaconda has no UI for the bootc image, so "pick which hurunagus image to install" is always a boot entry, and BIB's `anaconda-iso` emits exactly one (`/osbuild.ks` on the ISO root, payload at `/container`); the extra entries are written in by a repack. Two rules that already shipped as defects once, so assert them: **menu text is built in ONE place** (a label in `variants.conf` is the NAME — `Install ` is added by the generator, never written twice, or both GRUB menus read `Install Install …`), and **the `offline` variant must own the FIRST entry** because GRUB boots the first entry when its timeout expires (insert the `pull` entries *after* BIB's own entry, or a network-requiring variant becomes the default of the ISO whose whole point is an offline payload). The Justfile's `build-iso`/`rebuild-iso`/`run-vm-iso`/`build-server-iso` still pass the legacy `iso` type while CI builds `anaconda-iso`. **Two ISO shapes come out of one BIB build, and size decides where each can live:** the full offline ISO (~7 GiB, embedded payload) is a CI artifact, while `--strip-payload` / `just net-iso` deletes the payload so it drops to ~1.15 GiB — the only shape a GitHub Release can carry (2 GiB per-file cap; even a `fedora-bootc` payload would land at ~2.15 GiB and still not fit). The network ISO needs the network at install time for every variant, and CI gates it at 1.5 GiB. Machinery: `references/installer-iso-variants.md`; feasibility/pricing: `references/installer-iso-variant-selection.md`; boot-testing: `references/boot-testing-images-headless.md`.

**Prove a built installer in this order, and hand over at the third rung.** Structure read out of the ISO file itself (`xorriso -indev … -report_el_torito`, the two GRUB configs, the FAT copy inside `images/efiboot.img`, `checkisomd5`) → the menu and the entry→kickstart wiring on real firmware, headless → **the interactive install, which belongs to the user** via `just run-vm` (VNC in a browser: pick the disk, Done, Begin Installation, three clicks) instead of a blind coordinate hunt that costs a screenshot plus a vision round-trip per click and can quit the installer on a mis-click. Report which rungs you proved and that the install itself is theirs.

## rpm-ostree and atomic updates

- **Concept:** Fedora atomic desktops use rpm-ostree for immutable OS updates
- **Rebase workflow:**
  1. `rpm-ostree rebase ostree-unverified-registry:<image>:<tag>` - rebase to unsigned image
  2. `systemctl reboot` - complete the rebase
  3. `rpm-ostree rebase ostree-image-signed:docker://<image>:<tag>` - switch to signed image
  4. `systemctl reboot` - complete installation
- **Chunking:** Use `rpm-ostree compose build-chunked-oci` for smaller delta updates (replaces `rechunk` in the Justfile)
- **Key packages:**
  - `rpm-ostree`, `bootc`, `fedora-bootc` (base image)
  - `osbuild`, `osbuild-contrib` (for ISO generation)

## Just build automation

- **Key recipes to know:**
  - `build` - build container image
  - `build-qcow2`, `build-raw`, `build-iso` - build disk images
  - `rebuild-qcow2`, `rebuild-raw`, `rebuild-iso` - rebuild disk images
  - `run-vm-qcow2`, `run-vm-raw`, `run-vm-iso` - run VMs
  - `ostree-rechunk`, `rechunk` - create smaller delta updates
  - `tag-images <target> <tag> <tags>` - create multiple tags
  - `generate-default-tag`, `generate-build-tags` - generate tags
  - `check` / `fix` - syntax check/fix Justfiles
  - `clean` - clean build artifacts
- **GitHub Actions CI/CD:**
  - `build.yml`: Builds container image on push/PR/schedule (cron: 00 06 * * 2 = Tuesday 06:00 UTC)
  - `build-disk.yml`: Builds disk images on PR with disk_config changes, or manual dispatch
  - `just` installation: `extractions/setup-just@53165ef7e734c5c07cb06b3c8e7b647c5aa16db3` (v4.0.0)
  - Image pushed to: `ghcr.io/<owner>/<repo>:<tag>`
  - Optional: chunkah rechunking for smaller deltas

## Containerfile build quirks (ublue base)

**`FROM scratch AS ctx` has no `/bin/sh`.** The ctx stage is a `scratch` image, which contains no shell at all. Any `RUN` in the ctx stage fails with `error: executable file not found` or `Permission denied`. **Fix:** do not run scripts in the ctx stage — copy files only, and do any permissions or transformations in the main image stage instead.

**`COPY build_files /` copies the CONTENTS of `build_files` to the image root**, not the directory itself. So `build.sh` (inside `build_files/`) ends up at `/build.sh` in the ctx stage, not `/build_files/build.sh`. The main-stage RUN command references `/ctx/build.sh` (which resolves to the root of the ctx stage). **Gotcha:** do not be tempted to reference `/ctx/build_files/build.sh` — that path does not exist.

**`--mount=type=bind,from=ctx,source=/,target=/ctx` does NOT work in this Podman version.** The `type=bind` form silently fails. **Use** `--mount=from=ctx,source=/,target=/ctx` (without `type=bind`).

**The ublue base image ships `/usr/local` as a symlink to `/var/usrlocal`.** `/usr/local/bin` is NOT a real directory. A command like `mkdir -p /usr/local/bin` fails with `cannot create directory '/usr/local': File exists`. **Fix:** create `/var/usrlocal/bin` directly (the real target of the symlink), or use the full real path `/var/usrlocal/bin/<script>` in `install` commands.

## Hyprland configuration (see also: hyprland-config skill)

The user has two main patterns:

### Pattern 1: Lua-based Hyprland config (dms)

- Uses `hl.config({})`, `hl.monitor({})`, `hl.bind()`, `hl.env()`, etc.
- Files: `hyprland.lua`, `monitors.lua`, `bindings.lua`, `input.lua`, `looknfeel.lua`, `autostart.lua`
- Lua API:
  - `hl.config({ general = { gaps_in = 5, gaps_out = 20, border_size = 2, layout = "dwindle" } })`
  - `hl.monitor({ output = "HDMI-A-1", mode = "preferred", position = "1920x0", scale = "auto" })`
  - `hl.bind("SUPER + Q", hl.dsp.exec_cmd("kitty"))`
  - `hl.env("XCURSOR_SIZE", "24")`
  - `hl.gesture({ fingers = 3, direction = "horizontal", action = "workspace" })`
  - `hl.window_rule({ name = "no-gaps", match = { float = false, workspace = "w[tv1]" }, border_size = 0 })`
  - `hl.workspace_rule({ workspace = "w[tv1]", gaps_out = 0, gaps_in = 0 })`
- Layouts: `dwindle` (default), `master`, `scrolling`

### Pattern 2: Omarchy dotfiles (hyprland2)

- Uses `dofile(...bootstrap.lua)` and `require(...)` for config modules
- Omarchy provides `o.bind()`, `o.launch_on_start()`, `o.window()` helpers
- Uses dynamic module system with `hl.lua` config

## GSchema overrides

- Location: `gschema-overrides/zz0-<name>.gschema.override`
- Format: GNOME GSettings schema overrides
- Examples from user repos:
  ```ini
  [org.gnome.desktop.interface]
  accent-color='purple'
  color-scheme='prefer-dark'
  [org.gnome.desktop.wm.preferences]
  button-layout=':minimize,maximize,close'
  [org.gnome.desktop.background]
  picture-uri='file:///usr/share/backgrounds/hurunagus/leaf.jpg'
  [org.gnome.shell]
  enabled-extensions=['<email>', 'blur-my-shell@aunetx']
  ```

## System files and first-boot services

- **system_files/**: Copied to `/` during build via `cp -avf /ctx/system_files/. /`
- **add-default-user-groups.service**: Enables default user groups
- **flatpak-system-install.service**: Installs system Flatpaks from `system-flatpaks.list`
- **SDDM theming:**
  - Custom SDDM theme in `/usr/share/sddm/themes/omarchy`
  - Mirrored to `/usr/share/omarchy/default/sddm/omarchy` for `omarchy-refresh-sddm`
  - Custom greeter: `dms-greeter` from COPR
- **Wayland sessions:**
  - Remove base-image session entries: `omedora.desktop`, `hyprland.desktop`, `hyprland-uwsm.desktop`
  - Enable SDDM: `systemctl enable sddm.service`

## build.sh patterns

- Install build tooling: `dnf5 install -y dnf5-plugins python3`
- Enable COPR repos: `dnf5 -y copr enable <owner>/<repo>`
- Install packages: `dnf5 -y install <packages>`
- Disable COPR after install: `dnf5 -y copr disable <owner>/<repo>`

### Shipping a system-wide yt-dlp plugin (PO token provider)

yt-dlp does **not** search `/usr/share` for plugins, so a plugin installed there is
on disk and never loaded. What works, and is what the image now does for
`bgutil-ytdlp-pot-provider` (the BotGuard PO-token minter):

- binary to `/usr/bin/bgutil-pot` (Rust port, `jim60105/bgutil-ytdlp-pot-provider-rs`,
  pinned v0.8.1 + sha256; glibc + openssl only, so no extra package **except**
  `openssl3-libs`: Fedora 45 ships OpenSSL 4 (`libssl.so.4`) and keeps the v3 sonames
  in that separate compat package, which nothing else in the image pulls in. Its
  `NEEDED` entries are `libssl.so.3` + `libcrypto.so.3`, so without `dnf5 install -y
  openssl3-libs` the binary cannot start at all — two image builds died on exactly
  that, and a `host` that runs it proves nothing (a local RPM had pulled the compat
  package in there). Install it inside the block, after the package transaction,
  before the `--version` smoke check — and keep that check: it is what turned a
  broken binary into a named failure instead of a broken unit at runtime),
- plugin zip extracted to `/usr/share/yt-dlp/plugins/bgutil-ytdlp-pot-provider/`,
- **one line in `/etc/yt-dlp.conf`: `--plugin-dirs /usr/share/yt-dlp/plugins`**, which
  every yt-dlp on the box reads — the RPM's and a standalone `~/.local/bin` build
  alike (verified in a `fedora:45` container: `System config "/etc/yt-dlp.conf"`
  lists it, then `PO Token Providers: bgutil:http-0.8.1 (external)` and the server
  mints a token),
- `bgutil-pot.service` as a **user** unit, enabled by a symlink in
  `system_files/etc/systemd/user/graphical-session.target.wants/` (the `hcal.service`
  pattern), bound to `127.0.0.1:4416` — the minter is unauthenticated by design and
  must never be LAN-reachable.

**A downloaded binary goes AFTER the base package transaction, and is smoke-run
inside the build.** Measured the hard way: with this block above the package list the
build died `exit 127` at `/usr/bin/bgutil-pot --version` with
`error while loading shared libraries: libssl.so.3: cannot open shared object file` —
the base image before the transaction provides nothing that links openssl, so a
release binary compiled against it cannot even start. Placement rule: fetch →
sha256-verify → `install -Dm0755` → run the binary's own `--version` happens after
`dnf5 install -y "${EPHEMERAL_COPR_PACKAGES[@]}"`, never beside the early `curl`
block. Keep the `--version` check: it is what turns a binary that would ship broken
into a red build instead of a silent runtime failure on every host. Two smaller
rules from the same block: pin the asset by hash (`echo '<sha256>  /tmp/x' |
sha256sum -c -`) instead of trusting the URL, and unpack zips with
`python3 -c 'import zipfile…'` rather than assuming `unzip` exists in the base.

A token does not beat an IP-level bot check (measured: 7/8 videos either way; a real
cookie session moved the same videos 403 → 206). Ship it as insurance, never as a
substitute for the session, and never expect a plugin in `/usr/share` to load by
itself.

**Prove such a config line without touching `/etc` and without a container:**
`yt-dlp --config-locations <that same file> -v --simulate <url>` prints
`Plugin directories: …` and then `PO Token Providers: bgutil:http-… (external)`, which
is the same evidence the throwaway `fedora:45` container gives (`System config
"/etc/yt-dlp.conf"`). Writing `/etc/yt-dlp.conf` on a bootc host is a real host change
— it belongs to the image, not to a probe.

**After the user rebases, prove the shipped USER unit is RUNNING, not just present.**
Presence (a file in `/usr/lib/systemd/user/` plus a symlink in
`/etc/systemd/user/graphical-session.target.wants/`) and install (`rpm -q`, `ls -l`) are
finished at build time; whether the thing works is four reads from the agent shell, which
needs `XDG_RUNTIME_DIR=/run/user/1000` and
`DBUS_SESSION_BUS_ADDRESS=unix:path=/run/user/1000/bus` or `systemctl --user` answers
nothing:

```bash
systemctl --user is-active  <unit>.service          # active, not "inactive (dead)"
journalctl --user -u <unit>.service -n 4 -o cat     # its own startup lines
curl -sS -m 5 http://127.0.0.1:<port>/ping         # a loopback service answering
/usr/bin/<binary> --version                          # the packaged binary runs
```

A unit that is `active` with no journal lines is usually a `Type=simple` process that
died and is being restarted — read `Restart=`/`RestartSec=` before calling it healthy.
Also confirm which image the box is actually on (`rpm-ostree status --booted` → the
`latest.<date>-<sha>` tag equals the commit that built it) before crediting a new file
to this build.

### The `omedora` COPR dependency (hurunagus-hyprland2)

The Hyprland desktop is built almost entirely from `agaspar/omedora-4`
(`dnf5 -y copr enable agaspar/omedora-4`, then `omedora omedora-settings`).
Hyprland is **not in Fedora's official repos**, so this image cannot drop the
COPR without either source-compiling the whole Hyprland lib chain in the
Containerfile (fragile) or switching to another maintainer's COPR (still
external). The *Omarchy configs/dotfiles/SDDM theme* the COPR ships, by contrast,
copy straight into `system_files/` and need no package. See
`references/omedora-copr.md` for the full package split and the verdict
framework for "can I remove the 3rd-party repo?".

- **Always `chmod +x` shell scripts in the repo** before committing (`chmod +x build_files/*.sh system_files/usr/libexec/*.sh`). git preserves the executable bit on commit; if a script is not executable, the container build fails with `Permission denied` when it tries to execute it.
- **Before enabling a systemd service, guard it:** services that are not present in the ublue base image (e.g., `flatpak-system-install.service`) cause the build to fail with `Failed to enable unit: Unit X.service does not exist`. Check first:
  ```bash
  if systemctl cat flatpak-system-install.service >/dev/null 2>&1; then
      systemctl enable flatpak-system-install.service
  fi
  ```

## Running plan-then-prompt with this user (design + scope decisions)

Big infra/build work is **plan → STOP → go**, and for THIS user the plan travels
as chat prose, never as a question form:

- Deliver the plan as compact prose plus a table of the decision points, each with a
  marked recommended default ("my defaults unless you say otherwise: …"), then stop.
  Do NOT open a multi-question `clarify` form for design decisions — the user steers in
  short fragments instead ("X is dead", "Y is to become the flagship", "we should not
  support Z"), and a blocking form goes unanswered while the plan rots.
- Expect SCOPE PRUNING as the main feedback loop: rows and options get deleted one message
  at a time. After every correction, restate the whole plan compactly with the pruned
  table — that restatement is how they check you tracked all of it.
- Turn each prune into the artifact immediately (table row, refusal list, README) and say
  what it changed ("dropped; `*-nvidia*` refs are now refused, not warned about"), instead
  of just acknowledging it.
- Say what the change does NOT touch (which repo, which live system). By default the user
  runs the build, the push and the rebase; when they hand one over ("push to github
  please"), do it and prove it from the remote rather than restating the command.
- On "go", the deliverable is the working artifact plus real tool output proving it — not
  a description of one, and not a replay of the process.
- **Put ALL prose in the LAST message of a turn; never narrate between tool calls.** The
  Hermes desktop renders a turn as one bubble: text written before a tool call is stored with
  `finish_reason=tool_calls`, treated as *interim*, and dropped from the transcript when the
  turn's later rows arrive (and entirely dropped when the user's next message interrupts the
  turn). The text is still in `state.db` but invisible to the user, who reads it as "your
  messages are being deleted" and loses the thread of what you are doing. One final message
  per turn is the only shape that survives to their screen.
- **A background NOTIFICATION is not a request for a status line.** Answering each
  finished job or GitHub run with a one-sentence "that notification was X, nothing new"
  is the same fragmentation from the other side and comes back as "you are parsing your
  msgs to me". Fold it into the work it unblocks: act, then report once. If there is
  genuinely nothing to do, one line total — never a stream of acknowledgements.
- **Open every execution reply with what you DID, in order, before any numbers.** One plain
  verb per action — probed the live box, wrote `docs/feature-inventory.md`, ran three
  throwaway containers, committed locally, posted to Slack — then the findings. A table of
  results with no action list is unreadable to anyone who was not watching the tool log: it
  does not separate a measurement from a change to their repo, and it comes back as "no idea
  what you did because again you did not tell me what you were doing". The "not a replay of
  the process" rule above forbids narrating *instead of* the artifact; it never licenses
  dropping the action list. The same applies to the chat summary when the findings went out
  another channel while they were away: it must stand alone.
- **A report whose only content is measurements is not a report.** After a long autonomous
  stretch, close with three things in this order — what changed on disk (paths, commits,
  branch position vs `origin`), what those changes are NOT (no build, no push, no CI, nothing
  touched on the running host), and what is waiting on them. Findings that cannot be attached
  to one of those three belong in a reference file, not in the chat body.
- **While executing a phased plan, decide by default and ask only about what changes the NEXT step.**
  Take the recommendation you marked for any decision the current phase does not touch, say which
  defaults you took and which you deliberately held back (with the reason), and keep going. Holding
  a phase on a decision it does not depend on spends the user's attention for nothing; they confirm
  with a one-liner once the recommendation is in front of them.
- **Ask once, then leave it. A question the user has not answered is not a prompt to
  repeat it.** A form that expires while they read is impatience: they read text far
  slower than you write it, and two unanswered asks in a row read as nagging ("you are
  too impatient"). Put the question in plain chat prose once, keep working on anything
  that does not depend on it, and wait.
- **Define a decision's terms before asking for it, and never invent shorthand the
  user has not seen.** A choice whose labels are jargon cannot be answered ("i cant
  answer questions that i dont know what you are talking about"), and a made-up short
  name echoes across turns as if it were established ("why do you keep mentioning a
  jar? i feel like i missed a conversation"). Explain the mechanism in one plain
  paragraph, then ask with the options spelled out and a marked recommendation; call a
  file the same thing the user would call it (`cookies.txt`, not `the jar`).
- **When they ask "what do you need to know from me?", answer with a short NUMBERED list of blocking
  questions** (three is plenty), one line each, each answerable in a word, with your recommendation
  attached — plus one line naming what is deferred and to which phase. Do not re-dump the plan and
  do not re-ask anything already answered.
- **A "how feasible is X?" ask is a feasibility report, not a plan to execute:** lead with the verdict in one line, then the facts you verified read-only WITH their evidence (probe output, extracted package contents, a generated manifest), then an options table (shape / what it buys / cost+risk) with a marked recommendation, then the files it would touch and what it deliberately does NOT touch —  then stop. No edits, no builds, and never hold the verdict back until the end.
- **A "why is it so big / can we lose N packages?" ask is an INVENTORY, not a proposal.** Deliver
  the decomposition first — the request list's provenance, how many names it really resolves to,
  what each group costs in MB, what has no requirer, what is a hard `Requires` floor — and price
  any base change against the CURRENT image's request set rather than base-vs-base. Only then
  offer shapes, and expect the pruning to converge to one line ("firefox is not really needed but
  the rest is") that gets applied to the EXISTING image, not to a new repo. A from-scratch lean
  line is the same ask one step further: the evidence base is the usage census in
  `references/package-trimming.md`, and the deliverable is the feature→tool→evidence table plus the
  cut table committed in the repo (`docs/feature-inventory.md`), not a package count in chat.
- **Scope the investigation to what they named, and treat their own facts as settled.**
  When they ask about a specific app or feature, keep the probes inside it — widening to
  the surrounding stack (which browsers are installed, the whole DRM inventory) burns turns
  and reads as not listening. Once they state a fact about their own system ("that works
  fine in a browser", "X is not the issue"), stop probing for it and build on it;
  re-verifying a stated fact is the fastest way to look like you ignored them.
- **A build you are watching finishes in an UNATTENDED turn, and that turn cannot push.**
  A background `gh run watch` / `copr-watch.py` that ends while the user is away returns
  as a notification-started turn, where remote writes are refused (`writes to a remote
  repository … leave the push for the user`) and `execute_code` is denied. So a failed
  build's fix is `patch`/`write_file` + a LOCAL `git commit`, then ONE line naming the
  commit and asking for `go` — never retry the push by another route. Diagnose before
  fixing: `gh run view <id> --log > /tmp/run.log`, then read the lines AROUND the failure
  (the `Error: building at STEP "RUN …"` line names only the container step; the command
  that actually died, e.g. `exit status 127` and its preceding `+ …` trace line, sits a
  few lines above). Separate a real failure from the GHCR cache flake (`reading blob …:
  image not known` while pushing cache) by that trace alone — the flake deserves a rerun,
  and nothing else does.
- **A bare "go" after you listed several differently-sized workstreams is a CHOICE, not blanket
  approval.** Ask ONE single-select question (recommended option first, sizes attached) rather than
  starting the biggest or the newest one; the answer comes back within a minute. This does not
  contradict the plan-form ban above — that forbids blocking forms for design decisions INSIDE a
  plan, not disambiguating which already-approved workstream to start.
- **Heavy compute is the user's call, not the plan's.** "Plan only, be gentle on this
  computer" holds even for throwaway-container work: ask before a full compile, and let
  them supply the environment fact that unlocks it ("cpu on powersave mode so … go").
  When you do build in a container, cap **CPUs** (`--cpus=8`) but leave memory generous —
  a fat-LTO Rust link is nearly single-threaded and can peak past a tight `--memory=` cap,
  where the kernel kills `cargo` and bash reports only `Killed`.
- **An "update me on Slack until I'm home" instruction is scoped to their absence.**
  While they are away, post the plan and then the findings to their Slack DM in the usual
  report shape (what changed, what is proven, what is theirs to do). The moment they say
  they are back at the machine, move everything to chat and stop posting.

## Adding a package or service to the image

**Settled: do not port Omarchy 4.6's local-AI music stack** (`omarchy-local-ai` + `flowtunes` + `fantasi`, verdict 2026-12). Packaging is trivial (noarch, pure-Python, `depends=('python' 'systemd')`, `validate` passes on F45), but every hurunagus box has only an Intel **i915** iGPU (Iris Xe 0x46a6, HD4600 0x0412, UHD 0x46d1), which the engine excludes by design — `omarchy models list` answers "no GPU", and `best.toml` has music picks only for Strix Halo/Point, Arc B390/140V/B580 and NVIDIA. The one CPU escape, Stable Audio 3 Medium (2.3 GiB RAM, ~80 s per 180 s instrumental song), is flagged `experimental`, so Flowtunes never sees it. User's ruling on the quality: not worth it. Do not reopen without new GPU hardware or a genuinely good music model.

**NEVER layer RPMs** on a running system (`rpm-ostree install`, bootc layering): every
package reaches an image through `build_files/build.sh`, a `fedora.toml` bake, or a
build-time COPR — then rebuild → publish → rebase. **A green build must never hide broken
software**: shipped installs are unguarded and fail the build. What does not need the image,
how to price a change, the plan shape the user expects, and the only sanctioned `|| true`
tolerances: → `references/adding-a-package.md`.

## Removing a package from the image

Same discipline as adding, with one extra decision — the seam. The bake set is
`omarchy-base.packages` + `fedora-baseline.packages` resolved through
`fedora.toml`, then filtered by `EXCLUDED_PACKAGES`. Choose by who ADDS the
package: nothing at runtime → an `EXCLUDED_PACKAGES` line in `build_files/build.sh`
(match the RESOLVER's RPM names, not the Arch list's); a migration, menu
installer or `setup` command that calls `omarchy-pkg-add <name>` → a
`source = "skip"` entry in `install/packages/fedora.toml`, because a skip `add`
exits 0 while an unmapped, not-baked `add` exits 1 and aborts the whole migration
queue. Verify against the resolver output (excluded names still appear there — the
filter is shell-side), gate the user-facing menu row with
`"when":"omarchy-cmd-present <cmd>"`, and say plainly that a trim never uninstalls
anything from the running host. **Check the map's VALUES before trimming, not the Arch names you recognise:** a migration calls `omarchy-pkg-add <arch-name>`, the map resolves that to a Fedora rpm, and trimming THAT rpm kills the migration on every fresh system — the ostree adder refuses to install at runtime and exits 1, taking the rest of the queue with it. A `dnf5 remove` trim block is a separate removal surface from `EXCLUDED_PACKAGES`, so grep both lists for the resolved rpm. Procedure, dependency tracing, the weak-dep lever
and the keep-list: `references/package-trimming.md`.

**For "a new image with as few packages as possible", the base is the lever, not the lists:**
`ghcr.io/ublue-os/base-main:latest` is 1,376 packages and `quay.io/fedora/fedora-bootc:45` is
542, so a lean line starts from the bootc base and re-adds what ublue supplied (mesa, ffmpeg,
a langpack, the update path). Price it in throwaway containers by installing block by block and
counting `rpm -qa` after each — never from the resolver output or an estimate. And price a base
**swap** against the current image's request set, not base-vs-base: the base gap overstates the
win by the closure the new base lacks (measured: −531 packages, not −834). The measured ladder,
per-app deltas and the traps: end of `references/package-trimming.md`.

**Three gates a lean manifest does not pass until it has actually been booted.** (1) Name the
package that PROVIDES each D-Bus service the bar or a unit talks to — a container pass
(`ldd`, `systemctl cat`, `rpm -q`) is green while the session logs `org.freedesktop.UPower.PowerProfiles
… not activatable` and a bar widget is silently dead; the provider is `power-profiles-daemon`
(**not** `tuned-ppd`: that shim dies on a fresh disk because `/var/log/tuned` is created at
boot as `var_log_t` and SELinux denies `tuned_ppd_t` write on it), and neither Hyprland,
omarchy nor the payload pulls either one. Do the same for `firewalld`, `avahi`,
`lm_sensors`, `thermald`, `intel-lpmd` (that package ships `intel_lpmd.service`, underscore)
rather than trusting a transitive dep. (2) Sweep the BUILT image against the design's
feature list with `command -v`, not against the manifest: a feature delivered by a
`build.sh` curl block has no package line at all (cliamp, bgutil-pot), and one that
arrives only as a transitive dep proves nothing about intent. Measured: the package
audit was clean while `rclone` — the two FUSE cloud mounts — was missing everywhere.
(3) Boot it once:
build a qcow2 with `bootc-image-builder` and a throwaway account
(`templates/bib-smoke-config.toml`), log in at the greeter, and open a terminal and the
browser by keybinding. Details, bindings and the qemu recipe: `references/lean-line.md`.

**"Which line is this box on?" is the first question of any "X is missing / broken"
report — two manifests publish from one repo and nothing keeps them in sync.**
`omarchy-base.packages` builds `:latest`; `build_files/lean/packages/*.txt` builds
`:lean-<stamp>`. `rpm-ostree status` names the booted ref, then answer the capability
question from the SAME line's list (`grep -n '<pkg>' build_files/omarchy-base.packages
build_files/lean/packages/*.txt`) instead of assuming the flagship's inventory. A lean
box missing `nss-mdns` while carrying `avahi` made every fleet peer look offline and
`fleetmsg` look uninstalled — a half-shipped PAIR, not a broken binary. Check the
partner half of any feature whose package is only half of a mechanism (resolver +
daemon, client + config package), and prove it by the feature's own output on the box
(`getent ahostsv4 <name>.local`, `pactl list short sinks`), never by `command -v`.
Pair-package detail, plus **moving a live box between variants** (what a rebase does and
does not delete, why `rpm-ostree rebase` refuses a ref string that already exists, and the
un-pin step that keeps upgrades flowing): `references/lean-line.md`.

**A variant rebase rewrites `/usr` and MERGES `/etc`; it never touches `/var/home` or
`/var`, so "the rebase ate my browser profiles / flatpaks" is almost never what happened.**
Profiles live in `~/.config/<vendor>` and `~/.var/app/<app-id>`, system flatpaks and their
remote config in `/var/lib/flatpak`, keyrings in `~/.local/share/keyrings` — all of that
survives `rpm-ostree rebase` by construction. Two things do read as data loss: (a) the
browser changing PACKAGING, because rpm Brave (`~/.config/BraveSoftware`) and flatpak Brave
(`~/.var/app/com.brave.Browser`) are separate profile roots, so whichever survives opens an
empty one — compare the two images' package and flatpak sets before answering; and (b) a
keyring provider the target image omits, which leaves Chromium-family saved passwords
undecryptable — confirm `gnome-keyring` + `gnome-keyring-pam` + `libsecret` are in the
TARGET image, and read `os_crypt` out of the profile's `Local State` (no `encrypted_key`
means it is not keyring-encrypted at all, so there is no decrypt path to lose). Answer from
the pulled image plus those two roots, not from "rebases sometimes eat things".

**A base swap also has to replace what the old base shipped as FILES, and the one that
bites is `/etc/containers/policy.json`.** `base-main` carries it (default `reject` plus
per-registry rules); `fedora-bootc` does not, and ostree's `/etc` merge DELETES a file
the new deployment lacks — so the first box rebased onto a lean image came up unable to
pull anything, including its own next update:
`containers-policy.json specifies a default of 'insecureAcceptAnything'; refusing usage`.
That is a one-way lock (no pulling, therefore no fix by pulling). Ship the file as
payload (`system_files/etc/containers/policy.json`, copied verbatim from the working
image, not hand-written) BEFORE any box rebases, and know the on-box recovery from a
retained old deployment for boxes already bitten.

**Hardware decode is per GENERATION, not per vendor, and a lean manifest that names one Intel
VA driver ships software-only video to half the fleet.** Gen8+ needs `libva-intel-media-driver`
(iHD), Gen4.5–9.5 needs `intel-vaapi-driver` (i965 — the retired name `libva-intel-driver`
resolves to nothing), neither pulls the other, and nothing in the desktop pulls either. Two
boxes here are Haswell. Radios, GPUs, drivers, codec limits and the firmware↔hardware table:
`references/fleet-hardware-and-codecs.md`.

### When "add X" is really "rebrand this fork of X"

Three rules that apply to every forked-app adoption, before any plan is written —
the full procedure is `references/rebranding-a-forked-app.md`:

1. **Recon read-only first**: `gh repo view <fork> --json parent` + the upstream
tree + `distro/fedora/*.spec` if the upstream org ships one. Never clone and grep
the tree before you know the token surface.
2. **Check the licence for baked third-party credentials** (OAuth client IDs).
They are normally licensed to the upstream app only — a rebrand strips them or the
user registers their own; never bake upstream's into a renamed build.
3. **Never rename the app's config/data/state namespace** if the user's db,
keyring or settings already live under it (`ls ~/.config/<name> ~/.local/share/<name>`).
Say so explicitly in the plan — it can flip a decision the user was about to make.

## GitHub Actions patterns

→ Moved to `references/github-actions.md` — the image repos' two-workflow split, plus how to read the logs of an IN-PROGRESS run. Load that file when working on this.

## User doc/book-writing preference

Fork READMEs and the repos' public docs must be CONCISE for GitHub — a short lead (what it is, why it exists), a few crisp bullets for what's different, and pointers. The user explicitly rejected an exhaustive, everything-documented draft as "too detailed for github" and prefers to rewrite from the concise upstream README. Do not dump the full technical inventory into a README; the deep detail lives in this skill and `references/`, and the README points elsewhere (e.g. `omedora/README.md`). When asked to "draft a README" for a fork, start lean and expect the user to want a simpler cut than the complete analysis.

**The user also edits these READMEs in the GitHub web UI WHILE you work, and their cuts win.** `git fetch` and compare before any push, and read each push's own output (a scripted block whose tag push succeeds while `main` was rejected reports a false success). When a rebase collides with a doc they rewrote, take THEIR version and drop yours — a long technical section you added is precisely what they were deleting, so merging the two is the wrong direction. Move that depth into the app's own surfaces (`--status`, the `?` key list) and the skill, and say in one line where it went.

## omedora fork == immutable (2026-11)

→ Moved to `references/omedora-immutable-port.md` — the canonical Omedora-to-immutable adaptation: what changed, the `fedora-ostree` token, the pruning rules. Load that file when working on this.

## COPR ownership (2026-11)

→ Moved to `references/omedora-copr.md` — who owns the omedora COPR and where that default lives. Load that file when working on this.

## COPR build gotchas: fresh-project seed + Hyprland order-dependence (2026-11)

→ Moved to `references/omedora-copr.md` — COPR build gotchas: fresh-project seed + Hyprland order-dependence. Load that file when working on this.

## Omarchy updater override (Fedora atomic)

→ Moved to `references/update-notification.md` — the Omarchy updater override (and the immutable-specific checker) for Fedora atomic. Load that file when working on this.

## Harvesting the user's own config onto the image

→ Moved to `references/user-config-delta-capture.md` — harvesting the user's own config onto the image. Load that file when working on this.

## Hurunagus look-and-feel payload + `omarchy-hurunagus-configs` (2026-11)

→ Moved to `references/user-config-delta-capture.md` — the hurunagus look-and-feel payload + `omarchy-hurunagus-configs`. Load that file when working on this.

## Plymouth boot splash (2026-11)

- This image family defaults to the **`bgrt`** theme (firmware logo). Dropping a custom `watermark.png` into `themes/spinner/` does NOTHING until the theme is selected — which is exactly the state the silverblue repo's "custom plymouth theme" was in (one 27 KB PNG, no selection anywhere).
- Select it via `/etc/plymouth/plymouthd.conf` (`[Daemon]` / `Theme=spinner`). That one file is read twice: plymouthd at runtime, and dracut's `45plymouth/module-setup.sh` when building the initramfs (it prefers this file over `/usr/share/plymouth/plymouthd.defaults`). Ship it from `system_files/etc/plymouth/plymouthd.conf`.
- The stock `spinner` theme is `ModuleName=two-step` (that plugin already ships) and renders `watermark.png` from its `ImageDir`.
- That watermark path is owned by **`fedora-logos`**, not `plymouth-theme-spinner` (verify with `rpm -qf`), so overriding it shows up as `rpm -V fedora-logos` noise — harmless on an image-based OS.
- dracut embeds theme directories wholesale: the baked initramfs carries 81 theme files including every spinner animation frame, so an overridden watermark rides along.
- To prove a splash change, check inside the image: the conf says `spinner`, the watermark hash matches, and `lsinitrd /usr/lib/modules/*/initramfs.img | grep -i spinner` lists the theme.

## Local shell-plugin forks (2026-12)

- A `PopupCard` inside a `BarWidget` **needs the widget root to define `function close() { … }`** — the card routes its own dismissal (and its coordinator bookkeeping) through `owner.close()`, and without that member a click on the bar icon can appear to do nothing at all while nothing logs an error. Symptom: `popupOpen` toggles in the widget but no card appears, and even `--set popupOpen=true` in the look harness shows only the bar strip. Proven on `user.agents` (2026-12): adding `close()` made the card open and dismiss properly.
- A plugin's own code hot-reloads on save, but **a LAYOUT change in `~/.config/omarchy/shell.json` does not**: swapping a bar entry (e.g. replacing the stock `omarchy.agents` with a user widget id) is read only when the bar is rebuilt. Use `omarchy bar put` / `omarchy bar move`, or `omarchy restart shell` (safe, restart cover). Symptom of the stale bar: your QML edits appear to do nothing and the OLD widget's icon still answers — prove it by changing the widget's glyph text and re-screenshotting before debugging the QML.
- Verify a bar widget without the user's eyes: `grim -g "x,y w×h"` a bar crop (geometry from `hyprctl -j monitors`; `HYPRLAND_INSTANCE_SIGNATURE` comes from `/run/user/<uid>/hypr/` when the compositor's environ lacks it, plus `WAYLAND_DISPLAY=wayland-1 XDG_RUNTIME_DIR=/run/user/<uid>`). `active: true` renders in the theme's urgent colour, so the glyph's colour is the proof the binding ran. `omarchy agent look plugin` renders the widget alone and never the popup card (it needs a real screen to anchor to) — card content must be opened on the live bar. Its `jq: parse error` on this Fedora port is a harness quirk, not your manifest (it hits stock plugins too).
- A built-in Omarchy shell plugin **cannot** be overridden in place: a copy in `~/.config/omarchy/plugins/` that keeps the built-in id is rejected at startup (`plugin <id> rejected: id is reserved for first-party Omarchy plugins`) and silently ignored. Fork it under a new id, rename `moduleName` / `ipcTarget` / `ShellIpc target` to match, and swap the bar entry in `~/.config/omarchy/shell.json`; the built-in then reports `enabled: false`.
- Existing fork: **`user.display`** = `omarchy.monitor` plus the per-display on/off list upstream dropped in #17159 (2026-10-31). On every upstream sync, diff `~/.config/omarchy/plugins/user.display/Panel.qml` against `$OMARCHY_PATH/shell/plugins/panels/monitor/Panel.qml` and merge the upstream changes in — otherwise the fork freezes at the version it was cut from (brightness, layout, resolution fixes stop arriving).
- A panel's QML is compiled once. Editing a fork's `Panel.qml` reloads bar widgets but an already-built panel keeps the old code; `omarchy-restart-shell` (restart cover, safe on a live session) recompiles it.
- Runtime monitor changes go through `hyprctl eval 'hl.monitor({ output = "...", disabled = true })'` — `hyprctl keyword` is refused under the Lua config, and `eval` validates field names.

## Base-image version drift (2026-11)

`FROM ghcr.io/ublue-os/base-main:latest` + `--pull=newer` means the Fedora MAJOR version can move under you on any build: ublue flipped `base-main:latest` from `44.20261102.0` to `45.20261108.23` within one week, so a CI run suddenly resolved 481 fc45 NEVRAs (`dnf5`/COPR chroot `fedora-45-x86_64`) and published a Fedora 45 image while the host was still F44. **Diagnose from evidence, not the tag string:** check the base's OCI version label (`skopeo inspect --no-tags docker://ghcr.io/ublue-os/base-main:latest | jq .Labels["org.opencontainers.image.version"]`) and confirm in the image (`podman run --rm <img> rpm -E %fedora; rpm -q fedora-release`). A handful of stale `fc44` packages in an otherwise-fc45 image is normal — they are inherited ublue base/vendored deps (jemalloc, jsoncpp, libvisual, tini-static, zimg, ublue-os-luks), not a build bug. Rebase implication: this is a Fedora MAJOR upgrade for the host, so warn the user rather than treating it as a routine update. `base-main` carries stable (`44`) and dated (`45-20261108.24`) tags for pinning when reproducibility is wanted; the Containerfile comment already flags this.

## Cross-DE/DM rebase helper (`hurubase`, 2026-11)

→ Moved to `references/hurubase.md` — the hurubase cross-DE/DM rebase helper: mechanics, prompts, state, the mock+real test seam. Load that file when working on this.

## Pushing a work branch into one of these repos

Read the target checkout's own `git config user.email` before committing (the identity is
per-repo here), confirm `origin` is the user's before promising a push, and treat a checkout
with no remote and no GitHub repo as a **publish** decision to ask about in one line. What
each push actually triggers, force-push/squash etiquette and how to report a run: →
`references/pushing-a-work-branch.md`.

## Driving the live desktop from an agent shell

GUI work needs the compositor's environment (`WAYLAND_DISPLAY`, `XDG_RUNTIME_DIR`,
`HYPRLAND_INSTANCE_SIGNATURE`), which reaches only the compositor's children, never a fresh
shell; on a remote host read the two facts off `/run/user/<uid>/` because the `/proc` scan
finds nothing. Setup, the `systemd-run --user` launch recipe, and how to prove a window
really rendered: → `references/driving-the-live-desktop.md`.

## Pitfalls summary (if you remember nothing else)

1. `FROM scratch AS ctx` has **no `/bin/sh`** — no RUN in the ctx stage.
2. `COPY build_files /` copies contents to root, not the directory — the build script is at `/build.sh`, not `/build_files/build.sh`.
3. `--mount=type=bind,from=ctx` **does not work** — use `--mount=from=ctx,source=/,target=/ctx`.
4. The ublue base ships `/usr/local` → symlink to `/var/usrlocal` — `/usr/local/bin` is not a real directory; create `/var/usrlocal/bin` instead.
5. `build.sh` and other shell scripts must be `chmod +x`ed in the repo — git preserves the mode.
6. Guard every `systemctl enable X.service` with `systemctl cat X.service` first — missing services fail the build.
7. When an env-var means "enable X / use path P", never default it with `${VAR:-default}` if an explicitly EMPTY value must mean "off/mutable" — `:-` silently coerces empty back to the default. Test set-but-empty with `${VAR+x}` and only then fall back for the truly-unset case.
8. Test fixtures that assert a mutable path must force it explicitly on an ostree dev host (`/run/ostree-booted` exists there) rather than relying on the default. See `references/omedora-immutable-port.md`.

**Never layer packages on a running system** — `rpm-ostree install` / bootc layering is forbidden on every one of this user's boxes; RPMs go into the image (sole exception: Wi-Fi drivers on the mac).

**A build step that installs shipped software never gets `|| echo "warning: …"`** — sole exception cliamp (a media player, not desktop function: a dead URL must not block a security update). Green means every app, payload and enabled service is present, because green is what publishes and reboots a machine. Fail loud: unguarded install, `install_packages` returns 1 on any failure (no optional tier), and `enable_unit` fails when a unit exists but will not enable. Flatpaks are the user's declared exception here — `install-system-flatpaks.sh` intentionally exits 0.

**Never `pkill -f <pattern>` from an agent shell when the pattern appears in your own command line.** The tool wraps every command in `bash -c '<your command>'`, so `pkill -f 'build/huruwave'` matches that bash and SIGTERMs your own shell — the call returns exit -15 with no output and looks like a timeout. Kill by exact name (`pkill -x huruwave`) or, when you need a cmdline match, put the pattern in a script FILE and scan `/proc/*/cmdline` yourself, skipping your own pid and its ancestors (probe: `scripts/stop-by-cmdline.py` pattern). **`-x` is no help for a name longer than 15 characters either** — the kernel truncates `comm`, so `pgrep -x qemu-system-x86_64` returns zero matches and a "nothing of mine is still running" check proves nothing; list with `ps -eo pid,comm,etime` and kill by pid.

**A rebuild leaves the previous GUI process running, and then there are TWO windows.** `/proc/<pid>/exe` for the stale one reads `.../build/<app> (deleted)`, so a stop helper that matches `endswith('/build/<app>')` silently skips it; `hyprctl -j clients` then lists two windows and a screenshot lands on whichever comes first — measured: a playing app was "proven" flat through an idle window. Match the suffix with ` (deleted)` stripped (a `/proc/*/cmdline` scan is immune — the cmdline keeps the original path text, which is why `scripts/stop-by-cmdline.py` still finds a rebuilt app), assert exactly one instance before measuring, and never `pkill -f` for this (it kills the calling shell).

**C++ raw string literals cannot contain an escaped quote.** `QStringLiteral(R"(^\s*=\s*\"([^\"]*)\")")` terminates at the first `\"` and fails to compile with `missing terminating " character`. Use a custom delimiter: `R"re(..."...")re"`. Same trap in a test fixture written as a JSON string: build the fixture with `QJsonObject`/`QJsonArray` instead, because a hand-counted brace error inside a raw literal tests nothing while looking like a parser bug.

**9-17: the long ones live in `references/pitfalls.md`** — load that file before touching tests, migrations, kernels, packages or the distro token. Index:

- (9) **This user's tests must never run against the live desktop. The suite executes commands that reach systemctl/firewall/root against the INSTALLED …
- (10) Migrations that pkg-add a not-baked package fail on bootc — the removal may be a `dnf5 remove` trim block rather than `EXCLUDED_PACKAGES`, so resolve the Arch name through `fedora.toml` to its rpm and grep BOTH lists. Bake the package (edit the trim/exclusion, rebuild), don't gate the …
- (11) **A bootc REBASE never re-seeds `/etc/skel` into an existing user's `$HOME`.** Anything a later image adds to `/etc/skel` (e.g. …
- (12) **The `fedora-ostree` mismatch hits COMMAND case-dispatch and `== fedora` checks too, not just migration guards (gotcha 8).** Any `case … — and a logo file that carries SGR breaks the About's OWN width + landmark probes: the window maps at the theme default and never corrects itself, and the sheen never builds (both probes must strip escapes; probe: `scripts/about-logo-probe.sh`).
- (13) **Custom-kernel swap — SHIPPED in hurunagus-hyprland (2026-11, commits ba703d2 + 107d504); Secure Boot signing of that kernel SHIPPED too** (`phase_sign` + committed cert + enroll helper, proven in an enforcing-SB OVMF VM — see `references/secure-boot-signing.md`).** `kernel-cachyos` (GCC flavor — the user explicitly chose …
- (14) **Bake a non-Fedora, non-buildable CLI by curl'ing its release binary inside build.sh — do NOT reach for a COPR spec or commit a git blob.** When the …
- (15) **A package can install cleanly, look enabled, and still do NOTHING — check its default target path against the real fstype before proposing it.** …
- (16) **A freshly built image can present as "chronologically older" to `rpm-ostree upgrade`, and the refusal has nothing to do with your content.** The guard compares the ostree commit stamp carried in the image — which a derived image can inherit from its ublue base — against the booted deployment's, never your build time; diagnose read-only with `rpm-ostree upgrade --check`/`--preview`, clear it with `--allow-downgrade`. Also: no `Staged:` line in `rpm-ostree status` means the transaction failed (the second entry is the rollback, not a staged update), and a push to main builds by itself. …
- (17) **Per-monitor workspaces (Omarchy 4.5+): the bar churn, the state file, and why a hand-edit vanishes.** Never pin workspaces with `hl.workspace_rule`; a pre-4.5 workspaces widget that reads workspace rules lists the wrong numbers and must go; `~/.local/state/omarchy/monitor-workspaces` needs a `hyprctl reload` after any hand-edit (the Lua module holds it in memory and writes it back); reassigning a block renumbers workspaces in place rather than moving windows. …
