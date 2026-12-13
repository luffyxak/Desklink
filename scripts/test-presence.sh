#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ ! -f .build/libDesk.a ]]; then ./scripts/build.sh; fi
swiftc -swift-version 5 -parse-as-library -I .build -import-objc-header Mac/Bridge.h \
  Shared/PresenceLink.swift Mac/PresencePolicy.swift Mac/PresencePower.swift Mac/WalkAway.swift Mac/NearbyPhone.swift Mac/Desktop.swift Mac/Keyboard.swift \
  tests/PresenceChecks.swift .build/libDesk.a -framework Security -framework SystemConfiguration -o .build/PresenceChecks
.build/PresenceChecks "$@"
