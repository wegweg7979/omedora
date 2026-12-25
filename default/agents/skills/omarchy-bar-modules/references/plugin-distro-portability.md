# Porting an Omarchy plugin to Fedora / bootc hosts

For a plugin whose pages read the machine — packages, apps, disks, about — and
was written against Arch. The window, the theme, the QML kit and the pages are
distro-neutral; what is not is the vocabulary underneath: pacman's database, the
AUR, and `omarchy-` commands that already dispatch per distro on their own.

## Fork shape first

Make the port a real fork with upstream history, not a copy: `gh repo create
<owner>/<plugin>-fedora`, clone upstream, `git remote rename origin upstream`,
add the new repo as `origin`, push. Upstream then merges (`git fetch upstream`)
instead of being a source you have to eyeball. Give the fork its own manifest
`id` (`<user>.<plugin>`) so it can sit beside the original, and change every
place that id appears — see the SKILL's renaming pitfall.

## Split, don't rewrite

omedora already routes per distro by exec'ing siblings from `bin/fedora/` and
`bin/omarchy-ostree/`. Follow that shape instead of editing upstream's readers:

- `lib/distro.sh` — one memoised `omacontrol_distro`-style helper returning
  `arch | fedora | fedora-ostree` from `omarchy-distro` (fallback: `/run/ostree-booted`
  → image, `command -v dnf` → mutable Fedora, else arch), plus `image_mode` and
  `rpm_host` predicates.
- `lib/<topic>.sh` keeps its subcommand contract and its Arch readers; each
  reader starts with `if rpm_host; then fedora_<reader>; return; fi`.
- `lib/<topic>-fedora.sh` holds rpm/Flatpak/mise/deployment readers.

The state document keeps every existing field name and only **adds** (`mode`,
`image`, …), so no page has to be re-learned and a merge from upstream stays a
textual merge.

## What each Arch concept becomes

| Arch | Fedora (mutable) | Fedora (bootc/ostree) |
|---|---|---|
| `expac -Q` inventory | `rpm -qa --qf` one read | same |
| `expac -S` sync database / repository name | `%{VENDOR}` from the package | same |
| AUR / `foreign` | Flatpak and mise tools | same |
| `checkupdates` + `yay -Qua` pending | `dnf repoquery --upgrades` + `flatpak remote-ls --updates` | a **staged deployment** (see below) + Flatpak |
| `pacman -Qqo` ownership | `rpm -qf` | same |
| `pacman -Rns` removal | `dnf remove` / `flatpak uninstall` | nothing: explain the rebake |
| `*.pacnew` | `*.rpmnew` / `*.rpmsave` (no `rpmconf` on omedora hosts) | same |
| pacman cache prune | `dnf clean`, `flatpak uninstall --unused` | same (dnf5 keeps no superseded versions) |
| `/var/log/pacman.log` history | — | `rpm-ostree status --json` deployments |
| OS age from the first pacman line | — | oldest deployment timestamp |

Point anything that decides "is an update waiting" at the `staged` rule in the
`fedora-atomic-hurunagus` skill: timestamps lie for rebuilt images.

## Data sources that work, with the numbers

- `rpm -qa --qf '%{SIZE}\t%{NAME}\t%{VERSION}-%{RELEASE}\t%{VENDOR}\t%{INSTALLTIME}\t%{SUMMARY}\n'`
  — 2 170 packages in 0.4 s. `%{VENDOR}` is the whole "where did it come from"
  column: `Fedora Project` → Fedora, `Fedora Copr - user <u>` → COPR `<u>`,
  `(none)` → local, anything else (negativo17.org, ublue-os, a vendor) as-is.
- `flatpak list --app --columns=application,name,version,origin,size` — 79 apps
  in 20 ms. Sizes are prose (`1.2 GB`) with a narrow no-break space: match
  `([0-9.]+)[^0-9A-Za-z]*([A-Za-z]+)` rather than splitting on a space.
- `flatpak remote-ls --updates --columns=application,version,origin` — network,
  so cache it on the same "checked at" schedule as the Arch side's sync.
- `mise ls --json` — one row per **tool**, not per version: the JSON lists
  versions a config asks for as well as installed ones, and its `installed`
  flag is not reliable (a tool with an install dir reports false). Prefer
  `active`, then `installed`, then the first entry.
- `rpm-ostree status --json` — deployments with `booted`, `staged`, `version`,
  `container-image-reference`, `timestamp`; unprivileged (`bootc status` is not).
- `fastfetch --format json -s Packages` on Fedora answers
  `{all, rpm, flatpakSystem}` — there is **no `pacman` key**, so an
  `$f.Packages.pacman` fallback renders blank. Use `all // pacman // rpm`.

## Traps that cost real time

- **`rpm -q` reports a missing package on stdout**: `package foo is not
  installed`. A non-empty answer is not a record — check the first field equals
  the name asked for, or the sentence is parsed as a package with no fields
  (`startswith() requires string inputs` downstream). Same for `%{URL}`: only
  hand an address on if it starts `http`.
- **Ownership cannot be batched.** `rpm -qf` prints the package, not the file it
  was asked about, and unowned paths produce no line at all, so N paths do not
  line up with N answers. One `rpm -qf` per path, cached in a map keyed by the
  candidate list (and the Flatpak versions, or an upgrade serves a stale
  version); 400 entries are ~1 s cold, 0.6 s per poll warm.
- **Reuse the wrappers that already dispatch.** `omarchy-update` (rebases on an
  image host), `omarchy-pkg-remove` (already prints the immutable-host refusal),
  `omarchy-launch-floating-terminal-with-presentation` for anything that wants a
  password or a `gum confirm`, `omarchy-launch-tui` for a log. Reimplementing one
  of these is how the plugin starts disagreeing with the bar.
- **Removal on an image host is a *sentence*, not a failure.** An rpm in the
  image cannot be removed; say what to change in `fedora.toml`/Containerfile and
  rebase, and hide the buttons that would do nothing (the bulk picker, the
  "remove several" row). A Flatpak and a mise tool can go, in a terminal.
- **Buttons that open a terminal must quote the name** (`printf '%q'`) — it came
  off the machine, and a message assembled with `'$name'` breaks on an
  apostrophe.
- **Chip rows that grow with the data overflow.** Eleven vendors as eleven chips
  run off the page; filter by *tier* (Image / Flatpak / mise, Arch keeps
  origin chips) and let a From column carry the vendor name.

## Verify with counts, from the installed copy

```sh
P=~/.config/omarchy/plugins/<id>
st=$($P/bin/<cli> packages state); ls=$($P/bin/<cli> packages list)
[ "$(jq length <<<"$ls")" = "$(( $(rpm -qa | wc -l) + $(flatpak list --app | wc -l) + $(mise ls --json | jq 'keys|length') ))" ]
echo "inventory $(jq .installed <<<"$st") vs rows $(jq length <<<"$ls")"
```

Then `omarchy plugin validate <dir>`, Qt 6 `qmllint` (on Fedora the binary is
`/usr/lib64/qt6/bin/qmllint`, not the `/usr/lib/qt6/bin` some repo scripts
assume), and a journal read filtered to the plugin path — a page that failed to
load reports as `TypeError`/`is not a type` there, never as the word "error"'s
neighbours alone.
