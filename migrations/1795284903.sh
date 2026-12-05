echo "Install the FaceTime HD camera driver on Intel Macs that have one"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

# Fresh installs get this from install/hardware/apple/fix-facetimehd.sh. Existing
# Macs only pick it up on omarchy update via this migration.
if omarchy-hw-facetimehd; then
  source "$OMARCHY_PATH/install/hardware/apple/fix-facetimehd.sh"

  # The module only loads at boot, so the camera stays missing until then.
  (( ${#packages[@]} == 0 )) || omarchy-state set reboot-required

  # The leaf only enables the fetch for the next boot; on a running system it can start now.
  if pacman -Q facetimehd-firmware-fetcher &>/dev/null; then
    sudo systemctl start --no-block facetimehd-firmware-fetcher.service
  fi
fi
