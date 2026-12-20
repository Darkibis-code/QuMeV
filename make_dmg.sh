#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="QuMeV"
BUNDLE_ID="com.ibis.qumev"
# Version comes from the latest git tag (v1.2 -> 1.2); override with VERSION=1.2 ./make_dmg.sh.
#   VERSION     CFBundleShortVersionString, numeric (from the tag)
#   BUILD       CFBundleVersion, increasing build number (commit count)
#   DMG_LABEL   DMG file name: the version on a tagged commit, otherwise e.g. 1.2-3-gabc1234
if [[ -z "${VERSION:-}" ]]; then
    TAG="$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)"
    if [[ -z "$TAG" ]]; then
        echo "No v* git tag found; set VERSION explicitly (e.g. VERSION=1.2 ./make_dmg.sh)." >&2
        exit 1
    fi
    VERSION="${TAG#v}"
    DMG_LABEL="$(git describe --tags --match 'v[0-9]*' 2>/dev/null)"
    DMG_LABEL="${DMG_LABEL#v}"
else
    DMG_LABEL="$VERSION"
fi
if [[ ! "$VERSION" =~ '^[0-9]+(\.[0-9]+){0,2}$' ]]; then
    echo "Version '$VERSION' is not numeric (expected e.g. 1.2 or 1.2.3)." >&2
    exit 1
fi
BUILD="${BUILD:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
APP_DIR="dist/$APP_NAME.app"
DMG_PATH="dist/$APP_NAME-$DMG_LABEL.dmg"

# Signing configuration (optional, for distribution):
#   CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)"
#   NOTARY_PROFILE="notary-profile"   (created via: xcrun notarytool store-credentials)
# When unset, falls back to an ad-hoc signature for local use.
CODE_SIGN_IDENTITY="${CODE_SIGN_IDENTITY:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

rm -rf dist
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources"

# Universal binary (arm64 + x86_64). `--arch a --arch b` needs Xcode's xcbuild; with only the
# Command Line Tools, build each architecture separately and join them with lipo. Falls back to
# the host architecture if neither works.
echo "Building universal release binary..."
UNIVERSAL_BIN=".build/out/Products/Release/$APP_NAME"
ARM_BIN=".build/arm64-apple-macosx/release/$APP_NAME"
X86_BIN=".build/x86_64-apple-macosx/release/$APP_NAME"
is_universal() { lipo -info "$1" 2>/dev/null | grep -q x86_64 && lipo -info "$1" 2>/dev/null | grep -q arm64; }
if swift build -c release --arch arm64 --arch x86_64 >/dev/null 2>&1 && is_universal "$UNIVERSAL_BIN"; then
    cp "$UNIVERSAL_BIN" "$APP_DIR/Contents/MacOS/"
elif swift build -c release --triple arm64-apple-macosx13.0 >/dev/null 2>&1 \
    && swift build -c release --triple x86_64-apple-macosx13.0 >/dev/null 2>&1; then
    lipo -create "$ARM_BIN" "$X86_BIN" -output "$APP_DIR/Contents/MacOS/$APP_NAME"
else
    echo "Universal build unavailable, building for host arch only."
    swift build -c release >/dev/null
    cp ".build/release/$APP_NAME" "$APP_DIR/Contents/MacOS/"
fi
echo "Binary: $(lipo -info "$APP_DIR/Contents/MacOS/$APP_NAME" 2>/dev/null || file "$APP_DIR/Contents/MacOS/$APP_NAME")"

cat > "$APP_DIR/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundleVersion</key><string>$BUILD</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
    <key>CFBundleDocumentTypes</key>
    <array>
        <dict>
            <key>CFBundleTypeName</key><string>Image</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.image</string>
            </array>
        </dict>
        <dict>
            <key>CFBundleTypeName</key><string>Movie</string>
            <key>CFBundleTypeRole</key><string>Viewer</string>
            <key>LSItemContentTypes</key>
            <array>
                <string>public.movie</string>
            </array>
        </dict>
    </array>
</dict>
</plist>
PLIST

# Generate the app icon (macOS-style rounded square with a photo card + play badge)
ICONSET_DIR="$(mktemp -d)/$APP_NAME.iconset"
mkdir -p "$ICONSET_DIR"
ICON_BIN="$(mktemp -d)/icon_gen"
swiftc -O tools/icon_gen.swift -o "$ICON_BIN"
"$ICON_BIN" "$ICONSET_DIR" >/dev/null

iconutil -c icns "$ICONSET_DIR" -o "$APP_DIR/Contents/Resources/$APP_NAME.icns"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string $APP_NAME" "$APP_DIR/Contents/Info.plist"

# Codesign
if [[ -n "$CODE_SIGN_IDENTITY" ]]; then
    echo "Signing with Developer ID: $CODE_SIGN_IDENTITY"
    ENTITLEMENTS="$(mktemp -d)/entitlements.plist"
    cat > "$ENTITLEMENTS" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.security.automation.apple-events</key><false/>
</dict>
</plist>
ENT
    codesign --force --deep --options runtime --timestamp \
        --entitlements "$ENTITLEMENTS" -s "$CODE_SIGN_IDENTITY" "$APP_DIR"
    codesign --verify --deep --strict "$APP_DIR" && echo "Signature verified"
else
    # Ad-hoc signature for local use
    codesign --force --deep -s - "$APP_DIR"
fi

# Build DMG with a drag-to-Applications layout
STAGE_DIR="$(mktemp -d)/dmg"
mkdir -p "$STAGE_DIR"
cp -R "$APP_DIR" "$STAGE_DIR/"
ln -s /Applications "$STAGE_DIR/Applications"
rm -f "$DMG_PATH"
if ! diskutil image create from --format UDZO --volumeName "$APP_NAME $VERSION" "$STAGE_DIR" "$DMG_PATH" >/dev/null 2>&1; then
    # Fallback for older macOS without `diskutil image`
    hdiutil create -volname "$APP_NAME $VERSION" -srcfolder "$STAGE_DIR" -ov -format UDZO "$DMG_PATH"
fi
rm -rf "$STAGE_DIR"

# Notarize the DMG (requires CODE_SIGN_IDENTITY and NOTARY_PROFILE)
if [[ -n "$NOTARY_PROFILE" && -n "$CODE_SIGN_IDENTITY" ]]; then
    echo "Submitting DMG for notarization..."
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
    echo "Notarization complete."
fi

echo "Done: $DMG_PATH (version $VERSION, build $BUILD)"
