#!/bin/bash
# Builds and runs the check of `NestedScroll` on this Mac (Checks/nested-scroll/main.swift),
# with the scroll bars as this Mac has them and shown always. It opens a window for a few
# seconds twice and exits non-zero when a scroll did not reach where it belongs, or when what
# scrolls is laid out larger than the room it was measured for (cut at its top and bottom).
# Needs a logged-in session of the window server.
set -euo pipefail
here="$(cd "$(dirname "$0")/.." && pwd)"
cd "$here"
swift build --product nested-scroll-check
check="$(swift build --show-bin-path)/nested-scroll-check"
"$check"
# Again as with the Mac's scroll bars set to show always, where they take room of their own.
"$check" -AppleShowScrollBars Always
