echo "Install omarchy-local-ai so the agents panel can offer local models that fit this machine"

# omedora: skipped on Fedora — omarchy-local-ai isn't packaged for Fedora.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

omarchy-pkg-add omarchy-local-ai
