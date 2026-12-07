# Version labels and the ostree downgrade guard

## What the client actually checks

`rpm-ostree upgrade` / `bootc upgrade` compare the **ostree commit timestamps** of the
candidate revision and the running revision. The `org.opencontainers.image.version`
label is not what gates the deploy. A candidate that is newer, or even identical in
version, is refused when its commit stamp is older:

    Upgrade target revision <new> with timestamp <t1> is chronologically older than
    current revision <r> with timestamp <t2>; use --allow-downgrade to permit

So `--allow-downgrade` can be required without anything going backwards semantically.

Diagnose from the journal, including the *previous* boot (the failed attempt is usually
in the boot you already left):

```bash
journalctl --list-boots --no-pager | tail -6
journalctl -b -1 --no-pager | grep -iE 'downgrade|chronologically|Upgrade target'
```

`rpm-ostreed-automatic` hits the same guard and only logs `Txn AutomaticUpdateTrigger
failed`. The machine then silently stops staging updates until a human passes the flag,
so a downgrade complaint from the user is also an "auto-updates are stranded" report.

The guard is not a content check. Compare `rpmostree.inputhash` on both images: equal
hash means identical payload and only the stamp ordering differs, so nothing bad shipped.

## Where the timestamps come from

- **Rechunked image** (`just ostree-rechunk`, i.e. `rpm-ostree compose build-chunked-oci`):
  gets a fresh commit created at rechunk time, so its stamp is ~build time. The rechunker
  strips the inherited `ostree.commit` / `ostree.final-diffid` labels and writes new ones.
- **Plain podman build on a ublue base**: creates no commit of its own. It inherits the
  base image's `ostree.commit` label (and the base's `45.YYYYMMDD` version metadata), so
  the deployed commit is stamped with the *base image's* build time. The client's local
  deployment commit is a child of that commit.
- Consequence: a plain build published after a rechunked build from the same base day
  looks older than what is already running, and the guard fires. This is systematic when
  merges never rechunk but scheduled/manual runs do.

## Checking deployed vs published

```bash
rpm-ostree status                                  # digest + version + commit timestamp
rpm-ostree status --json | jq -r '.deployments[] |
  [.version, (.booted|tostring), .checksum, (.timestamp|tostring),
   .["container-image-reference"]] | @tsv'
ostree show --repo=/sysroot/ostree/repo <commit> | head -6        # commit Date + Version
ostree show --repo=/sysroot/ostree/repo --print-metadata-key=version <commit>
```

`bootc status` needs an interactive polkit prompt and fails with
`Querying root privilege: This command must be executed as the root user` from a
non-interactive agent shell; use `rpm-ostree status` instead.

jq: `base-commit-meta` keys contain dots, so they need bracket indexing —
`.["ostree.commit.timestamp"]`, never `.ostree.commit.timestamp` (jq parses that as an
expression and errors).

```bash
skopeo inspect --no-tags docker://ghcr.io/<owner>/<image>@<digest> \
  | jq -r '.Digest, .Labels."ostree.commit", .Labels."org.opencontainers.image.version",
           .Labels."org.opencontainers.image.created", .Labels."rpmostree.inputhash"'
skopeo inspect --no-tags docker://ghcr.io/ublue-os/base-main:latest \
  | jq -r '.Labels."ostree.commit", .Created, .Labels."org.opencontainers.image.version"'
```

If the image's `ostree.commit` label equals the base image's current commit, the build
was not rechunked. Same-day alias tags (`YYYYMMDD`, `latest-YYYYMMDD`, `YYYYMMDD-<sha>`)
are separate pushes in a loop — a later run overwrites them, and an older image survives
only as an untagged digest.

```bash
gh run view <run-id> --json jobs --jq '.jobs[] | .name, (.steps[] |
  "  " + .name + " : " + (.conclusion|tostring))'   # did "Rechunk with rpm-ostree" run?
gh run view <run-id> --log | grep -aE 'Tags for this Action|podman push'
```

## Version-label pitfalls in the ublue template

- The `Justfile` build recipe stamps `org.opencontainers.image.version` as
  `<tag>.<YYYYMMDD>-<shortsha>`. No per-build counter means every rebuild of one commit on
  one UTC day gets the same version string while producing different digests, and
  `rpm-ostree status` then lists several deployments all called the same thing.
- The version date is computed inside the build recipe (podman build time);
  `generate-build-tags` computes its own `date` in a later step. A run crossing UTC
  midnight gets a version label from one day and tags from the next. Compute `BUILD_DATE`
  once (workflow "Prepare environment" step, exported through `$GITHUB_ENV`) and feed both.
- Fix shape: add the CI run number to the version, e.g.
  `<tag>.<YYYYMMDD>.<run-number>-<shortsha>`, falling back to `%H%M` for local builds, so
  versions stay unique and monotonic inside a day.

## Preventing the guard

- Rechunk every published build (drop the `if:` restricting the rechunk step to scheduled
  or manual runs) so `:latest` always carries a freshly stamped commit. Costs ~10 min/build.
- Or publish plain builds only to dated tags and let `:latest` move only on rechunked builds.
- Do not paper over it on the client with habitual `--allow-downgrade`: the automatic
  updater has no such flag and stays stranded.
