echo "Keep the Lenovo Yoga Slim 7x from waking itself in deep suspend with the lid open"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

hook=/usr/lib/systemd/system-sleep/yoga-slim7x-lid-wake

if omarchy-hw-aarch64-qualcomm && omarchy-hw-match "83ED" && [[ ! -e $hook ]]; then
  sudo install -Dm755 "$OMARCHY_PATH/default/systemd/system-sleep/yoga-slim7x-lid-wake" "$hook"
fi
