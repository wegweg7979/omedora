echo "Install the Surface Laptop 7 13.8\"'s Wi-Fi and Bluetooth addresses, iptsd and camera relay"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

# See install/hardware/microsoft/surface-laptop-7.sh. Without the addresses
# Bluetooth has no controller, iptsd gives the touchpad its gestures and runs
# the touchscreen, and microsoft-surface-laptop-7-support relays the front
# camera to a webcam device. Packages already installed are skipped.
if ! omarchy-hw-aarch64-qualcomm || ! omarchy-hw-match-device-tree microsoft,romulus13; then
  exit 0
fi

omarchy-pkg-add microsoft-surface-snapdragon-addresses iptsd microsoft-surface-laptop-7-support
