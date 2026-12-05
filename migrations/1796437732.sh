echo "Keep the mise CLI tools Omedora declared for every user, now that Omarchy declares none"

# omedora: Fedora only. Omarchy 4.6 empties /etc/mise/conf.d/omarchy-tools.toml;
# on Arch migration 1795441383 installs packages in its place. omedora-settings
# declared only the non-agent tools there. The ones this user has installed
# move to their own mise config at the version they were, so they stay on PATH.
# The rest are one Install > CLI action away, as on Arch.
[[ "$(omarchy-distro)" == "fedora" ]] || exit 0
omarchy-cmd-present mise || exit 0

if [[ -n $(omarchy-mise-default-tools list) ]]; then
  echo "Waiting for the omedora-settings package that drops the default mise tools" >&2
  exit 75
fi

# Installed, and no mise config asks for it any more: Omedora's old declaration.
from_omedora() {
  mise ls "$1" --json 2>/dev/null | jq -e 'length > 0 and all(.[]; .source == null)' >/dev/null
}

# From $HOME, so a project's mise config doesn't count as asking for a tool.
cd "$HOME"
for tool in basecamp gh ghui hey-cli hunk npm:cf node playwright uv; do
  if from_omedora "$tool"; then
    version=$(mise ls "$tool" --json | jq -r 'map(.version) | last')
    MISE_OFFLINE=1 mise use -g --quiet "$tool@$version"
  fi
done
