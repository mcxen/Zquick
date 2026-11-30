#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
MACOS_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
SDK_PATH="$(xcrun --show-sdk-path)"
OUT_BIN="/tmp/zquick_core_tests_$$"

trap 'rm -f "$OUT_BIN"' EXIT

echo "==> Compiling macOS CoreTests..."
swiftc -swift-version 5 \
  -parse-as-library \
  -sdk "$SDK_PATH" \
  -framework Foundation \
  -framework Cocoa \
  -framework Security \
  -framework CoreServices \
  "$MACOS_DIR/Sources/Shared/Models.swift" \
  "$MACOS_DIR/Sources/App/Services/KeychainHelper.swift" \
  "$MACOS_DIR/Sources/App/Services/ConfigService.swift" \
  "$MACOS_DIR/Sources/App/Services/HistoryService.swift" \
  "$MACOS_DIR/Sources/App/Services/PathGuard.swift" \
  "$MACOS_DIR/Sources/App/Services/ProcessRunner.swift" \
  "$MACOS_DIR/Sources/App/Services/ActionExecutor.swift" \
  "$SCRIPT_DIR/CoreTests.swift" \
  -o "$OUT_BIN"

echo "==> Running macOS CoreTests..."
"$OUT_BIN"
