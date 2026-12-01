#!/usr/bin/env bash
# Builds the app for windowless work and leaves it at build/render/pr-inspector: a debug build,
# copied, stamped with the SDK as bundle.sh does (or it draws in the old look), and signed ad hoc.
# `scripts/render-previews.sh` and `scripts/check-layout-workflows.sh` run it first. It puts
# nothing on screen.
set -euo pipefail
cd "$(dirname "$0")/.."

if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
swift build --product pr-inspector >/dev/null
SOURCE="$(swift build --show-bin-path)/pr-inspector"
BIN="build/render/pr-inspector"
mkdir -p build/render
cp "$SOURCE" "$BIN"
# The copy finds Sparkle, which the binary looks for beside itself (@loader_path). Renders never start it.
ln -sfn "$(dirname "$SOURCE")/Sparkle.framework" build/render/Sparkle.framework
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
xcrun vtool -set-build-version macos 27.0 "$SDK_VERSION" -replace -output "$BIN" "$BIN" 2>/dev/null
codesign --force --sign - "$BIN" 2>/dev/null
