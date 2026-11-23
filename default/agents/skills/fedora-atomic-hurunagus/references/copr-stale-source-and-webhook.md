# A submit that "succeeded" but built the WRONG commit

Measured on `wegweg7979/huruwave` (2026-11-20): a push to `main` and a tag push built
NOTHING, and the build submitted by hand came back **succeeded** while producing the
PREVIOUS release.

## What the project's silence looks like

- `api_3/build/list` showed a single old build, `state: succeeded` — no error anywhere.
- The repo still offered `huruwave-0.1.0-1.fc45` after "release" day, and the freshly
downloaded RPM carried a signature timestamp from minutes earlier: a build HAD run,
just of the old tree.
- `api_3/package?ownername=…&projectname=…&packagename=…` answered only
  `{name, source_type: scm, auto_rebuild: false}` — the SCM fields (clone_url,
  committish, spec) are NOT readable there, so "the config looks empty" is not evidence
  of anything.

## The two facts that explain it, and how to read them

1. **No GitHub webhook.** `gh api repos/<owner>/<repo>/hooks --jq length` → `0`. With
   `auto_rebuild: false` nothing tells COPR to re-read the repo, so a push and even a
   tag push build NOTHING. Their other app repos have the hook; check, do not assume.
2. **COPR builds from its own source snapshot, not from GitHub directly.** The build
   log says which commit:
   ```
   git clone https://copr-dist-git.fedorainfracloud.org/git/<owner>/<project>/<pkg> …
   git checkout 79b9076… --
   HEAD is now at 79b9076 automatic import of <pkg>
   INFO: Downloading <pkg>-0.1.0.tar.gz
   ```
   A stale snapshot looks exactly like a correct build from the API (`succeeded`, right
   chroots, plausible version) — only the log and the produced NEVRA expose it.

Read the log before believing any submit:
`https://copr-be.cloud.fedoraproject.org/results/<owner>/<project>/<chroot>/<build_id>-<pkg>/builder-live.log.gz`
(next to it: `huruwave.spec` = the spec it REALLY built, plus `success`, `build.info`,
`configs.tar.gz`). `grep -E 'git checkout|Downloading <pkg>'` answers "which commit"
and "which tarball" in one line.

## The fix that worked

1. **Re-point the package at the real repo** (auth, `POST`, and the BODY needs
   `package_name`):
   ```
   POST /api_3/package/edit/<owner>/<project>/<pkg>/scm
   {package_name, clone_url: "https://github.com/<owner>/<repo>.git", committish: "main",
    spec: "rpm/<pkg>.spec", scm_type: "git", source_build_method: "rpkg",
    webhook_rebuild: true}
   ```
   The response's `source_dict.clone_url` is the confirmation; `auto_rebuild` in the
   package read then flips to `True`.
2. `POST /api_3/package/build` → the log then shows the fresh import and
   `Downloading <pkg>-0.2.0.tar.gz`, and the build reaches the right NEVRA (measured:
   0.2.0-1 in ~2 min).
3. **Register the webhook** so this never needs a manual submit again:
   `POST /api_3/webhook/generate/<owner>/<project>` → `{id, webhook_secret}`; build the
   URL `/webhooks/github/<id>/<secret>/<pkg>/`, then
   `gh api --method POST repos/<owner>/<repo>/hooks --input <body.json>` with
   `{name: web, active: true, events: [create, push], config: {url, content_type: json}}`.
   Pass the body by FILE (`--input`) so the secret never reaches argv, and print a
   **masked** URL in any report. Proof it points somewhere real: redeliver the ping
   (`POST repos/<owner>/<repo>/hooks/<id>/pings`) and check `last_response.code == 200`.

## Keep a green build honest

A rebuild at the SAME NVR (main still says `Version: 0.2.0`) is normal here and replaces
the artifact; what must never happen is publishing the OLD content under a new version —
which is what the stale-snapshot build did (signature timestamp current, version old).
Verify the version in the PRODUCED NEVRA, never in the build's state.
