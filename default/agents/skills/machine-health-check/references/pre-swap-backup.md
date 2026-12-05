# Getting a box ready to be returned or replaced

When a host is going back (RMA, a recall, a hardware fault that will not be fixed in
place), the deliverable is one archive of the agent's own state that the user can upload
and restore, plus proof it is intact. Work it in this order.

## 1. Inventory before archiving — precious vs regenerable

`du -sh` every top-level entry of `~/.hermes` first. On a normal profile the whole tree is
~7 GB and the regenerable part is almost all of it; including it makes an unusable upload.

- **Precious, small (tens of MB):** `SOUL.md`, `memories/{MEMORY,USER}.md`, `skills/`,
  `scripts/`, `cron/` (job definitions + `executions.db` + per-run output), `state/`,
  `config.yaml` (+ its `.bak-*`), `sessions/`, `profiles/`, `.curator_backups/`, and the
  small meta files (`desktop.json`, `ui-preferences.json`, `slack-manifest.json`,
  `install_id`, `.hermes_history`).
- **Precious, large (include deliberately):** `state.db` (+ `-wal`/`-shm`) is the
  conversation history and the session-search index, ~200 MB. It compresses well; keep it.
- **Regenerable bulk — exclude:** `hermes-agent/` (the app checkout), `cache/`,
  `tools/`, `installs/`, `lsp/`, `models_dev_cache.json`. Together these are ~7 GB of
  re-downloadable content.
- Also exclude runtime-only entries: `*.lock`, `gateway.sock`, `gateway.pid`. tar logs
  `socket ignored` for a stale socket — benign, not a truncated archive.

## 2. Exclude network mounts by path — they live INSIDE the home directory

`~/GoogleDrive` and `~/iCloudDrive` are rclone FUSE mounts. A naive `cp -a ~` or
`rsync -a ~` walks into them and starts downloading the entire cloud (measured: 123 GB
against 241 GB of real home). Measure with `du -x` (stay on one filesystem) and list the
mounts with `findmnt -rno TARGET,FSTYPE | grep <home>` before quoting any size.

## 3. Build the archive with a self-describing inventory at its root

```bash
tar -cf - --exclude='./cache' --exclude='./tools' --exclude='./installs' \
  --exclude='./hermes-agent' --exclude='./lsp' --exclude='*.lock' \
  -C "$HOME/.hermes" . -C "$SCRATCH" BACKUP-INVENTORY.txt | zstd -T0 -o "$OUT"
```

Write the inventory file in the scratch dir (never inside the tree being archived) and
pull it in with a second `-C`; it is what makes the archive restorable by someone who was
not in the conversation — included/excluded rationale, the restore command, and which
files are credentials. Emit the archive outside the tree as well, so it cannot contain
itself.

## 4. Verify — an archive nobody opened is an assumption

1. `zstd -t <archive>` (or `gzip -t`) for container integrity.
2. Extract into the scratch dir and count: `tar --zstd -xf <archive> -C <dir>` then
   `find <dir> -type f | wc -l`.
3. `sha256sum` the handful of files that matter — `SOUL.md`, `memories/*.md`,
   `config.yaml`, `skills/<one>/SKILL.md`, the main script — against the live originals.
4. Open the archived `state.db` and run `pragma integrity_check` plus a table list. A
   copied sqlite file can look fine by size and fail here; this is the check that proves
   the history survived.

## 5. The checksum sidecar must use a RELATIVE name

`sha256sum "$A" > "$A.sha256"` from inside the directory that holds the file. An
absolute path in the sidecar is fine until the file moves, and then `sha256sum -c` prints
`FAILED open or read` — which reads exactly like a corrupted archive and sends you
re-verifying a file that is intact. Report the hash itself so the user can compare it
after the upload too.

## 6. Destination caveats worth one line each

- A USB-stick destination on **exFAT/NTFS silently drops symlinks, permissions and
  ownership** — ship a tar archive there, never a synced directory tree.
- The archive contains **live credentials** (`.env` with provider keys, `auth.json`, cron
  prompts with channel ids). Say so plainly and tell the user to keep it private; the
  cloud drive is fine, a shared link is not.
- Repos are NOT agent state: git checkouts in the home directory are covered by their
  remotes. List the ones with commits that exist nowhere else in the same report, since
  the machine may not come back.
