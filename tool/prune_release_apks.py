#!/usr/bin/env python3
"""Remove APK files from old releases (Codeberg or GitHub), keeping pages and notes.

Policy (2026-10-31): attached APKs stay on the newest KEEP releases only, plus
any tag listed in the keep-forever file. Every release page stays forever; only
its attached files are deleted. release.yml runs this before uploading a new
APK, so a full storage quota can't block the upload.

Usage:
  CODEBERG_TOKEN=... python3 tool/prune_release_apks.py \
      --repo morow/morow --current-tag v0.8.26
  python3 tool/prune_release_apks.py --repo morow/morow --dry-run
  GITHUB_TOKEN=... python3 tool/prune_release_apks.py --platform github \
      --repo chrisdebian/morow --current-tag v0.8.29
"""

import argparse
import json
import os
import sys
import urllib.request

PLATFORMS = {
    # name: (API base, token variable, auth scheme, page-size parameter)
    "codeberg": ("https://codeberg.org/api/v1", "CODEBERG_TOKEN", "token", "limit"),
    "github": ("https://api.github.com", "GITHUB_TOKEN", "Bearer", "per_page"),
}


def read_keep_forever(path):
    """Tags in the keep-forever file: one per line, '#' starts a comment."""
    if not path or not os.path.exists(path):
        return set()
    tags = set()
    with open(path, encoding="utf-8") as f:
        for line in f:
            tag = line.split("#", 1)[0].strip()
            if tag:
                tags.add(tag)
    return tags


def plan_deletions(releases, keep, current_tag, keep_forever, suffixes):
    """Return (release, asset) pairs to delete. Pure function, no network."""
    published = [r for r in releases if not r.get("draft")]
    published.sort(key=lambda r: r["created_at"], reverse=True)
    # A release created seconds ago may be missing from the list (GitHub's
    # list lagged on v0.8.29, 2026-12-12). It is still the newest release, so
    # it takes one of the `keep` places.
    listed = {r["tag_name"] for r in published}
    others = keep - 1 if current_tag and current_tag not in listed else keep
    kept = {r["tag_name"] for r in published[:others]}
    kept |= keep_forever
    if current_tag:
        kept.add(current_tag)
    deletions = []
    for r in published:
        if r["tag_name"] in kept:
            continue
        for a in r.get("assets", []):
            if a["name"].endswith(tuple(suffixes)):
                deletions.append((r, a))
    return deletions


def request(method, url, token=None, scheme="token"):
    # GitHub refuses requests without a User-Agent.
    headers = {"Accept": "application/json", "User-Agent": "morow-prune-release-apks"}
    if token:
        headers["Authorization"] = f"{scheme} {token}"
    req = urllib.request.Request(url, headers=headers, method=method)
    with urllib.request.urlopen(req) as resp:
        body = resp.read()
        return json.loads(body) if body else None


def fetch_releases(platform, repo, token):
    api, _, scheme, size = PLATFORMS[platform]
    releases, page = [], 1
    while True:
        batch = request(
            "GET", f"{api}/repos/{repo}/releases?{size}=50&page={page}", token, scheme
        )
        if not batch:
            return releases
        releases.extend(batch)
        page += 1


def main():
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("--platform", choices=sorted(PLATFORMS), default="codeberg")
    p.add_argument("--repo", required=True, help="owner/name")
    p.add_argument("--keep", type=int, default=5, help="newest releases to keep files on")
    p.add_argument("--current-tag", help="tag being released now (always kept)")
    p.add_argument("--keep-file", default="release-keep-forever.txt")
    p.add_argument("--suffix", action="append", help="asset suffix to prune (default .apk)")
    p.add_argument("--dry-run", action="store_true", help="list what would go; delete nothing")
    args = p.parse_args()

    if args.keep < 1:
        sys.exit("--keep must be at least 1")
    api, token_var, scheme, _ = PLATFORMS[args.platform]
    token = os.environ.get(token_var)
    if not token and not args.dry_run:
        sys.exit(f"{token_var} is not set")

    suffixes = args.suffix or [".apk"]
    keep_forever = read_keep_forever(args.keep_file)
    releases = fetch_releases(args.platform, args.repo, token)
    deletions = plan_deletions(
        releases, args.keep, args.current_tag, keep_forever, suffixes
    )

    print(f"{len(releases)} releases; keeping files on the newest {args.keep}"
          f" plus keep-forever {sorted(keep_forever) or 'none'}.")
    if not deletions:
        print("Nothing to prune.")
        return
    for r, a in deletions:
        mb = a.get("size", 0) / 1_000_000
        action = "Would delete" if args.dry_run else "Deleting"
        print(f"{action} {a['name']} ({mb:.1f} MB) from {r['tag_name']}")
        if not args.dry_run:
            if args.platform == "github":
                url = f"{api}/repos/{args.repo}/releases/assets/{a['id']}"
            else:
                url = f"{api}/repos/{args.repo}/releases/{r['id']}/assets/{a['id']}"
            request("DELETE", url, token, scheme)


if __name__ == "__main__":
    main()
