#!/usr/bin/env bash
# Run a GUI app from a throwaway container ON THE USER'S LIVE Wayland session.
#
# Every flag below was missing in a first attempt at this, and each absence reads as
# an application bug rather than a harness one:
#   --device /dev/dri    without it Mesa reports "failed to retrieve device
#                        information" / "egl: failed to create dri2 screen" and no
#                        window appears at all
#   --shm-size=2g        podman's default 64 MB /dev/shm starves Chromium: its
#                        dynamically imported modules fail with
#                        net::ERR_INSUFFICIENT_RESOURCES, the page half-mounts, and
#                        the visible symptom is a modal spinner that never resolves
#   /run/user/<uid>      the compositor socket AND the PipeWire/Pulse socket
#   ~/.config/pulse      the pulse cookie - without it the app renders but is silent
#   label=disable        SELinux on the host binds
#
# Usage: container-gui-live.sh <name> <image> <binary-in-container> [app args...]
#
#   MOUNTS="/abs/host:/ctr[:ro] ..."  extra binds: repo checkout, build dir, the
#                                     WebEngine profile, a CDM directory
#   APP_ENV="VAR=value ..."            extra environment (e.g. the CDM path override)
#   DEPS="pkg ..."                     installed into the container on creation
#   DETACH=1                           launch and return (use for a long-lived app)
#
# The container is deliberately left running. `podman exec <name> pkill -x <app>`
# stops the app inside it and CANNOT touch the user's own copy of the app (they often
# have one running); `podman rm -f <name>` removes it. NOTE: removing it discards
# everything DEPS installed, so a later build inside a surviving host-mounted build
# dir fails on a missing -devel component - that is the lost package, not a
# regression in the code. Keep the container alive for the whole test.
set -euo pipefail

name=${1:?container name}
image=${2:?image}
bin=${3:?binary inside the container}
shift 3

uid_num=$(id -u)
: "${MOUNTS:=}" "${APP_ENV:=}"
: "${DEPS:=qt6-qtwebengine qt6-qtwebengine-devel}"

if ! podman inspect "$name" >/dev/null 2>&1; then
  # shellcheck disable=SC2086
  podman run -d --name "$name" --security-opt label=disable \
    --device /dev/dri --shm-size=2g \
    -v "/run/user/$uid_num:/run/user/$uid_num" \
    -v "$HOME/.config/pulse:/root/.config/pulse:ro" \
    $(for m in $MOUNTS; do printf -- '-v %s ' "$m"; done) \
    --entrypoint sleep "$image" infinity
  echo "container $name created"
  if [ -n "$DEPS" ]; then
    # shellcheck disable=SC2086
    podman exec "$name" dnf install -y --setopt=install_weak_deps=False $DEPS
  fi
fi

wall=$(ls "/run/user/$uid_num/" 2>/dev/null | grep -m1 '^wayland-' || true)
if [ -z "$wall" ]; then
  echo "no wayland socket under /run/user/$uid_num" >&2
  exit 1
fi
sig=$(ls "/run/user/$uid_num/hypr/" 2>/dev/null | head -1 || true)

# shellcheck disable=SC2086
podman exec ${DETACH:+-d} \
  -e WAYLAND_DISPLAY="$wall" \
  -e XDG_RUNTIME_DIR="/run/user/$uid_num" \
  -e HYPRLAND_INSTANCE_SIGNATURE="${sig:-}" \
  -e QT_QPA_PLATFORM=wayland \
  -e PULSE_SERVER="unix:/run/user/$uid_num/pulse/native" \
  $(for e in $APP_ENV; do printf -- '-e %s ' "$e"; done) \
  "$name" "$bin" "$@"
