#!/usr/bin/env bash
# Build a debug APK for installation on a real device (not the Android
# emulator). Bakes in the production backend URL via --dart-define, since
# the app's own default (http://10.0.2.2:8000, the emulator's loopback
# alias) is meaningless on a real phone and fails silently with no
# indication why -- see roadmap_and_todo_list.md Technical Debt.
#
# For emulator builds, or to point at a local backend instead, use
# `flutter build apk --debug` directly with your own --dart-define.

set -euo pipefail

MOROW_API_BASE_URL="${MOROW_API_BASE_URL:-https://morow.2e0fru.uk}"

echo "Building debug APK for a real device, backend: ${MOROW_API_BASE_URL}"

flutter build apk --debug \
  --dart-define="MOROW_API_BASE_URL=${MOROW_API_BASE_URL}" \
  "$@"
