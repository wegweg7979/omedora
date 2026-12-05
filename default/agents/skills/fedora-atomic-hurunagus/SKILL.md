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
- `references/huruwave-apple-drm.md` — **load before promising DRM playback (Apple Music full tracks) in any of the user's players, or when asked "how do I fix Widevine on my own system"**: why mpv can never use a CDM (it needs an EME/CDM *host*, so the fix is an engine swap to Chromium/QtWebEngine, not a package), where a CDM may legitimately come from (each browser's own component updater; there is no `widevine` package in Fedora or negativo17), the finder rules (`HURUWAVE_WIDEVINE` wins, highest `QVersionNumber` wins, a version dir without the module does not count), the ordering trap (`--widevine-path` must be set before `QGuiApplication`, since QtWebEngine reads it at `initialize()`), the option-OFF/spec-ON packaging split and the **+304 MiB `qt6-qtwebengine` the app's own Requires drags into every image** (the image itself needs no edit; the CDM never ships), the analyser-ownership move to QML and the one-Escape-handler rule, and the account-free verification recipe (container of the user's own image + EME probe read back through a QML property, with the no-flag run as the control, plus `dnf5 builddep --spec` and a real `rpmbuild -bb`), the **container-on-the-live-session recipe** (`--device /dev/dri`, `--shm-size=2g`, compositor + audio + CDM + profile mounts, and why a recreated container losing its `dnf install`s reads as a code regression), and the **CDP recipe for a page inside the embedded engine** (frame tree via isolated worlds, exception capture over the JS console, the `offsetParent` false negative, and the plain-Chromium A/B that clears the app), and the **measured, UNRESOLVED Apple sign-in blocker** — Apple's own auth endpoints (`auth/v1/web/accountName/validate`, `liteReplayProtection/initializeSession`) come back CORS-blocked from `music.apple.com`, Apple's JS then throws `reading 'trigger'` and the widget spins forever, and the identical pair reproduces in a fresh-scratch-profile Brave on the host, so the in-app sign-in is unproven and the browser handoff remains the working path for full tracks. Scripts: `scripts/container-gui-live.sh`, `scripts/cdp-page-probe.py`.
- `references/hurutube-yt-player.md` — **load before touching the user's own YouTube player (`~/Work/hurutube`) or building any other player on the mpv-over-IPC + inner-API stack**: Shorts are separable *structurally* (the WEB search reply keeps them in `shortsLockupViewModel`, measured 12 videos vs 30 Shorts on one query) so never filter by duration; the inner `browse` endpoint returns no contents to an anonymous client, so channel/playlist listings go through `yt-dlp --flat-playlist`; the pre-resolve fast path (`yt-dlp -g` → `loadfile <video> replace -1 {"audio-file": …}`) takes Enter-to-picture from ~18 s to 0.7–1.8 s, and its options object **rejects time values as numbers** with `invalid parameter` (the loadfile then silently does nothing); `--watch-later=no` is not an mpv option (mpv exits 1 with no socket, and `--really-quiet` hides it — capture the engine's stderr); SIGTERM never runs Qt destructors so the engine is orphaned holding the socket (signal handler + a startup sweep scoped to *this* socket path, never `pkill -x mpv`, because the user's own huruwave engine runs for days); the QML defects that were real (`visible:false` still occupies layout, `Shortcut.autoRepeat` defaults true, focus must move to the list after a search, a stretched Material `TextField` clips its floating label); and the verification recipe (AO=null seam, `wtype`, `hwdec-current`+`video-params`+advancing `time-pos` as the hardware proof, the app's own status line as the diagnosis). Also carries the cookie policy (anonymous first, cookies as a retry) with its correction: **signed-in cookies returning zero formats is a yt-dlp-VERSION symptom, not a cookies problem** — the n-challenge lever lives in the `cliamp-ytmusic` skill.
- `references/flea-port.md` — **load when porting, packaging or bumping Flea (the Omarchy-first file manager)**: the measured upstream anatomy (two Rust binaries + Python D-Bus helpers + a retained Quickshell QML entry + the `shelf` bar plugin; 637 crates, ONE git dep = the `gpui-omarchy` fork pinned by rev), the Fedora/omedora mapping table (`omarchy` is Provided by omedora, rust 1.100 in F45, `bsdtar` is a SEPARATE package from libarchive here, no `gvfs-dnssd`), the one code-level Arch assumption (`pacman -Qi/-Qqo` in `src/update.rs` + `crates/flea-gui/.../provenance.rs` feeding Settings→About, deferred on purpose), the delivery shape (flea-rpm repo + COPR `enable_net` + unguarded image bake, no rebrand), the phase plan incl. why the package must never set itself as the desktop default, and the **thin-LTO `%build` divergence that keeps its COPR build inside the ceiling** — do not "restore" upstream's fat-LTO profile.
- `references/justfile-recipes.md` — key Just build recipes
- `references/installer-iso-variant-selection.md` — **load before promising a "choose which distro at install time" installer, or changing how `disk_config/*.toml` boot/ISO behaviour works**: Anaconda has no UI for the bootc image (kickstart only), what BIB's `anaconda-iso` actually generates (ONE boot entry, `/osbuild.ks` at the ISO root, payload at `/container`, boot config in TWO places incl. a FAT `efiboot.img`), how to read all of it out of `output/manifest-iso.json` without building, the F45 `bootc` kickstart command and its conflict with BIB's auto-added `ostreecontainer`, mkksiso's add-a-file-but-not-an-entry limit, image-builder `generic-iso`'s native `iso.yaml` menu, the anonymous-pull probe for the variant images, the priced option table (repacked menu / per-variant ISOs / live picker / first-boot rebase), and the repo traps (Justfile legacy `iso` vs CI `anaconda-iso`; Network module off while `%post` switches to the registry).
- `references/byte-identity-audit.md` — **load before touching an upstream-owned omedora file, or when asking "is the port still additive-only?"**: the audit SKIPS with an `ok` when the pin tag is absent (the tag lives in the PARENT repo, so a normal clone AND the L1 CI job both skip it — a green run proves nothing), the read-only `git fetch --depth=1` that makes it real, why `OMEDORA_BASE_TAG=HEAD` is the fast loop and what it cannot tell you (it diffs your change against your own last commit), the measured state (128 files with undocumented deletions: 118 pruned command families + 10 edited in place), and the ALLOW-vs-CARRIED authoring rules with the exact-line and quoting traps. Also covers retiring an upstream FILE as a documented divergence.
- `references/gtk-dark-theming-fedora.md` — **load when the user reports light dialog boxes / light GTK apps on a hurunagus box**: omedora's `omarchy-theme-set-gnome` sets dconf `gtk-theme=Adwaita-dark`, which GTK 3.24 cannot resolve as a theme name (it derives `Adwaita-dark-dark` and silently falls back to LIGHT Adwaita) while GTK4/libadwaita stays dark; dconf's key overrides the `gtk-3.0/settings.ini` value, reading `gtk-theme-name` off `Gtk.Settings` proves nothing, and the same name leaks into Flatpaks via xdg-desktop-portal-gtk and into Qt via `QT_QPA_PLATFORMTHEME=gtk3`. Carries the offscreen-pixel verification probe, the `theme-set.d` hook that re-asserts `Adwaita` + `prefer-dark` after every theme switch (theme hooks run AFTER `omarchy-theme-set-gnome`), and the repo-side fix for a future image build.
- `references/agents-skills-shipping.md` — **load before editing anything under an omedora checkout's `default/agents/skills/`**: those files ship via the `omedora-settings` RPM and `omarchy-provision-user` symlinks them into six agent skill dirs on every hurunagus host, so the skill text is what agents actually follow; the byte-identity additive-only rule for upstream files (and how to generate the `ALLOW` blob from `git diff` when the pin tag is absent and the audit self-skips), why a wrong upstream line must be replaced in place rather than corrected in an appended section, the three per-distro commands an Arch-only skill always gets wrong, and the static L1 gate + explicit CI step pattern that stops a rebase from reverting it.
- `references/github-actions.md` — GitHub Actions CI/CD workflow patterns: the image repos' two-workflow split, plus CI for a repo that is NOT an image build (lint + test jobs, action SHA pinning, running shellcheck locally before CI sees it) Also absorbs SKILL.md's *GitHub Actions patterns* section.
- `references/kernel-swap-and-omarchy-kernel.md` — swapping a custom kernel into an atomic image (the proven silverblue custom-kernel module mechanics to port into build.sh) + building the Omarchy `linux-omarchy` kernel for Fedora (Arch-only source, no existing Fedora RPM, COPR spec/plan) + where the user's repos live on disk.
- `references/secure-boot-signing.md` — **load before signing a custom kernel, promising Secure Boot support, or verifying a signed kernel**: what the chain actually requires on this image family (measured: shim is MS-signed and embeds `fedoraca`, Fedora's grub is dual-signed incl. a `fedoraca` signature, grub carries the `shim_lock` verifier, the CachyOS vmlinuz had no signature table, modules are already signed by the kernel's build-time key), the own-key + committed-cert + enroll-helper design, the traps (a build secret is invisible to the layer cache so signing needs its own layer; secrets vs build args; `podman run --secret` syntax differs from build's; SELinux blocks `$HOME` bind mounts), the per-machine MOK enrollment order, **the VM firmware pairing rules (plain OVMF has no SB support at all, so `mokutil` answers "This system does not support Secure Boot" — a firmware fact, never a helper bug; a secboot CODE paired with a keyless varstore hangs the kernel handoff; `virsh define` does not touch a RUNNING domain)**, and the OVMF mini-rig that proves accept/refuse without hardware. Probes: `scripts/sb-rig-mk-esp.sh`, `scripts/sb-rig-run-vm.sh`.
- `references/user-config-delta-capture.md` — capturing the user's OWN look-and-feel/shell changes off a live box into a reapplyable image payload: baselines to diff against, the classification traps (upstream version drift, theme-generated files in `~/.config`, "absent from `/etc/skel`" ≠ "not a setting"), the agreed delivery shape, and **keeping the payload current across upstream major bumps** (migrations rewrite only the `$HOME` copy; replay only ever writes and never deletes). Probe: `scripts/config-delta.py`. Also absorbs SKILL.md's *Harvesting the user's own config onto the image* and *Hurunagus look-and-feel payload* sections.
- `references/virtualization-host.md` — **load before promising a VM a LAN IP, when asked "is the RPM better than the flatpak?", or before proving an Arch/Omarchy-only app in a throwaway VM (that file carries the Omarchy VM-image route: preinstalled qcow2, no ISO install, rootless, SSH handed in through the firmware tables)**: the ordered diagnosis (host on Wi-Fi explains almost all of it — three-address framing means no bridge and no macvtap, ever; then session-mode libvirt being rootless), the macvtap recipe with its host↔guest caveat, the measured flatpak-QEMU facts (KVM + host-passthrough inside the sandbox, `/dev/vhost-net` usable, SLIRP cannot take `vhost=on`, extension AppStream version disagrees with the binary), which F45 package ships which modular daemon socket (`rpm2cpio` is the only reliable way to read them), why the default NAT network must be baked from `default.xml` + the autostart symlink, the gid and marker-guard traps in `add-default-user-groups.sh`, the measured 266-vs-276 MiB bake sizes, and the post-deploy checks that prove it.
- `references/btrfs-maintenance.md` — scheduled btrfs maintenance IN the image: why `btrfsmaintenance`'s stock defaults silently no-op on a composefs root, the `/etc/default/` override seam, how the job timers' schedules get generated (and how to switch a job off), and the post-deploy checks. Never ship the package without the override file.
- `references/build-times-and-layer-cache.md` — where a 20-30 minute image build's minutes actually go (the per-step timing command, ublue vs bluebuild anatomy), why `just ostree-rechunk` is ~10 minutes of optional work, the volatility-staged Containerfile + phased `build.sh` pattern with per-stage ARG cache-busts, the CI-cache caveat, and the checks that prove a restructure without a full build. Also absorbs SKILL.md's *Build time: measure, then stage the layers* section.
- `references/omedora-upstream-sync.md` — keeping the fork current: the read-only survey procedure, the measurement traps (a display-captured `git diff --name-only` listing TRUNCATES and silently undercounts — the both-sides figure is 828, not 357; never fan parallel git calls at one clone, they race on `index.lock`), the merge-vs-re-port decision rule with the measured 4.5 numbers (179 conflicts / 2-of-9 clean cherry-picks), the per-phase re-port procedure, per-file porting rules, the **dispatch sweep** (every `case … fedora)` arm that falls through to pacman, every `== "fedora"` check that silently skips Fedora-isms, with route-vs-refuse verdicts), the resume point of the `omedora-4.5` branch, and the side-branch push check (which workflows fire on a branch that is not `omedora-4`, and which of them have live side effects). Probes: `scripts/upstream-delta-report.py`, `scripts/distro-dispatch-sweep.py`.
- `references/hurubase.md` — the `hurubase` cross-DE/DM rebase helper as a shipped tool: the interactive checklist, `/var/lib/hurubase/state`, the prompt / `HURUBASE_ANSWERS` mechanics, and the mock+real test seam.
- `references/rclone-cloud-mounts.md` — cloud drives in Nautilus: why GNOME Online Accounts can no longer do Google Drive (no `gvfsd-google`, no `libgdata` in F45) and never could do iCloud, the plain-Fedora `rclone` package + image block, the extract-the-RPM-and-run-it proof (remote + `Type=notify` mount verified before any image build), the verified systemd user units and `gtk-3.0/bookmarks` sidebar pin, the shared-Google-client_id retirement and the iCloud trust-token login, and how to diagnose a past "rclone didn't work" attempt from shell history. Load this when the user asks to mount cloud storage on the desktop.
- `references/icloud-suite-port.md` — porting **icloud-for-omarchy** (the Rust/GTK4/Qt6 iCloud suite: Drive sync, Photos app, shared sign-in) to Fedora: why it beats the rclone mounts it sits beside, the phase-0 container compile proof and the crate-name trap, the Arch→Fedora dependency adaptations (`org.freedesktop.secrets` → `gnome-keyring`; system SQLite, not the bundled amalgamation), the measured no-op of `%global debug_package %{nil}` on Rust, the four-package spec layout, the `dnf5 builddep` verification recipe, and the COPR settings incl. `enable_net: true`. Load this when touching the iCloud suite, its packaging repo or its COPR.
- `references/zig-app-packaging.md` — **load before porting/packaging any Zig app** (hyprglaze and friends): the verified Fedora 45 container build recipe, the `zig 0.16-vs-0.17` toolchain gap that forces shipping the compiler, the devel-package equivalences (`libglvnd-devel` also covers EGL+GLESv2, no `mesa-libGLES-devel` in F45, `stb-devel` path, `hyprland-bin` vs the nonexistent `hyprland` package), `%{_userunitdir}` for user units, and the Lua-watcher / omarchy.background-layer integration checks. Also carries the app's **enable/disable contract** (the injected Lua watcher is dropped only by a config reload, and the wallpaper revert is pixel-exact because the daemon draws *over* Omarchy's own background surface) and its **settings surface** — one optional TOML that hot-reloads, whose `effect`/`music` keys have no upstream writer. Load it before building anything that toggles or configures such an app. Probe: `scripts/hyprland-ipc-events.py`.
- `references/huru-calendar.md` — the user's iCloud calendar stack (`~/huru-calendar`, fork of Dux Calendar) as **headless Go daemon + Omarchy bar widget**, not a repackaged app: why the engine is reused and the UI replaced, the verified IPC/JSON surface (incl. `subscribe` topics and `tasks.*` for iCloud Reminders), the rebrand conventions that must NOT change (`dankcal` namespace, `DANKCAL_*`, module path), the OAuth-credentials licence trap that forces blanking them, the word-boundary rewrite rule for `dcal` → `hcal`, the podman verification recipe, and the remaining spec/COPR/plugin/image phases.
- `references/cloud-storage-mounts.md` — **load before promising a cloud drive in the file manager** ("can I mount Google Drive / iCloud in Nautilus?"): the probe that shows which cloud backends this gvfs/GOA build actually ships (Google Drive is NOT one of them — no `gvfsd-google`, no `libgdata` in any repo; iCloud never had a provider and has no file-level WebDAV), rclone as the delivery route (Fedora-repo package, backends verified by extracting the RPM, `drive` + `iclouddrive` confirmed present), the per-user systemd-unit + Nautilus-bookmark shape, the hard secrets rule for `rclone.conf`, the failure modes visible in the user's own shell history, and the `git log -S` false positive that hides where a removed package really lived.
- `references/agent-skill-payload.md` — **load before editing any doc or agent skill the image delivers** (`/usr/share/omarchy/default/agents/skills/*`): the provenance chain (omedora `default/agents/skills/<name>/` → the `omedora-settings` RPM → `omarchy-provision-user` symlinks into ~/.agents, ~/.claude, ~/.codex, ~/.pi/agent, ~/.gemini/config and ~/.hermes/skills, so this agent's own `omarchy` skill IS the installed copy), the single edit location, the two constraints that shape the edit (the same RPM also serves mutable Fedora hosts, so write an `omarchy-distro` delta; byte-identity is additive-only with per-file ALLOW entries), the live route probes that beat reading the fork's intent (`OMARCHY_PKG_DRY_RUN=1 omarchy-pkg-add <pkg>`, `omarchy commands --json`, `omarchy-distro`, `rpm -q`), the claim classes the fork's shipped skill gets wrong on the immutable base, and the COPR-gated delivery cost.
- `references/arch-only-app-portability.md` — **load before answering "how hard is this port?" for an Arch/Omarchy-only app** (OmaTools-style: a `.pkg.tar.zst`, a PKGBUILD, no Fedora packaging upstream): the five-step read-only triage (distro coupling lives in the BUILD GLUE, not the source — measured 4 `pacman` sites; price every dep with one `dnf5 repoquery` loop against the repos this host already has, with the F45 name mappings nobody should re-derive; the CARRIED-libraries licence rule that decides COPR-vs-own-repo for a bundled FFmpeg; verifying the desktop-integration seam (the Omarchy bar plugin's `shell.json`/`plugins/` path) on the user's real desktop; and the ambient requirements — PKGBUILD-derived version, unconditional Intel+AMD driver deps, unsigned package, no upstream spec).
- `references/package-trimming.md` — **load before dropping anything from the bake set**: the seam decision (`EXCLUDED_PACKAGES` vs a `fedora.toml` `skip` entry, and why the wrong one aborts the migration queue), verifying against the RESOLVER output instead of the list text, keeping the vendored `build_files/fedora.toml` byte-identical, gating the menu row and appending into the SAME byte-identity ALLOW blob, size / `--whatrecommends` evidence for candidates, the `install_weak_deps=False` hammer with its `iw` and `glibc-langpack-en` caveats, what a trim does NOT do (no live uninstall), and the keep-list (`herdr`, fcitx5 core, podman).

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
- **While executing a phased plan, decide by default and ask only about what changes the NEXT step.**
  Take the recommendation you marked for any decision the current phase does not touch, say which
  defaults you took and which you deliberately held back (with the reason), and keep going. Holding
  a phase on a decision it does not depend on spends the user's attention for nothing; they confirm
  with a one-liner once the recommendation is in front of them.
- **When they ask "what do you need to know from me?", answer with a short NUMBERED list of blocking
  questions** (three is plenty), one line each, each answerable in a word, with your recommendation
  attached — plus one line naming what is deferred and to which phase. Do not re-dump the plan and
  do not re-ask anything already answered.
- **A "how feasible is X?" ask is a feasibility report, not a plan to execute:** lead with the verdict in one line, then the facts you verified read-only WITH their evidence (probe output, extracted package contents, a generated manifest), then an options table (shape / what it buys / cost+risk) with a marked recommendation, then the files it would touch and what it deliberately does NOT touch — then stop. No edits, no builds, and never hold the verdict back until the end.
- **Scope the investigation to what they named, and treat their own facts as settled.**
  When they ask about a specific app or feature, keep the probes inside it — widening to
  the surrounding stack (which browsers are installed, the whole DRM inventory) burns turns
  and reads as not listening. Once they state a fact about their own system ("that works
  fine in a browser", "X is not the issue"), stop probing for it and build on it;
  re-verifying a stated fact is the fastest way to look like you ignored them.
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

**NEVER layer RPMs on a running system — no `rpm-ostree install`, no bootc layering, on any of this user's boxes.** They forbid it outright; the single exception they allow is Wi-Fi drivers on the mac. Every package reaches an image one of three ways: a `build_files/build.sh` install (trimmed via `EXCLUDED_PACKAGES`), a `build_files/fedora.toml` bake, or a pre-enabled COPR at build time — then rebuild → publish → rebase → reboot. So when a task looks like it needs a layered RPM, propose the IMAGE change and price it honestly (build + publish + reboot, and the update now rides the image release train) instead of reaching for `rpm-ostree install`. Things that do NOT need the image: Flatpaks, `~/.local/bin` shims, `/etc` drop-ins, user units — and an app whose official installer is strictly PER-USER (hermes-agent) belongs in a user unit that runs it at first login, never in `build.sh`, where running it as root installs under `/root` and ships nothing to any desktop user. Procedure and the pre-push verification: `references/rebase-and-first-boot-verification.md` §7.

**A green build must never hide missing or broken software — the user's rule, stated as: problem with software → red build → no update → no problem.** A green build publishes, the host updates and reboots, and the user finds the app broken on a machine they can no longer trust. So in `build_files/build.sh` every install of SHIPPED software is unguarded: `curl | bash` installers, GitHub-release binaries, downloaded RPMs, `dnf5 install`, and the `enable_unit`/payload steps all abort the build on failure. There is NO "optional package" tier — `install_packages` retries one package at a time only to NAME the failures, then returns 1 (the required/optional case list was deleted for this reason). A dead release URL or a COPR that never reached `succeeded` is exactly what should go red. **One sanctioned exception: cliamp**, guarded on purpose with the user's ruling — it is a media player they actually use but not part of the desktop's function, so a dead release URL must not block an update carrying fixes for everything else. Two more deliberate tolerances that are NOT software: `install-system-flatpaks.sh` ends `exit 0` on purpose ("flatpaks don't matter" — it retries every boot and prints what failed), and `enable_unit` still SKIPS a unit that is not in the image (`docker.socket` is requested while the Docker stack is excluded). The rest of the `|| true` sites are cleanup: disabling base-image units/timers that may not exist, the stock-kernel removal (a later strict check catches a double kernel), CJK font removal, `restorecon` when the tool is absent, and log-only lines. When adding anything new, match that split rather than reaching for `|| echo "warning: …"`.

When the user says "we should add X to the image", the deliverable is an item-by-item
plan (file, line range, one-line reason each) with **no edits until they say go** — this
user runs the build and the push themselves; the agent drafts and verifies. Establish
these facts read-only first:

1. **Availability + release.** `dnf5 repoquery --available --qf '%{name} %{evr} [%{reponame}]' <pkg>` on the running host (its repos mirror the image's). Confirm the release with `rpm -E %fedora` — NOT the release the Containerfile comment claims, since `base-main:latest` moves.
   - **For a package that lives in a COPR the host does NOT have enabled, query the repo ad hoc — never `copr enable` it to look:** `copr enable` writes `/etc/yum.repos.d` on a box whose `/usr` is read-only and whose repo list is part of the delivered state. Use a throwaway repo + cache instead:
     ```bash
     dnf5 --setopt=cachedir=<scratch>/dnfcache \
       --repofrompath=<name>,https://download.copr.fedorainfracloud.org/results/<owner>/<project>/fedora-<N>-x86_64/ \
       --repo=<name> repoquery --available --qf '%{name} %{evr}\n' <pkg>
     ```
     Nothing lands outside the scratch cache, and a hit proves the repo metadata is live (not just that a build once succeeded).
   - **Check the package's RUNTIME deps against the running host before proposing the install** — the host is the same image family, so one loop is the cheapest proof they are already satisfied. Resolve each requirement by PROVIDES, never with a bare `rpm -q`: most of a binary package's `Requires` are library provides (`libpulse.so.0()(64bit)`) and `rpm -q 'libpulse.so.0()(64bit)'` answers "no such package" for every one of them — measured, a 25-line MISSING list that was entirely fiction. Use `rpm -q --whatprovides`, and for `/usr/bin/...` entries fall back to a file-existence check:
     ```bash
     for p in $(rpm -qp --requires <pkg>.rpm); do
         owner=$(rpm -q --whatprovides "$p" 2>/dev/null | head -1)
         [ -n "$owner" ] && printf '%-40s <- %s\n' "$p" "$(rpm -q --qf '%{NAME}-%{VERSION}-%{RELEASE}' "$owner")" \
                         || echo "UNRESOLVED: $p"
     done
     ```
     A missing **`Recommends`** (a weak dep, e.g. `iw` for a Wi-Fi tool) is NOT a blocker: dnf5 pulls weak deps by default when a repo offers them.
   - **An app's own COPR is enabled only long enough to install from it:** `dnf5 -y copr enable <owner>/<app>` → install → `dnf5 -y copr disable <owner>/<app>`. Only the omedora COPR stays enabled, because its package helpers consume it at runtime; nothing consumes an app repo on demand once the app is baked in. Locate the insertion point in the app-install region of `build_files/build.sh` (next to the brave / cliamp / hermes-desktop blocks), not in the resolved Omarchy package lists — those are synced from the fork and would revert the addition.
   - **Decide the app repo's `auto_prune` deliberately.** `api_3/project?ownername=…&projectname=…` answers it, and with `auto_prune: true` COPR eventually prunes the RPM out of the repo. An UNGUARDED `dnf5 install -y <app>` then fails the whole image build — including the weekly scheduled run — while a guarded install (warning-and-continue, like the hermes-desktop / cliamp blocks) ships an image that quietly lacks the app. Default to the unguarded install, because a missing app should be loud, and turn auto-prune off for that project; only guard it if the user prefers a build that survives a dead repo.
   - **When they say the package "used to be in the image and I removed it", find the removal before planning — and expect the reason to be elsewhere.** A `-S <pkg>` hit in the flagship repo is often a false positive (`hurunagus-hyprland`'s only `rclone` match is `.github/workflows/build-disk.yml`, CI installing it on the RUNNER to upload disk images to S3), the real history is usually in a sibling line (bluebuild `recipes/recipe.yml` `dnf: packages:` vs ublue/bootc `build_files/build.sh`), a commented-out entry is what "removed" looks like, and the removal commit rarely says why. Read the user's shell history for the actual failure (`grep -h <pkg> ~/.bash_history ~/.zsh_history`) — that is where the diagnosis lives, and it usually is NOT the package's fault.
2. **Read the RPM without installing it.** `dnf5 repoquery --location <pkg>` → `curl -O` into the scratch dir → `rpm2cpio <pkg>.rpm | cpio -idm` to extract; `rpm -qpl` / `rpm -qp --scripts` for files and scriptlets. Read the shipped unit files, config template and job scripts. This is the step that catches a package whose defaults cannot work on this image.
   - **Then RUN it from the extracted tree whenever the package's value is behavioural** — a viewer, a CLI or a mount helper usually starts straight from the scratch dir against the user's real config and files, which answers "is this actually useful here?" with nothing installed and no rebuild. This user asks for it by name ("lets test it in a scratch dir") before agreeing to bake something in, and it is far cheaper than a 20-30 minute image build. When `ldd <binary>` reports a missing library, fetch the providing package the same way (`dnf5 repoquery --available --whatprovides 'libX.so.N()(64bit)' --qf '%{name}'`) and put its extracted `usr/lib64` on `LD_LIBRARY_PATH` — do NOT conclude the package cannot be tested. Launch it on the live session with `scripts/wayland-env.sh` and verify from pixels (see §"Driving the live desktop from an agent shell").
3. **Do its defaults even fire here?** Check the tool's default target against the real fstype: `stat -f --format=%T /` is `overlayfs` (composefs) while `/var`, `/etc`, `/sysroot`, `/var/home` are btrfs subvolumes of ONE device. A tool defaulting to `/` will no-op **and exit 0**, so it reads as success. Pick the replacement path from `findmnt --types btrfs` rather than assuming.
4. **Find the override seam.** Sysconfig-era packages source `/etc/sysconfig/<name>` and then `/etc/default/<name>` — the LAST one wins, so ship your own `/etc/default/<name>` from `system_files/` and leave the rpm-owned file pristine. Plain systemd packages want a `.d/` drop-in or a preset.
5. **Enumerate the enabling step separately from the install.** `systemctl` calls made by a package's own refresh script are silenced inside a container build, so scriptlet-generated schedules (timer drop-ins) do not exist yet: run the package's generator once at build time AND enable the unit explicitly through the guarded `enable_unit` wrapper.
6. **State what you are deliberately NOT adding** and why (extra timers the package drags in), plus the post-deploy verification commands.

Worked example with the full config table, the generated-schedule mechanics and the
checks: `references/btrfs-maintenance.md`. When the package's whole point is a
FILE-MANAGER mount (cloud drives, sync clients), the verdict, the probe and the mount
shape are in `references/cloud-storage-mounts.md`.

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

## Base-image version drift (2026-11)

`FROM ghcr.io/ublue-os/base-main:latest` + `--pull=newer` means the Fedora MAJOR version can move under you on any build: ublue flipped `base-main:latest` from `44.20261102.0` to `45.20261108.23` within one week, so a CI run suddenly resolved 481 fc45 NEVRAs (`dnf5`/COPR chroot `fedora-45-x86_64`) and published a Fedora 45 image while the host was still F44. **Diagnose from evidence, not the tag string:** check the base's OCI version label (`skopeo inspect --no-tags docker://ghcr.io/ublue-os/base-main:latest | jq .Labels["org.opencontainers.image.version"]`) and confirm in the image (`podman run --rm <img> rpm -E %fedora; rpm -q fedora-release`). A handful of stale `fc44` packages in an otherwise-fc45 image is normal — they are inherited ublue base/vendored deps (jemalloc, jsoncpp, libvisual, tini-static, zimg, ublue-os-luks), not a build bug. Rebase implication: this is a Fedora MAJOR upgrade for the host, so warn the user rather than treating it as a routine update. `base-main` carries stable (`44`) and dated (`45-20261108.24`) tags for pinning when reproducibility is wanted; the Containerfile comment already flags this.

## Cross-DE/DM rebase helper (`hurubase`, 2026-11)

→ Moved to `references/hurubase.md` — the hurubase cross-DE/DM rebase helper: mechanics, prompts, state, the mock+real test seam. Load that file when working on this.

## Pushing a work branch into one of these repos

**Check `git config user.email` before any commit that will be pushed — the git identity
is per-repo here.** Every checkout carries its own value (the `thord.workspaces` plugin is
`wegweg7979 <<user-email>>`, while a scaffolding clone can be configured
with a build identity), so read the per-repo value rather than assuming one; amend a wrong
author with `git commit --amend --author='wegweg7979 <…>' --no-edit` instead of shipping it.

**Confirm the remote is the user's before promising a push.** `git remote get-url origin`
— a checkout cloned from someone else's repo (the `thord.workspaces` plugin points at
`McNutty/omarchy-workspaces`) cannot be pushed at all, so a commit there stays local until
it has a fork under `wegweg7979`. A `git status -sb` line with no `...origin/<branch>`
tracking ref is the same signal: there is nothing to push to. Say which repo is local-only
rather than reporting a push that cannot happen.

**A checkout with no remote AND no upstream repo is a PUBLISH decision, not a push — ask, in
one line, do not create it.** "Push whatever needs pushing" authorises the pushes of work in
flight; it does not authorise bringing a new public repo into existence under the user's
account, which is a one-way visibility decision on an unfinished app (and it takes the COPR
+ image-bake decision with it, since the packaging fetches from that remote). The correct
answer is "repo A pushed (sha, run id) / repo B is local-only, no remote and no GitHub repo —
create it?". Check with `gh repo view <owner>/<name>` before assuming one exists: an empty
exit there plus an empty `git remote -v` is the signal.

**On a push to `main` the image repo runs ONE workflow — say so, and do not imply more.**
`build.yml` fires (minus `paths-ignore: ['**/README.md']`); `build-disk.yml` is
`workflow_dispatch` only (with an optional S3 upload), so no ISO/qcow2 is built and no S3
object is written unless it is dispatched deliberately. So "push whatever needs pushing and
trigger the builds" resolves to: commit + push `main` in `~/hurunagus-hyprland`, confirm the
run exists for that sha, watch it to a conclusion, then report what actually fired (and name
what did NOT: a disk build, a COPR build) — the user asked for the builds, so an omission
left unnamed reads as a silent skip.

**A failed registry cache export must never discard a good image, and the build recipe now guards that itself.** `podman build` exits 125 for a cache-push failure (`failed pushing cache … locating image with ID …: image not known`) exactly as it does for a real build error, and the workflow then skips Tag/Push/Sign so NOTHING publishes — measured twice in two dispatches. The Justfile's `build` recipe therefore inspects its own tag after a failure: tag present means only the cache failed (warn, continue, publish), tag absent means a real failure (exit 1). So an image run that is dead on a cache error now means the GUARD is missing from the Justfile — re-running is the fallback, not the fix. Verify such a guard by faking `podman` (build exits 125; `image exists` 0 or 1) round both branches, and keep `just --unstable --fmt --check` plus `bash -n` on the extracted recipe body green before pushing it.

**Never `rm -rf` a checkout until its commits are proven to exist elsewhere.** A leftover
clone can have NO remote at all (`git remote -v` empty) with the only unique commit being
one you just made, and deleting it loses that commit permanently. Order: `git remote -v` →
`git log --oneline origin/<branch>..HEAD` where a remote exists, and `git ls-remote origin
<branch>` to see what the remote really holds → for anything unreachable, `git bundle
create <file>.bundle --all` FIRST → prove the bundle by cloning from it into the scratch
dir and checking the tip commit is present → then delete. It is one file, and it turns an
irreversible deletion into a reversible one.

Before pushing ANY branch that is not the repo's own build branch, read each
`.github/workflows/*.yml`'s **whole** `on:` block — never a first-N-lines window.
`sed -n '1,18p' … | grep -A12 '^on:'` cut off `copr-build.yml`'s `branches: [omedora-4]`
filter, which is exactly the line that decides whether the push publishes COPR
packages, and the wrong all-clear is the dangerous direction. What the fork's
workflows actually do:

- `copr-build.yml` — `on: push` **scoped to `omedora-4`** plus a spec-payload `paths:`
  filter, so a side branch cannot submit a COPR build. This is the one that matters:
  `wegweg7979/omedora-4` is the repo the running images consume.
- `test.yml` — also `omedora-4`-scoped, so a side branch does not run it.
- `i18n-sync.yml` — unscoped `on: push`, so it WILL run: it lands an `i18n-sync`
  branch/PR, never writes into the pushed branch, and no-ops when its translation
  secrets are absent.
- `i18n-check.yml` — `pull_request` only.

A new branch is safe by construction — it cannot alter the default branch — so push it
and prove it from the remote rather than from the push output: `git ls-remote origin`
shows the new ref AND the untouched default-branch sha in one listing, then
`gh run list -R <owner>/<repo> --limit 5` shows whatever actually fired. When the user
says "it's on a separate branch so it's safe to push, I assume" the honest answer is the
measured one — name the workflows that fire and the one live side effect that would have
been a problem, rather than agreeing.

On `omedora-4` the push is also the ONLY way a fix reaches the COPR: a build carries the
commit it is pinned to (`--commit <github.sha>`, self-sourced packages built from
`git archive` of that ref), so an unpushed local fix cannot be built by a push OR a
dispatch — the dispatch would simply build the old remote tip. When the user says "trigger
the build for my fix", push the ref first and say so; the mechanics are in
`references/omedora-copr.md` §"Which commit a build actually carries". **Then gate the image build on the COPR build reaching `succeeded`** — the image CI re-resolves the repo on every run (`OMEDORA_BUST`), so triggering it while the COPR build is still `running` bakes the PREVIOUS NEVRA and the host keeps the old payload on a green build (the ordering race in `references/omedora-copr.md` item 4). Poll `api_3/build/list?…&limit=2` until neither build is `running`, then push `main` (which is the trigger — `build.yml` has no separate dispatch requirement) and prove the run exists for that sha.

**A fork fix plus its image-side bake is TWO pushes in TWO repos — never let "the push is done" stand for the set.** After the `omedora-4` push, the matching image commit (the `build_files/fedora.toml` bake) is still local until you push `main` in `~/hurunagus-hyprland`; leave it local ONLY deliberately (for the COPR gate above) and name its sha in the same report, so the user is not the one who discovers the gap. When they later ask "did you push", answer PER REPO from the real remote, not from memory and not from local tracking refs (those only move on a fetch/push here): `git ls-remote origin <branch>` for each repo, `git log --oneline origin/<branch>..<branch>` for what is still missing, `gh run list -R <owner>/<repo> --limit 8 --json headSha,status,conclusion,event,createdAt` to see which sha the CI actually ran on, and the COPR `api_3/build/list` state for what the fork push published. The honest shape of the answer is "repo A landed (sha, CI, build state) / repo B is still local (sha)" — a single "yes" hides the half that did not go.

**A bare go with no context ("do the pushes and trigger the builds required") arrives in a FRESH
session/thread that holds none of the drafting conversation — reconstruct it from the CHECKOUTS, not by
asking.** The deferred work is uncommitted WORKING-TREE changes by design, so `git log @{u}..HEAD` is
empty and tells you nothing: `git status -sb` in `~/omedora-inspect` (a dirty `bin/**` or `install/**`
is the self-sourced COPR trio) and in `~/hurunagus-hyprland` (a dirty `build_files/fedora.toml` is the
bake that pairs with it) is what identifies the set. Then read the last session's tail for the agreed
shipping order and the gate — the drafts were left uncommitted precisely so the order stays open. Do not
re-derive the order, and do not ask the user to re-explain what they already approved.

**Fetch before pushing `main` in these repos — the README is edited in the GitHub web UI, so the
remote moves under you.** A `git push origin main` in the image repo came back
`! [rejected] … (fetch first)` while five commits sat on the remote. Recovery, in order:
`git fetch origin` → `git log --oneline HEAD..origin/main` → `git diff --name-only HEAD...origin/main`
(confirm no overlap with the files you touched) → `git rebase origin/main` (your commit is
unpublished, so nothing shared is rewritten) → re-run the syntax gates → push again. A local
`main` that matched `origin/main` at the last fetch proves nothing.
**A docs-only push then produces NO run at all**: `build.yml` carries
`paths-ignore: ['**/README.md']`, so a missing run after a README change is the filter working,
not a broken trigger. Check `git show --stat HEAD` before blaming the workflow.

**Verifying a PUBLISHED image: pull unconditionally, then confirm WHICH image you
are reading.** A probe gated on `podman image exists <img> ||` inspects whatever
`:latest` podman last pulled, and a local tag from an earlier verification makes
that gate pass while reading the OLD build — measured: a green run pushed a new
digest at 22:16 while the local tag still held the 17:26 image, so an in-image
probe reported "the widget is missing" and the payload's absence was pure stale
cache. The pull is also slower than a default foreground timeout (run it
backgrounded with notify). Before trusting anything read inside the image, match
`podman image inspect <img> --format '{{.Id}} {{.Created}}'` against
`skopeo inspect --no-tags docker://<img> | jq -r .Digest` and the version label
(`org.opencontainers.image.version` = `latest.<date>-<sha>`) — the sha is what
proves the run you watched is the image you are inspecting.

## Driving the live desktop from an agent shell

GUI work on these boxes — launching a viewer, screenshotting a claim, proving a window
actually rendered — needs the compositor's environment, which is exported to its
CHILDREN and never to a fresh shell:

```bash
eval "$(bash scripts/wayland-env.sh)"   # WAYLAND_DISPLAY, XDG_RUNTIME_DIR, HYPRLAND_INSTANCE_SIGNATURE
```

- **On a REMOTE host over ssh the `/proc` scan has nothing to find** — a fleet box can
  sit with zero Wayland clients. Read the two facts off `/run/user/<uid>/` instead:
  the socket (`wayland-1`) and the compositor's signature directory
  (`hypr/<signature>`). Launch through the user manager so the app inherits a real
  session bus and audio (mpv, cava and `pactl` all need it), and get the logs and a
  clean stop for free:
  ```bash
  systemd-run --user --collect --unit=<app>-test \
    --setenv=XDG_RUNTIME_DIR=/run/user/1000 --setenv=WAYLAND_DISPLAY=wayland-1 \
    --setenv=HYPRLAND_INSTANCE_SIGNATURE=<sig> /path/to/<app>
  journalctl --user -u <app>-test -n 25   # then: systemctl --user stop <app>-test
  ```
  Copying a freshly built binary over is `scp` + an `md5sum` on both sides; confirm
  the window with `hyprctl -j clients` (class/title/size) rather than the app's exit.
  Stopping the unit is not optional — an audio app left running plays into the
  user's speakers from a machine they are not sitting at.

- **Never improvise the discovery.** `pgrep -f 'quickshell|Hyprland'` plus the first
  readable `/proc/<pid>/environ` returns a process that has `XDG_RUNTIME_DIR` but NOT
  `WAYLAND_DISPLAY`, and then `grim`, `hyprctl` and every Qt/GTK app fail with
  `failed to create display` — which reads as a broken tool rather than a missing
  variable, and costs a re-diagnosis every time. The script scans `/proc` for a process
  owned by the current user whose environ CONTAINS `WAYLAND_DISPLAY`; confirm it with
  `hyprctl -j monitors` before trusting it.
- **If the user is sitting at the machine, ASK FIRST.** "Is the panel open, what does it say?" is one word of their attention and beats a screenshot, a `/proc` scan and a scratch-profile rerun every time — measured the other way round: five minutes of forensic probing to answer a question their eyes already had, which they called out. Pixels and CDP are for when nobody is there to look (remote box, away from keyboard, or verifying after the fact).
- **Prove GUI claims from pixels, not exit codes.** `hyprctl clients` gives
  class/title/size/at (window existence); `grim <file>` + `vision_analyze` on the PNG is
  how you verify what is actually rendered — that a gallery shows real previews rather
  than placeholder icons, or which entries a file manager's sidebar really lists. A live
  process is not a rendered window.
- **Measure colour; never report a colour defect off a vision description.** The model
  reads a small amount of a soft accent as "white/grey/monochrome" — it called a
  correctly-themed window "entirely greyscale" while the render carried the theme's
  `#7aa2f7` in 105–334 px. Before claiming an accent or theme is missing, count pixels
  (`PIL`: most-common colours plus a blue-dominant filter, `B > max(R,G) + 25`) and quote
  the hex and the count. The description is reliable for layout, text and clipping; not
  for hue.
- **Drive a GUI you cannot click through the app's OWN key bindings, with `wtype`.**
  `hyprctl activewindow` first (a freshly launched app is usually already focused), then
  `wtype -M ctrl -k l -m ctrl` (the app's Ctrl+L), `wtype 'query text'`, `wtype -k
  Return`. That proves a search-box → backend → list path with no mouse at all. A UI
  whose rows are `TapHandler`-only has NO keyboard path, so launch such an app in a mode
  that needs no click (its CLI flag or URL argument) and test the click separately.
- **`hyprctl dispatch` speaks Lua on this Hyprland line.** The old string form
  (`hyprctl dispatch focuswindow class:<cls>`) dies with a Lua parse error
  (`')' expected near 'class'`); dispatchers are `hl.dsp.*` (`hl.dsp.exec_cmd`,
  `hl.dsp.focus`), and a focus call needs the window's `address` from `hyprctl -j
  clients`. Check `hyprctl activewindow` before dispatching anything — the window you
  just launched is normally focused already, so the dispatch is usually unnecessary.
- **For a stateful GUI, reach the state BEFORE capturing.** A screenshot taken at the
  wrong moment is a false defect report: a player's first capture landed during a 15 s
  resolve and showed the raw URL as the title and `0:00 / 0:00`. Poll the app's own
  authority — its IPC socket, its log, its state file — until what you are proving is
  true, then `grim`, and verify the image before sending it to the user. For an
  mpv-backed player that authority is mpv's JSON IPC socket (`--input-ipc-server`):
  `time-pos` advancing plus a populated `audio-out-params` (`samplerate`,
  `channel-count`) is the proof audio is flowing, where a window title saying "playing"
  is not. Probe: `scripts/mpv-ipc-probe.py`.
- **Stop a test instance when the check is done** — the user is often away, and leaving
  audio playing on their session is an intrusion. Kill by exact name or with the
  `/proc`-scanning script (never `pkill -f` from an agent shell, see below), and if a
  sink-input is still active afterwards, name its owner before touching it: it is
  usually their own player, not yours.
- **Sweeping the test artifacts afterwards is two cleanups, and one of them can break
  your own shell.** On the remote box the copied binary lives in `~/.cache/<app>-test` —
  remove that directory and confirm it is gone; a test started with `systemd-run
  --collect` leaves NO unit behind, so do not report a stopped unit as still present.
  In the scratch dir, keep `hermes-snap-*.sh` — it is this session's environment
  snapshot, rewritten by every terminal call, and deleting it kills the shell for the
  rest of the conversation — plus any venv you will reuse (the `coprvenv`). The
  scratch pruner can still remove that venv (and an extracted source tree) mid-session
  while a long build runs; it is one `python3 -m venv` + `pip install copr` to bring
  back, so recreate it and carry on rather than reading it as a broken token. Clear the
  rest, then report `du -sh` and the entry count before→after rather than a list of
  names.
- **Launch long-lived GUIs with `terminal(background=true)`** — `&`, `setsid` and
  `nohup` wrappers are refused, and the app must outlive the call.
- **Running a GUI app from a CONTAINER onto the live session needs four things, and each
  absence reads as an app bug.** `--device /dev/dri` (no device → Mesa cannot create a
  screen and no window appears), `--shm-size=2g` (podman's default 64 MB `/dev/shm`
  starves Chromium: its dynamic imports fail with `net::ERR_INSUFFICIENT_RESOURCES`, the
  page half-mounts and a modal spins forever), the compositor's socket
  (`-v /run/user/<uid>:/run/user/<uid>` + `WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR`), and its
  audio (`-v ~/.config/pulse:…:ro` + `PULSE_SERVER=unix:/run/user/<uid>/pulse/native`).
  Recipe: `scripts/container-gui-live.sh`. Two traps: **recreating the container discards
  every package `dnf install`ed into it** (the next build then dies on a missing `-devel`
  component — not a regression), and its `/dev/shm` size, not its fd limit or memory cap
  (measured fine at `nofile 524288`), is the one that bites.
- **Before killing a GUI process, check whose it is.** `ps -eo pid,etime,args` — a long
  `etime` on `/usr/bin/<app>` is the USER's own running instance beside your test build
  (measured: 38 minutes vs a 2-minute test), and leaving theirs alone matters more than a
  clean sweep. `podman exec <ctr> pkill -x <app>` is namespace-scoped and cannot reach
  theirs; from the host, kill by pid.
- **For a page inside an embedded engine, read the engine's console instead of guessing at
  CSS or the user agent.** Add `--remote-debugging-port=9222` to
  `QTWEBENGINE_CHROMIUM_FLAGS`, then `scripts/cdp-page-probe.py <port>` (frame tree +
  per-frame geometry; `--errors` reloads, clicks and prints the deduped
  exceptions/log entries). The port appears only once a view has been instantiated, and
  subframes need `Page.createIsolatedWorld` — they are not `/json` targets.
- **A file-manager default that looks "not installed" is usually a Flatpak:** its
  `.desktop` lives under `/var/lib/flatpak/exports/share/applications/`, so
  `ls /usr/share/applications | grep -i <app>` finds nothing while the default works
  fine. Check `flatpak list --app` before declaring a handler broken.
- Parsing `hyprctl -j` belongs in a FILE, not an inline `python3 -c` (pitfall 12f):
  quoted f-strings inside a shell command die with `unexpected character after line
  continuation character`.
- **When a screenshot diff IS the evidence, diff only a region no window covers.** A whole-output
  `grim` frame measures whatever the user's windows are doing: a chat window streaming its own tool
  output moved a 35 % pixel delta on the monitor under test and read as a failed wallpaper revert,
  while the wallpaper-only strip below that window was pixel-identical (0.1 %, and 0.0 % on the 12 px
  gutter). Crop to that strip — the gap a tiled layout leaves — and quote the crop, never the full
  frame. `hyprctl layers` answers "which surface is on top, and is mine still mapped" with no pixels
  at all, and is the stronger claim. Probe: `scripts/window-rect.py <class>` prints the
  window's `x,y WxH` ready for `grim -g`, and warns when two windows match, so the crop
  rectangle is never hand-built from pasted geometry (a two-window session prints two rects
  and the shell then feeds `grim` a mangled string — `invalid geometry`).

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
