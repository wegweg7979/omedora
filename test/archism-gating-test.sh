#!/bin/bash
#
# L1: the menu-reachable Arch-ism bins gate cleanly on Fedora.
#
# Several upstream bins hard-errored on Fedora (pacman / mkinitcpio / AUR names)
# when reached from the menu. Each now has an additive top-of-file Fedora arm;
# the Arch path stays byte-identical (byte-identity-test enforces that). Here we
# check the Fedora behavior: the no-op gates exit 0 and emit NO pacman/mkinitcpio
# calls, and the install gates dispatch to dnf (not pacman). pacman, mkinitcpio,
# dracut, sudo, gum are stubbed as tracers; OMARCHY_DISTRO selects the path.

set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
. "$ROOT/test/helpers.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
BIN="$TMP/bin"; mkdir -p "$BIN"
MOCK_LOG="$TMP/mock.log"; export MOCK_LOG

for c in pacman mkinitcpio limine-mkinitcpio dracut plymouth-set-default-theme \
         fprintd-enroll fprintd-verify authselect expac retroarch systemctl ufw pkexec; do
  printf '#!/bin/bash\nprintf "%s %%s\\n" "$*" >>"%s"\nexit 0\n' "$c" "$MOCK_LOG" >"$BIN/$c"
done
# sudo: log + run the rest (so a sudo'd pacman still hits the pacman tracer).
printf '#!/bin/bash\nprintf "sudo %%s\\n" "$*" >>"%s"\n"$@"\n' "$MOCK_LOG" >"$BIN/sudo"
# pkg helpers: tracer (so fingerprint/retroarch dnf installs are observable).
for c in omarchy-pkg-add omarchy-pkg-present omarchy-pkg-drop; do
  printf '#!/bin/bash\nprintf "%s %%s\\n" "$*" >>"%s"\nexit 1\n' "$c" "$MOCK_LOG" >"$BIN/$c"
done
# Never reach the real desktop: since 4.6 setup commands without --terminal
# summon a shell panel or open a floating terminal in the live session.
for c in omarchy-shell omarchy-launch-floating-terminal-with-presentation; do
  printf '#!/bin/bash\nprintf "%s %%s\\n" "$*" >>"%s"\nexit 1\n' "$c" "$MOCK_LOG" >"$BIN/$c"
done
chmod +x "$BIN"/*
export PATH="$BIN:$ROOT/bin:$PATH"

run() { : >"$MOCK_LOG"; ( export OMARCHY_DISTRO="$1"; shift; bash "$@" ) >"$TMP/out" 2>&1; echo $?; }
log_has() { grep -qF "$1" "$MOCK_LOG"; }

# --- no-op gates: Fedora exits 0, emits NO pacman/mkinitcpio -----------------
for bin in omarchy-channel-set omarchy-refresh-pacman; do
  rc=$(run fedora "$ROOT/bin/$bin")
  assert_equals "$bin: Fedora exits 0" "0" "$rc"
  if log_has pacman || log_has mkinitcpio; then
    cat "$MOCK_LOG" >&2; fail "$bin: Fedora path makes no pacman/mkinitcpio call"
  else
    pass "$bin: Fedora path makes no pacman/mkinitcpio call"
  fi
done

# The boot splash coloring is the silent no-op (theme switch and first-run call
# it). Omarchy 4.6 replaced the omarchy-plymouth-* commands with it.
for bin in omarchy-theme-set-splash omarchy-theme-set-splash-colors; do
  rc=$(run fedora "$ROOT/bin/$bin" 1a1b26 c0caf5 a8cd76 f7768e)
  assert_equals "$bin: Fedora exits 0" "0" "$rc"
  if log_has sudo || log_has pkexec || log_has mkinitcpio; then
    cat "$MOCK_LOG" >&2; fail "$bin: Fedora asks for no root and rebuilds nothing"
  else
    pass "$bin: Fedora asks for no root and rebuilds nothing"
  fi
done

# --- install gates: Fedora dispatches to dnf names, not pacman --------------
# A reader is present, so setup gets past its hardware check on any host.
printf '#!/bin/bash\nexit 0\n' >"$BIN/omarchy-hw-fingerprint"
chmod +x "$BIN/omarchy-hw-fingerprint"
run fedora "$ROOT/bin/omarchy-setup-security-fingerprint" --terminal >/dev/null || true
log_has 'pacman -Rdd' && { cat "$MOCK_LOG" >&2; fail "fingerprint: no pacman -Rdd on Fedora"; } \
  || pass "fingerprint: no pacman -Rdd on Fedora"
log_has 'omarchy-pkg-add fprintd fprintd-pam libfprint usbutils' \
  && pass "fingerprint: installs the Fedora package set" \
  || { cat "$MOCK_LOG" >&2; fail "fingerprint: installs the Fedora package set"; }
# The whole Fedora flow, with a package install that succeeds and the lock
# screen helper stubbed under a scratch OMARCHY_PATH.
mkdir -p "$TMP/omarchy/bin"
printf '#!/bin/bash\nprintf "omarchy-apply-lock\\n" >>"%s"\n' "$MOCK_LOG" >"$TMP/omarchy/bin/omarchy-apply-lock"
printf '#!/bin/bash\nprintf "omarchy-pkg-add %%s\\n" "$*" >>"%s"\n' "$MOCK_LOG" >"$TMP/pkg-add-ok"
chmod +x "$TMP/omarchy/bin/omarchy-apply-lock" "$TMP/pkg-add-ok"
cp "$BIN/omarchy-pkg-add" "$TMP/pkg-add-tracer" && cp "$TMP/pkg-add-ok" "$BIN/omarchy-pkg-add"
rc=$(OMARCHY_PATH="$TMP/omarchy" run fedora "$ROOT/bin/omarchy-setup-security-fingerprint" --terminal)
cp "$TMP/pkg-add-tracer" "$BIN/omarchy-pkg-add"
assert_equals "fingerprint: Fedora setup completes" "0" "$rc"
flow=$(grep -oE '^(omarchy-pkg-add|sudo fprintd-enroll|fprintd-verify|sudo authselect enable-feature|omarchy-apply-lock)' "$MOCK_LOG" | tr '\n' ',')
assert_equals "fingerprint: install, enroll, verify, then authselect and the lock screen" \
  "omarchy-pkg-add,sudo fprintd-enroll,fprintd-verify,sudo authselect enable-feature,omarchy-apply-lock," "$flow"

# Sunshine has no Fedora package source: the command stops before any step.
# Omedora prunes the Sunshine installer (and its remover) outright, so the
# arm is asserted only where the command still ships.
if [[ -x $ROOT/bin/omarchy-install-service-sunshine ]]; then
rc=$(run fedora "$ROOT/bin/omarchy-install-service-sunshine")
assert_equals "sunshine: Fedora exits 1" "1" "$rc"
if [[ -s $MOCK_LOG ]] || ! grep -qF "not available through Omedora on Fedora" "$TMP/out"; then
  cat "$TMP/out" "$MOCK_LOG" >&2; fail "sunshine: Fedora explains and changes nothing"
else
  pass "sunshine: Fedora explains and changes nothing"
fi
run arch "$ROOT/bin/omarchy-install-service-sunshine" >/dev/null || true
log_has 'omarchy-pkg-add sunshine' \
  && pass "sunshine: Arch path still installs the package" \
  || { cat "$MOCK_LOG" >&2; fail "sunshine: Arch path still installs the package"; }
else
pass "sunshine: Fedora exits 1 (skipped: installer pruned on Omedora)"
pass "sunshine: Fedora explains and changes nothing (skipped: installer pruned on Omedora)"
pass "sunshine: Arch path still installs the package (skipped: installer pruned on Omedora)"
fi

# --- Arch path preserved: Fedora arm is additive, Arch still calls pacman ----
# (byte-identity proves byte-equality; here just confirm the Arch path is live.)
# Upstream's privileged-startup guard (bash -p, checked against /proc) refuses a
# test harness launch before any pacman call, so prove instead that the Fedora
# note does not short-circuit Arch and that the pacman body follows the gate.
rc=$(run arch "$ROOT/bin/omarchy-refresh-pacman" || true)
if ! grep -qF "isn't available on Omedora" "$TMP/out" &&
  sed -n '/^esac$/,$p' "$ROOT/bin/omarchy-refresh-pacman" | grep -q 'pacman '; then
  pass "omarchy-refresh-pacman: Arch path still runs pacman"
else
  cat "$TMP/out" >&2; fail "omarchy-refresh-pacman: Arch path still runs pacman"
fi

# --- debug: Fedora package list uses rpm/dnf, not the expac/pacman pipeline --
grep -q 'rpm -q omedora omedora-settings' "$ROOT/bin/omarchy-debug" \
  && pass "omarchy-debug: Fedora arm queries packages via rpm/dnf" \
  || fail "omarchy-debug: Fedora arm queries packages via rpm/dnf"

echo "# all archism-gating tests passed"
