# The SDDM greeter's Hyprland SIGSEGV (every boot, every box)

A core dump owned by the `sddm` uid at almost every login is the norm on this
fleet, not a symptom of a bad rebase:

```
PID 26xx (Hyprland)  UID 954 (sddm)  SIGSEGV  SEGV_MAPERR at 0x68
Command Line: Hyprland --watchdog-fd 4 --config /usr/share/sddm/hyprland.lua
```

It is the **greeter compositor** dying as it is torn down after authentication, not
the user session. SDDM then falls back to `/etc/sddm/wayland-session` + `uwsm start`
and the desktop comes up, so the cost is a partly-painted login screen (the theme
stops mid-draw, e.g. a truncated greeting), a black gap, and ~3 MB of cores per
login. It appears on `:latest` and `:lean` alike, and on desktop/mini as well as
workstation — check `coredumpctl list | grep Hyprland` on more than one box before
calling it a regression.

## Reading the core

A core owned by sddm is `inaccessible` to the agent's user, so the user runs it:

```bash
sudo coredumpctl info <pid> --no-pager | awk '/Stack trace of thread <pid>:/,/^$/' \
  | head -20
```

Select by TID, not by position: `coredumpctl info` prints the whole loaded-module
list first, so `head` returns modules and `tail` returns parked worker threads
(glib pools, fontconfig, dconf) that say nothing about the fault.

## The stack that identifies it

```
#0 Aquamarine::CDRMAtomicRequest::restateConnectors(...)
#1 Aquamarine::CDRMAtomicImpl::commit(...)
#2 Aquamarine::SDRMConnector::disconnect()
#3 Aquamarine::CDRMBackend::~CDRMBackend()
#8 __cxa_finalize … #13 exit
```

Frames through `exit`/`__cxa_finalize`/`_dl_fini` mean the process was already
exiting: this is destruction order, not a live crash. `~CDRMBackend` disconnected
and released each connector inside one loop, so a later `disconnect()`'s modeset
(`commit -> restateConnectors`) walked a slot the destructor had already nulled.

## The fix, and where it lives

Upstream main has it (disconnect every connector first, then clear the vector);
the release RPMs do not. It is carried as a local backport in the omedora COPR:
`omedora/packaging/copr/aquamarine.spec` with
`Patch0: aquamarine-teardown-disconnect-first.patch` and a bumped `Release`. Ship
it per the omedora section of the `rpm-copr-packaging` skill, then rebake the
images so `dnf` resolves the new release — a package build alone changes nothing
on a booted box.

## What not to do

Do not chase this as an SDDM theme, GPU, monitor or Hyprland-config fault: it is
not one, the session is healthy (`hyprctl configerrors` empty, `hyprctl plugin
list` populated), and unpicking the greeter's Lua config only moves the crash. Fix
the teardown order or leave the cores.
