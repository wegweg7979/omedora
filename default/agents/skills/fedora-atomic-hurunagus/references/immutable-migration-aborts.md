# Migrations that abort on the immutable host

Omarchy runs migrations at update time; a non-zero exit stops the queue and every later
migration stays pending. On an immutable host the usual cause is `omarchy-pkg-add` for a
package that is not baked — the helper answers "is not in the image … bake it into the image
build (fedora.toml / Containerfile) and rebase".

## Check the image's vendored map before booting a payload

- `build_files/fedora.toml` and `build_files/omarchy-base.packages` in the image repo are
  COPIES of omedora's `install/packages/fedora.toml` and `install/omarchy-base.packages`.
  A stale `source = "skip"` silently drops the package, and it only surfaces at boot when a
  Fedora-side migration calls `omarchy-pkg-add` for it and the queue dies.
- Diff by the `source` field, not by text (tomllib over both files). Every entry where the
  image says `skip` and omedora says `dnf` is a candidate break. Keep the intentional ones —
  e.g. `cliamp` is `skip` in the image because `build.sh` installs its GitHub release binary.
- Confirm with the image's own resolver before pushing:
  `python3 build_files/fedora-resolve.py --map build_files/fedora.toml --fedora-version 45
   --copr-out /tmp/c.txt build_files/omarchy-base.packages | grep '<pkg>'`
- The fix is to bake it (`source = "dnf"`, `names = [...]`, commit, push — that triggers the
  image build), not to leave the migration unblocked forever.

## Emergency unblock (temporary only)

    mkdir -p ~/.local/state/omarchy/migrations
    touch ~/.local/state/omarchy/migrations/<id>.sh

The marker dir comes from `OMARCHY_MIGRATION_STATE` (default above) and the marker name is
the migration's filename. Use it only so the rest of the queue can run, then fix the image —
the skipped migration never installs what it was meant to.

## Read the gate's polarity before assuming a migration runs

- `[[ "$(omarchy-distro)" == fedora* ]] && exit 0` means SKIP ON FEDORA. Most upstream 4.6
  hardware migrations are Arch-only expressed exactly this way.
- `[[ "$(omarchy-distro)" == fedora* ]] || exit 0` also skips (it exits when NOT fedora).
- Only a migration with no guard, or one whose guard continues on fedora, will call
  `omarchy-pkg-add` here. Audit those names against the resolved image list; auditing an Arch
  name against the map alone overstates risk, because most `pkg-add` calls sit behind
  Arch-only gates.
- A `pkg-add` that runs only when a runtime probe fails (e.g. `/usr/bin/python3 -I -c 'import
  yaml'`) is not a risk when the probe passes — run the probe on the host before flagging it.

## After the 4.6 payload: per-user mise pins

The 4.6 agent policy empties the system mise tools file (`/etc/mise/conf.d/omarchy-tools.toml`),
so tool shims stop resolving ("No version is set for shim: gh"). Re-pin per user:
`mise use -g gh@2.106.1` (writes `~/.config/mise/config.toml`). Every box that rebases needs
this, and it is expected behaviour from the policy, not a broken tool.
