#!/bin/bash
#
# Host runner for upgrade-live-verify.sh: boots the L4 base image under
# systemd, mounts this checkout (/repo), an older checkout of the published
# release (/repo-old) and a candidate repo (/opt/omedora-repo), then runs the
# live-upgrade gate.
#
#   OMEDORA_LOCAL_REPO_DIR=<candidate repo> \
#     omedora/test/fedora/run-upgrade-live.sh <old-checkout> [--keep]
#
# The candidate repo must hold this checkout's HEAD core RPMs (see
# lib/local-repo.sh). OMEDORA_FEDORA_RELEASE picks the release (default 44);
# OMEDORA_L3_CTR and OMEDORA_DNF_CACHE_VOL give private names. Extra env for
# the gate (OMEDORA_UPGRADE_XR, OMEDORA_UPGRADE_EXPECT) passes through.

set -euo pipefail

REPO=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)
. "$REPO/omedora/test/fedora/lib/release.sh"
. "$REPO/omedora/test/fedora/lib/local-repo.sh"
. "$REPO/omedora/test/fedora/lib/systemd-container.sh"

old=${1:?usage: run-upgrade-live.sh <old-checkout> [--keep]}
old=$(cd -- "$old" && pwd)
keep=false
[[ ${2:-} == "--keep" ]] && keep=true

if ! reason=$(local_repo_core_status); then
  echo "The candidate repo does not hold HEAD's core RPMs: $reason" >&2
  exit 1
fi

ctr="${OMEDORA_L3_CTR:-omedora-l3-upgrade-live$OMEDORA_RELEASE_SUFFIX}"
cache="${OMEDORA_DNF_CACHE_VOL:-omedora-dnf-cache$OMEDORA_RELEASE_SUFFIX}"
systemd_base_ensure
$keep || trap 'podman rm -f "$ctr" >/dev/null 2>&1 || true' EXIT
podman volume exists "$cache" || podman volume create "$cache" >/dev/null
echo "Booting $SYSTEMD_BASE_IMAGE as $ctr (old: $old, candidate: $OMEDORA_LOCAL_REPO_DIR)"
systemd_container_run "$ctr" -v "$REPO:/repo" -v "$old:/repo-old" \
  -v "$OMEDORA_LOCAL_REPO_DIR:/opt/omedora-repo:ro" -v "$cache:/var/cache/libdnf5"
systemd_container_wait "$ctr"
rc=0
podman exec -e OMEDORA_TEST_LOCAL_REPO=/opt/omedora-repo \
  -e "OMEDORA_TEST_EXPECT_TAG=$(local_repo_head_tag)" \
  -e "OMEDORA_UPGRADE_XR=${OMEDORA_UPGRADE_XR:-1}" \
  -e "OMEDORA_UPGRADE_EXPECT=${OMEDORA_UPGRADE_EXPECT:-}" \
  "$ctr" bash /repo/omedora/test/fedora/upgrade-live-verify.sh || rc=$?
! $keep || echo "Container $ctr kept: podman exec -it $ctr bash"
exit "$rc"
