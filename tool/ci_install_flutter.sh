#!/usr/bin/env bash
# Install the Flutter SDK named in .flutter-version, for GitHub Actions.
# Checks the download against the SHA-256 that Flutter publishes in its
# release list before unpacking it: the release APK is built with this SDK.
set -euo pipefail

version=$(cat .flutter-version)
base="https://storage.googleapis.com/flutter_infra_release/releases"
archive="stable/linux/flutter_linux_${version}-stable.tar.xz"
fetch() { curl -fsSL --connect-timeout 30 --retry 3 --retry-connrefused "$@"; }

fetch "$base/$archive" -o /tmp/flutter.tar.xz
want=$(fetch "$base/releases_linux.json" | python3 -c '
import json, sys
archive = sys.argv[1]
hits = [r["sha256"] for r in json.load(sys.stdin)["releases"] if r["archive"] == archive]
if not hits:
    sys.exit(f"{archive} is not in Flutter'"'"'s release list")
print(hits[0])
' "$archive")
echo "$want  /tmp/flutter.tar.xz" | sha256sum -c -

tar -xf /tmp/flutter.tar.xz -C "$HOME"
rm /tmp/flutter.tar.xz
echo "$HOME/flutter/bin" >> "$GITHUB_PATH"
