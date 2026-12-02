#!/bin/sh
# Compile the actual controller, scanner, delegate bridge, intent and command adapter on the host.
# Substitute only the Apple radio / FindMyTagKit runtime and unrelated app services. No simulator,
# device, sleeping, network, app container or user defaults needed.
set -eu
checks=$(cd "$(dirname "$0")" && pwd)
app=$(cd "$checks/../.." && pwd)
svc=$app/EasyFind/Services
out=$(mktemp -d "${TMPDIR:-/tmp}/easyfind-sound-checks.XXXXXXXX")
trap 'rm -rf "$out"' EXIT HUP INT TERM
{
  printf 'import Foundation\nimport CoreFoundation\nimport Observation\n'
  awk '/^import UIKit$/ {p=1;next} p' "$svc/DeviceController.swift"
  awk '/^struct TagAttempt / {p=1} p' "$svc/SavedTagHistory.swift"
  for file in "$app/../EasyFind/Sources/Services/TagScanner.swift" "$app/EasyFind/FinderPhase.swift" \
      "$svc/ConfirmedTagLink.swift" "$svc/DetailSoundLink.swift"; do
    # Only the real iOS build needs ObjC selector export and platform imports.
    sed -e '/^import /d' -e 's/@objc func centralManager/func centralManager/' "$file"
  done
} > "$out/Production.swift"
DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}" xcrun --sdk macosx swiftc -swift-version 5 \
  "$out/Production.swift" "$svc/DetailSoundIntent.swift" "$checks/DetailSoundChecks.swift" -o "$out/check"
"$out/check"
