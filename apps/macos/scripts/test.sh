#!/usr/bin/env bash
# Runs the macOS unit tests locally. Use this before merging.
set -euo pipefail

cd "$(dirname "$0")/.."

DERIVED_DATA="${DERIVED_DATA:-build/DerivedData}"

echo "Running Jotlet tests..."
xcodebuild test \
  -project Jotlet.xcodeproj \
  -scheme Jotlet \
  -destination 'platform=macOS' \
  -derivedDataPath "$DERIVED_DATA" \
  -quiet

echo "Tests passed."
