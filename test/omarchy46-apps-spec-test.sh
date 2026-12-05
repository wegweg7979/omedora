#!/bin/bash
#
# L1 static guard for the specs Omedora added for Omarchy 4.6's new packages:
# folio, omaview, plain and qtengine (CMake/Qt6), omarchy-screensaver (vendored
# cargo) and the omarchy-themes-backgrounds/-intros/-loops data packages. Pure
# bash + grep; no build.
#
# For every spec:
#   - spec + .sources exist, and .sources pins exactly Source0's basename
#   - Release is <n>%{?dist}, the arch is pinned (x86_64, or noarch for data), and
#     the top %changelog entry matches Version-Release
#   - %files owns the path Omarchy invokes or reads
#   - the Arch name maps to the package in fedora.toml as a dnf source (the
#     backgrounds package, an omarchy dependency rather than a base package,
#     comes from the Fedora baseline instead)
#   - build-repo.sh builds it, and omedora-upgrade-to-4 keeps it
# Plus the per-package runtime contracts Omarchy relies on.

set -euo pipefail

ROOT=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)
. "$ROOT/test/helpers.sh"

COPR="$ROOT/omedora/packaging/copr"
MAP="$ROOT/install/packages/fedora.toml"
BASELINE="$ROOT/omedora/install/fedora-baseline.packages"

# spec : %files line Omarchy depends on (an ERE) : arch (x86_64|noarch)
apps=(
  'folio:^%\{_bindir\}/folio$:x86_64'
  'omaview:^%\{_bindir\}/omaview$:x86_64'
  'plain:^%\{_bindir\}/plain$:x86_64'
  'cliamp:^%\{_bindir\}/cliamp$:x86_64'
  'qtengine:^%\{_qt6_plugindir\}/platformthemes/libqt6engine-plugin\.so$:x86_64'
  'omarchy-screensaver:^%\{_prefix\}/lib/omarchy-screensaver/omarchy-screensaver$:x86_64'
  'omarchy-themes-backgrounds:^%files -f files\.list$:noarch'
  'omarchy-themes-intros:^%files -f files\.list$:noarch'
  'omarchy-themes-loops:^%files -f files\.list$:noarch'
)

kept=$(sed -n '/^v4_kept_packages=(/,/^)/p' "$ROOT/bin/omedora-upgrade-to-4")
specs=$(sed -n '/^SPECS=(/,/^)/p' "$COPR/build-repo.sh" | sed 's/#.*//')

for entry in "${apps[@]}"; do
  IFS=: read -r spec owned arch <<<"$entry"
  file="$COPR/$spec.spec"
  sources="$COPR/$spec.spec.sources"
  assert_file_exists "$spec.spec exists" "$file"
  assert_file_exists "$spec.spec.sources exists" "$sources"

  name=$(awk '/^Name:/ {print $2; exit}' "$file")
  ver=$(awk '/^Version:/ {print $2; exit}' "$file")
  rel=$(awk '/^Release:/ {print $2; exit}' "$file")
  assert_equals "$spec: Name matches the spec file" "$name" "$spec"
  [[ $rel =~ ^[1-9][0-9]*%\{\?dist\}$ ]] || fail "$spec: Release is <n>%{?dist} (got $rel)"
  pass "$spec: Release is <n>%{?dist}"
  if [[ $arch == "noarch" ]]; then
    grep -qE '^BuildArch:[[:space:]]+noarch\b' "$file" \
      && pass "$spec: BuildArch noarch" || fail "$spec: BuildArch noarch"
  else
    grep -qE '^ExclusiveArch:[[:space:]]+x86_64\b' "$file" \
      && pass "$spec: ExclusiveArch x86_64" || fail "$spec: ExclusiveArch x86_64"
  fi

  src0=$(awk '/^Source0:/ {print $2; exit}' "$file")
  src0=${src0//%\{version\}/$ver}
  src0=${src0//%\{name\}/$name}
  pinned=$(awk 'NF && $1 !~ /^#/ {print $2; exit}' "$sources")
  assert_equals "$spec: .sources pins Source0's basename" "$pinned" "$(basename "$src0")"
  sha=$(awk 'NF && $1 !~ /^#/ {print $1; exit}' "$sources")
  [[ $sha =~ ^[0-9a-f]{64}$ ]] && pass "$spec: .sources holds a sha256" \
    || fail "$spec: .sources holds a sha256"

  top=$(sed -n '/^%changelog/{n;p;q}' "$file")
  assert_output_contains "$spec: top %changelog entry is $ver-${rel%%%*}" "$top" "- $ver-${rel%%%*}"

  grep -qE "$owned" "$file" && pass "$spec: %files owns what Omarchy uses" \
    || fail "$spec: %files owns what Omarchy uses ($owned)"

  if [[ $spec == "omarchy-themes-backgrounds" ]]; then
    grep -qx "$spec" "$BASELINE" && pass "the Fedora baseline installs $spec" \
      || fail "the Fedora baseline installs $spec"
  else
    block=$(awk -v key="[$spec]" '$0 == key {on=1; next} /^\[/ {on=0} on' "$MAP")
    grep -qx 'source = "dnf"' <<<"$block" && grep -qF "\"$name\"" <<<"$block" \
      && pass "fedora.toml maps $spec to the $name RPM" \
      || fail "fedora.toml maps $spec to the $name RPM"
  fi

  grep -qw "$spec.spec" <<<"$specs" \
    && pass "build-repo.sh builds $spec.spec" || fail "build-repo.sh builds $spec.spec"
  grep -qw "$name" <<<"$kept" \
    && pass "omedora-upgrade-to-4 keeps $name" || fail "omedora-upgrade-to-4 keeps $name"
done

# --- per-package runtime contracts --------------------------------------------
# omarchy-launch-screensaver execs this exact path.
grep -qF 'exec /usr/lib/omarchy-screensaver/omarchy-screensaver' "$ROOT/bin/omarchy-launch-screensaver" \
  && pass "omarchy-launch-screensaver execs the path the spec installs" \
  || fail "omarchy-launch-screensaver execs the path the spec installs"
# Fedora's cargo macros build with --profile rpm.
grep -qF 'target/rpm/omarchy-launch-screensaver' "$COPR/omarchy-screensaver.spec" \
  && pass "omarchy-screensaver installs from target/rpm" \
  || fail "omarchy-screensaver installs from target/rpm"
# The git dependency must be routed to the vendor dir for the offline build.
grep -qF '[source."git+https://github.com/omacom/ttfx?tag=' "$COPR/omarchy-screensaver.spec" \
  && pass "omarchy-screensaver routes its ttfx git source to vendor/" \
  || fail "omarchy-screensaver routes its ttfx git source to vendor/"

# envs.lua sets QT_QPA_PLATFORMTHEME=qtengine; both Qt majors get the theme.
grep -qE 'QT_QPA_PLATFORMTHEME.*qtengine' "$ROOT/default/hypr/envs.lua" \
  && pass "envs.lua still selects qtengine" || fail "envs.lua still selects qtengine"
grep -qE '^%package qt5$' "$COPR/qtengine.spec" \
  && pass "qtengine ships the Qt 5 theme as qtengine-qt5" \
  || fail "qtengine ships the Qt 5 theme as qtengine-qt5"

# folio must not claim org.freedesktop.FileManager1, which Nautilus owns on Fedora.
if grep -qE '^%\{_datadir\}/dbus-1/services/org\.freedesktop\.FileManager1\.service' "$COPR/folio.spec"; then
  fail "folio leaves org.freedesktop.FileManager1 to Nautilus"
fi
pass "folio leaves org.freedesktop.FileManager1 to Nautilus"
grep -qF 'org.freedesktop.impl.portal.desktop.folio.service' "$COPR/folio.spec" \
  && pass "folio ships its portal FileChooser service" \
  || fail "folio ships its portal FileChooser service"

grep -qE '^Requires:[[:space:]]+/usr/bin/ffmpeg\b' "$COPR/omaview.spec" \
  && pass "omaview: Requires ffmpeg by path" || fail "omaview: Requires ffmpeg by path"

# The data packages install where omarchy-theme-set looks.
for spec in omarchy-themes-backgrounds omarchy-themes-intros omarchy-themes-loops; do
  grep -qF '%{buildroot}%{_datadir}/omarchy/themes/$theme/backgrounds' "$COPR/$spec.spec" \
    && pass "$spec installs under themes/<theme>/backgrounds" \
    || fail "$spec installs under themes/<theme>/backgrounds"
done
grep -qF 'OMARCHY_PACKAGED_THEMES_PATH="${OMARCHY_PACKAGED_THEMES_PATH:-/usr/share/omarchy/themes}"' \
  "$ROOT/bin/omarchy-theme-set" \
  && pass "omarchy-theme-set reads packaged backgrounds from /usr/share/omarchy/themes" \
  || fail "omarchy-theme-set reads packaged backgrounds from /usr/share/omarchy/themes"

echo "# all omarchy46-apps-spec tests passed"
