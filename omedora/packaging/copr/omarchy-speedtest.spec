# omarchy-speedtest.spec — Omarchy network speed test client (Go, standard-library-only).
#
# Source: https://github.com/omacom/omarchy-speedtest (tag v0.2.4).
# Installs the binary to /usr/lib/omarchy/speedtest, the path
# bin/omarchy-network-speedtest expects (client=${OMARCHY_SPEEDTEST_BINARY:-/usr/lib/omarchy/speedtest}).
#
# HERMETIC / BINARY-PACKAGED build (COPR-ready): the project is stdlib-only
# (go.mod declares no dependencies), so we ship the release binary pre-built
# (CGO_ENABLED=0) in Source1 instead of compiling inside the COPR mock. The
# mock chroot has no network and no Go toolchain, so this avoids a from-source
# build and keeps the build offline.

Name:           omarchy-speedtest
Version:        0.2.4
Release:        2%{?dist}
Summary:        Omarchy network speed test client
License:        MIT
URL:            https://github.com/omacom/omarchy-speedtest
Source0:        https://github.com/omacom/omarchy-speedtest/archive/refs/tags/v%{version}.tar.gz
Source1:        omarchy-speedtest_%{version}_linux_amd64.tar.gz

ExclusiveArch:  x86_64
%global debug_package %{nil}
%global __os_install_post %{nil}

%description
omarchy-speedtest is Omarchy's network speed test client. It measures
download or upload speed against speed.omarchy.org and powers the
`omarchy network speedtest` command and the speed test panel.

%prep
# Source1 is the release bundle: a FLAT archive whose root is the binary.
tar xzf %{SOURCE1}

%install
install -D -m 0755 omarchy-speedtest %{buildroot}%{_prefix}/lib/omarchy/speedtest

%files
%{_prefix}/lib/omarchy/speedtest
