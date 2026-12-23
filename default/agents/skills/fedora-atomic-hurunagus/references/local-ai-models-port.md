# Omarchy's local-AI model stack on Fedora (`omarchy-local-ai`, Fantasi, Flowtunes)

Load this when the user asks for **Flowtunes** ("the omarchy AI music app"), Fantasi,
local models in the agents panel, or "add omarchy-local-ai to the image".

## What the stack is

- **`omarchy-local-ai` — the engine.** Python entry script plus `catalog.toml`,
  `best.toml`, `recipes/`, `runtimes/`, `reviews/`, `measurements/`. Arch installs it to
  `/usr/share/omarchy-local-ai` and symlinks `/usr/bin/omarchy-local-ai`. The engine reads
  the catalog from the directory it is installed in, so tree and engine ship as ONE
  package and always match.
- **`omarchy-models`** (in `/usr/share/omarchy/bin`, owned by omedora) is the dispatcher:
  `omarchy models use best <text|image|video|music>`, `list [--json]`, `status`,
  `start|stop|hold|update|remove|share|network|pair|forget|logs|link`.
- **Models are rootless podman containers**: `ghcr.io/omacom/omarchy-local-ai/<runtime>@sha256:…`
  (amd64 + arm64 manifest lists) run as Quadlet units in `~/.config/containers/systemd`
  under the user systemd manager. The runtimes carry Mesa RADV/ANV *inside the image*, so
  the host needs no matching Mesa build — only a render node (`devices = ["render"]`,
  `group_add = "keep-groups"`).
- **Front ends**: Fantasi (images/video/songs), Flowtunes (endless generated music), and
  the agents panel for text models.

## Read-only proof first — before pricing or packaging

```
git clone --depth=1 https://github.com/omacom/omarchy-local-ai ~/.hermes/cache/scratch/ola
cd ~/.hermes/cache/scratch/ola
./omarchy-local-ai validate .     # "Catalog valid: N recipe(s), M runtime(s)", exit 0
./omarchy-local-ai list           # first line names the machine; per-recipe fit reasons
./omarchy-local-ai list --json    # id | kind | runtime | why it does not fit
```

This proves the engine runs on Fedora before a spec, a COPR build or an image build is
spent, and `list` alone gives the whole hardware verdict for that machine.

## Fedora packaging shape

- Upstream Arch recipe: `arch=('any')`, `depends=('python' 'systemd')`,
  `optdepends=('podman: …' 'crun: …')`; `package()` copies `catalog.toml best.toml recipes
  runtimes reviews measurements`, `agent_local.py`, the entry script, and the `/usr/bin`
  symlink. Nothing compiled.
- Mirror it as a noarch spec in `omedora/packaging/copr/omarchy-local-ai.spec` (same family
  as the `omarchy-themes-*` data specs): `BuildArch: noarch`, `Requires: python3, systemd`,
  `Recommends: podman, crun`. The engine is pure Python stdlib
  (`ctypes/fcntl/pty/termios/select/…`), so no Python packaging work is needed.
- It shells out to `omarchy-hw-platform` (machine pattern) and `omarchy-apply-gpu-memory`
  (a `ttm.pages_limit` drop-in) — both already in the omedora tree. `omarchy-agent-local`
  appears only as systemd unit and User-Agent *names*; do not go hunting for a missing
  binary called that.
- Fork state to flip on landing: `install/packages/fedora.toml` already carries
  `[omarchy-local-ai]`, `[fantasi]`, `[flowtunes]` as `source = "skip"` with the reason
  "package it when local-ai is ported". Change to `source = "dnf"` + `names = [...]`, and
  un-skip the omedora-disabled migrations that call `omarchy-pkg-add omarchy-local-ai`.
- The apps are SEPARATE packages and separate specs: `flowtunes` and `fantasi` are C++/Qt6
  Quick CMake apps — derive their specs from `packaging/copr/omaview.spec` (Qt6
  base + base-private + declarative + multimedia, wayland-client, `%global debug_package
  %{nil}`, `ExclusiveArch: x86_64`).

## The hardware gate — check it BEFORE promising anything plays

The catalog only knows these GPU classes (hard-coded in `agent_local.py`):

- `GFX_FAMILIES`: `gfx1151` → `amd-strix-halo`, `gfx1150` → `amd-strix-point`.
- `INTEL_FAMILIES` by PCI id: `0xb080` Arc B390, `0x64a0` Arc 140V, `0xe20b` Arc B580; any
  other Intel GPU on the **xe** kernel driver becomes `intel-xe-<id>`.
- NVIDIA via CDI: `nvidia-gb10`, `nvidia-n1x`, `nvidia-rtx*`, discrete.
- **Intel i915-era integrated graphics are deliberately excluded** (Iris Xe, HD, UHD),
  exactly as AMD iGPUs under 8 CUs are.

So on an i915 host `list` prints `This machine: no GPU, NN GB, x86` and every recipe reports
`unavailable: No supported GPU found on this machine`. `best.toml` carries `music` /
`images` / `videos` picks only per supported class, and Flowtunes reads the engine's list,
so it lands on "None of Omarchy's music models runs on this hardware." **Packaging does not
fix this.** Probe `lspci -d ::0300 -nn` on the box and state the verdict for that machine
instead of proposing an engine patch — a class added by hand is unmeasured and worth a
measurement run first, not a promise.

## Hidden recipes: experimental and retired

`HIDDEN_FLAGS = ("experimental", "retired")` keep a recipe out of `list` / `list.json` and
out of every `use best` pick (it can still be started by name). The only music model with a
CPU runtime — Stable Audio 3 Medium (`runtimes/stable-audio-3.toml`, `gpus = ["cpu"]`, ~2.5
GiB download, ~2.3 GiB peak RAM, a 180 s song in ~80 s, instrumental only) — is
`experimental`, so the GUI cannot see it. That CPU path is the one that runs on unsupported
or absent GPUs, and exposing it costs a catalog edit or an `--experimental`-aware front end,
not a port.

## Memory figures worth quoting

Music: ACE-Step 1.5 Turbo ~7.6 GiB download, ~8 GiB peak (with vocals), Vulkan, AMD+Intel
only; Stable Audio 3 ~8 GiB on NVIDIA, ~2.3 GiB on CPU (instrumental). Images: ~12 GiB
(FLUX.2 Klein 4B), 15 GiB (Z-Image Turbo). Video: MiniMax H3 ~25 GiB, so 64 GB machines.
When a model does not fit, the engine and the apps name the memory needed, list the models
holding the rest, and offer to stop the fewest of them.

## Proposing this to the user

Four separable workstreams, priced smallest first — present them as a table and mark (1)+(2)
as the default:

1. Package the engine (noarch spec + COPR build + `fedora.toml` flip) → `omarchy models*`
   works on every host.
2. Package `flowtunes` / `fantasi` specs → the apps exist at all.
3. Patch GPU classes for Intel i915 → needs a real measurement (~8 GiB GPU memory through
   Vulkan ANV on shared RAM); hold it, do not imply it will work.
4. Expose the CPU Stable Audio 3 → instrumental music anywhere, ~80 s per song.
