#!/bin/bash
#
# L3 live-upgrade gate: an existing user on the published release takes the
# next release through `omarchy update`. Runs as root INSIDE a PID 1 systemd
# container (the L4 base image); run-upgrade-live.sh boots it.
#
#   1. install the PUBLISHED release: the old checkout's install-4.sh (mounted
#      at $OLD_REPO) against the live COPR, with no overlay
#   2. opt into XR the way a user does (hypxrland-omedora + hyprshare from the
#      live COPR), when OMEDORA_UPGRADE_XR=1 (default)
#   3. overlay the candidate repo ($OMEDORA_TEST_LOCAL_REPO, priority 1) and run
#      the INSTALLED (old) `omarchy update` twice, as a user would
#   4. assert the core RPMs are the candidate build, the candidate's packages
#      won, the XR stack moved with Hyprland, `dnf check` is clean, no pacman
#      leaked, and the new release's base packages arrived
#
# Env:
#   OLD_REPO                  old checkout (default /repo-old)
#   OMEDORA_TEST_LOCAL_REPO   candidate repo inside the container
#   OMEDORA_TEST_EXPECT_TAG   git<sha7> of the candidate core RPMs
#   OMEDORA_UPGRADE_XR        1 (default) to install and check the XR stack
#   OMEDORA_UPGRADE_EXPECT    space-separated name=substring checks after the
#                             update (e.g. "hyprland-no-session=0.57.2")

set -euo pipefail

REPO="${REPO:-/repo}"
OLD_REPO="${OLD_REPO:-/repo-old}"
LOCAL_REPO="${OMEDORA_TEST_LOCAL_REPO:?candidate repo required}"
EXPECT_TAG="${OMEDORA_TEST_EXPECT_TAG:?candidate core tag required}"
XR="${OMEDORA_UPGRADE_XR:-1}"
read -r -a expect <<<"${OMEDORA_UPGRADE_EXPECT:-}"

fail() { echo "UPGRADE GATE FAILED: $*"; exit 1; }

if [[ ! -d /run/systemd/system || ! -S /run/dbus/system_bus_socket ]]; then
  fail "needs PID 1 systemd and a system bus; run through run-upgrade-live.sh"
fi

su omedora -c "OMEDORA_PLAN_AUTOCONFIRM=1 bash $OLD_REPO/omedora/install-4.sh" >/tmp/install.log 2>&1 \
  || { tail -20 /tmp/install.log; fail "published install"; }
echo "published install ok: $(rpm -q omedora) $(rpm -q hyprland-no-session)"

if [[ $XR == "1" ]]; then
  dnf install -y --setopt=install_weak_deps=False hypxrland-omedora hyprshare >/tmp/xr.log 2>&1 \
    || { tail -20 /tmp/xr.log; fail "published XR install"; }
  echo "published XR ok: $(rpm -q hypxrland hyprshare omarchy-hyprland-titlebars-hypxr | tr '\n' ' ')"
fi
rpm -qa --qf '%{NAME} %{EVR}\n' | sort >/tmp/before.txt

bash "$REPO/omedora/test/fedora/lib/local-repo-overlay.sh" "$LOCAL_REPO"

printf 'Defaults:omedora !authenticate\n' >/etc/sudoers.d/zz-omedora-test-noauth
chmod 0440 /etc/sudoers.d/zz-omedora-test-noauth
env="OMARCHY_PATH=/usr/share/omarchy OMEDORA_COPR_REPO_ID=omedora-local"
for run in 1 2; do
  su omedora -c "$env timeout 1800 omarchy-update -y" >/tmp/up$run.log 2>&1 \
    || { tail -40 /tmp/up$run.log; fail "omarchy update run $run (rc=$?)"; }
  echo "omarchy update run $run ok"
done
rpm -qa --qf '%{NAME} %{EVR}\n' | sort >/tmp/after.txt

for pkg in omedora omedora-settings; do
  from=$(dnf repoquery --installed --qf '%{from_repo}\n' "$pkg" | head -n1)
  [[ $from == "omedora-local" ]] && rpm -q "$pkg" | grep -qF "$EXPECT_TAG." \
    || fail "$pkg is $(rpm -q "$pkg") from $from, want $EXPECT_TAG from omedora-local"
done
echo "core RPMs are the candidate $EXPECT_TAG build"

# Every managed package the candidate repo holds that is installed must be the
# candidate's build (priority 1 must win everywhere, not just for the core).
# The updater only names managed RPMs; anything else (the HypXR bundle) moves
# only when a dependency forces it, so a lag there is reported, not failed.
managed=$(OMARCHY_PATH=/usr/share/omarchy python3 /usr/bin/fedora/managed_packages.py 2>/dev/null) \
  || fail "managed package resolution failed after the update"
mismatch=0
while read -r name evr; do
  installed=$(rpm -q --qf '%{EVR}\n' "$name" 2>/dev/null | head -n1) || continue
  [[ -n $installed ]] || continue
  [[ $installed == "$evr" ]] && continue
  if grep -qxF "$name" <<<"$managed"; then
    echo "  $name installed $installed, candidate $evr"
    mismatch=1
  else
    echo "  WARN (unmanaged, dependency-driven only): $name installed $installed, candidate $evr"
  fi
done < <(dnf repoquery --repo omedora-local --qf '%{name} %{evr}\n' --latest-limit=1 2>/dev/null | sort -u)
(( mismatch == 0 )) || fail "installed managed packages lag the candidate repo"
echo "every installed managed candidate package is the candidate build"

if [[ $XR == "1" ]]; then
  rpm -q hypxrland hyprshare omarchy-hyprland-titlebars-hypxr hypxrland-omedora >/dev/null \
    || fail "the XR stack lost a package: $(rpm -q hypxrland hyprshare omarchy-hyprland-titlebars-hypxr hypxrland-omedora | tr '\n' ' ')"
  echo "XR stack after update: $(rpm -q hypxrland hyprshare omarchy-hyprland-titlebars-hypxr | tr '\n' ' ')"
fi

for check in "${expect[@]}"; do
  name=${check%%=*} want=${check#*=}
  got=$(rpm -q --qf '%{NAME}-%{EVR}\n' "$name" 2>/dev/null || true)
  [[ $got == *"$want"* ]] || fail "$name is '${got:-not installed}', want *$want*"
  echo "$name ok: $got"
done

dnf check >/tmp/dnfcheck.log 2>&1 || { cat /tmp/dnfcheck.log; fail "dnf check"; }
echo "dnf check clean"

# A pacman invocation, not prose: upstream migration titles mention pacman
# ("Leave Firefox and Zen updates to pacman ..."), and the update prints them.
pacman_run='(^|[[:space:]/])(sudo +)?(pacman|omarchy-update-pacman|yay|paccache)(: | +-[A-Za-z])'
grep -qE "$pacman_run" /tmp/up1.log /tmp/up2.log \
  && { grep -hE "$pacman_run" /tmp/up1.log /tmp/up2.log | head -3; fail "pacman in the Fedora update path"; }
echo "no pacman in the update path"

if grep -nE 'Migration .* failed|migration.*FAILED|Failed to run migration' /tmp/up1.log /tmp/up2.log; then
  fail "a migration failed during the update"
fi
echo "migrations: up1 log tail:"
grep -iE 'migrat' /tmp/up1.log | tail -5 || true

echo "upgraded packages:"
diff <(cut -d' ' -f1 /tmp/before.txt) <(cut -d' ' -f1 /tmp/after.txt) | grep -E '^[<>]' | sed 's/^/  /' || true
echo "# L3 live-upgrade gate: ALL GREEN"
