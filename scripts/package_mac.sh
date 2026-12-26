#!/bin/bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/.." && pwd)"
VERSION="${TELEMACHUS_VERSION:-0.0.0}"
ARTIFACT_VERSION="${TELEMACHUS_ARTIFACT_VERSION:-$VERSION}"
BINARY="${TELEMACHUS_BINARY:-$ROOT_DIR/MacHost/.build/release-universal/Telemachus}"
# An explicitly empty identity (e.g. a failed lookup) must not fall back to ad hoc.
SIGNING_IDENTITY="${TELEMACHUS_SIGNING_IDENTITY--}"
SKIP_DMG="${TELEMACHUS_SKIP_DMG:-0}"

if [[ ! "$VERSION" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "TELEMACHUS_VERSION must be a semantic version, got '$VERSION'." >&2
    exit 1
fi
if [[ ! "$ARTIFACT_VERSION" =~ ^v?[0-9]+\.[0-9]+\.[0-9]+(-[0-9A-Za-z.-]+)?$ ]]; then
    echo "TELEMACHUS_ARTIFACT_VERSION is not a safe release version: '$ARTIFACT_VERSION'." >&2
    exit 1
fi
if [ ! -x "$BINARY" ]; then
    echo "Missing package binary: $BINARY" >&2
    exit 1
fi
if [[ ! "$SIGNING_IDENTITY" =~ [^[:space:]] ]]; then
    echo "TELEMACHUS_SIGNING_IDENTITY must be a signing identity or '-' for ad hoc." >&2
    exit 1
fi
if [ "$SIGNING_IDENTITY" = "-" ]; then
    ARTIFACT_SUFFIX="${TELEMACHUS_ARTIFACT_SUFFIX:-mac-universal-unsigned-source-build}"
    if [ "$ARTIFACT_SUFFIX" != "mac-universal-unsigned-source-build" ]; then
        echo "Ad-hoc signed packages must be labeled unsigned-source-build." >&2
        exit 1
    fi
    echo "Ad-hoc signing: Screen Recording may need re-granting after updates. See docs/releasing.md." >&2
else
    ARTIFACT_SUFFIX="${TELEMACHUS_ARTIFACT_SUFFIX:-mac-universal-local-signed}"
    case "$ARTIFACT_SUFFIX" in
        mac-universal-local-signed)
            echo "Signing a local build (not notarized)." >&2
            TIMESTAMP=--timestamp=none
            ;;
        mac-universal-unsigned-source-build)
            echo "Only ad-hoc packages may be labeled unsigned-source-build." >&2
            exit 1
            ;;
        *) TIMESTAMP=--timestamp ;;
    esac
fi
DMG_PATH="$ROOT_DIR/Telemachus-${ARTIFACT_VERSION}-${ARTIFACT_SUFFIX}.dmg"

# Keep the previous app intact if the requested identity cannot sign the new one.
DMG_DIR="$(mktemp -d)"
trap 'rm -rf "$DMG_DIR"' EXIT
APP_DIR="$DMG_DIR/Telemachus.app"
mkdir -p "$APP_DIR/Contents/MacOS" \
    "$APP_DIR/Contents/Resources/Legal/licenses"
cp "$BINARY" "$APP_DIR/Contents/MacOS/Telemachus"
cp "$ROOT_DIR/MacHost/Info.plist" "$APP_DIR/Contents/Info.plist"
cp "$ROOT_DIR/LICENSE" "$APP_DIR/Contents/Resources/Legal/LICENSE"
cp "$ROOT_DIR/NOTICE" "$APP_DIR/Contents/Resources/Legal/NOTICE"
cp "$ROOT_DIR/licenses/Apache-2.0.txt" \
   "$APP_DIR/Contents/Resources/Legal/licenses/Apache-2.0.txt"
cp "$ROOT_DIR/MacHost/Resources/Credits.html" \
   "$APP_DIR/Contents/Resources/Credits.html"

/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $VERSION" \
    "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" \
    "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c \
    "Set :CFBundleGetInfoString Telemachus $VERSION — a fork of SideScreen" \
    "$APP_DIR/Contents/Info.plist"

if [ -f "$ROOT_DIR/MacHost/Resources/AppIcon.icns" ]; then
    cp "$ROOT_DIR/MacHost/Resources/AppIcon.icns" "$APP_DIR/Contents/Resources/"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" \
        "$APP_DIR/Contents/Info.plist" 2>/dev/null ||
        /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon" \
            "$APP_DIR/Contents/Info.plist"
fi

if [ "$SIGNING_IDENTITY" = "-" ]; then
    codesign --force --deep --sign - \
        --entitlements "$ROOT_DIR/MacHost/Telemachus.entitlements" \
        "$APP_DIR"
else
    codesign --force --deep --options runtime "$TIMESTAMP" \
        --sign "$SIGNING_IDENTITY" \
        --entitlements "$ROOT_DIR/MacHost/Telemachus.entitlements" \
        "$APP_DIR"
fi
codesign --verify --deep --strict --verbose=2 "$APP_DIR"
plutil -lint "$APP_DIR/Contents/Info.plist"

rm -rf "$ROOT_DIR/Telemachus.app"
cp -R "$APP_DIR" "$ROOT_DIR/"
if [ "$SKIP_DMG" = "1" ]; then
    echo "$ROOT_DIR/Telemachus.app"
    exit 0
fi

ln -s /Applications "$DMG_DIR/Applications"
hdiutil create -volname "Telemachus" -srcfolder "$DMG_DIR" \
    -ov -format UDZO "$DMG_PATH"

if [ "$SIGNING_IDENTITY" != "-" ]; then
    codesign --force "$TIMESTAMP" --sign "$SIGNING_IDENTITY" "$DMG_PATH"
    codesign --verify --verbose=2 "$DMG_PATH"
fi

echo "$DMG_PATH"
