#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

echo "=== 1. Validating Package.swift ==="
swift package dump-package >/dev/null
echo "OK: Package.swift is valid"

echo "=== 2. Parsing all Swift source files (Swift 5 mode on Swift 6.4) ==="
mapfile -t SWIFT_FILES < <(find Sources/NazzelOne -name "*.swift" | sort)
for f in "${SWIFT_FILES[@]}"; do
    swiftc -parse -swift-version 5 "$f"
    echo "OK: $f"
done

echo "=== 3. Validating Support/Info.plist & Support/AppIcon.png ==="
python3 - <<'PY'
import plistlib
with open("Support/Info.plist", "rb") as fp:
    plist = plistlib.load(fp)
print("OK: Info.plist keys ->", sorted(plist.keys()))
with open("Support/AppIcon.png", "rb") as fp:
    assert fp.read(8) == b"\x89PNG\r\n\x1a\n", "Invalid PNG header"
print("OK: AppIcon.png valid PNG")
PY

echo "=== 4. Checking xtool & Swift SDK status ==="
xtool --version
swift sdk list || true
