#!/bin/bash
#
# L1: no AI coding agent, or any other tool, is declared system-wide on Fedora,
# and the agents still install from the menu.
#
# Omarchy 4.6 declares no mise tools: etc/mise/conf.d/omarchy-tools.toml is
# comments only, and the agents are packages in Omarchy's repository. On Fedora
# omarchy-install-ai-cli installs an agent with mise for that user instead
# (bin/fedora/install-ai-cli, install/packages/fedora-ai-cli.list).
#
# This test checks:
#   - upstream's tools file declares nothing, so a tool it adds back can't reach
#     every Fedora user's PATH unclassified;
#   - omedora-settings installs upstream's mise files verbatim and no wrappers;
#   - every agent omarchy-install-ai-cli knows has a Fedora mise declaration, and
#     none is lazy;
#   - the Fedora arm writes the declaration into the user's own mise config;
#   - migrations/1795404424.sh (4.5's default-agent keep) on Arch and Fedora;
#   - migrations/1796437732.sh moves only installed, unrequested tools.

set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
. "$ROOT/test/helpers.sh"
cd "$ROOT"

spec="$ROOT/omedora/packaging/copr/omedora-settings.spec"
upstream="$ROOT/etc/mise/conf.d/omarchy-tools.toml"
agents_list="$ROOT/install/packages/fedora-ai-cli.list"
installer="$ROOT/bin/fedora/install-ai-cli"
migration="$ROOT/migrations/1795404424.sh"
tools_migration="$ROOT/migrations/1796437732.sh"

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

tool_keys() {
  awk '
    /^\[/ { in_tools = ($0 == "[tools]"); next }
    in_tools && match($0, /^("[^"]+"|[^ =]+) = /) {
      key = substr($0, RSTART, RLENGTH - 3)
      gsub(/"/, "", key)
      print key
    }
  ' "$1" | sort
}

# --- upstream declares nothing ---------------------------------------------------
assert_equals "upstream's omarchy-tools.toml declares no tools" "$(tool_keys "$upstream")" ""
if grep -vE '^[[:space:]]*#' "$upstream" | grep -q '[^[:space:]]'; then
  fail "upstream's omarchy-tools.toml is comments only (classify anything it declares before shipping it)"
fi
pass "upstream's omarchy-tools.toml is comments only"
[[ ! -e $ROOT/etc/mise/conf.d/omarchy-agent-accounts.toml ]] \
  || fail "upstream no longer ships the agent-account wrappers (review them before shipping)"
pass "upstream no longer ships the agent-account wrappers"

# --- the spec --------------------------------------------------------------------
grep -qF 'install -pm644 etc/mise/conf.d/omarchy-tools.toml %{buildroot}%{_sysconfdir}/mise/conf.d/omarchy-tools.toml' "$spec" \
  || fail "omedora-settings installs upstream's omarchy-tools.toml verbatim"
pass "omedora-settings installs upstream's omarchy-tools.toml verbatim"
if grep -qE 'agent-accounts|filter-mise-tools' "$spec"; then
  fail "omedora-settings installs no agent-account wrappers and runs no tools filter"
fi
pass "omedora-settings installs no agent-account wrappers and runs no tools filter"

# --- every agent has a Fedora declaration ------------------------------------------
case_agents=$(sed -n '/^case "\$agent" in/,/^esac/p' bin/omarchy-install-ai-cli \
  | grep -oE '^[a-z][a-z0-9-]*\)' | tr -d ')' | sort)
[[ -n $case_agents ]] || fail "omarchy-install-ai-cli lists its agents"
list_agents=$(awk '!/^#/ && NF { print $1 }' "$agents_list" | sort)
assert_equals "fedora-ai-cli.list covers exactly omarchy-install-ai-cli's agents" "$list_agents" "$case_agents"
if awk '!/^#/ && NF' "$agents_list" | grep -q 'lazy = true'; then
  fail "no Fedora agent declaration is lazy"
fi
pass "no Fedora agent declaration is lazy"

# --- the Fedora arm ----------------------------------------------------------------
mkdir -p "$TMP/armbin" "$TMP/arm-home"
printf '#!/bin/bash\necho "mise $* (in $PWD)" >>"$TEST_CALLS"\n' >"$TMP/armbin/mise"
chmod +x "$TMP/armbin/mise"
: >"$TMP/arm-calls"
( export PATH="$TMP/armbin:/usr/bin:/bin" HOME="$TMP/arm-home" TEST_CALLS="$TMP/arm-calls" \
    OMEDORA_AI_CLI_LIST="$agents_list"; unset XDG_CONFIG_HOME
  "$installer" kimi ) >"$TMP/out" 2>&1 || { cat "$TMP/out" >&2; fail "install-ai-cli kimi succeeds"; }
arm_dropin="$TMP/arm-home/.config/mise/conf.d/omedora-agent-kimi.toml"
assert_file_exists "the agent's declaration lands in the user's mise config" "$arm_dropin"
assert_equals "the drop-in declares only kimi's tool" "$(tool_keys "$arm_dropin" | tr '\n' ' ')" "npm:@moonshot-ai/kimi-code "
assert_equals "mise installs the tool from \$HOME, then reshims" "$(cat "$TMP/arm-calls")" \
  "$(printf '%s\n' "mise install npm:@moonshot-ai/kimi-code (in $TMP/arm-home)" "mise reshim (in $TMP/arm-home)")"
if ( export PATH="$TMP/armbin:/usr/bin:/bin" HOME="$TMP/arm-home" TEST_CALLS="$TMP/arm-calls" \
    OMEDORA_AI_CLI_LIST="$agents_list"; "$installer" not-an-agent ) >/dev/null 2>&1; then
  fail "install-ai-cli refuses an agent it has no declaration for"
fi
pass "install-ai-cli refuses an agent it has no declaration for"

# --- migrations/1796437732.sh: installed, unrequested tools move to the user ---------
mkdir -p "$TMP/tbin" "$TMP/thome"
printf '#!/bin/bash\necho "$STUB_DISTRO"\n' >"$TMP/tbin/omarchy-distro"
printf '#!/bin/bash\nexit 0\n' >"$TMP/tbin/omarchy-cmd-present"
printf '#!/bin/bash\nexit 0\n' >"$TMP/tbin/omarchy-mise-default-tools"
# gh: installed by the old declaration; node: in the user's own config; uv: never installed.
cat >"$TMP/tbin/mise" <<'STUB'
#!/bin/bash
if [[ $1 == ls ]]; then
  case $2 in
  gh) echo '[{"version":"2.80.0","source":null}]' ;;
  node) echo '[{"version":"24.1.0","source":{"type":"mise.toml","path":"/home/u/.config/mise/config.toml"}}]' ;;
  *) echo '[]' ;;
  esac
  exit 0
fi
echo "MISE_OFFLINE=${MISE_OFFLINE:-} mise $*" >>"$TEST_CALLS"
STUB
chmod +x "$TMP/tbin"/*
: >"$TMP/tcalls"
( export PATH="$TMP/tbin:/usr/bin:/bin" HOME="$TMP/thome" TEST_CALLS="$TMP/tcalls" STUB_DISTRO=fedora
  bash -euo pipefail "$tools_migration" ) >"$TMP/out" 2>&1 || { cat "$TMP/out" >&2; fail "the tools migration exits 0 on Fedora"; }
assert_equals "only the installed, unrequested tool moves to the user's config, at its version" \
  "$(cat "$TMP/tcalls")" "MISE_OFFLINE=1 mise use -g --quiet gh@2.80.0"
: >"$TMP/tcalls"
( export PATH="$TMP/tbin:/usr/bin:/bin" HOME="$TMP/thome" TEST_CALLS="$TMP/tcalls" STUB_DISTRO=arch
  bash -euo pipefail "$tools_migration" ) >/dev/null 2>&1 || fail "the tools migration exits 0 on Arch"
assert_equals "on Arch the tools migration runs no mise" "$(cat "$TMP/tcalls")" ""

# The 4.5 reference file migration 1795404424 reads, as Omedora 4.5 shipped it.
mkdir -p "$TMP/omarchy/etc-overrides/mise/conf.d"
{ echo "[tools]"; awk '!/^#/ && NF { sub(/^[^ ]+ /, ""); print }' "$agents_list"; } \
  >"$TMP/omarchy/etc-overrides/mise/conf.d/omarchy-agent-tools.toml"

# --- the migration ---------------------------------------------------------------
assert_equals "migration is mode 0644" "$(stat -c %a "$migration")" "644"
head -n1 "$migration" | grep -q '^echo "' || fail "migration starts with a one-line description echo"
pass "migration starts with a one-line description echo"

stub_bin="$TMP/bin"
mkdir -p "$stub_bin"
cat >"$stub_bin/omarchy-distro" <<'EOF'
#!/bin/bash
echo "$STUB_DISTRO"
EOF
cat >"$stub_bin/omarchy-cmd-present" <<'EOF'
#!/bin/bash
command -v "$1" >/dev/null
EOF
cat >"$stub_bin/omarchy-default-agent" <<'EOF'
#!/bin/bash
[[ -n ${STUB_AGENT:-} ]] && echo "$STUB_AGENT"
exit 0
EOF
cat >"$stub_bin/mise" <<'EOF'
#!/bin/bash
echo "MISE_OFFLINE=${MISE_OFFLINE:-} mise $*" >>"$TEST_CALLS"
EOF
chmod +x "$stub_bin"/*

run_migration() { # distro agent
  rm -rf "$TMP/home" "$TMP/calls"
  mkdir -p "$TMP/home"
  : >"$TMP/calls"
  ( export PATH="$stub_bin:/usr/bin:/bin" HOME="$TMP/home" OMARCHY_PATH="$TMP/omarchy" \
      TEST_CALLS="$TMP/calls" STUB_DISTRO="$1" STUB_AGENT="$2"
    bash -euo pipefail "$migration" ) >"$TMP/out" 2>&1
}
dropin="$TMP/home/.config/mise/conf.d/omedora-default-agent.toml"

run_migration arch kimi || fail "the migration exits 0 on Arch"
assert_equals "on Arch the migration runs no mise" "$(cat "$TMP/calls")" ""
[[ ! -e $dropin ]] || fail "on Arch the migration writes no drop-in"
pass "on Arch the migration does nothing"

run_migration fedora "" || fail "the migration exits 0 on Fedora with no default agent"
assert_equals "on Fedora the migration reshims offline, system then user" "$(cat "$TMP/calls")" \
  "$(printf '%s\n' 'MISE_OFFLINE=true mise reshim --system' 'MISE_OFFLINE=true mise reshim')"
[[ ! -e $dropin ]] || fail "with no default agent the migration keeps no agent"
pass "with no default agent the migration only reshims"

run_migration fedora kimi || fail "the migration exits 0 on Fedora with kimi as the default agent"
assert_file_exists "the default agent keeps its declaration in the user's mise config" "$dropin"
assert_output_contains "the drop-in declares kimi's upstream tool" "$(cat "$dropin")" '"npm:@moonshot-ai/kimi-code" = {'
assert_equals "the drop-in declares only the default agent" "$(tool_keys "$dropin" | tr '\n' ' ')" "npm:@moonshot-ai/kimi-code "

run_migration fedora omp || fail "the migration exits 0 with omp as the default agent"
assert_equals "omp keeps oh-my-pi" "$(tool_keys "$dropin" | tr '\n' ' ')" "oh-my-pi "

# A drop-in the user already has, or edited, is theirs.
rm -rf "$TMP/home"; mkdir -p "$(dirname "$dropin")"
printf 'mine\n' >"$dropin"
( export PATH="$stub_bin:/usr/bin:/bin" HOME="$TMP/home" OMARCHY_PATH="$TMP/omarchy" \
    TEST_CALLS="$TMP/calls" STUB_DISTRO=fedora STUB_AGENT=claude
  bash -euo pipefail "$migration" ) >"$TMP/out" 2>&1 || fail "the migration exits 0 next to an existing drop-in"
assert_equals "an existing drop-in is left alone" "$(cat "$dropin")" "mine"

echo "# all Fedora mise agent-tools tests passed"
