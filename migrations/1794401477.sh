echo "Bring back Ghostscript, removed along with Nautilus"

# omedora: skipped on Fedora — it adds, swaps or removes Arch packages. On Fedora new base packages
# arrive through omedora's managed set, and installed apps stay the user's.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

# The first version of the Nautilus migration removed sushi with pacman -Rns,
# which also took Ghostscript where it had only arrived as a dependency of
# Nautilus. CUPS still picks its Ghostscript filter for driverless printers, so
# every print job failed with "gs: No such file or directory". This puts it
# back where it went.
omarchy-pkg-add ghostscript

# Where Nautilus goes in this same update, Ghostscript is still here as its
# dependency, and the orphan cleanup that follows would remove it.
if pacman -Qqd ghostscript &>/dev/null; then
  sudo pacman -D --asexplicit ghostscript
fi
