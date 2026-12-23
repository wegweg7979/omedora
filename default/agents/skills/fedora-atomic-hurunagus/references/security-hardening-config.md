# Security-hardening config in the image repo

Where hardening lives, how it is staged, and the traps. Companion to the
`linux-host-security-review` skill (the review + delivery rules).

## Where files land

`system_files/` is copied verbatim to `/` during the build:
`cp -avf /ctx/system_files/. /` (`build_files/build.sh`, phase 1, runs BEFORE the
`/etc/skel` seeding at ~line 442, so a file dropped under `system_files/etc/`
survives). So `system_files/etc/ssh/sshd_config.d/x.conf` → `/etc/ssh/sshd_config.d/x.conf`
in the image. Match the existing precedent: `system_files/usr/lib/sysctl.d/` already
holds `99-swappiness.conf`.

## SSH

- Fedora's `/etc/ssh/sshd_config` starts with `Include /etc/ssh/sshd_config.d/*.conf`,
  so a drop-in there is read FIRST and wins. sshd reads ONLY `*.conf` — an
  extension like `.disabled` is ignored, which is the staging mechanism below.
- The image enables sshd on purpose (`build.sh` ~line 513) so the fleet shares
  `~/Public` over SFTP (`sftp://<alias>/var/home/user/Public`). A freshly installed
  box has no `authorized_keys`, so shipping `PasswordAuthentication no` live would
  break that share before a key can be installed.
- Files in use (see repo): `00-hurunagus-ssh-hardening.conf` = always-safe
  (`PermitRootLogin no`, `PermitEmptyPasswords no`, `PermitUserEnvironment no`,
  `PubkeyAuthentication yes`, `MaxAuthTries 3`, `LoginGraceTime 30`).
  `10-hurunagus-ssh-keys-only.conf.disabled` = `PasswordAuthentication no` +
  `KbdInteractiveAuthentication no`, armed by renaming to `.conf`.
- NEVER put key material in the image (an `authorized_keys`, any pubkey file): this
  repo is PUBLIC. Baking an `authorized_keys` into a shareable image also means
  anyone who runs the image has that key trusted. Consequence: the image CANNOT ship
  keys-only -- a fresh box has no key and no way to get one -- so password auth stays
  ON in the image and keys-only is a PER-HOST step (stream the drop-in into
  /etc/ssh/sshd_config.d/ once the key is deployed by hand). Keep the in-repo
  keys-only file named `.disabled`; it is documentation, never shipped active.

## Staging a lockout risk (the order that is mandatory)

1. Push the pubkey to every host: `ssh-copy-id -i ~/.ssh/id_ed25519.pub user@<host>`.
2. PROVE key auth first: `ssh -o PasswordAuthentication=no -o BatchMode=yes user@<host> true`
   must print nothing and exit 0.
3. Only then arm keys-only. Verify with `sudo sshd -t` + `systemctl reload sshd`,
   then `sudo sshd -T | grep -iE 'passwordauth|kbdinteractive|permitrootlogin'`.
   Keep a console or an already-open session.

## sysctl

- Ship at `system_files/usr/lib/sysctl.d/99-security-hardening.conf`. Grep the key
  across `/usr/lib/sysctl.d /etc/sysctl.d /run/sysctl.d /usr/lib/tuned /etc/tuned`
  before calling a live value a finding — see the review skill's traps.
- Do NOT set `kernel.perf_event_paranoid`: the admin's `/etc/sysctl.d/90-perfmon.conf`
  sets it to 0 intentionally for GPU/perf tooling.
- Do NOT set `net.ipv4.conf.*.rp_filter`: Fedora's `50-default.conf` already sets 2
  (loose) per interface, which is the effective value.
- `/usr` is read-only on a live atomic host, so a live one-off sysctl goes to
  `/etc/sysctl.d/`; the durable copy is the image file. Do not create both and let
  them drift if a rebase is coming.

## Firewall

- firewalld config is site-specific — hand over as live `firewall-cmd` lines, not image
  files. This user leaves the firewall alone (the router filters inbound IPv6; the box
  exposes only ssh + mdns + dhcpv6-client).
- A source-restricted ssh rule must NOT break the fleet's own SSH: this fleet connects
  over IPv6 link-local (`fe80::…%wlp4s0`), so an IPv4-only CIDR rule cuts inter-host SSH.

## Applying a drop-in to live hosts (pitfalls)

- `/etc/ssh/sshd_config.d/` is `0700 root` on these images. A normal user cannot
  read, stat or `scp` anything inside it: `scp /etc/ssh/sshd_config.d/x user@host:`
  fails with `stat local ...: Permission denied`, and `ls`/`grep`/`find` on that path
  silently return nothing. Copy from a user-readable source instead (the repo's
  `system_files/` copy, or a `printf`-built temp file in `$HOME`) -- never from the
  live `/etc` path.
- Verify by the STATE, not the file. The server's own error names the offered
  methods: `ssh -o BatchMode=yes -o PreferredAuthentications=none <host> true` ->
  `Permission denied (publickey,...,password)`; `password` gone = armed. No root, no
  password needed. A `04-`/`50-` drop-in sorting AFTER ours would override it, so if a
  host still offers `password`, list `/etc/ssh/sshd_config.d/` on it.
- Key direction is not symmetric. The remotes held workstation's PUBKEY in
  `authorized_keys` but no private key of their own, so key auth was ONE-WAY
  (workstation -> remote). Turning password auth off on workstation therefore closed
  remote -> workstation until the keypair was copied to the remotes. Check both
  directions before arming: `ssh <remote> 'ssh -o BatchMode=yes -o PasswordAuthentication=no user@<workstation-ip> true'`.
- This fleet uses ONE shared keypair (each host has the same `id_ed25519`); every host
  already trusts its public half, so propagating the keypair opens all directions with
  no extra `authorized_keys` edits.

## Never

- Never layer RPMs (image-only); `fail2ban` is redundant once password login is off and
  modern OpenSSH ships `PerSourcePenalties` on by default.
- Never commit or push on your own; draft in the repo, let the user build/rebase/push.
