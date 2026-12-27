#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

work="$(mktemp -d)"
trap 'rm -f "$work/release-checks"; rmdir "$work"' EXIT

xcrun swiftc -parse-as-library \
    LyricScreen/Models/LyricsModel.swift \
    LyricScreen/Services/LRCLIBService.swift \
    LyricScreen/Presentation/MenuBarOverlay/MenuBarIconBounds.swift \
    Tests/ReleaseChecks.swift -o "$work/release-checks"
"$work/release-checks"
