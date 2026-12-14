# Auto-update policy, and proving what a published image contains

Depth for two jobs that go together: changing the unattended-update policy of a
bootc line, and proving the change is in the image that got published. Load this
whenever a box restarts itself, reports a staged/queued update, or after any
`build.sh` edit that ships or overrides a systemd unit.

## The base enables an unattended reboot (every bootc-derived line)

- `quay.io/fedora/fedora-bootc` ships `/usr/lib/systemd/system-preset/85-bootc.preset`
  and `86-bootc-standard.preset`; the second is literally
  `enable bootc-fetch-apply-updates.timer`. **Neither preset file is owned by an rpm**
  (`rpm -qf` says "not owned by any package"), so package-list reasoning never sees
  them — inherited base *content*, invisible to any manifest. Read the image, not
  the package list.
- The unit itself IS rpm-owned (`bootc-1.17.x`) and is
  `ExecStart=/usr/bin/bootc upgrade --apply --quiet`. `bootc upgrade --help` on the
  box: *"--apply: Restart or reboot into the new target image."* Timer:
  `OnBootSec=1h`, `OnUnitInactiveSec=8h`, `RandomizedDelaySec=2h` — so a newly
  published image (a line whose tag moves on its own) restarts the machine 1-3 h
  after boot, with nobody asking. `bootc upgrade` WITHOUT `--apply` only stages;
  `ostree-finalize-staged.service` applies it at the next shutdown/reboot the user
  asks for.
- Diagnose from the journal as the plain user, no root: `journalctl -u
  bootc-fetch-apply-updates.service --since -7days` names the staged digest/version
  (`Queued for next boot: … Version: latest.<date>-<sha>`), and the self-initiated
  restart shows in that boot as `plymouth-reboot.service` plus
  `ostree-finalize-staged.service`. `bootc status` is useless here — it refuses
  without root (`error: Status: Preparing for write: Querying root privilege`), and
  `bootc status --json` is the same trap. `rpm-ostree status` prints the booted
  deployment, the tagged ref, and any older/staged one, unprivileged.
- Change the policy in the image, never on a host (`/usr` is read-only, and `/etc`
  edits die at the next rebase): a drop-in that clears the rpm's ExecStart and
  re-runs it without `--apply`
  (`bootc-fetch-apply-updates.service.d/10-no-auto-reboot.conf`: `[Service]`,
  `ExecStart=`, `ExecStart=/usr/bin/bootc upgrade --quiet`). Guard it with
  `if systemctl cat bootc-fetch-apply-updates.service >/dev/null 2>&1; then` so a
  base that stops shipping the unit degrades to a no-op instead of failing the
  build. The alternative shape is `systemctl disable
  bootc-fetch-apply-updates.timer` — pick it only when the line should never touch
  the registry unattended.
- **Always state the rollout lag.** Boxes still booted into the older image carry
  the old `--apply` service, so each one will self-reboot ONCE more to reach the
  fixed image. Offer the exits: update and reboot it themselves (`sudo rpm-ostree
  upgrade`, their own `reboot`), or `sudo systemctl mask bootc-fetch-apply-updates.timer`
  until then. Remotes cannot be rebooted from an agent session (polkit refuses a
  non-interactive reboot), so this is a hand-over block, not a step to promise.

## Proving a published image (do not trust the green check)

A successful `Build image` step proves the recipe ran, not that a file is inside
the artifact. Pull and read it:

```bash
podman pull -q ghcr.io/<owner>/<image>:<tag>
podman run --rm --entrypoint cat  <img> /usr/lib/systemd/system/<unit>.service.d/<drop-in>.conf
podman run --rm --entrypoint grep <img> -n 'ExecStart' /usr/lib/systemd/system/<unit>.service
podman run --rm --entrypoint sh   <img> -c 'ls -l /etc/systemd/system/timers.target.wants/'
```

Check all three sides of a unit override: the drop-in you shipped, the rpm's own
unit (still unmodified — that is the point), and the **enablement symlink under
`/etc/systemd/system/<target>.wants/`**. Enabled state lives in `/etc`, not `/usr`:
listing `/usr/lib/systemd/system/timers.target.wants/` and finding nothing is NOT
"the unit is disabled".

Tag/version movement, for the report: `skopeo inspect --no-tags
docker://…:<tag>` → `Digest` + `org.opencontainers.image.version`
(`latest.<date>-<sha>`, matching the pushed commit). `ghcr.io` still needs an
Accept that includes the OCI manifest/index type unless you let skopeo do it.

`gh` pitfall while gathering run data: `--json databaseId --template '{{.databaseId}}'`
renders ids in scientific notation (`4.9338608533e+10`), which silently breaks any
follow-up `gh run view <id>`. Use `--json … -q '.[] | "\(.databaseId) \(.status)"'`
instead.

## Verifying a systemd drop-in offline, before spending a build

`systemctl cat`/`show` refuse to work against a staged root ("Verb 'cat' cannot be
used with --root= or --image="), so fake the root and use `systemd-analyze`:

```bash
R=<scratch>/fakeroot; install -d "$R/usr/lib/systemd/system/<unit>.service.d"
cp /usr/lib/systemd/system/<unit>.service "$R/usr/lib/systemd/system/"
# write the drop-in into "$R/usr/lib/systemd/system/<unit>.service.d/"
SYSTEMD_LOG_LEVEL=debug systemd-analyze verify --man=no \
  "$R/usr/lib/systemd/system/<unit>.service" 2>&1 | grep -E 'DropIn Path|ExecStart'
```

The debug log must show `DropIn Path: <your file>` and an `→ ExecStart:` line
showing the reset. **A clean verify with no output is not evidence** — prove the
file is read by adding a throwaway drop-in in the same `.d/` with a bogus key and
confirming `Unknown key '<BogusKey>' in section [Service], ignoring` appears; then
remove it.
