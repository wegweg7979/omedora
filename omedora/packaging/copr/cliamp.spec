# cliamp.spec — the retro terminal music player Omarchy 4.6 pins in its dock
# (omedora).
#
# cliamp (https://github.com/bjarneo/cliamp, MIT) is in Omarchy's base set: the
# 4.6 dock pins it (config/omarchy/shell.json) and SUPER+SHIFT+ALT+M opens it
# (default/hypr/bindings/applications.lua). Arch recipe:
# omacom-io/omarchy-pkgs/pkgbuilds/cliamp.
#
# COPR-safe: the Go module tree is vendored at SRPM time (.copr/srpm.sh's
# *-go-vendor.tar.* step runs `go mod vendor` against Source0's go.sum), so the
# build phase runs offline with -mod=vendor. Audio goes through oto's ALSA
# backend and the FLAC/MP3/Vorbis decoders link the system codec libraries, all
# through cgo (the PKGBUILD's alsa-lib/flac/mpg123/libvorbis/libogg depends).
# ffmpeg and yt-dlp are runtime tools (transcoding, streaming sources).

# Built -s -w like the PKGBUILD; there is no debug info worth a package.
%global debug_package %{nil}

Name:           cliamp
Version:        2.5.0
Release:        1%{?dist}
Summary:        A retro terminal music player inspired by Winamp 2.x

# cliamp is MIT; the vendored Go modules are under their own permissive
# licenses (MIT, BSD-2/3-Clause, Apache-2.0, ISC, MPL-2.0).
License:        MIT
URL:            https://github.com/bjarneo/cliamp

# GitHub's tag archive unpacks to cliamp-<version>/. build-local.sh (spectool -g)
# fetches it and verifies it against cliamp.spec.sources.
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz
# Generated at SRPM time (go mod vendor), not downloaded; unpacks to vendor/.
Source1:        %{name}-%{version}-go-vendor.tar.zst

# Compiled for x86_64 (the only arch omedora targets right now).
ExclusiveArch:  x86_64

# go.mod: go 1.26.11. Fedora 44 ships 1.26.11, Fedora 45 1.27.
BuildRequires:  golang >= 1.26.11
BuildRequires:  gcc
BuildRequires:  pkgconfig(alsa)
# cgo decoders: go-librespot's flac/mp3 and vorbis-go link the system codecs.
BuildRequires:  pkgconfig(flac)
BuildRequires:  pkgconfig(libmpg123)
BuildRequires:  pkgconfig(ogg)
BuildRequires:  pkgconfig(vorbis)
BuildRequires:  pkgconfig(vorbisenc)
BuildRequires:  desktop-file-utils

Requires:       /usr/bin/ffmpeg
Requires:       yt-dlp
# ALSA output reaches PipeWire through its ALSA plugin.
Recommends:     pipewire-alsa

%description
cliamp is a terminal music player modelled on Winamp 2.x: local files,
playlists, internet radio and streaming sources, with a spectrum visualizer
and equalizer. Omarchy pins it in its dock as the default music player.

%prep
%autosetup -n %{name}-%{version} -a1

%build
export CGO_ENABLED=1 GOTOOLCHAIN=local GOFLAGS="-mod=vendor -trimpath -buildmode=pie"
export CGO_CFLAGS="%{optflags}" CGO_LDFLAGS="%{?build_ldflags}"
go build -ldflags="-s -w -X main.version=v%{version} -linkmode=external" -o cliamp .

%install
install -Dm755 cliamp %{buildroot}%{_bindir}/cliamp
install -Dm644 cliamp.desktop %{buildroot}%{_datadir}/applications/cliamp.desktop
install -Dm644 Cliamp.png %{buildroot}%{_datadir}/icons/hicolor/512x512/apps/cliamp.png
install -Dm644 Cliamp.png %{buildroot}%{_datadir}/pixmaps/cliamp.png

%check
desktop-file-validate %{buildroot}%{_datadir}/applications/cliamp.desktop
# The binary links and starts (no terminal, no audio needed).
./cliamp --version

%files
%license LICENSE
%doc README.md
%{_bindir}/cliamp
%{_datadir}/applications/cliamp.desktop
%{_datadir}/icons/hicolor/512x512/apps/cliamp.png
%{_datadir}/pixmaps/cliamp.png

%changelog
* Sat Dec 05 2026 omedora <noreply@omedora> - 2.5.0-1
- Initial from-source (Go, vendored) build of cliamp
  (https://github.com/bjarneo/cliamp) for Omarchy 4.6's dock pin.
