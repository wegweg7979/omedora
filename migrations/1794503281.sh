echo "Give Snapdragon power profiles a CPU frequency floor for bursty work"

# omedora: skipped on Fedora — hardware support packages, firmware, udev rules and kernel modules come
# from Fedora, not Omarchy's repository.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

# See bin/omarchy-powerprofiles-floor. Another user's run has already enabled
# the service, so it is only started.
if ! omarchy-hw-aarch64-qualcomm; then
  exit 0
fi

if [[ ! -e /etc/systemd/system/omarchy-powerprofiles-floor.service ]]; then
  sudo env PATH="$PATH" OMARCHY_PATH="$OMARCHY_PATH" bash -euo pipefail -c '
    source "$OMARCHY_PATH/install/hardware/qualcomm/powerprofiles-floor.sh"
  '
fi

sudo systemctl start omarchy-powerprofiles-floor.service
