#!/bin/bash
# Checks typing and the app list. Posts no input events, so it is safe on a desktop or in CI.
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p .build
swiftc -swift-version 5 -parse-as-library Mac/Keyboard.swift Mac/AppCatalog.swift tests/KeyboardChecks.swift \
  -o .build/KeyboardChecks
.build/KeyboardChecks
