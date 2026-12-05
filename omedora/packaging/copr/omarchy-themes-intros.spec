# omarchy-themes-intros.spec — Background intro videos for the Omarchy themes (omedora).
#
# omarchy-themes-intros (https://github.com/omacom/omarchy-themes-intros, MIT) holds
# the short intro video owe plays when a theme is switched to. Omarchy 4.6 split the intros out of the omarchy package.
# Arch recipe: omacom-io/omarchy-pkgs/pkgbuilds/omarchy-themes-intros, for omarchy-themes-intros (a 4.6 base package).
#
# Data only: the files install where omarchy-theme-set looks for packaged
# backgrounds (OMARCHY_PACKAGED_THEMES_PATH, /usr/share/omarchy/themes), with
# the same selection as the PKGBUILD's package(). COPR-safe: no build step.

Name:           omarchy-themes-intros
Version:        2026.12.03
Release:        1%{?dist}
Summary:        Background intro videos for the Omarchy themes

License:        MIT
URL:            https://github.com/omacom/omarchy-themes-intros

# GitHub's tag archive unpacks to omarchy-themes-intros-<version>/. build-local.sh (spectool -g)
# fetches it and verifies it against omarchy-themes-intros.spec.sources.
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz

BuildArch:      noarch

%description
Background intro videos for the Omarchy themes: the short intro video owe plays when a theme is switched to.

%prep
%autosetup -n %{name}-%{version}

%build
# Nothing to build: the package is the files.

%install
# One directory per theme; the same glob as the PKGBUILD, so hidden and tool
# directories (.github, bin) stay out.
for f in */*.mp4; do
  [[ -f $f ]] || continue
  theme=$(dirname "$f")
  install -D -m 0644 "$f" "%{buildroot}%{_datadir}/omarchy/themes/$theme/backgrounds/intros/${f#*/}"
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
* Fri Dec 04 2026 omedora <noreply@omedora> - 2026.12.03-1
- Initial data package for omarchy-themes-intros (https://github.com/omacom/omarchy-themes-intros),
  mirroring the PKGBUILD's layout under /usr/share/omarchy/themes.
