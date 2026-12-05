echo "Install Flowtunes, endless music in the genre you pick"

# omedora: skipped on Fedora — it adds, swaps or removes Arch packages. On Fedora new base packages
# arrive through omedora's managed set, and installed apps stay the user's.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

if [[ ! -f $HOME/.local/state/omarchy/preinstalls-removed ]]; then
  omarchy-pkg-add flowtunes
fi
