echo "Install kmscon, which setup after a factory reset is drawn in"

# omedora: skipped on Fedora — Fedora keeps Plymouth and GDM; Omarchy's boot splash, greetd login and
# kmscon setup are Arch-only.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

omarchy-pkg-add kmscon
