#!/bin/bash
# Build/test/run driver for jk-notify.
#
# This project ships a valid Package.swift, but this machine's Command Line Tools
# has a mismatched PackageDescription (interface vs. dylib) AND a stale duplicate
# SwiftBridging module map, so `swift build` can't link the manifest and bare swiftc
# can't import Foundation. We work around both here:
#   * compile each executable directly with swiftc as a single module (no SPM), and
#   * if the stale `module.modulemap` is present alongside `bridging.modulemap`
#     (both defining SwiftBridging), hide the stale one with a VFS overlay so the
#     module is defined exactly once. The fix is non-destructive — no system files
#     are touched. (A permanent fix is `sudo mv .../module.modulemap{,.bak}`.)

set -euo pipefail
cd "$(dirname "$0")"

BUILD_DIR="build"
APP_NAME="jk-notify"
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
CORE_SOURCES=(Sources/JKNotifyCore/*.swift)
APP_SOURCES=(Sources/JKNotifyApp/*.swift)
TEST_SOURCES=(Tests/JKNotifyCoreTests/*.swift)
TARGET="arm64-apple-macosx14.0"
SWIFT_INC="/Library/Developer/CommandLineTools/usr/include/swift"

mkdir -p "$BUILD_DIR"

# Build the VFS overlay flags only when the duplicate-SwiftBridging breakage is present.
overlay_flags() {
  if [[ -f "$SWIFT_INC/module.modulemap" && -f "$SWIFT_INC/bridging.modulemap" ]] \
     && grep -ql "module SwiftBridging" "$SWIFT_INC/module.modulemap" \
     && grep -ql "module SwiftBridging" "$SWIFT_INC/bridging.modulemap"; then
    : > "$BUILD_DIR/empty.modulemap"
    cat > "$BUILD_DIR/clt-fix.vfs.yaml" <<EOF
{ "version": 0, "case-sensitive": false, "roots": [
  { "type": "directory", "name": "$SWIFT_INC", "contents": [
    { "type": "file", "name": "module.modulemap",
      "external-contents": "$(pwd)/$BUILD_DIR/empty.modulemap" } ] } ] }
EOF
    echo "-vfsoverlay $BUILD_DIR/clt-fix.vfs.yaml"
  fi
}

OVERLAY=$(overlay_flags)

build_tests() {
  echo "→ compiling tests${OVERLAY:+ (with CLT modulemap overlay)}"
  swiftc -target "$TARGET" $OVERLAY -o "$BUILD_DIR/CoreTests" "${CORE_SOURCES[@]}" "${TEST_SOURCES[@]}"
}

run_tests() {
  build_tests
  echo "→ running tests"
  "$BUILD_DIR/CoreTests"
}

build_app() {
  echo "→ compiling app${OVERLAY:+ (with CLT modulemap overlay)}"
  swiftc -target "$TARGET" $OVERLAY -O -o "$BUILD_DIR/$APP_NAME" "${CORE_SOURCES[@]}" "${APP_SOURCES[@]}"
  echo "→ assembling $APP_BUNDLE"
  rm -rf "$APP_BUNDLE"
  mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources"
  cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
  cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
  echo "APPL????" > "$APP_BUNDLE/Contents/PkgInfo"
  echo "✓ built $APP_BUNDLE"
}

build_dmg() {
  build_app
  echo "→ packaging $BUILD_DIR/$APP_NAME.dmg"
  local stage="$BUILD_DIR/dmg-stage"
  rm -rf "$stage"; mkdir -p "$stage"
  cp -R "$APP_BUNDLE" "$stage/"
  ln -s /Applications "$stage/Applications"            # drag-to-install target
  rm -f "$BUILD_DIR/$APP_NAME.dmg"
  hdiutil create -volname "$APP_NAME" -srcfolder "$stage" -ov -format UDZO "$BUILD_DIR/$APP_NAME.dmg" >/dev/null
  rm -rf "$stage"
  echo "✓ built $BUILD_DIR/$APP_NAME.dmg  ($(du -h "$BUILD_DIR/$APP_NAME.dmg" | cut -f1))"
}

case "${1:-test}" in
  test)  run_tests ;;
  app)   build_app ;;
  run)   build_app; echo "→ launching"; open "$APP_BUNDLE" ;;
  dmg)   build_dmg ;;
  clean) rm -rf "$BUILD_DIR"; echo "✓ cleaned" ;;
  *) echo "usage: $0 {test|app|run|dmg|clean}"; exit 2 ;;
esac
