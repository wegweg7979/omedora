echo "Restore wired Xbox controller support alongside xpadneo"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

legacy_blacklist=/etc/modprobe.d/blacklist-xpad.conf

# hid-tmff2 suggests this same file for Thrustmaster wheels, so only where the Xbox installer ran: xpadneo-dkms or its modules-load file.
# Not the xpadneo package, which becomes a default and says nothing about who wrote the file.
if [[ -f $legacy_blacklist ]] && { [[ -e /etc/modules-load.d/xpadneo.conf ]] || omarchy-pkg-present xpadneo-dkms; }; then
  # The installer's sudo tee could leave it unreadable; a failed read must stop here rather than pass as someone else's file.
  if [[ -r $legacy_blacklist ]]; then
    contents=$(<"$legacy_blacklist")
  else
    contents=$(sudo cat -- "$legacy_blacklist")
  fi

  if [[ $contents == "blacklist xpad" ]]; then
    sudo rm -f -- "$legacy_blacklist"

    # --use-blacklist leaves xpad alone where another driver, such as xone, still blacklists it.
    # A kernel upgraded in this update has removed the running kernel's modules; udev loads xpad after the reboot.
    if ! sudo modprobe --use-blacklist xpad; then
      echo "Reboot to load the wired Xbox controller driver."
    fi
  fi
fi
