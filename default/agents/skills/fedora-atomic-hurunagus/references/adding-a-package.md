# Adding a package or service to the image

Moved out of SKILL.md's body; the always-on rules stay there. Load this when the task is
"add X to the image", when pricing that change, or when deciding whether a `|| true` is
sanctioned.


**NEVER layer RPMs on a running system — no `rpm-ostree install`, no bootc layering, on any of this user's boxes.** They forbid it outright; the single exception they allow is Wi-Fi drivers on the mac. Every package reaches an image one of three ways: a `build_files/build.sh` install (trimmed via `EXCLUDED_PACKAGES`), a `build_files/fedora.toml` bake, or a pre-enabled COPR at build time — then rebuild → publish → rebase → reboot. So when a task looks like it needs a layered RPM, propose the IMAGE change and price it honestly (build + publish + reboot, and the update now rides the image release train) instead of reaching for `rpm-ostree install`. Things that do NOT need the image: Flatpaks, `~/.local/bin` shims, `/etc` drop-ins, user units — and an app whose official installer is strictly PER-USER (hermes-agent) belongs in a user unit that runs it at first login, never in `build.sh`, where running it as root installs under `/root` and ships nothing to any desktop user. Procedure and the pre-push verification: `references/rebase-and-first-boot-verification.md` §7.

**A green build must never hide missing or broken software — the user's rule, stated as: problem with software → red build → no update → no problem.** A green build publishes, the host updates and reboots, and the user finds the app broken on a machine they can no longer trust. So in `build_files/build.sh` every install of SHIPPED software is unguarded: `curl | bash` installers, GitHub-release binaries, downloaded RPMs, `dnf5 install`, and the `enable_unit`/payload steps all abort the build on failure. There is NO "optional package" tier — `install_packages` retries one package at a time only to NAME the failures, then returns 1 (the required/optional case list was deleted for this reason). A dead release URL or a COPR that never reached `succeeded` is exactly what should go red. **One sanctioned exception: cliamp**, guarded on purpose with the user's ruling — it is a media player they actually use but not part of the desktop's function, so a dead release URL must not block an update carrying fixes for everything else. Two more deliberate tolerances that are NOT software: `install-system-flatpaks.sh` ends `exit 0` on purpose ("flatpaks don't matter" — it retries every boot and prints what failed), and `enable_unit` still SKIPS a unit that is not in the image (`docker.socket` is requested while the Docker stack is excluded). The rest of the `|| true` sites are cleanup: disabling base-image units/timers that may not exist, the stock-kernel removal (a later strict check catches a double kernel), CJK font removal, `restorecon` when the tool is absent, and log-only lines. When adding anything new, match that split rather than reaching for `|| echo "warning: …"`.

**A compiled app is built in a throwaway stage, not in the final image.** Installing the
`-devel` packages into the final image can replace a runtime compatibility package it already
ships — on F45, `SDL2-devel` is satisfied by `sdl2-compat-devel` and swaps `sdl2-compat`
2.32.74 → 2.32.76. Compile in a `fedora:45`/target-release stage, `COPY --from` the binary,
and ship only the runtime libs the binary actually needs (`ldd` inside the final image proves
it). The `build.sh` inline-compile path is the fallback only for tiny apps whose `-devel` set
is provably removable — and even then run `dnf5 install --assumeno` first to see whether the
install swaps a package the image already carries.

When the user says "we should add X to the image", the deliverable is an item-by-item
plan (file, line range, one-line reason each) with **no edits until they say go** — this
user runs the build and the push themselves; the agent drafts and verifies. Establish
these facts read-only first:

**Intake: is this third-party project safe and sane to add?** Before any package work,
answer from evidence, not the README's feature table:

1. **Canonical source and release.** If the URL is a fork, check the API `fork`/
   `parent` and compare HEAD with upstream. A fork made for convenience is a build
   source, not a distribution — use upstream's releases/COPR unless you are
   deliberately patching. Check the license, whether the repo ships binaries
   (source-only is better), and that CI builds from tags and runs tests before
   publishing.
2. **Provenance and security.** Read the published security advisories and their
   patched versions; confirm the version you would bake is past every fix. Check
   release artifacts for signing/checksums (unsigned assets need a pinned hash or
   a source build), and grep `daemon`/`core` for hardcoded external hosts,
   telemetry, and `curl|bash`/`eval` in install scripts. A bridge may legitimately
   call a third-party API for icons/metadata — decide whether that egress is
   acceptable; an unusual commit author (bot/agent) is not a finding by itself,
   read the diff. Check data handling too: what the daemon logs and stores, at
   what permissions, and whether plaintext PII (recipients, message contents)
   lands in logs or backups — an encrypted store does not make a 0644 log safe.
3. **Runtime fit on this image.** Measure the closure in the published image
   (`dnf5 install --assumeno`), then install that exact RPM into the published
   image in a container and run the daemon under a private session bus; prove the
   listener/behavior it exists for. A green build must never be the first proof.

If the project fails intake, say so and stop — do not bake around a known
unfixed security issue or a feature the package cannot deliver. Record the
version, closure size, and smoke-test result with the plan so the next person
does not re-litigate it. For a third-party bridge, the RPM/Flatpak/AppImage
decision is in `references/desktop-integrations.md`.

**A tool that no repo carries (pypi/uv only) is a fourth delivery shape.** A python CLI
with no Fedora and no COPR package — `edge-tts` was one — gets vendored, never
pip-installed into `/usr/lib/python3/...`, because the next python minor bump orphans
site-packages and the tool dies on an unrelated update. The shape that works:

```bash
# in build_files/build.sh, base phase
dnf5 install -y python3-pip
python3 -m venv /usr/lib/hurunagus/<tool>
/usr/lib/hurunagus/<tool>/bin/pip install --no-cache-dir --disable-pip-version-check <tool>
test -x /usr/lib/hurunagus/<tool>/bin/<tool>            # unguarded: a missing tool must go red
echo "<tool>: $(/usr/lib/hurunagus/<tool>/bin/<tool> --version)"   # the build log records what was resolved
```

plus a two-line `system_files/usr/bin/<tool>` wrapper (`exec /usr/lib/hurunagus/<tool>/bin/<tool> "$@"`)
so every caller names one stable path. Prove the whole sequence inside the published
image before pushing (the same `podman run … <image> bash -lc '…'` pattern used above):
the venv path is exactly the thing a pip/venv change breaks. "No version was pinned"
is worth saying out loud — the build log line above is the only record of what shipped,
and pinning the version is the fix once the tool stops being incidental.

**Config an rpm owns with no drop-in directory gets patched at build time, with a guard.**
speech-dispatcher reads one `/etc/speech-dispatcher/speechd.conf` and has no `conf.d/`, so
the module registration is a `sed -i` in `build.sh` followed by `grep -q` for every line
it should have added: a sed that quietly matched nothing then fails the build instead of
shipping an image whose default voice is silently absent. Prefer a drop-in wherever the
daemon offers one — this is the fallback, and the grep is what makes it safe.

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
   - **Prove the PAIR in the PUBLISHED image, on BOTH images, before writing a line.** Two cheap reads answer whether the package is there on purpose and whether it is actually switched on: `rpm -q <pkg> && rpm -q --whatrequires <pkg>` plus `dnf5 repoquery --installed --qf '%{name}: %{reason}\n' <pkg>` (inside `podman run --rm --entrypoint /bin/bash <image> -lc '…'`), and `systemctl is-enabled <unit>` in that same container. A reason of **`Weak Dependency`** with an empty `--whatrequires` means the package is present BY ACCIDENT — name it (`EXTRA_PACKAGES` on the flagship, `build_files/lean/packages/*.txt` on lean) so it is an intent rather than a side effect of some Recommends. `is-enabled` answering **`disabled`** is the half that actually matters and is missing, since package presets do not fire in the build container: add `enable_unit <unit>` to that line's services group. Measured shape of this trap: the flagship shipped the daemon's rpm with its unit disabled while the lean line had neither, and on the box that reads as "the app is installed and nothing works".
   - **Never hand the user a static-tarball or other hand-rolled install for something the image will carry.** A hand-written `/etc/systemd/system/<unit>.service` overrides the packaged `/usr/lib/systemd/system/<unit>.service` after the rebase and keeps execing the old path, and binaries parked in `/var/opt` or `/usr/local` are invisible to `rpm -V`, `dnf5 remove` and the capability gate. When sudo on the box needs a password (it does on these hosts), stop at ONE prepared script — `write_file` it into the scratch dir and give a single `sudo bash <path>` line — and say plainly that nothing was installed, instead of walking them through sudo commands they must retype.
6. **State what you are deliberately NOT adding** and why (extra timers the package drags in), plus the post-deploy verification commands.

Worked example with the full config table, the generated-schedule mechanics and the
checks: `references/btrfs-maintenance.md`. When the package's whole point is a
FILE-MANAGER mount (cloud drives, sync clients), the verdict, the probe and the mount
shape are in `references/cloud-storage-mounts.md`.

## When a Flatpak is the wrong shape (the user's own apps)

"Could these all be flatpaks?" is a fair question that has a short answer: for this app
family, no — and the reason is structural, not effort. A Flatpak cannot do these, so the
app either gets worse or needs a rewrite of its integration:

- **writes the compositor's config or talks Hyprland IPC** (`hyprglaze`: injected Lua
  watcher + per-monitor daemons) — the sandbox cannot write `~/.config/hypr`;
- **is a headless daemon with a user unit** (`hcal`) — Flatpak has no daemon model;
- **reads the `/usr` payload and drives its own binaries under a pty/sudo**
  (`hurureplay`, `hururebase`);
- **needs keyring + whole-home access as a sync client** (the iCloud suite);
- **must be the default handler and the picker** (`flea`) — portals make a file manager
  second-class by design;
- **is a settings window for `~/.config/omarchy` + IPC** (`omacontrol`).

What is left would work only by bundling mpv/ffmpeg/yt-dlp/cava inside the sandbox (~+100 MB
runtime each, and no host mpv/VA-API), or is a 0.5 MB RPM that gains nothing
(`airgraph`, `radio-atlas`). All twelve together cost ~2.5 MB of image and are already
built and signed in their own COPRs, so the RPM path is both cheaper and the only one that
keeps the integration. Say that, name the six hostile patterns, and stop — do not offer a
manifest-per-app migration as if it were a size win.
