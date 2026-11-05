#!/bin/bash
# Builds Ledge without an Xcode project: swiftc for the app, then a hand-assembled .app bundle.
set -euo pipefail
cd "$(dirname "$0")"

APP_NAME="Ledge"
BUNDLE_ID="com.jeremyjones.ledge"
VERSION="1.0"
# Everything is assembled in build/.staging and only moved to build/Ledge.app once it is
# complete and signed, so build/Ledge.app is never a half-written bundle (install.sh copies it).
# build/.complete records which bundle finished.
OUT_DIR="build"
BUILD_DIR="$OUT_DIR/.staging"
APP="$BUILD_DIR/$APP_NAME.app"
MACOS_DIR="$APP/Contents/MacOS"
RES_DIR="$APP/Contents/Resources"
DEPLOY_TARGET="14.0"
INSTALL_DIR="${INSTALL_DIR:-/Applications}"

SIGN_ID="${SIGN_ID:-}"
if [ -z "$SIGN_ID" ]; then
  SIGN_ID=$(security find-identity -v -p codesigning 2>/dev/null \
            | grep "Apple Development" | head -1 | sed -E 's/.*"(.*)"/\1/') || true
fi
[ -z "$SIGN_ID" ] && SIGN_ID="-"

echo "==> Cleaning"
rm -rf "$BUILD_DIR"
mkdir -p "$OUT_DIR" "$MACOS_DIR" "$RES_DIR"

echo "==> Generating icon"
swiftc -O icongen.swift -o "$BUILD_DIR/icongen" 2>/dev/null
"$BUILD_DIR/icongen" "$RES_DIR/AppIcon.icns" >/dev/null

echo "==> App (universal)"
SOURCES=(Sources/*.swift)
echo '["AppIntent","EntityQuery","AppEntity","TransientEntity","AppEnum","AppShortcutProviding","AppShortcutsProvider","AnyResolverProviding","AppIntentsPackage","DynamicOptionsProvider","_IntentValueRepresentable","_AssistantIntentsProvider","_GenerativeFunctionExtractable"]' > "$BUILD_DIR/protocols.json"
THIN=()
for ARCH in arm64 x86_64; do
  OUT="$BUILD_DIR/ledge-$ARCH"
  # FoundationModels (Intelligent Shelf Names) is weak-linked: Ledge still launches on macOS 14/15.
  # Whole-module builds emit the constant values App Intents metadata needs.
  if swiftc -O -wmo -swift-version 5 -parse-as-library -module-name "$APP_NAME" -target "$ARCH-apple-macos$DEPLOY_TARGET" \
      -Xlinker -weak_framework -Xlinker FoundationModels \
      -emit-const-values-path "$BUILD_DIR/$ARCH.swiftconstvalues" \
      -Xfrontend -const-gather-protocols-file -Xfrontend "$BUILD_DIR/protocols.json" \
      "${SOURCES[@]}" -o "$OUT" 2>"$BUILD_DIR/build-$ARCH.log"; then
    THIN+=("$OUT")
    echo "    $ARCH ok"
  else
    echo "    $ARCH failed:"
    grep -E "error|warning: unre" "$BUILD_DIR/build-$ARCH.log" | head -40
    exit 1
  fi
done
lipo -create "${THIN[@]}" -output "$MACOS_DIR/$APP_NAME"

echo "==> App Intents metadata"
# What Xcode does for Shortcuts actions: read the compiled intents into Metadata.appintents.
printf '%s\n' "$PWD"/Sources/*.swift > "$BUILD_DIR/sources.txt"
echo "$PWD/$BUILD_DIR/arm64.swiftconstvalues" > "$BUILD_DIR/constvals.txt"
xcrun appintentsmetadataprocessor --output "$RES_DIR" \
  --toolchain-dir "$(dirname "$(dirname "$(xcrun --find swiftc)")")" --module-name "$APP_NAME" \
  --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
  --platform-family macOS --deployment-target "$DEPLOY_TARGET" --target-triple "arm64-apple-macos$DEPLOY_TARGET" \
  --source-file-list "$BUILD_DIR/sources.txt" --swift-const-vals-list "$BUILD_DIR/constvals.txt" \
  --binary-file "$BUILD_DIR/ledge-arm64" --force >/dev/null 2>&1 \
  && echo "    Metadata.appintents ok" || echo "    (skipped: appintentsmetadataprocessor failed)"

echo "==> Resources"
cp -R Resources/brand "$RES_DIR/brand"

echo "==> Bundle"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>$APP_NAME</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>$APP_NAME</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>LSMinimumSystemVersion</key><string>$DEPLOY_TARGET</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSHumanReadableCopyright</key><string>Copyright © 2026 Jeremy Jones. MIT License.</string>
    <key>NSAppleEventsUsageDescription</key><string>Ledge asks Finder to show Get Info windows for files on a shelf.</string>
    <key>CFBundleDocumentTypes</key>
    <array><dict>
        <key>CFBundleTypeName</key><string>Files</string>
        <key>CFBundleTypeRole</key><string>Viewer</string>
        <key>LSHandlerRank</key><string>None</string>
        <key>LSItemContentTypes</key><array><string>public.data</string><string>public.folder</string></array>
    </dict></array>
    <key>CFBundleURLTypes</key>
    <array><dict>
        <key>CFBundleURLName</key><string>$BUNDLE_ID</string>
        <key>CFBundleURLSchemes</key><array><string>ledge</string></array>
    </dict></array>
    <key>NSServices</key>
    <array><dict>
        <key>NSMenuItem</key><dict><key>default</key><string>Add to Ledge</string></dict>
        <key>NSMessage</key><string>addToLedgeService</string>
        <key>NSPortName</key><string>$APP_NAME</string>
        <key>NSRequiredContext</key><dict/>
        <key>NSSendTypes</key><array>
            <string>NSStringPboardType</string>
            <string>NSFilenamesPboardType</string>
            <string>NSURLPboardType</string>
            <string>NSRTFPboardType</string>
            <string>public.file-url</string>
            <string>public.utf8-plain-text</string>
        </array>
    </dict></array>
</dict>
</plist>
PLIST
echo "APPL????" > "$APP/Contents/PkgInfo"

echo "==> Share extension"
# Share ▸ Ledge: a sandboxed share-services extension that hands items to Ledge via ledge://add.
APPEX="$APP/Contents/PlugIns/LedgeShare.appex"
mkdir -p "$APPEX/Contents/MacOS"
EXT_THIN=()
for ARCH in arm64 x86_64; do
  swiftc -O -swift-version 5 -parse-as-library -application-extension -module-name LedgeShare \
    -target "$ARCH-apple-macos$DEPLOY_TARGET" ShareExtension/*.swift \
    -Xlinker -e -Xlinker _NSExtensionMain -o "$BUILD_DIR/share-$ARCH" 2>"$BUILD_DIR/share-$ARCH.log" \
    || { grep error "$BUILD_DIR/share-$ARCH.log" | head -20; exit 1; }
  EXT_THIN+=("$BUILD_DIR/share-$ARCH")
done
lipo -create "${EXT_THIN[@]}" -output "$APPEX/Contents/MacOS/LedgeShare"
cat > "$APPEX/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>LedgeShare</string>
    <key>CFBundleDisplayName</key><string>$APP_NAME</string>
    <key>CFBundleExecutable</key><string>LedgeShare</string>
    <key>CFBundleIdentifier</key><string>$BUNDLE_ID.share</string>
    <key>CFBundlePackageType</key><string>XPC!</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>$DEPLOY_TARGET</string>
    <key>NSExtension</key><dict>
        <key>NSExtensionPointIdentifier</key><string>com.apple.share-services</string>
        <key>NSExtensionPrincipalClass</key><string>LedgeShare.ShareViewController</string>
        <key>NSExtensionAttributes</key><dict>
            <key>NSExtensionActivationRule</key><dict>
                <key>NSExtensionActivationSupportsFileWithMaxCount</key><integer>999</integer>
                <key>NSExtensionActivationSupportsImageWithMaxCount</key><integer>999</integer>
                <key>NSExtensionActivationSupportsMovieWithMaxCount</key><integer>999</integer>
                <key>NSExtensionActivationSupportsWebURLWithMaxCount</key><integer>1</integer>
                <key>NSExtensionActivationSupportsText</key><true/>
            </dict>
        </dict>
    </dict>
</dict>
</plist>
PLIST
cat > "$BUILD_DIR/share.entitlements" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>com.apple.security.app-sandbox</key><true/>
    <key>com.apple.security.files.user-selected.read-only</key><true/>
</dict></plist>
ENT

echo "==> Signing with: $SIGN_ID"
cat > "$BUILD_DIR/entitlements.plist" <<ENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
    <key>com.apple.security.automation.apple-events</key><true/>
</dict></plist>
ENT
# The extension is signed first with its own sandbox entitlements, then the app around it.
codesign --force --options runtime --entitlements "$BUILD_DIR/share.entitlements" --sign "$SIGN_ID" "$APPEX"
codesign --force --options runtime --entitlements "$BUILD_DIR/entitlements.plist" --sign "$SIGN_ID" "$APP"
codesign --verify --deep --strict "$APP"
[ -x "$APP/Contents/MacOS/$APP_NAME" ] || { echo "executable missing"; exit 1; }
echo "    signature ok"

# Publish the finished bundle with renames only.
rm -f "$OUT_DIR/.complete"
rm -rf "$OUT_DIR/$APP_NAME.app.old"
[ -d "$OUT_DIR/$APP_NAME.app" ] && mv "$OUT_DIR/$APP_NAME.app" "$OUT_DIR/$APP_NAME.app.old"
mv "$APP" "$OUT_DIR/$APP_NAME.app"
rm -rf "$OUT_DIR/$APP_NAME.app.old"
APP="$OUT_DIR/$APP_NAME.app"
date +%s > "$OUT_DIR/.complete"

if [ "${NO_INSTALL:-0}" = "1" ]; then
  echo "==> Built at $APP (not installed)"
  exit 0
fi

echo "==> Installing to $INSTALL_DIR"
pkill -x "$APP_NAME" 2>/dev/null || true
sleep 0.5
./install.sh
echo "==> Done: $INSTALL_DIR/$APP_NAME.app"
