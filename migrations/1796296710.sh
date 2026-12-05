echo "Install omarchy-boot-secure for opt-in UEFI Secure Boot"

# omedora: skipped on Fedora — boot images, the initramfs and kernel parameters are Fedora's
# (dracut, grubby), not Omarchy's boot tooling.
[[ "$(omarchy-distro)" == "fedora" ]] && exit 0

# omarchy-boot-secure has no aarch64 build (install/omarchy-x86_64-only.packages).
if omarchy-hw-x86; then
  omarchy-pkg-add omarchy-boot-secure
fi
