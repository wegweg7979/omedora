echo "Install CMake for building Omarchy-style apps"

# omedora: skipped on Fedora — it adds, swaps or removes Arch packages. On Fedora new base packages
# arrive through omedora's managed set, and installed apps stay the user's.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

# The omarchy-app agent skill now builds apps with CMake, Qt 6's own build
# system, as Folio does, rather than qmake6.
omarchy-pkg-add cmake
