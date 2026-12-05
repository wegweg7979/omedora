echo "Install the speaker tuning for XPS 2026 14/16"

# Speaker tunings are PipeWire filter-chain drop-ins gated on a hardware
# predicate, so this is a no-op on machines without one. The limiter is an LV2
# plugin and the graph will not instantiate without it.
#
# omedora: skip on the immutable host. lsp-plugins-lv2 is not baked into the
# image, and the immutable pkg helper exits 1 on an unmapped dnf package —
# which would abort the whole migration run rather than tune a speaker. If the
# tuning is ever baked (fedora.toml + image build), drop this gate.
[[ "$(omarchy-distro)" == fedora* ]] && exit 0

if omarchy-audio-tuning match >/dev/null 2>&1; then
  omarchy-pkg-add lsp-plugins-lv2
  omarchy-audio-tuning on
fi
