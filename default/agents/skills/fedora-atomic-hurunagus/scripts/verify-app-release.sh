#!/bin/bash
# Verify a PUBLISHED COPR release of one of the user's apps, end to end.
#
#   verify-app-release.sh <build-id> <package> <expected-version> [in-container-command]
#
# Three rungs, cheapest first:
#   1. provenance  -- what the build actually imported (from the build's own log)
#   2. the packaged artifact installed INSIDE a container of the user's own image
#   3. the version ASSERTED, not printed for someone to eyeball
#
# Two ways a check here lies, both measured, both avoided below:
#   * `dnf5 install` does NOT upgrade. The image already ships the package, so an
#     install is a no-op and the container happily runs the OLD one -- always
#     `dnf5 -y upgrade`, and assert the version.
#   * `cmd | sed ...; echo $?` reports SED's exit code. Capture the output first.
#
# A COPR-enabled container has no /dev/dri, so an app that reports the machine it
# is on (e.g. hurutube --status) will legitimately exit 1 there. That is a real
# answer about the hardware, not a failure.
set -u
BUILD="${1:?build id}"
PKG="${2:?package name}"
EXPECT="${3:?expected version}"
INSIDE="${4:-}"

OWNER="${COPR_OWNER:-wegweg7979}"
PROJECT="${COPR_PROJECT:-$PKG}"
CHROOT="fedora-${FEDORA_RELEASE:-45}-x86_64"
BASE="https://copr-be.cloud.fedoraproject.org/results/$OWNER/$PROJECT/$CHROOT/$BUILD-$PKG"
IMAGE="${IMAGE:-ghcr.io/wegweg7979/hurunagus-hyprland:latest}"

# A file written by the agent has no execute bit and an unlabelled bind mount is
# refused by SELinux, so the in-container check travels on STDIN.
check() { podman run --rm -i --entrypoint bash "$IMAGE" -s; }

COPR_BLOCK="dnf5 -y copr enable $OWNER/$PROJECT >/dev/null 2>&1; dnf5 -y upgrade $PKG >/dev/null 2>&1"

fail=0

echo "=== 1. provenance for build $BUILD (the log is .gz only once the build ended) ==="
if curl -sfL "$BASE/builder-live.log.gz" | gunzip 2>/dev/null \
     | grep -aE 'HEAD is now at|Downloading |Executing.*%check' | head -4 | sed 's/^/  /'; then
    :
else
    echo "  (no log yet -- a running build has only the uncompressed builder-live.log)"
fi

echo "=== 2. the packaged build, inside a container of the image ==="
check <<EOF | sed 's/^/  /'
$COPR_BLOCK
printf 'installed: %s\n' "\$(rpm -q --qf '%{name}-%{version}-%{release}' $PKG)"
printf 'launcher:  %s\n' "\$(ls /usr/share/applications/$PKG.desktop 2>/dev/null || echo MISSING)"
EOF

if [ -n "$INSIDE" ]; then
    echo "=== 2b. the app's own surface (proves the FEATURE, not the version) ==="
    check <<EOF | sed 's/^/  /'
$COPR_BLOCK
$INSIDE
EOF
fi

echo "=== 3. assert the version ==="
GOT=$(check <<EOF
$COPR_BLOCK
rpm -q --qf '%{version}' $PKG
EOF
)
if [ "$GOT" = "$EXPECT" ]; then
    echo "  PASS: the published package is $EXPECT"
else
    echo "  FAIL: expected $EXPECT, the container has '${GOT:-nothing}'"
    fail=1
fi

exit $fail
