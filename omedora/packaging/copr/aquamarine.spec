# aquamarine.spec — light Linux rendering/backend library for Hyprland (omedora).
#
# Hyprland's rendering backend. 0.16.0 (the version Omarchy 4.6 stable ships)
# exports libaquamarine.so.15, so hyprland, hypxrland, hyprshare, hyprtoolkit
# and the titlebars plugins are rebuilt with it in the same wave. Not in
# Fedora 44. Adapted from solopasha/hyprlandRPM. omedora conventions: pinned
# Version, explicit Release + changelog, soname via glob.

Name:           aquamarine
Version:        0.16.0
Release:        2%{?dist}
Summary:        A very light linux rendering backend library

License:        BSD-3-Clause
URL:            https://github.com/hyprwm/aquamarine
Source0:        %{url}/archive/v%{version}/%{name}-%{version}.tar.gz
# Teardown order: ~CDRMBackend disconnected and reset each connector inside one
# loop, so a later disconnect()'s modeset (commit -> restateConnectors) walked a
# slot the destructor had already nulled -> SEGV_MAPERR at 0x68. That fired on
# every SDDM greeter exit, so each login dumped a core. Disconnect all, then
# clear; same shape as upstream main (hyprwm/aquamarine#383/#429/#430).
Patch0:         aquamarine-teardown-disconnect-first.patch

# https://fedoraproject.org/wiki/Changes/EncourageI686LeafRemoval
ExcludeArch:    %{ix86}

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  mesa-libEGL-devel
# 0.16.0 links OpenGL::GLES3 (libGLESv2) instead of OpenGL::OpenGL.
BuildRequires:  pkgconfig(glesv2)

BuildRequires:  pkgconfig(gbm)
BuildRequires:  pkgconfig(hwdata)
BuildRequires:  pkgconfig(hyprutils) >= 0.14.4
BuildRequires:  pkgconfig(hyprwayland-scanner) >= 0.4.6
BuildRequires:  pkgconfig(libdisplay-info)
BuildRequires:  pkgconfig(libdrm)
BuildRequires:  pkgconfig(libinput)
BuildRequires:  pkgconfig(libseat)
BuildRequires:  pkgconfig(libudev)
BuildRequires:  pkgconfig(pixman-1)
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  pkgconfig(wayland-protocols)

%description
%{summary}.

%package        devel
Summary:        Development files for %{name}
Requires:       %{name}%{?_isa} = %{version}-%{release}
%description    devel
Development files for %{name}.

%prep
%autosetup -p1

%build
%cmake -DCMAKE_BUILD_TYPE=Release
%cmake_build

%install
%cmake_install

%files
%license LICENSE
%doc README.md
%{_libdir}/lib%{name}.so.*

%files devel
%{_includedir}/%{name}/
%{_libdir}/lib%{name}.so
%{_libdir}/pkgconfig/%{name}.pc

%changelog
* Sun Dec 13 2026 omedora <noreply@omedora> - 0.16.0-2
- Patch the segfault in ~CDRMBackend at session exit: it disconnected and reset
  each connector inside one loop, so a later disconnect() ran commit() ->
  CDRMAtomicRequest::restateConnectors() over a slot already nulled by the
  destructor and died on SEGV_MAPERR at 0x68. Observed as a core dump from the
  SDDM greeter's Hyprland on every login, on every box. Disconnect every
  connector first, then clear the list (upstream main's shape;
  hyprwm/aquamarine#383, #429, #430).
* Fri Dec 04 2026 omedora <noreply@omedora> - 0.16.0-1
- Update to aquamarine 0.16.0, the version Omarchy 4.6 stable ships.
- SONAME 14 -> 15: hyprland, hypxrland, hyprshare, hyprtoolkit and both
  titlebars plugins are rebuilt in the same wave.
- Links OpenGL::GLES3 instead of OpenGL::OpenGL; BuildRequire GLES.

* Wed Nov 18 2026 omedora <noreply@omedora> - 0.15.1-1
- Update to aquamarine 0.15.1, the version Omarchy stable ships.
- SONAME 13 -> 14: hyprland, hypxrland and hyprtoolkit are rebuilt in the
  same wave.

* Mon Aug 03 2026 omedora <noreply@omedora> - 0.14.0-1
- Update to aquamarine 0.14.0, the ABI pair for Hyprland 0.56.1.
- Exports libaquamarine.so.13; rebuilt against hyprutils 0.14.0.

* Tue Jun 16 2026 omedora <noreply@omedora> - 0.12.1-1
- Bump to upstream 0.12.1 (part of the Hyprland 0.55.4 wave; SONAME unchanged).

* Sat May 30 2026 omedora <noreply@omedora> - 0.12.0-1
- Initial omedora build of aquamarine 0.12.0 (adapted from solopasha/hyprlandRPM).
- Exports libaquamarine.so.11, matching Hyprland 0.55.2.
