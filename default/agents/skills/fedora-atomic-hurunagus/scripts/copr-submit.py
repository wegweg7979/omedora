#!/usr/bin/env python3
"""Submit a COPR SCM build from ~/.config/copr, standard library only.

    copr-submit.py <project> <committish> [spec-path]

Why not copr-cli/copr.v3: a scratch venv under the scratch dir can be pruned
mid-session, and copr-cli 2.9's `create` lacks --homepage/--contact anyway. The
API call is one POST.

AUTH: the basic-auth USERNAME is the `login` field, NOT `username`. With
`username`+`token` COPR answers HTTP 401 "Login invalid/expired. Please visit
.../api to get or renew your API token." for a perfectly valid token -- which
reads like an expired credential and is not one. If this script 401s, do not send
the user off to renew anything: check that `login` and `username` were not
mistaken for each other.

The token is read from the file and never printed.
"""
import base64
import configparser
import json
import os
import sys
import urllib.error
import urllib.request

API = "https://copr.fedorainfracloud.org/api_3/build/create/scm"


def main() -> int:
    if len(sys.argv) < 3:
        print(__doc__.strip(), file=sys.stderr)
        return 2
    project, committish = sys.argv[1], sys.argv[2]
    spec = sys.argv[3] if len(sys.argv) > 3 else "rpm/%s.spec" % project

    config = configparser.ConfigParser()
    config.read(os.path.expanduser("~/.config/copr"))
    if "copr-cli" not in config:
        print("no [copr-cli] section in ~/.config/copr", file=sys.stderr)
        return 1
    section = config["copr-cli"]
    user = section.get("login", "")
    owner = section.get("username", "") or user
    token = section.get("token", "")
    if not user or not token:
        print("~/.config/copr has no login/token", file=sys.stderr)
        return 1

    payload = {
        "ownername": owner,
        "projectname": project,
        "scm_type": "git",
        "clone_url": "https://github.com/%s/%s.git" % (owner, project),
        "committish": committish,
        "spec": spec,
        "source_build_method": "rpkg",
    }
    request = urllib.request.Request(
        API,
        data=json.dumps(payload).encode(),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    request.add_header(
        "Authorization",
        "Basic " + base64.b64encode(("%s:%s" % (user, token)).encode()).decode(),
    )
    try:
        with urllib.request.urlopen(request, timeout=60) as response:
            body = json.loads(response.read().decode())
    except urllib.error.HTTPError as error:
        print("HTTP %s: %s" % (error.code, error.read().decode()[:300]), file=sys.stderr)
        return 1

    print("submitted %s/%s @ %s" % (owner, project, committish))
    print("build id=%s state=%s" % (body.get("id"), body.get("state")))
    print("https://copr.fedorainfracloud.org/coprs/%s/%s/build/%s/"
          % (owner, project, body.get("id")))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
