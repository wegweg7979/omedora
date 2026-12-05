echo "Install xrandr so Wine tray menus open at the pointer"

# omedora: skipped on Fedora — it adds, swaps or removes Arch packages. On Fedora new base packages
# arrive through omedora's managed set, and installed apps stay the user's.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

# omarchy-tray-context-menu reads Xwayland's monitor layout with xrandr to
# place a Wine app's own tray menu where it was right-clicked.
omarchy-pkg-add xorg-xrandr
