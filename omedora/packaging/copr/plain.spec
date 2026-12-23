# plain.spec — Omarchy's text editor for config files (omedora).
#
# plain (https://github.com/omacom/plain, MIT) is Omarchy 4.6's default text
# editor (Setup > Defaults > Editor > Plain, omarchy-launch-editor). Arch
# recipe: omacom-io/omarchy-pkgs/pkgbuilds/plain.
#
# COPR-safe: a plain C++17 CMake build against Fedora's Qt 6, so every
# dependency is a BuildRequires and the build needs no network. Mirrors
# upstream's ./bin/build and the PKGBUILD's package() layout, like
# monologue.spec. The version comes from the tarball's plain-<version>
# directory name, which %%autosetup keeps.

# Upstream builds Release (no -g); there is no debug info worth a package.
%global debug_package %{nil}

Name:           plain
Version:        0.4.2
Release:        2%{?dist}
Summary:        Omarchy's text editor for config files

License:        MIT
URL:            https://github.com/omacom/plain

# GitHub's tag archive unpacks to plain-<version>/. build-local.sh (spectool -g)
# fetches it and verifies it against plain.spec.sources.
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz
# Fedora: SELinux gives every file a security.selinux attribute, which plain
# took as a reason to refuse its atomic (rename) save, so every save asked to
# write in place and the save tests failed in COPR's SELinux builders. Ignore
# just that attribute; the renamed-in copy gets its folder's default label.
Patch0:         plain-ignore-selinux-label.patch

# Compiled for x86_64 (the only arch omedora targets right now).
ExclusiveArch:  x86_64

BuildRequires:  cmake >= 3.21
BuildRequires:  gcc-c++
BuildRequires:  make
BuildRequires:  desktop-file-utils
# Core Gui Qml Quick QuickControls2 DBus Network Test (CMakeLists.txt).
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtdeclarative-devel

# QML modules and the Wayland platform the UI loads at runtime, and the portal
# behind its file dialogs (the PKGBUILD's depends).
Requires:       qt6-qtdeclarative%{?_isa}
Requires:       qt6-qtwayland%{?_isa}
Requires:       xdg-desktop-portal
Requires:       hicolor-icon-theme

%description
Plain is Omarchy's small text editor for config and text files, following the
Omarchy theme.

%prep
%autosetup -n %{name}-%{version} -p1

%build
%set_build_flags
cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
cmake --build build %{?_smp_mflags}

%install
install -D -m 0755 build/plain %{buildroot}%{_bindir}/plain
install -D -m 0644 pkgbuild/plain.svg \
  %{buildroot}%{_datadir}/icons/hicolor/scalable/apps/plain.svg
install -D -m 0644 pkgbuild/plain.desktop \
  %{buildroot}%{_datadir}/applications/plain.desktop

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/plain.desktop
cd build
# The file tree sorts names naturally (file9 before file10) through QCollator,
# which ignores numeric ordering in the C locale (C.UTF-8 included), the one
# rpmbuild runs under. Qt's collation comes from ICU, so naming a real locale
# is enough; no glibc langpack is needed.
LANG=en_US.UTF-8 LC_ALL=en_US.UTF-8 ctest --output-on-failure

%files
%license LICENSE
%doc README.md
%{_bindir}/plain
%{_datadir}/icons/hicolor/scalable/apps/plain.svg
%{_datadir}/applications/plain.desktop

%changelog
* Sat Dec 05 2026 omedora <noreply@omedora> - 0.4.2-2
- Ignore the SELinux label when deciding whether a save can replace the file
  by rename (plain-ignore-selinux-label.patch).

* Fri Dec 04 2026 omedora <noreply@omedora> - 0.4.2-1
- Initial from-source (CMake/Qt6) build of plain (https://github.com/omacom/plain),
  Omarchy 4.6's default text editor. Mirrors upstream's ./bin/build and the
  PKGBUILD layout.
