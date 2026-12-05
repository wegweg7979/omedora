echo "Install OpenRazer on Razer laptops so the keyboard lighting follows the theme"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

omarchy-hw-razer && omarchy-pkg-present linux-omarchy || exit 0

# The modules only install next to the kernel they were built with.
installed=$(pacman -Q linux-omarchy | cut -d' ' -f2)
offered=$(pacman -Si linux-omarchy-openrazer 2>/dev/null | grep -o 'linux-omarchy=[^ ]*' || true)

if [[ $offered != "linux-omarchy=$installed" ]] || ! pacman -Si openrazer-driver &>/dev/null; then
  echo "Waiting for linux-omarchy-openrazer $installed to reach this machine's packages"
  exit 75
fi

sudo env PATH="$PATH" OMARCHY_PATH="$OMARCHY_PATH" OMARCHY_INSTALL_USER="$USER" bash -euo pipefail -c '
  source "$OMARCHY_PATH/install/hardware/razer.sh"
'

# Only lands now if this session already holds the group; otherwise at the first theme change after a reboot.
omarchy-theme-set-keyboard-razer
