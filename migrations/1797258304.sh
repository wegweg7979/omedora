echo "Unload Broadcom Wi-Fi before hibernating on MacBookPro12,1"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

source "$OMARCHY_PATH/install/hardware/apple/fix-brcmfmac-hibernate.sh"
