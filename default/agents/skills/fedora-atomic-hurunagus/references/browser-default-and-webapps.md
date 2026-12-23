# Default browser and web apps (why "web apps need a Chromium-based browser" bites)

Every Omarchy web app — Game Vibes / vibes-studio, installed webapps, the
games launcher — dies at one hop, not in its own code:

`omarchy-games-vibes-launch` → `omarchy-launch-webapp <boot-url>` →
`omarchy-cmd-default-browser` → desktop entry → `browser --app=<url>`.

## The chain on this image family

- `~/.config/hyprland-mimeapps.list` ships with `x-scheme-handler/http=` and
  `https=omarchy-browser.desktop`. That is **correct and intended**: the entry
  only routes links back through `omarchy-launch-browser`, which focuses the
  running browser's window.
- `~/.config/mimeapps.list` must hold the **real** browser (e.g.
  `x-scheme-handler/http=brave-origin.desktop`). `omarchy-default-browser <x>`
  writes it via `xdg-settings set default-web-browser`.
- `omarchy-cmd-default-browser` reads each list in order, skips any
  `omarchy-browser.desktop` entry (it names no browser), and takes the first
  entry after it whose `Exec=` binary resolves.
- `omarchy-launch-webapp` only accepts a Chromium-based browser. If the default
  is Firefox-family, it falls back to `google-chrome.desktop` / `chromium.desktop`.

## The 4.6-rebase regression (both hurunagus hosts, Dec 2026)

Symptom: launching a game/webapp shows "web apps need a Chromium-based
browser" (or the launch silently shows nothing).

Cause: `~/.config/mimeapps.list`'s http line was the router entry
(`x-scheme-handler/http=omarchy-browser.desktop`) with no browser after it —
that belongs in `hyprland-mimeapps.list`, not here. With no usable http entry,
the resolver walked on to **Fedora's** `/usr/share/applications/mimeapps.list`
(from `shared-mime-info`, which names `org.mozilla.firefox.desktop`), answered
firefox, and the webapp launcher found no Chrome/Chromium to fall back to.

Diagnose in one line each (all safe, no window opens):

```bash
omarchy-cmd-default-browser        # firefox.desktop when the router leaked into mimeapps.list
grep -E '^x-scheme-handler/https?=' ~/.config/mimeapps.list
grep -E '^x-scheme-handler/https?=' ~/.config/hyprland-mimeapps.list
# prove the launch command without opening a window:
d=$(mktemp -d); printf '#!/bin/bash\necho "$*"\n' >$d/uwsm-app; chmod +x $d/uwsm-app
PATH="$d:$PATH" omarchy-launch-webapp about:blank; rm -rf $d
```

## Fixes

User-level, instant, reversible (back up `mimeapps.list` first):

```bash
xdg-mime default brave-origin.desktop x-scheme-handler/http
```

Then `omarchy-cmd-default-browser` answers `brave-origin.desktop`, and the
launcher runs `/usr/bin/brave-origin-stable --app=<url>`.

Image-level (omedora, additive-only — see `references/byte-identity-audit.md`):

- `bin/omarchy-launch-webapp`: append `brave-origin.desktop brave-browser.desktop`
  to the Chrome/Chromium fallback list (pure addition, no ALLOW entry needed).
- `bin/omarchy-cmd-default-browser`: read the same list again for its **https**
  handler before falling through to the data dirs — this edits upstream lines,
  so it needs a `CARRIED[...]` entry in `test/byte-identity-test.sh`.

## Traps

- **Never `omarchy-browser.desktop` in `~/.config/mimeapps.list`**: it resolves
  to nothing and hands the answer to Fedora's firefox list.
- **Flatpak Chromium cannot be the webapp browser.** Its entry is
  `org.chromium.Chromium.desktop` (does not match `chromium*`) and its `Exec=`
  is `flatpak 'run' --command=/app/bin/chromium org.chromium.Chromium ...`, so
  the launcher's first-word `browser_exec` would be `flatpak`. Use the native
  `brave-origin` RPM the image ships instead (it matches `brave*`, and its
  `Exec=/usr/bin/brave-origin-stable` takes `--app=`).
- `xdg-settings set default-web-browser` must run with `XDG_CURRENT_DESKTOP=`
  unset (that is what `omarchy-default-browser` does), otherwise it reads back
  the router from the desktop-specific list and refuses to change anything.
- The vibes **server** is rarely the fault: `omarchy-games-vibes-launch` boots
  node and prints the boot URL fine; only the browser hop fails. Test the hop
  with the stub above before digging into `vibes-server.mjs`.
