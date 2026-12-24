echo "Grant local seat access to DRM accelerator devices (Intel NPU)"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

accel_rule=/etc/udev/rules.d/71-omarchy-accel-uaccess.rules

if [[ ! -r $accel_rule ]]; then
  echo "Waiting for omarchy-settings to ship $accel_rule"
  exit 75
fi

if [[ -d /run/udev ]] && ! systemd-detect-virt --chroot -q 2>/dev/null; then
  has_accel=0
  for dev in /sys/class/accel/accel*; do
    [[ -e $dev ]] && { has_accel=1; break; }
  done
  if (( has_accel )); then
    sudo udevadm control --reload
    sudo udevadm trigger --subsystem-match=accel --action=add
  fi
fi
