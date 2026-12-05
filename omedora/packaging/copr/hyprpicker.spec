# hyprpicker.spec — wlroots-compatible Wayland color picker (omedora).
#
# Adapted from solopasha/hyprlandRPM. omedora conventions: pinned Version,
# explicit Release + changelog.

Name:           hyprpicker
Version:        0.4.8
Release:        1%{?dist}
Summary:        A wlroots-compatible Wayland color picker
# LICENSE: BSD-3-Clause; bundled wlr-layer-shell XML: HPND-sell-variant
License:        BSD-3-Clause AND HPND-sell-variant
URL:            https://github.com/hyprwm/hyprpicker
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz

BuildRequires:  cmake
BuildRequires:  gcc-c++

BuildRequires:  pkgconfig(cairo)
BuildRequires:  pkgconfig(hyprutils) >= 0.14.4
BuildRequires:  pkgconfig(hyprwayland-scanner) >= 0.4.6
BuildRequires:  pkgconfig(libjpeg)
BuildRequires:  pkgconfig(pango)
BuildRequires:  pkgconfig(pangocairo)
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  pkgconfig(wayland-protocols) >= 1.37
BuildRequires:  pkgconfig(xkbcommon)

Recommends:     wl-clipboard

%description
%{summary}.

%prep
%autosetup -p1

%build
%cmake \
    -DCMAKE_BUILD_TYPE=Release \
    -DCMAKE_INSTALL_MANDIR=%{_mandir}
%cmake_build

%install
%cmake_install

%files
%license LICENSE
%doc README.md
%{_bindir}/%{name}
%{_mandir}/man1/%{name}.1.*

%changelog
* Fri Dec 04 2026 omedora <noreply@omedora> - 0.4.8-1
- Update to hyprpicker 0.4.8, the version Omarchy 4.6 stable ships.
  Captures through ext-image-copy-capture-v1 (wayland-protocols >= 1.37).

* Mon Aug 03 2026 omedora <noreply@omedora> - 0.4.7-2
- Rebuild against hyprutils 0.14.0 (libhyprutils SONAME 12 -> 13).

* Sat May 30 2026 omedora <noreply@omedora> - 0.4.7-1
- Initial omedora build of hyprpicker 0.4.7 (adapted from solopasha/hyprlandRPM).
