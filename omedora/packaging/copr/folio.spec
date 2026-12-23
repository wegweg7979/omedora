# folio.spec — Files, Omarchy's file manager (omedora).
#
# folio (https://github.com/omacom/folio, MIT) replaced Nautilus in Omarchy
# 4.6's base set: omarchy-launch-files, the dock and the portal FileChooser all
# call it. Arch recipe: omacom-io/omarchy-pkgs/pkgbuilds/folio.
#
# COPR-safe: a plain C++17 CMake build against Fedora's Qt 6, so every
# dependency is a BuildRequires and the build needs no network. The install is
# upstream's own `cmake --install`, as the PKGBUILD does, with one Fedora
# difference (below): the org.freedesktop.FileManager1 D-Bus service.

# Upstream builds Release (-O3, no -g); keep its flags but there is no debug
# info worth a separate package.
%global debug_package %{nil}

Name:           folio
Version:        0.8.4
Release:        1%{?dist}
Summary:        Omarchy's keyboard-first file manager

License:        MIT
URL:            https://github.com/omacom/folio

# GitHub's tag archive unpacks to folio-<version>/. build-local.sh (spectool -g)
# fetches it and verifies it against folio.spec.sources.
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz

# Compiled for x86_64 (the only arch omedora targets right now).
ExclusiveArch:  x86_64

BuildRequires:  cmake >= 3.21
BuildRequires:  gcc-c++
BuildRequires:  make
BuildRequires:  desktop-file-utils
# Core Gui Network Qml Quick QuickControls2 DBus Concurrent Test, plus the
# GuiPrivate header that hands out a window's wl_surface (CMakeLists.txt).
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtbase-private-devel
BuildRequires:  qt6-qtdeclarative-devel
BuildRequires:  pkgconfig(gio-2.0)
BuildRequires:  pkgconfig(gio-unix-2.0)
BuildRequires:  pkgconfig(fontconfig)
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  pkgconfig(zlib)
# The test suite's stubs, PDF thumbnails (the PKGBUILD's checkdepends),
# archive listing and the MIME database its type checks read.
BuildRequires:  jq
BuildRequires:  poppler-utils
BuildRequires:  bsdtar
BuildRequires:  shared-mime-info

# QML modules and image formats the UI loads at runtime (the PKGBUILD's
# depends), and bsdtar for archive previews and extraction.
Requires:       qt6-qtdeclarative%{?_isa}
Requires:       qt6-qtimageformats%{?_isa}
Requires:       qt6-qtmultimedia%{?_isa}
Requires:       qt6-qtsvg%{?_isa}
Requires:       qt6-qtwayland%{?_isa}
Requires:       bsdtar
Requires:       xdg-utils
Requires:       hicolor-icon-theme
# Thumbnails, previews and plugins, each optional upstream.
Recommends:     ffmpegthumbnailer
Recommends:     poppler-utils
Suggests:       qt6-qtwebengine
Suggests:       jq
Suggests:       gvfs
Suggests:       xdg-terminal-exec

%description
Files (folio) is Omarchy's file manager: quiet, keyboard-first and following
the Omarchy theme. It also serves other apps' Open and Save dialogs as an
xdg-desktop-portal FileChooser backend.

%prep
%autosetup -n %{name}-%{version}
# tests/test_ui.cpp and tests/test_places_disks.cpp build drag events with the
# QPointF constructors new in Qt 6.12; Fedora 44/45 ship Qt 6.11. Folio itself
# builds and the other five suites run, so only those two are left out.
sed -i -e '/folio_add_test(NAME test_ui /d' \
       -e '/folio_add_test(NAME test_places_disks /d' CMakeLists.txt

%build
%set_build_flags
cmake -S . -B build \
  -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_INSTALL_PREFIX=%{_prefix} \
  -DCMAKE_INSTALL_LIBDIR=%{_lib} \
  -DCMAKE_SKIP_INSTALL_RPATH=ON
cmake --build build %{?_smp_mflags}

%install
DESTDIR=%{buildroot} cmake --install build
# Fedora: org.freedesktop.FileManager1 belongs to Nautilus, which stays on
# Omedora (the Fedora baseline, and GNOME on Workstation). Two activatable
# services under one bus name would also collide as files. Folders still open
# in Files through Omarchy's mimeapps.list; Files' own copy of the service is
# kept as a reference for anyone who drops Nautilus.
install -d %{buildroot}%{_datadir}/folio/dbus-1
mv %{buildroot}%{_datadir}/dbus-1/services/org.freedesktop.FileManager1.service \
  %{buildroot}%{_datadir}/folio/dbus-1/
# Upstream installs the licence under licenses/folio and the docs under the
# unversioned docdir; %%license and %%doc own them below.
rm -rf %{buildroot}%{_datadir}/licenses/folio

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/folio.desktop
desktop-file-validate %{buildroot}%{_datadir}/applications/folio-chooser.desktop
cd build
export QT_QPA_PLATFORM=offscreen
ctest --output-on-failure -E '^(test_fileops|test_theme_chooser)$'
# Two checks in those suites depend on Arch's package versions rather than on
# Folio: the source-code MIME list (a type there resolves to "other" against
# Fedora 44's shared-mime-info) and the exact QT_DEBUG_PLUGINS wording, which
# differs in Fedora's Qt 6.11. Every other function in both suites runs.
for suite in test_fileops test_theme_chooser; do
  case $suite in
  test_fileops) skip=kindsFromMimeTypes ;;
  test_theme_chooser) skip=cliHelpAndFlags ;;
  esac
  ./$suite $(./$suite -functions | sed 's/()$//' | grep -vx "$skip")
done

%files
%license LICENSE
%{_docdir}/folio/
%{_bindir}/folio
%{_datadir}/applications/folio.desktop
%{_datadir}/applications/folio-chooser.desktop
%{_datadir}/xdg-desktop-portal/portals/folio.portal
%{_datadir}/dbus-1/services/org.freedesktop.impl.portal.desktop.folio.service
%{_datadir}/icons/hicolor/scalable/apps/folio.svg
%{_datadir}/folio/

%changelog
* Fri Dec 04 2026 omedora <noreply@omedora> - 0.8.4-1
- Initial from-source (CMake/Qt6) build of folio (https://github.com/omacom/folio),
  Omarchy 4.6's file manager. Upstream's cmake --install layout, except the
  FileManager1 D-Bus service, which stays Nautilus's on Fedora.
