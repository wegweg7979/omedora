# omarchy-screensaver.spec — Omarchy's native Wayland screensaver (omedora).
#
# omarchy-screensaver (https://github.com/omacom/omarchy-screensaver, MIT) is
# the Rust screensaver Omarchy 4.6 added to its base set; omarchy-launch-
# screensaver execs it from /usr/lib/omarchy-screensaver/, a path the
# byte-identical launcher, omarchy-system-lock and omarchy-debug-idle all name.
# Arch recipe: omacom-io/omarchy-pkgs/pkgbuilds/omarchy-screensaver.
#
# COPR-safe like tensaku.spec: crates come from a cargo-vendor tarball that
# .copr/srpm.sh (and build-local.sh) generate from upstream's Cargo.lock at
# SRPM time, and the build runs offline. One crate, ttfx, is a git dependency
# (github.com/omacom/ttfx, tag v0.5.1); %%prep points its git source at the
# same vendor directory, since %%cargo_prep only replaces crates.io.

Name:           omarchy-screensaver
Version:        1.3.1
Release:        1%{?dist}
Summary:        Native Wayland screensaver for Omarchy

# omarchy-screensaver is MIT; the vendored crates' licenses are listed in
# LICENSE.dependencies (the %%cargo_license output).
License:        MIT
URL:            https://github.com/omacom/omarchy-screensaver

# GitHub's tag archive unpacks to omarchy-screensaver-<version>/.
Source0:        %{url}/archive/refs/tags/v%{version}/%{name}-%{version}.tar.gz
# Source1: `cargo vendor` tarball of upstream's pinned Cargo.lock. NOT committed:
# generated deterministically into SOURCES/ at SRPM time. Unpacks to vendor/.
Source1:        %{name}-%{version}-vendor.tar.zst

# Compiled for x86_64 (the only arch omedora targets right now).
ExclusiveArch:  x86_64

BuildRequires:  cargo
BuildRequires:  rust
# %%cargo_prep / %%cargo_build and the license macros; >= 24 has -v vendor.
BuildRequires:  cargo-rpm-macros >= 24
BuildRequires:  gcc
BuildRequires:  pkgconf-pkg-config
# smithay-client-toolkit links libxkbcommon; wayland-client links libwayland.
BuildRequires:  pkgconfig(xkbcommon)
BuildRequires:  wayland-devel

# Without JetBrains Mono Nerd Font at its Arch path, the screensaver asks
# fontconfig for a monospace font.
Requires:       fontconfig

%description
omarchy-screensaver draws Omarchy's text-effect screensaver on every display
as a native Wayland layer surface.

%prep
%autosetup -n %{name}-%{version}
%setup -q -T -D -a 1 -n %{name}-%{version}
%cargo_prep -v vendor
# cargo vendor also copied the git dependency into vendor/; route its source
# there too, or the offline build would try to fetch it.
cat >> .cargo/config.toml <<'EOF'

[source."git+https://github.com/omacom/ttfx?tag=v0.5.1"]
git = "https://github.com/omacom/ttfx"
tag = "v0.5.1"
replace-with = "vendored-sources"
EOF

%build
%cargo_build
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
# Fedora's cargo macros build with --profile rpm (target/rpm/).
install -D -m 0755 target/rpm/omarchy-launch-screensaver \
  %{buildroot}%{_prefix}/lib/omarchy-screensaver/omarchy-screensaver

%check
%{buildroot}%{_prefix}/lib/omarchy-screensaver/omarchy-screensaver --help >/dev/null

%files
%license LICENSE
%license LICENSE.dependencies
%license cargo-vendor.txt
%doc README.md
%dir %{_prefix}/lib/omarchy-screensaver
%{_prefix}/lib/omarchy-screensaver/omarchy-screensaver

%changelog
* Fri Dec 04 2026 omedora <noreply@omedora> - 1.3.1-1
- Initial from-source (vendored, offline Cargo) build of omarchy-screensaver
  (https://github.com/omacom/omarchy-screensaver), Omarchy 4.6's screensaver,
  at the /usr/lib path omarchy-launch-screensaver execs.
