# omaview.spec — Omarchy's picture viewer and media player (omedora).
#
# omaview (https://github.com/omacom/omaview, MIT) replaced imv and mpv in
# Omarchy 4.6's base set; screen-recording and download notifications open
# their files with `omaview open`. Arch recipe:
# omacom-io/omarchy-pkgs/pkgbuilds/omaview.
#
# COPR-safe: a plain C++ CMake build against Fedora's Qt 6, so every dependency
# is a BuildRequires and the build needs no network. Installs what the
# PKGBUILD's package() does, through upstream's own install rules.

# Upstream builds Release (-O3, no -g); there is no debug info worth a package.
%global debug_package %{nil}

Name:           omaview
Version:        0.1.2
Release:        1%{?dist}
Summary:        Omarchy's picture viewer and media player

License:        MIT
URL:            https://github.com/omacom/omaview

# GitHub's tag archive unpacks to omaview-<version>/. build-local.sh (spectool -g)
# fetches it and verifies it against omaview.spec.sources.
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz

# Compiled for x86_64 (the only arch omedora targets right now).
ExclusiveArch:  x86_64

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  make
BuildRequires:  desktop-file-utils
# Core Gui GuiPrivate Network Qml Quick QuickControls2 Multimedia DBus
# Concurrent Test (CMakeLists.txt); GuiPrivate only for the wl_surface header.
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtbase-private-devel
BuildRequires:  qt6-qtdeclarative-devel
BuildRequires:  qt6-qtmultimedia-devel
# The idle-inhibit protocol's client code is generated at build time.
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  pkgconfig(wayland-protocols)
BuildRequires:  wayland-devel

# QML modules, image formats and the multimedia backend the UI loads at
# runtime (the PKGBUILD's depends).
Requires:       qt6-qtdeclarative%{?_isa}
Requires:       qt6-qtimageformats%{?_isa}
Requires:       qt6-qtmultimedia%{?_isa}
Requires:       qt6-qtsvg%{?_isa}
Requires:       qt6-qtwayland%{?_isa}
# Run, not linked: frames, subtitles and probing shell out to ffmpeg/ffprobe
# (by path, so ffmpeg-free or RPM Fusion's ffmpeg satisfies it), and copying
# a frame uses wl-copy.
Requires:       /usr/bin/ffmpeg
Requires:       /usr/bin/ffprobe
Requires:       wl-clipboard
Requires:       xdg-desktop-portal
Requires:       hicolor-icon-theme
# HEIC, AVIF and JPEG XL pictures; printing; volume above 100%.
Recommends:     kf6-kimageformats
Suggests:       cups-client
Suggests:       wireplumber

%description
omaview is Omarchy's picture viewer and media player: it shows pictures,
plays videos and music, and follows the Omarchy theme.

%prep
%autosetup -n %{name}-%{version}

%build
%set_build_flags
cmake -S . -B build \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=%{_prefix} \
  -DCMAKE_SKIP_INSTALL_RPATH=ON
cmake --build build %{?_smp_mflags}

%install
DESTDIR=%{buildroot} cmake --install build
# %%license owns the licence below.
rm -rf %{buildroot}%{_datadir}/licenses/omaview

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/omaview.desktop
# Upstream's ctest suites build their fixture clips with ffmpeg's libx264,
# which Fedora's ffmpeg-free doesn't have, so every suite fails in setup. The
# CLI answers --help without a display; that much runs here.
%{buildroot}%{_bindir}/omaview --help >/dev/null

%files
%license LICENSE
%doc README.md
%{_bindir}/omaview
%{_datadir}/applications/omaview.desktop
%{_datadir}/icons/hicolor/scalable/apps/omaview.svg

%changelog
* Fri Dec 04 2026 omedora <noreply@omedora> - 0.1.2-1
- Initial from-source (CMake/Qt6) build of omaview (https://github.com/omacom/omaview),
  Omarchy 4.6's picture viewer and media player.
