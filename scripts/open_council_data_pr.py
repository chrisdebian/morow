#!/usr/bin/env python3
"""Open a PR against morow/morow with a refreshed council_open_data.json.

Called from .forgejo/workflows/refresh-council-data.yml after that workflow has
already committed and pushed the regenerated asset to a new branch. Needs two
environment variables: BRANCH (the branch just pushed) and CODEBERG_TOKEN (a
token with write access to morow/morow, already used elsewhere in this repo's
CI for release creation).
"""

from __future__ import annotations

import json
import os
import sys
import urllib.request


def main() -> None:
    branch = os.environ["BRANCH"]
    token = os.environ["CODEBERG_TOKEN"]

    body = {
        "title": "chore: regenerate council_open_data.json",
        "head": branch,
        "base": "main",
        "body": (
            "Automated regeneration from the prow-open-data tracker "
            "(council-open-data-tracker.md), triggered by this workflow. "
            "Review the diff, then cut a MOROW release to actually ship the refresh "
            "-- this asset is bundled at build time, not fetched live."
        ),
    }
    req = urllib.request.Request(
        "https://codeberg.org/api/v1/repos/morow/morow/pulls",
        data=json.dumps(body).encode(),
        headers={"Authorization": f"token {token}", "Content-Type": "application/json"},
        method="POST",
    )
    with urllib.request.urlopen(req) as r:
        print(json.load(r)["html_url"])


if __name__ == "__main__":
    sys.exit(main())
