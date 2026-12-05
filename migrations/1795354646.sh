echo "Install Podman and crun, which run local models, on machines installed before they were base packages"

# omedora: skipped on Fedora — it adds, swaps or removes Arch packages. On Fedora new base packages
# arrive through omedora's managed set, and installed apps stay the user's.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

omarchy-pkg-add podman crun
