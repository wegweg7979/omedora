# omarchy-themes-backgrounds.spec — Background stills for the Omarchy themes (omedora).
#
# omarchy-themes-backgrounds (https://github.com/omacom/omarchy-themes-backgrounds, MIT) holds
# the still backgrounds each Omarchy theme cycles through. Omarchy 4.6 moved the theme stills out of its git tree, so without this package every theme has no background.
# Arch recipe: omacom-io/omarchy-pkgs/pkgbuilds/omarchy-themes-backgrounds, for omarchy-themes-backgrounds (a dependency of the omarchy package, not in omarchy-base.packages).
#
# Data only: the files install where omarchy-theme-set looks for packaged
# backgrounds (OMARCHY_PACKAGED_THEMES_PATH, /usr/share/omarchy/themes), with
# the same selection as the PKGBUILD's package(). COPR-safe: no build step.

Name:           omarchy-themes-backgrounds
Version:        2026.12.01
Release:        1%{?dist}
Summary:        Background stills for the Omarchy themes

License:        MIT
URL:            https://github.com/omacom/omarchy-themes-backgrounds

# GitHub's tag archive unpacks to omarchy-themes-backgrounds-<version>/. build-local.sh (spectool -g)
# fetches it and verifies it against omarchy-themes-backgrounds.spec.sources.
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz

BuildArch:      noarch

%description
Background stills for the Omarchy themes: the still backgrounds each Omarchy theme cycles through.

%prep
%autosetup -n %{name}-%{version}

%build
# Nothing to build: the package is the files.

%install
# One directory per theme; the same glob as the PKGBUILD, so hidden and tool
# directories (.github, bin) stay out.
for f in */*; do
  [[ -f $f ]] || continue
  theme=$(dirname "$f")
  install -D -m 0644 "$f" "%{buildroot}%{_datadir}/omarchy/themes/$theme/backgrounds/${f#*/}"
done
# Own exactly what was installed, and the directories under each theme that
# this package creates (themes/<theme> itself belongs to omedora).
themes=%{buildroot}%{_datadir}/omarchy/themes
find "$themes" -mindepth 2 -type d | sed "s|^%{buildroot}|%%dir |" > files.list
find "$themes" -type f | sed "s|^%{buildroot}||" >> files.list

%files -f files.list
%license LICENSE
%doc README.md

%changelog
* Fri Dec 04 2026 omedora <noreply@omedora> - 2026.12.01-1
- Initial data package for omarchy-themes-backgrounds (https://github.com/omacom/omarchy-themes-backgrounds),
  mirroring the PKGBUILD's layout under /usr/share/omarchy/themes.
