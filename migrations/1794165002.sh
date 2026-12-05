echo "Replace Evince with Papers as the document viewer"

# omedora: skipped on Fedora — it adds, swaps or removes Arch packages. On Fedora new base packages
# arrive through omedora's managed set, and installed apps stay the user's.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

omarchy-pkg-add papers

# The packaged mimeapps.list now names Papers, but a personal one in ~/.config
# still wins, so point any Evince association there at Papers too.
user_mimeapps="$HOME/.config/mimeapps.list"
if [[ -f $user_mimeapps ]] && grep -q "org.gnome.Evince.desktop" "$user_mimeapps"; then
  sed --follow-symlinks -i 's/org\.gnome\.Evince\.desktop/org.gnome.Papers.desktop/g' "$user_mimeapps"
fi

omarchy-pkg-drop evince
