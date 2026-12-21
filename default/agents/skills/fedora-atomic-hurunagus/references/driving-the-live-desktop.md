# Driving the live desktop from an agent shell

Moved out of SKILL.md's body. Load this before launching, screenshotting or proving any
GUI app on these boxes - locally or over ssh.


GUI work on these boxes — launching a viewer, screenshotting a claim, proving a window
actually rendered — needs the compositor's environment, which is exported to its
CHILDREN and never to a fresh shell:

```bash
eval "$(bash scripts/wayland-env.sh)"   # WAYLAND_DISPLAY, XDG_RUNTIME_DIR, HYPRLAND_INSTANCE_SIGNATURE
```

- **On a REMOTE host over ssh the `/proc` scan has nothing to find** — a fleet box can
  sit with zero Wayland clients. Read the two facts off `/run/user/<uid>/` instead:
  the socket (`wayland-1`) and the compositor's signature directory
  (`hypr/<signature>`). Launch through the user manager so the app inherits a real
  session bus and audio (mpv, cava and `pactl` all need it), and get the logs and a
  clean stop for free:
  ```bash
  systemd-run --user --collect --unit=<app>-test \
    --setenv=XDG_RUNTIME_DIR=/run/user/1000 --setenv=WAYLAND_DISPLAY=wayland-1 \
    --setenv=HYPRLAND_INSTANCE_SIGNATURE=<sig> /path/to/<app>
  journalctl --user -u <app>-test -n 25   # then: systemctl --user stop <app>-test
  ```
  Copying a freshly built binary over is `scp` + an `md5sum` on both sides; confirm
  the window with `hyprctl -j clients` (class/title/size) rather than the app's exit.
  Stopping the unit is not optional — an audio app left running plays into the
  user's speakers from a machine they are not sitting at.

- **Never improvise the discovery.** `pgrep -f 'quickshell|Hyprland'` plus the first
  readable `/proc/<pid>/environ` returns a process that has `XDG_RUNTIME_DIR` but NOT
  `WAYLAND_DISPLAY`, and then `grim`, `hyprctl` and every Qt/GTK app fail with
  `failed to create display` — which reads as a broken tool rather than a missing
  variable, and costs a re-diagnosis every time. The script scans `/proc` for a process
  owned by the current user whose environ CONTAINS `WAYLAND_DISPLAY`; confirm it with
  `hyprctl -j monitors` before trusting it.
- **If the user is sitting at the machine, ASK FIRST.** "Is the panel open, what does it say?" is one word of their attention and beats a screenshot, a `/proc` scan and a scratch-profile rerun every time — measured the other way round: five minutes of forensic probing to answer a question their eyes already had, which they called out. Pixels and CDP are for when nobody is there to look (remote box, away from keyboard, or verifying after the fact).
- **Prove GUI claims from pixels, not exit codes.** `hyprctl clients` gives class/title/size/at (window existence); `grim <file>` + `vision_analyze` on the PNG is how you verify what is actually rendered — that a gallery shows real previews rather than placeholder icons, or which entries a file manager's sidebar really lists. A live process is not a rendered window.

**A window can be real and still frozen.** Mapping proves only that a surface exists; a port that blits one bitmap before the event loop ships a window that maps, plays audio and looks like a GUI while the picture never changes. For anything that should animate, the draw must be inside the event/beat loop and redraw every frame; verify with two `grim` frames ~1 s apart of the app's own rect — they must differ where the app owns pixels (beat dots/status), not merely be non-black. Compare a control element that should change so a dark or empty window isn't mistaken for a static image. For a mouse-driven app, click a known control and confirm its state/audio change (log or sink input), not just the pointer.
- **Measure colour; never report a colour defect off a vision description.** The model
  reads a small amount of a soft accent as "white/grey/monochrome" — it called a
  correctly-themed window "entirely greyscale" while the render carried the theme's
  `#7aa2f7` in 105–334 px. Before claiming an accent or theme is missing, count pixels
  (`PIL`: most-common colours plus a blue-dominant filter, `B > max(R,G) + 25`) and quote
  the hex and the count. The description is reliable for layout, text and clipping; not
  for hue.
- **Drive a GUI you cannot click through the app's OWN key bindings, with `wtype`.**
  `hyprctl activewindow` first (a freshly launched app is usually already focused), then
  `wtype -M ctrl -k l -m ctrl` (the app's Ctrl+L), `wtype 'query text'`, `wtype -k
  Return`. That proves a search-box → backend → list path with no mouse at all. A UI
  whose rows are `TapHandler`-only has NO keyboard path, so launch such an app in a mode
  that needs no click (its CLI flag or URL argument) and test the click separately.
- **`hyprctl dispatch` speaks Lua on this Hyprland line.** The old string form
  (`hyprctl dispatch focuswindow class:<cls>`) dies with a Lua parse error
  (`')' expected near 'class'`); dispatchers are `hl.dsp.*` (`hl.dsp.exec_cmd`,
  `hl.dsp.focus`), and a focus call needs the window's `address` from `hyprctl -j
  clients`. Check `hyprctl activewindow` before dispatching anything — the window you
  just launched is normally focused already, so the dispatch is usually unnecessary.
- **For a stateful GUI, reach the state BEFORE capturing.** A screenshot taken at the
  wrong moment is a false defect report: a player's first capture landed during a 15 s
  resolve and showed the raw URL as the title and `0:00 / 0:00`. Poll the app's own
  authority — its IPC socket, its log, its state file — until what you are proving is
  true, then `grim`, and verify the image before sending it to the user. For an
  mpv-backed player that authority is mpv's JSON IPC socket (`--input-ipc-server`):
  `time-pos` advancing plus a populated `audio-out-params` (`samplerate`,
  `channel-count`) is the proof audio is flowing, where a window title saying "playing"
  is not. Probe: `scripts/mpv-ipc-probe.py`.
- **Stop a test instance when the check is done** — the user is often away, and leaving audio playing on their session is an intrusion. Kill by exact name or with the `/proc`-scanning script (never `pkill -f` from an agent shell, see below), and if a sink-input is still active afterwards, name its owner before touching it: it is usually their own player, not yours.

For an audio app the user asks to stop, prove it is gone: no process by its name and no sink input owned by it (`pactl list short sink-inputs`; if one remains, `pactl list sink-inputs` names the owner). A flatpak instance or zombie can linger and keep the stream alive, and a pause/mute only silences the app while it keeps running.
- **Sweeping the test artifacts afterwards is two cleanups, and one of them can break
  your own shell.** On the remote box the copied binary lives in `~/.cache/<app>-test` —
  remove that directory and confirm it is gone; a test started with `systemd-run
  --collect` leaves NO unit behind, so do not report a stopped unit as still present.
  In the scratch dir, keep `hermes-snap-*.sh` — it is this session's environment
  snapshot, rewritten by every terminal call, and deleting it kills the shell for the
  rest of the conversation — plus any venv you will reuse (the `coprvenv`). The
  scratch pruner can still remove that venv (and an extracted source tree) mid-session
  while a long build runs; it is one `python3 -m venv` + `pip install copr` to bring
  back, so recreate it and carry on rather than reading it as a broken token. Clear the
  rest, then report `du -sh` and the entry count before→after rather than a list of
  names.
- **Launch long-lived GUIs with `terminal(background=true)`** — `&`, `setsid` and
  `nohup` wrappers are refused, and the app must outlive the call.
- **Running a GUI app from a CONTAINER onto the live session needs four things, and each
  absence reads as an app bug.** `--device /dev/dri` (no device → Mesa cannot create a
  screen and no window appears), `--shm-size=2g` (podman's default 64 MB `/dev/shm`
  starves Chromium: its dynamic imports fail with `net::ERR_INSUFFICIENT_RESOURCES`, the
  page half-mounts and a modal spins forever), the compositor's socket
  (`-v /run/user/<uid>:/run/user/<uid>` + `WAYLAND_DISPLAY`/`XDG_RUNTIME_DIR`), and its
  audio (`-v ~/.config/pulse:…:ro` + `PULSE_SERVER=unix:/run/user/<uid>/pulse/native`).
  Recipe: `scripts/container-gui-live.sh`. Two traps: **recreating the container discards
  every package `dnf install`ed into it** (the next build then dies on a missing `-devel`
  component — not a regression), and its `/dev/shm` size, not its fd limit or memory cap
  (measured fine at `nofile 524288`), is the one that bites.
- **Before killing a GUI process, check whose it is.** `ps -eo pid,etime,args` — a long
  `etime` on `/usr/bin/<app>` is the USER's own running instance beside your test build
  (measured: 38 minutes vs a 2-minute test), and leaving theirs alone matters more than a
  clean sweep. `podman exec <ctr> pkill -x <app>` is namespace-scoped and cannot reach
  theirs; from the host, kill by pid.
- **For a page inside an embedded engine, read the engine's console instead of guessing at
  CSS or the user agent.** Add `--remote-debugging-port=9222` to
  `QTWEBENGINE_CHROMIUM_FLAGS`, then `scripts/cdp-page-probe.py <port>` (frame tree +
  per-frame geometry; `--errors` reloads, clicks and prints the deduped
  exceptions/log entries). The port appears only once a view has been instantiated, and
  subframes need `Page.createIsolatedWorld` — they are not `/json` targets.
- **A file-manager default that looks "not installed" is usually a Flatpak:** its
  `.desktop` lives under `/var/lib/flatpak/exports/share/applications/`, so
  `ls /usr/share/applications | grep -i <app>` finds nothing while the default works
  fine. Check `flatpak list --app` before declaring a handler broken.
- Parsing `hyprctl -j` belongs in a FILE, not an inline `python3 -c` (pitfall 12f):
  quoted f-strings inside a shell command die with `unexpected character after line
  continuation character`.
- **When a screenshot diff IS the evidence, diff only a region no window covers.** A whole-output
  `grim` frame measures whatever the user's windows are doing: a chat window streaming its own tool
  output moved a 35 % pixel delta on the monitor under test and read as a failed wallpaper revert,
  while the wallpaper-only strip below that window was pixel-identical (0.1 %, and 0.0 % on the 12 px
  gutter). Crop to that strip — the gap a tiled layout leaves — and quote the crop, never the full
  frame. `hyprctl layers` answers "which surface is on top, and is mine still mapped" with no pixels
  at all, and is the stronger claim. Probe: `scripts/window-rect.py <class>` prints the
  window's `x,y WxH` ready for `grim -g`, and warns when two windows match, so the crop
  rectangle is never hand-built from pasted geometry (a two-window session prints two rects
  and the shell then feeds `grim` a mangled string — `invalid geometry`).
