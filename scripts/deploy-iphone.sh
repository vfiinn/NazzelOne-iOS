#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."

echo "=== NazzelOne iOS Build & Deploy via xtool ==="

if ! swift sdk list 2>/dev/null | grep -qi "darwin"; then
    echo "ERROR: Darwin Swift SDK is not installed yet."
    echo "Run 'xtool setup' first and provide the path to Xcode.xip (e.g. /mnt/c/Users/vfiin/Downloads/Xcode_27.1.xip)."
    exit 1
fi

echo "Checking connected iOS devices..."
xtool devices || true

echo "Building and installing NazzelOne to connected iPhone..."
xtool dev
