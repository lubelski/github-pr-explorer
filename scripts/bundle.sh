#!/usr/bin/env bash
# Builds "PR Inspector.app" into ./build and signs it. It never installs or launches it.
#
# The app carries its command line tool, pr-inspector-ctl, in Contents/Helpers, so an installed
# copy can be set up from a terminal or by a coding agent over MCP. The tool reads its version
# from the app's Info.plist.
#
# Modeled on mac-os-agent's scripts/bundle.sh. It embeds Sparkle, the updater, and compiles the
# app icon. scripts/release.sh runs it with the feed and the public key for a release.
#
# Environment, all optional:
#   PR_INSPECTOR_VERSION           The version to show, such as 1.2.0. Defaults to the
#                                  latest v* tag, or 0.1 without one.
#   PR_INSPECTOR_FEED_URL          The Sparkle feed. Set by scripts/release.sh, together
#   PR_INSPECTOR_PUBLIC_KEY        with the public key that updates are signed with. A
#                                  build without these two never updates itself.
#   PR_INSPECTOR_SIGNING_IDENTITY  The signing identity. See "Sign" below for the default.
set -euo pipefail
cd "$(dirname "$0")/.."

# Use full Xcode for SwiftUI without changing the global xcode-select setting.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi

swift build -c release --arch arm64 --product pr-inspector
swift build -c release --arch arm64 --product pr-inspector-ctl
BIN_DIR="$(swift build -c release --arch arm64 --show-bin-path)"

APP="build/PR Inspector.app"
# The command line tool. Contents/Helpers, not Contents/MacOS, so it is never taken for the
# app's own executable, and Foundation does not treat the app as the tool's main bundle.
CTL="$APP/Contents/Helpers/pr-inspector-ctl"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Helpers" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN_DIR/pr-inspector" "$APP/Contents/MacOS/pr-inspector"
cp "$BIN_DIR/pr-inspector-ctl" "$CTL"

# The tool links only the core library and the system. It gets no rpath to Contents/Frameworks,
# so a link to Sparkle or any other framework there would fail when it runs. Stop here instead.
if otool -L "$CTL" | tail -n +2 | grep -q '@rpath'; then
  otool -L "$CTL" >&2
  echo "error: pr-inspector-ctl links a library through @rpath, which it cannot find inside the app" >&2
  exit 1
fi

# Sparkle, the updater. SwiftPM builds it next to the binary but does not know about app
# bundles, so copy it in and tell the binary where to find it.
ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
install_name_tool -add_rpath @executable_path/../Frameworks "$APP/Contents/MacOS/pr-inspector"

# SwiftPM writes the deployment target into the binary's SDK field. macOS reads that field
# to decide whether to run the app in a compatibility mode for older apps, so stamp the
# SDK the app was really built with.
# The tool is stamped the same way, so both binaries say the same.
MIN_OS=27.0
SDK_VERSION="$(xcrun --sdk macosx --show-sdk-version)"
for binary in "$APP/Contents/MacOS/pr-inspector" "$CTL"; do
  xcrun vtool -set-build-version macos "$MIN_OS" "$SDK_VERSION" -replace -output "$binary" "$binary"
  STAMPED="$(xcrun vtool -show-build "$binary" | awk '$1 == "sdk" { print $2 }')"
  if [[ "$STAMPED" != "$SDK_VERSION" ]]; then
    echo "error: $(basename "$binary") is stamped with SDK '$STAMPED', expected '$SDK_VERSION'" >&2
    exit 1
  fi
done

# The app icon. actool compiles the Icon Composer file into Assets.car, which macOS draws
# with the system's glass, and AppIcon.icns, a flat copy for places that read only that.
# Info.plist names both below. This runs before signing, so the signature covers the icon.
# scripts/render-icon.sh redraws the icon's artwork.
#
# The paths are absolute because actool hands the work to a daemon, ibtoold, that outlives
# the command. The daemon resolves a relative path against the folder it was started in,
# which is another project's when that project's build started it. A relative path then
# fails, or compiles that project's icon into this app. On failure, show what actool said.
ICON_PLIST_DIR="$(mktemp -d)"
ICON_LOG="$ICON_PLIST_DIR/actool.log"
if ! xcrun actool "$PWD/Resources/AppIcon.icon" --compile "$PWD/$APP/Contents/Resources" \
  --platform macosx --minimum-deployment-target "$MIN_OS" --app-icon AppIcon \
  --output-partial-info-plist "$ICON_PLIST_DIR/icon.plist" --errors --warnings \
  --output-format human-readable-text >"$ICON_LOG" 2>&1; then
  cat "$ICON_LOG" >&2
  echo "error: actool failed to compile Resources/AppIcon.icon" >&2
  exit 1
fi
rm -rf "$ICON_PLIST_DIR"
for f in Assets.car AppIcon.icns; do
  if [[ ! -f "$APP/Contents/Resources/$f" ]]; then
    echo "error: actool did not produce $f from Resources/AppIcon.icon" >&2
    exit 1
  fi
done

GIT_COMMIT="$(git rev-parse --short HEAD 2>/dev/null || echo unknown)"
if [[ -n "$(git status --porcelain 2>/dev/null)" ]]; then
  GIT_COMMIT="$GIT_COMMIT-dirty"
fi
# The version comes from the latest release tag. The build number is the number of commits,
# which only grows on main. Sparkle compares build numbers to find a newer build.
LATEST_TAG="$(git describe --tags --abbrev=0 --match 'v*' 2>/dev/null || true)"
VERSION="${PR_INSPECTOR_VERSION:-${LATEST_TAG#v}}"
VERSION="${VERSION:-0.1}"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"

UPDATER_KEYS=""
if [[ -n "${PR_INSPECTOR_FEED_URL:-}" && -n "${PR_INSPECTOR_PUBLIC_KEY:-}" ]]; then
  UPDATER_KEYS="<key>SUFeedURL</key><string>$PR_INSPECTOR_FEED_URL</string>
  <key>SUPublicEDKey</key><string>$PR_INSPECTOR_PUBLIC_KEY</string>
  <key>SUEnableAutomaticChecks</key><true/>
  <key>SUAutomaticallyUpdate</key><true/>"
fi

# A window-first app: no LSUIElement, so it has a Dock icon and a menu bar.
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>PR Inspector</string>
  <key>CFBundleDisplayName</key><string>PR Inspector</string>
  <key>CFBundleIdentifier</key><string>dev.lubelski.github-pr-explorer</string>
  <key>CFBundleExecutable</key><string>pr-inspector</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD_NUMBER</string>
  <key>PRInspectorGitCommit</key><string>$GIT_COMMIT</string>
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.developer-tools</string>
  <key>NSHighResolutionCapable</key><true/>
  $UPDATER_KEYS
</dict>
</plist>
PLIST

# Sign. The identity is the first of these that exists:
#   1. PR_INSPECTOR_SIGNING_IDENTITY, when it is set.
#   2. A Developer ID Application certificate in the keychain.
#   3. This Mac's self-signed "github-pr-explorer development" certificate, if the owner made one.
#   4. Ad hoc.
DEVELOPER_ID="$(security find-identity -v -p codesigning 2>/dev/null | awk -F'"' '/Developer ID Application/ { print $2; exit }')"
if [[ -n "${PR_INSPECTOR_SIGNING_IDENTITY:-}" ]]; then
  IDENTITY="$PR_INSPECTOR_SIGNING_IDENTITY"
elif [[ -n "$DEVELOPER_ID" ]]; then
  IDENTITY="$DEVELOPER_ID"
elif security find-certificate -c "github-pr-explorer development" >/dev/null 2>&1; then
  IDENTITY="github-pr-explorer development"
else
  IDENTITY="-"
fi
SIGN=(codesign --force --sign "$IDENTITY")
if [[ "$IDENTITY" == *"Developer ID Application"* ]]; then
  # Notarization needs the hardened runtime and a secure timestamp.
  SIGN+=(--options runtime --timestamp)
fi

# Sparkle's helpers are signed one at a time, innermost first, as its documentation says.
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"
"${SIGN[@]}" "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
"${SIGN[@]}" --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
"${SIGN[@]}" "$SPARKLE/Versions/B/Autoupdate"
"${SIGN[@]}" "$SPARKLE/Versions/B/Updater.app"
"${SIGN[@]}" "$SPARKLE"
# The command line tool is nested code too, so it is signed before the app, with the same
# identity and options. A bare executable has no Info.plist to take an identifier from, so it
# gets one here. It needs no entitlements.
"${SIGN[@]}" --identifier dev.lubelski.github-pr-explorer.pr-inspector-ctl "$CTL"
# The app needs no entitlements, so it is signed without an entitlements file.
"${SIGN[@]}" "$APP"
codesign --verify --deep --strict "$APP"
# Check the tool on its own as well, so a release never ships an app without it.
if [[ ! -x "$CTL" ]]; then
  echo "error: $CTL is missing from the bundle" >&2
  exit 1
fi
if ! codesign --verify --strict "$CTL"; then
  echo "error: the signature on $CTL does not verify" >&2
  exit 1
fi
if [[ "$IDENTITY" == "-" ]]; then
  echo "Signed ad hoc."
else
  echo "Signed with \"$IDENTITY\""
fi
echo "Built $APP, version $VERSION ($BUILD_NUMBER), commit $GIT_COMMIT, with $CTL"
