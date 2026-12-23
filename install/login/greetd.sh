# omedora: Arch-only. Fedora stays on GDM (no greetd, and the display manager
# is never switched on Fedora). The body below is byte-identical to upstream.
# See omedora/architecture.md §"Omarchy 4 setup-system gating map".
if [[ "${OMARCHY_DISTRO:-$(omarchy-distro 2>/dev/null || echo arch)}" != "arch" ]]; then
  return 0 2>/dev/null || exit 0
fi

# greetd shows the login screen (default/splash/greeter). Who it signs in, and
# whether boot signs them in by itself, is the ISO's to set through
# omarchy-system-login, since it knows whether the target is encrypted; until
# then it offers the first person's account.
omarchy-system-login --reset
systemctl enable greetd.service
