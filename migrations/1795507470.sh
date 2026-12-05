echo "Leave Firefox and Zen updates to pacman instead of their own updater"

# omedora: skipped on Fedora — it hands browser and app updates to pacman, which Fedora doesn't have.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

source "$OMARCHY_PATH/install/helpers/browser-policy.sh"

for dir in "${BROWSER_POLICY_FIREFOX_DIRS[@]}"; do
  if browser_policy_firefox_hardened "$dir"; then
    browser_policy_firefox_disable_app_update "$dir"
  fi
done
