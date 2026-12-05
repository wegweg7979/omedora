# hyprland-preview-share-picker.spec — Hyprland screen-share picker (omedora).
#
# An alternative xdg-desktop-portal-hyprland custom share picker that shows
# live window + monitor previews. omarchy wires it in via
# config/hypr/xdph.conf (custom_picker_binary = hyprland-preview-share-picker)
# and ships a per-user config + theme under
# ~/.config/hyprland-preview-share-picker/.
#
# This is a FROM-SOURCE spec (like swayosd.spec): upstream ships no release
# binaries. It's a Rust project (edition 2024 — Fedora 44's rust 1.95 builds it
# fine; no nightly needed despite the AUR's cargo-nightly makedepend).
#
# Submodule wrinkle: the crate's `lib/` subcrate runs wayland-scanner at build
# time against hyprland-protocols XML that upstream vendors as a GIT SUBMODULE
# (lib/hyprland-protocols). GitHub release tarballs do NOT include submodule
# contents, so we fetch that protocols tree as a second Source and drop it into
# place in %prep. The submodule is pinned at hyprwm/hyprland-protocols commit
# 3a5c2bd (the commit lib/hyprland-protocols points at for v0.2.1, v0.3.1 and
# the pinned snapshot alike).
#
# Pinned to a snapshot past v0.3.1, as Omarchy 4.6 does (0.3.1.r3.g90ee200):
# it adds upstream PR #33, without which a monitor running a custom mode (e.g.
# 3840x2160@143 reporting 143.99 Hz) has no matching mode and is missing from
# the picker (upstream issue #32).
#
# Hermetic/offline crate build (like satty/swayosd): we build fully offline
# against a `cargo vendor` tarball (Source2) of upstream's pinned Cargo.lock,
# generated at SRPM-gen time by build-local.sh / .copr/srpm.sh. `%%cargo_prep -v
# vendor` writes .cargo/config.toml with offline mode on, so cargo never touches
# crates.io — a successful build proves every crate (image, gtk4-rs, …) was
# vendored. (COPR's mock build phase has no network, which is why this matters.)
#
# Runtime dep note: `Requires: xdg-desktop-portal-hyprland` now resolves from
# the omedora repo (vendored as omedora/packaging/copr/xdg-desktop-portal-
# hyprland.spec) and is built from omedora's own COPR (task #66 vendored the
# whole hyprwm stack).

%global protocols_commit 3a5c2bda1c1a4e55cc1330c782547695a93f05b2
%global base_version 0.3.1
%global commit 90ee200c6876174e434fefa124a9ce9a721e01b1
%global shortcommit %(c=%{commit}; echo ${c:0:7})
%global snapshot 20261116

Name:           hyprland-preview-share-picker
Version:        %{base_version}^%{snapshot}.git%{shortcommit}
Release:        1%{?dist}
Summary:        Alternative Hyprland share picker with window and monitor previews

# Upstream LICENSE is MIT.
License:        MIT
URL:            https://github.com/WhySoBad/hyprland-preview-share-picker

# Main source: the pinned commit's archive (unpacks to NAME-COMMIT/).
Source0:        %{url}/archive/%{commit}/%{name}-%{commit}.tar.gz
# The hyprland-protocols git submodule, fetched as a standalone tarball at the
# pinned commit. GitHub's archive for a commit unpacks to
# hyprland-protocols-<commit>/.
Source1:        https://github.com/hyprwm/hyprland-protocols/archive/%{protocols_commit}/hyprland-protocols-%{protocols_commit}.tar.gz
# Source2: `cargo vendor` tarball of upstream's pinned Cargo.lock. NOT committed;
# regenerated deterministically at SRPM-gen time. Unpacked to ./vendor/ in %%prep.
Source2:        %{name}-%{version}-vendor.tar.zst

# Compiled for x86_64 (the only arch omedora targets right now).
ExclusiveArch:  x86_64

# --- Build toolchain -------------------------------------------------------
# Rust + cargo build the binary; the gtk4 / wayland crates link C libs.
BuildRequires:  cargo
BuildRequires:  rust
# cargo-rpm-macros provides %%cargo_prep / %%cargo_build + the offline
# .cargo/config.toml seal and the license macros. >= 24 has the -v vendor flag.
BuildRequires:  cargo-rpm-macros >= 24
BuildRequires:  gcc
BuildRequires:  pkgconfig
# C libraries the gtk4-rs / gtk4-layer-shell / wayland crates link against.
BuildRequires:  gtk4-devel
BuildRequires:  gtk4-layer-shell-devel
BuildRequires:  wayland-devel

# --- Runtime ---------------------------------------------------------------
# RPM auto-detects link-time .so deps (gtk4, wayland) of the compiled binary;
# name the layer-shell lib explicitly so it's guaranteed present. The picker is
# invoked by xdg-desktop-portal-hyprland; slurp is used for region selection.
Requires:       gtk4-layer-shell
Requires:       xdg-desktop-portal-hyprland
Requires:       slurp

%description
hyprland-preview-share-picker is an alternative share picker for
xdg-desktop-portal-hyprland that renders live window and monitor previews when
selecting a screen-share source. omedora wires it in as the custom picker
binary for the portal's screencopy backend.

%prep
# The commit archive unpacks to %{name}-%{commit}/.
%autosetup -n %{name}-%{commit}
# Drop the hyprland-protocols submodule contents into lib/hyprland-protocols/.
# lib/src/protocols/*.rs reads ./hyprland-protocols/protocols/*.xml at build
# time (path relative to the lib/ crate root).
tar -xf %{SOURCE1}
rmdir lib/hyprland-protocols 2>/dev/null || true
mv hyprland-protocols-%{protocols_commit} lib/hyprland-protocols
# Unpack the (build-time-generated) cargo-vendor tarball (creates ./vendor/),
# then have %%cargo_prep wire .cargo/config.toml to it with offline mode on.
%setup -q -T -D -a 2 -n %{name}-%{commit}
%cargo_prep -v vendor
# build.rs shells out to `git describe` for the --version banner. Without git it
# prints "unknown"; with git but no repository it slices an empty string and
# panics. Pin the banner instead, as the Arch package does.
cat > build.rs <<'EOF'
fn main() {
    println!("cargo::rustc-env=GIT_VERSION=v%{base_version}-r3-g%{shortcommit}");
}
EOF

%build
# Offline build against the vendored crates (no crates.io).
%cargo_build
# Record the bundled crates' licenses + manifest for the %%license payload.
%{cargo_license_summary}
%{cargo_license} > LICENSE.dependencies
%{cargo_vendor_manifest}

%install
# cargo-rpm-macros 28 (F44/F45) builds with --profile rpm, so the binary is in
# target/rpm/, not target/release/.
install -Dm0755 -t %{buildroot}%{_bindir} target/rpm/%{name}
# Ship the config schema (the AUR package does the same), generated by the
# freshly built binary.
./target/rpm/%{name} schema > schema.json
install -Dm0644 -t %{buildroot}%{_datadir}/%{name} schema.json

%files
%license LICENSE
# Aggregated dependency license info from the vendored crate tree.
%license LICENSE.dependencies
%license cargo-vendor.txt
%doc README.md
%{_bindir}/%{name}
%dir %{_datadir}/%{name}
%{_datadir}/%{name}/schema.json

%changelog
* Fri Dec 04 2026 omedora <noreply@omedora> - 0.3.1^20261116.git90ee200-1
- Update to 0.3.1 plus upstream PR #33 (snapshot 90ee200, as Omarchy 4.6
  stable ships it): monitors on custom modes show up in the picker again.
- Build from the commit archive; the hyprland-protocols submodule pin is
  unchanged (3a5c2bd).
- Replace build.rs with a fixed --version banner instead of git describe.
- Install from target/rpm/: cargo-rpm-macros 28 builds with --profile rpm.

* Sat May 30 2026 omedora <noreply@omedora> - 0.2.1-1
- Initial from-source build of hyprland-preview-share-picker (cargo build).
- hyprland-protocols submodule fetched as Source1 (pinned commit 3a5c2bd) and
  staged into lib/hyprland-protocols for the build-time wayland-scanner step.
- Hermetic vendored/offline crate build (cargo-vendor tarball generated at
  SRPM-gen time), matching satty/swayosd; no crates.io access at build time.
