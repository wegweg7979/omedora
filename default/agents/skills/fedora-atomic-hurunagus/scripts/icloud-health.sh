#!/usr/bin/env bash
# Monthly iCloud credential health check (script-only cron job).
#
# Silent by design: prints NOTHING when both iCloud credentials work, so an
# empty stdout means "no delivery". Anything printed is a real problem plus the
# exact command that fixes it.
#
# Two credentials are checked, because they are independent:
#   1. the shared suite session  (icloud-sessiond: Photos app, calendar, etc.)
#   2. the rclone mount's trust token (~/iCloudDrive -> rclone-icloud.service)
#
# NOT checked on purpose: expires_at alone. The session cookie rolls forward
# ~30 days every time the session is used, so a date close to "now" is normal
# for an idle session; only a rejected request proves it is broken. Hence the
# live `validate` call (Apple round-trip) instead of trusting the timestamp.
#
# Read-only: never signs in, never reconnects, never restarts a unit.
set -uo pipefail

ICLOUD_SESSION=${ICLOUD_SESSION:-$(command -v icloud-session || echo /usr/sbin/icloud-session)}
RCLONE=${RCLONE:-$(command -v rclone || echo /usr/bin/rclone)}
REMOTE=${REMOTE:-icloud:}
UNIT=${UNIT:-rclone-icloud.service}
MOUNTPOINT=${MOUNTPOINT:-/var/home/user/iCloudDrive}

# cron/agent shells have no GUI session env; icloud-sessiond is D-Bus activated,
# so point libdbus at the systemd --user bus explicitly before calling it.
BUSDIR=/run/user/$(id -u)
export XDG_RUNTIME_DIR=${XDG_RUNTIME_DIR:-$BUSDIR}
export DBUS_SESSION_BUS_ADDRESS=${DBUS_SESSION_BUS_ADDRESS:-unix:path=$BUSDIR/bus}

# Preflight: without the user bus neither systemctl --user nor icloud-sessiond
# can be reached, and every check below would report a fake credential failure.
if ! systemctl --user show-environment >/dev/null 2>&1; then
  printf '⚠️ iCloud health check could not run — no systemd --user bus in this shell (%s)\n' "$(date -u '+%a %d %b %Y %H:%M UTC')"
  printf 'Nothing is known to be wrong; credentials were not evaluated. Re-run by hand:\n  bash %s\n' "$0"
  exit 1
fi

problems=()
fixes=()

# ---- 1. suite session -------------------------------------------------------
sess_out=$("$ICLOUD_SESSION" status --json 2>&1)
sess_rc=$?

if [ "$sess_rc" -eq 5 ]; then
  problems+=("icloud-session: daemon unreachable (it could not be D-Bus activated)")
  fixes+=("systemctl --user start dbus-:<email>   # then re-run this check")
elif [ "$sess_rc" -ne 0 ] || ! grep -q '"signed_in": *true' <<<"$sess_out"; then
  reason=$(printf '%s' "$sess_out" | tr -d '\n' | sed -E 's/.*"(code|sign_out_reason)": *"([^"]*)".*/\2/; t; s/.*//')
  problems+=("icloud-session: not signed in / session rejected${reason:+ ($reason)}")
  fixes+=("icloud-session sign-in   # Apple's own page, needs your password + 2FA")
else
  # Signed in on paper — prove it with a real Apple round-trip.
  if ! "$ICLOUD_SESSION" validate --count >/dev/null 2>&1; then
    problems+=("icloud-session: signed in but Apple rejected the request (webservices unavailable)")
    fixes+=("icloud-session sign-in   # Apple's own page, needs your password + 2FA")
  fi
fi

# ---- 2. rclone mount trust token -------------------------------------------
if ! systemctl --user is-active --quiet "$UNIT"; then
  problems+=("rclone: $UNIT is not running")
  fixes+=("systemctl --user restart $UNIT")
fi

if ! findmnt -n -o TARGET "$MOUNTPOINT" >/dev/null 2>&1; then
  problems+=("rclone: $MOUNTPOINT is not mounted")
  fixes+=("systemctl --user restart $UNIT")
fi

# Check the mount by READING THROUGH IT, not with the rclone CLI. A second CLI
# login on `icloud:` authenticates the same Apple account as the live mount, so
# it is not a neutral probe (and `421 Invalid global session` from it says nothing
# about the mount's own health beyond "the account's session is in play").
# An I/O error through the mount is the real signal.
ls_err=$(timeout 60 ls "$MOUNTPOINT" 2>&1 >/dev/null)
ls_rc=$?
if [ "$ls_rc" -eq 124 ]; then
  problems+=("rclone: reading $MOUNTPOINT timed out after 60s (mount not serving requests)")
  fixes+=("systemctl --user restart $UNIT")
elif [ "$ls_rc" -ne 0 ]; then
  problems+=("rclone: reading $MOUNTPOINT failed: $(printf '%s' "$ls_err" | tail -1)")
  # The mount cannot tell you WHY Apple said no. An EIO through FUSE is what an
  # expired 30-day trust token looks like from outside (verified on this box
  # 2026-12-14: mount up, every read EIO, `rclone lsd icloud:` answering
  # `421 Invalid global session`), and a restart does NOT cure that -- the unit
  # comes back and the reads keep failing. So offer the re-auth first, without
  # claiming to know which of the two it is.
  problems+=("rclone: if Apple rejected the session (30-day trust token), a restart cannot fix it")
  fixes+=("rclone config reconnect icloud:   # Apple ID password + 2FA; trailing colon matters")
  fixes+=("systemctl --user restart $UNIT   # only helps if the DAEMON died, not if the token expired")
fi

# ---- report (nothing to say = stay quiet) ----------------------------------
if [ "${#problems[@]}" -eq 0 ]; then
  if [ "${1:-}" = "--verbose" ] || [ "${1:-}" = "-v" ]; then
    exp=$(sed -n 's/.*"expires_at": *\([0-9]*\).*/\1/p' <<<"$sess_out" | head -1)
    [ -n "$exp" ] && exp="session cookie valid to $(date -u -d "@$exp" '+%a %d %b %Y %H:%M UTC') (rolls on use)"
    printf '✅ iCloud credentials OK — %s\n' "$(date -u '+%a %d %b %Y %H:%M UTC')"
    printf '   session: signed in as %s; %s\n' \
      "$(sed -n 's/.*"apple_id": *"\([^"]*\)".*/\1/p' <<<"$sess_out" | head -1)" "${exp:-unknown expiry}"
    printf '  rclone:  mount live at %s, %s authenticates\n' "$MOUNTPOINT" "$REMOTE"
  fi
  exit 0
fi

printf '🔴 iCloud credential check failed — %s\n\n' "$(date -u '+%a %d %b %Y %H:%M UTC')"
for p in "${problems[@]}"; do printf -- '- %s\n' "$p"; done
printf '\nFix:\n'
printf '%s\n' "${fixes[@]}" | awk '!seen[$0]++' | sed 's/^/  /'
exit 1
