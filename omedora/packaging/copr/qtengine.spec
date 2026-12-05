# qtengine.spec — Qt platform theme using KDE color schemes (omedora).
#
# qtengine (https://github.com/kossLAN/qtengine, BSD-2-Clause) is the Qt
# platform theme Omarchy 4.6 switched to: default/hypr/envs.lua sets
# QT_QPA_PLATFORMTHEME=qtengine, so without it Qt apps start unthemed and
# warn. Arch recipe: omacom-io/omarchy-pkgs/pkgbuilds/qtengine.
#
# Split like the PKGBUILD (and like kvantum): qtengine is the Qt 6 theme and
# qtengine-qt5 the Qt 5 one, so the Qt 6 theme doesn't pull in Qt 5 and KDE
# Frameworks 5. Both read the same config.json. COPR-safe: two CMake builds
# from one tree against Fedora's Qt and KF packages, no network.
#
# Both themes use Qt's private platform-theme API. Like quickshell.spec, the
# packages don't pin the exact Qt version (that would hold back Fedora's Qt
# updates); rebuild qtengine when Fedora moves to a new Qt minor release.

Name:           qtengine
Version:        0.2.4
Release:        1%{?dist}
Summary:        Easily configurable Qt 6 platform theme using KDE color schemes

License:        BSD-2-Clause
URL:            https://github.com/kossLAN/qtengine

# GitHub's tag archive unpacks to qtengine-<version>/. build-local.sh
# (spectool -g) fetches it and verifies it against qtengine.spec.sources.
Source0:        %{url}/archive/%{version}/%{name}-%{version}.tar.gz

# Compiled for x86_64 (the only arch omedora targets right now).
ExclusiveArch:  x86_64

BuildRequires:  cmake
BuildRequires:  gcc-c++
BuildRequires:  make
BuildRequires:  extra-cmake-modules
# Qt 6 theme: Core Gui Widgets DBus GuiPrivate QuickControls2 + KF6.
BuildRequires:  qt6-qtbase-devel
BuildRequires:  qt6-qtbase-private-devel
BuildRequires:  qt6-qtdeclarative-devel
BuildRequires:  kf6-kconfig-devel
BuildRequires:  kf6-kcolorscheme-devel
BuildRequires:  kf6-kiconthemes-devel
# Qt 5 theme: Core Gui Widgets DBus ThemeSupport (private) QuickControls2 + KF5.
BuildRequires:  qt5-qtbase-devel
BuildRequires:  qt5-qtbase-private-devel
# Qt5ThemeSupport is a static library; Fedora ships it in -static.
BuildRequires:  qt5-qtbase-static
BuildRequires:  qt5-qtquickcontrols2-devel
BuildRequires:  kf5-kconfig-devel
BuildRequires:  kf5-kconfigwidgets-devel
BuildRequires:  kf5-kiconthemes-devel

%description
qtengine is a Qt 6 platform theme that takes its colors from a KDE color
scheme and its settings from one JSON file, so Qt apps follow the desktop
theme without KDE.

%package qt5
Summary:        Easily configurable Qt 5 platform theme using KDE color schemes

%description qt5
The Qt 5 build of qtengine, a platform theme that takes its colors from a KDE
color scheme and its settings from the same JSON file as the Qt 6 theme.

%prep
%autosetup -n %{name}-%{version}

%build
%set_build_flags
# QtQuick Controls support (theme.quickStyle) is optional upstream and silently
# dropped when the module is missing; require it, as the PKGBUILD does.
cmake -S . -B build-qt6 \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DCMAKE_INSTALL_PREFIX=%{_prefix} \
  -DCMAKE_INSTALL_LIBDIR=%{_lib} \
  -DCMAKE_SKIP_INSTALL_RPATH=ON \
  -DCMAKE_REQUIRE_FIND_PACKAGE_Qt6QuickControls2=ON \
  -DBUILD_QT5=OFF \
  -DQT6_PLUGINDIR=%{_lib}/qt6/plugins
cmake --build build-qt6 %{?_smp_mflags}

cmake -S . -B build-qt5 \
  -DCMAKE_BUILD_TYPE=RelWithDebInfo \
  -DCMAKE_INSTALL_PREFIX=%{_prefix} \
  -DCMAKE_INSTALL_LIBDIR=%{_lib} \
  -DCMAKE_SKIP_INSTALL_RPATH=ON \
  -DCMAKE_REQUIRE_FIND_PACKAGE_Qt5QuickControls2=ON \
  -DBUILD_QT6=OFF \
  -DQT5_PLUGINDIR=%{_lib}/qt5/plugins
cmake --build build-qt5 %{?_smp_mflags}

%install
DESTDIR=%{buildroot} cmake --install build-qt6
DESTDIR=%{buildroot} cmake --install build-qt5

%check
# Each theme loads into its own Qt: the plugin files are where Fedora's Qt
# looks for platform themes and styles.
test -f %{buildroot}%{_qt6_plugindir}/platformthemes/libqt6engine-plugin.so
test -f %{buildroot}%{_qt6_plugindir}/styles/libqt6engine-style.so
test -f %{buildroot}%{_qt5_plugindir}/platformthemes/libqt5engine-plugin.so
test -f %{buildroot}%{_qt5_plugindir}/styles/libqt5engine-style.so

%files
%license LICENSE
%doc README.md
%{_libdir}/libqt6engine-common.so
%{_qt6_plugindir}/platformthemes/libqt6engine-plugin.so
%{_qt6_plugindir}/styles/libqt6engine-style.so

%files qt5
%license LICENSE
%{_libdir}/libqt5engine-common.so
%{_qt5_plugindir}/platformthemes/libqt5engine-plugin.so
%{_qt5_plugindir}/styles/libqt5engine-style.so

%changelog
* Fri Dec 04 2026 omedora <noreply@omedora> - 0.2.4-1
- Initial build of qtengine (https://github.com/kossLAN/qtengine), the Qt
  platform theme Omarchy 4.6 sets in QT_QPA_PLATFORMTHEME. Split into qtengine
  (Qt 6) and qtengine-qt5 like the PKGBUILD.
