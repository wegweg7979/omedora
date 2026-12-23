#!/bin/bash

set -euo pipefail

source "$(dirname "$0")/base-test.sh"

test_tmp=$(mktemp -d)
trap 'rm -rf "$test_tmp"' EXIT

UPDATE_SCRIPT="$ROOT/bin/omarchy-ostree/update"
BASH_BIN=$(command -v bash)
BIN="$test_tmp/bin"
CALLS="$test_tmp/calls"
mkdir -p "$BIN" "$test_tmp/home"

# The script runs with PATH pointing ONLY at $BIN, so every command it can reach
# is one this test placed there: no ujust, no real rpm-ostree, no real gum, and
# no omarchy-migrate/hook for the steps after the image apply. Whatever a driver
# did is therefore the script's own decision, not this host's package set.
cat >"$BIN/tee" <<'STUB'
#!/bin/bash
while IFS= read -r _; do :; done
STUB

# `gum confirm` answers no, so the run ends at "reboot later" instead of
# reaching omarchy-system-reboot.
cat >"$BIN/gum" <<'STUB'
#!/bin/bash
exit 1
STUB

# `sudo true` is how the script authorizes; the shim keeps that a real success
# rather than a missing-binary failure.
cat >"$BIN/true" <<'STUB'
#!/bin/bash
exit 0
STUB

# The script runs its driver as `bash -c "<cmd>"`, so bash itself has to be
# reachable — a shim to the real one, not a stub: what the driver does stays
# the driver's.
cat >"$BIN/bash" <<STUB
#!/bin/bash
exec $BASH_BIN "\$@"
STUB

cat >"$BIN/rpm-ostree" <<STUB
#!/bin/bash
printf 'rpm-ostree %s\n' "\$*" >>"$CALLS"
echo "No upgrade available."
STUB

cat >"$BIN/bootc" <<STUB
#!/bin/bash
printf 'bootc %s\n' "\$*" >>"$CALLS"
echo "error: Initializing storage: Preparing for write: Querying root privilege: This command must be executed as the root user" >&2
exit 1
STUB

sudo_ok() {
  cat >"$BIN/sudo" <<STUB
#!/bin/bash
printf 'sudo %s\n' "\$*" >>"$CALLS"
exec "\$@"
STUB
  chmod +x "$BIN/sudo"
}

sudo_deny() {
  cat >"$BIN/sudo" <<'STUB'
#!/bin/bash
echo "sudo: a password is required" >&2
exit 1
STUB
  chmod +x "$BIN/sudo"
}

chmod +x "$BIN"/*

run_update() {
  : >"$CALLS"
  update_status=0
  env -i PATH="$BIN" HOME="$test_tmp/home" \
    OMEDORA_UPDATE_MISE=0 OMEDORA_UPDATE_FLATPAK=0 "$@" \
    "$BASH_BIN" "$UPDATE_SCRIPT" >"$test_tmp/out" 2>&1 || update_status=$?
}

# rpm-ostree is on the host alongside bootc: it must be the driver, because it
# authenticates through polkit and bootc refuses to run without root. This is
# the regression that made `omarchy update` fail on every bootc host.
sudo_ok
run_update
[[ $update_status -eq 0 ]] || fail "rpm-ostree driver exits 0" "$(cat "$test_tmp/out")"
grep -qx 'rpm-ostree upgrade' "$CALLS" || fail "rpm-ostree is preferred over bootc" "$(cat "$CALLS")"
! grep -q '^bootc' "$CALLS" || fail "bootc is not run when rpm-ostree can do the update" "$(cat "$CALLS")"
! grep -q '^sudo' "$CALLS" || fail "the rpm-ostree driver asks for no sudo" "$(cat "$CALLS")"
pass "rpm-ostree present: it is the driver, no sudo, bootc untouched"

# Same host with a sudo that would refuse: the run must still succeed, which is
# the whole point of preferring the polkit-capable driver.
sudo_deny
run_update
[[ $update_status -eq 0 ]] || fail "rpm-ostree driver needs no sudo authorization" "$(cat "$test_tmp/out")"
grep -qx 'rpm-ostree upgrade' "$CALLS" || fail "rpm-ostree still runs when sudo is unavailable" "$(cat "$CALLS")"
pass "rpm-ostree driver runs with sudo refusing: no password needed"

# A host with only bootc: nothing can authenticate for it, so the script
# authorizes once and runs it as root.
mv "$BIN/rpm-ostree" "$test_tmp/rpm-ostree.stub"
sudo_ok
run_update
[[ $update_status -eq 1 ]] || fail "a failing bootc run exits non-zero" "$(cat "$test_tmp/out")"
grep -qx 'sudo bash -c bootc upgrade' "$CALLS" || fail "bootc is wrapped in sudo" "$(cat "$CALLS")"
grep -qx 'bootc upgrade' "$CALLS" || fail "bootc runs once, through sudo" "$(cat "$CALLS")"
pass "bootc-only host: authorized with sudo, then run"

# Authorization refused: report it and apply nothing.
sudo_deny
run_update
[[ $update_status -eq 1 ]] || fail "refused authorization exits 1" "$(cat "$test_tmp/out")"
! grep -q '^bootc' "$CALLS" || fail "bootc is not run without authorization" "$(cat "$CALLS")"
grep -q 'Not authorized' "$test_tmp/out" || fail "refusal is reported" "$(cat "$test_tmp/out")"
pass "bootc-only host, sudo refused: nothing runs, refusal reported"

mv "$test_tmp/rpm-ostree.stub" "$BIN/rpm-ostree"
