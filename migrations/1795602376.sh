echo "Offer to switch the default browser from Chromium to Google Chrome"

# omedora: skipped on Fedora — Omedora's browser on Fedora is Chromium; Google Chrome has no Fedora
# source here.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

[[ $(omarchy-cmd-default-browser) == "chromium.desktop" ]] || exit 0

# The update that brings this ends by asking for a reboot, and an offer shown
# now competes with that prompt. Make it at the next login instead, which also
# covers an update run from a TTY or over SSH.
omarchy-provision-next-boot add omarchy-default-browser-offer-chrome
