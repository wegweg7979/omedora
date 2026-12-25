# omarchy-themes-hurunagus.spec — the fork's own theme stills (data only).
#
# WHY A SEPARATE PACKAGE: Omarchy 4.6 moved theme stills out of its git tree
# into data-only RPMs (omarchy-themes-backgrounds / -intros / -loops), so the
# omarchy runtime no longer ships any. The fork's stills follow the same split
# instead of riding along in the omedora runtime RPM: the runtime is rebuilt on
# every payload commit, and a 27 MB of JPEGs in it would be re-downloaded by
# every installed system on every update.
#
# WHAT IS IN IT: only the stills that have no counterpart in
# omarchy-themes-backgrounds. The standard Omarchy stills come from that
# package; shipping our own copies of the same pictures in a second format
# would double every theme's cycle for no reason. The list is therefore short:
# nord's first two, osaka-jade's three plus its omarchy.png, and tokyo-night's
# seven. Adding more is a file in themes/<name>/backgrounds/ — but check the
# upstream package first.
#
# Source0 is a marker filename, not a URL: .copr/srpm.sh and build-local.sh
# produce it with `git archive HEAD`, exactly like omedora/omedora-settings.

Name:           omarchy-themes-hurunagus
Version:        2026.12.05
Release:        1%{?dist}
Summary:        Hurunagus theme stills for the Omarchy themes

License:        MIT
URL:            https://github.com/wegweg7979/omedora
Source0:        omedora-self.tar.gz

BuildArch:      noarch
# Data only: no compiler, no debuginfo, no post-install scriptlets.
%global debug_package %{nil}

%description
The still wallpapers the Hurunagus fork adds to Omarchy's themes: the ones
omarchy-themes-backgrounds does not carry. Data only; omarchy-theme-set cycles
whatever sits in the theme's backgrounds/ directory.

%prep
%setup -q -n omedora-%{version}

%install
# Every theme directory that still has a backgrounds/ dir in the checkout. The
# tree no longer carries the standard stills (4.6 moved them to their own
# package), so whatever is here is ours by definition.
installed=0
for dir in themes/*/backgrounds; do
  [[ -d $dir ]] || continue
  theme=$(basename "$(dirname "$dir")")
  install -d "%{buildroot}%{_datadir}/omarchy/themes/$theme"
  cp -a "$dir" "%{buildroot}%{_datadir}/omarchy/themes/$theme/"
  installed=1
done
(( installed )) || { echo "no theme backgrounds/ found in the checkout" >&2; exit 1; }

%files
%{_datadir}/omarchy/themes/

%changelog
* Sat Dec 05 2026 omedora <noreply@omedora> - 2026.12.05-1
- First cut: the fork's 13 unique stills (nord, osaka-jade, tokyo-night) split
  out of the omedora runtime RPM the way 4.6 split the stock ones.
