#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build.sh
swiftc -swift-version 5 -parse-as-library -I .build -import-objc-header Mac/Bridge.h \
    Mac/DeskLink.swift Mac/AppCatalog.swift Mac/Desktop.swift Mac/Keyboard.swift tests/NativeSession.swift .build/libDesk.a \
    -framework Security -framework CoreFoundation -framework SystemConfiguration -o .build/NativeSession
"${DESKLINK_PYTHON:-python3}" tests/phone.py
