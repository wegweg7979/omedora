#!/usr/bin/env python3
"""Watch a COPR build to its end, from the PUBLIC build list (no credentials).

    copr-watch.py <owner> <project> <build-id> [timeout-seconds]

Run it as a tracked background job (terminal background=true, notify=true): a
small app's SCM build is ~6-7 min and a heavy Rust workspace runs for hours, so a
foreground wait just times out.

Exits 0 when the build succeeded, 1 otherwise, and prints each state change so a
long build shows progress instead of silence.
"""
import datetime
import json
import sys
import time
import urllib.request


def main() -> int:
    if len(sys.argv) < 4:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    owner, project, build = sys.argv[1], sys.argv[2], sys.argv[3]
    budget = int(sys.argv[4]) if len(sys.argv) > 4 else 1800
    url = ("https://copr.fedorainfracloud.org/api_3/build/list"
           "?ownername=%s&projectname=%s&limit=8" % (owner, project))

    last = None
    deadline = time.time() + budget
    while time.time() < deadline:
        try:
            with urllib.request.urlopen(url, timeout=30) as response:
                items = json.loads(response.read().decode()).get("items", [])
        except Exception as error:
            print("build list unavailable: %s" % error)
            time.sleep(20)
            continue
        for item in items:
            if str(item.get("id")) != build:
                continue
            state = item.get("state")
            if state != last:
                print("%s  build %s: %s" % (datetime.datetime.now().strftime("%H:%M:%S"),
                                             build, state))
                last = state
            if state in ("succeeded", "failed", "canceled", "skipped"):
                if state == "succeeded":
                    # repos[].baseurl is the repo the artifact landed in. The list's
                    # `ended_on` is an epoch INT, not a string -- format it, do not slice it.
                    for repo in item.get("repos") or []:
                        print("repo: %s" % repo.get("baseurl", ""))
                    return 0
                print("build did not succeed; see the COPR page")
                return 1
        time.sleep(20)

    print("timed out after %ss (last state: %s)" % (budget, last))
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
