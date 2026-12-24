#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
binary="$(mktemp "${TMPDIR:-/tmp}/sparkle-archive-tests.XXXXXX")"
trap 'rm -f "$binary"' EXIT
xcrun clang -fobjc-arc -framework Foundation tests/ArchiveMediaTests.m src/Features/Tools/Archive/SPKArchiveMedia.m -o "$binary"
"$binary"
