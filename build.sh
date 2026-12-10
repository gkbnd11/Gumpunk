#!/bin/zsh
# Build Gumpunk.app — cukup Command Line Tools (xcode-select --install), tidak perlu Xcode.
#
#   ./build.sh             → build/Gumpunk.app (universal: Apple Silicon + Intel)
#   ./build.sh --install   → build lalu pasang ke /Applications
#   ./build.sh --release   → build lalu buat dist/Gumpunk-<versi>.zip untuk GitHub Releases
set -e
cd "$(dirname "$0")"

NAME="Gumpunk"
BUNDLE_ID="app.gumpunk"
VERSION="1.1.0"
APP="build/$NAME.app"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/obj

# Workaround untuk sebagian instalasi Command Line Tools 16: file module.modulemap lama bentrok dengan
# bridging.modulemap (error "redefinition of module 'SwiftBridging'"). Overlay ini menyembunyikan file
# tersebut hanya saat build, tanpa sudo dan tanpa mengubah sistem. Tidak berpengaruh kalau file-nya tidak ada.
OVERLAY_ARGS=()
CLT_MODMAP="/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap"
if [[ -f "$CLT_MODMAP" && -f "${CLT_MODMAP:h}/bridging.modulemap" ]]; then
  mkdir -p .buildfix && : > .buildfix/empty.modulemap
  OVERLAY="$PWD/.buildfix/overlay.yaml"
  cat > "$OVERLAY" <<EOF
{ "version": 0, "case-sensitive": "false", "roots": [ { "type": "file",
  "name": "$CLT_MODMAP", "external-contents": "$PWD/.buildfix/empty.modulemap" } ] }
EOF
  OVERLAY_ARGS=(-Xcc -ivfsoverlay -Xcc "$OVERLAY" -vfsoverlay "$OVERLAY")
fi

for ARCH in arm64 x86_64; do
  swiftc -O -parse-as-library -swift-version 5 \
    -target $ARCH-apple-macos15.0 \
    "${OVERLAY_ARGS[@]}" \
    Sources/main.swift \
    -o "build/obj/$NAME-$ARCH"
done
lipo -create build/obj/$NAME-arm64 build/obj/$NAME-x86_64 -output "$APP/Contents/MacOS/$NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>$NAME</string>
  <key>CFBundleDisplayName</key><string>$NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleExecutable</key><string>$NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSHumanReadableCopyright</key><string>Code: MIT License. Logo © petri retak.</string>
</dict>
</plist>
PLIST

cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/MenuBarIcon.png Resources/MenuBarIcon@2x.png "$APP/Contents/Resources/"

# Tanda tangan ad-hoc dengan "designated requirement" berbasis bundle ID saja,
# supaya izin Accessibility tidak lepas setiap kali app di-build ulang.
codesign --force --deep --sign - -r="designated => identifier \"$BUNDLE_ID\"" "$APP"
echo "OK → $APP ($(lipo -archs "$APP/Contents/MacOS/$NAME"))"

case "$1" in
  --install)
    DEST="/Applications/$NAME.app"
    pkill -x "$NAME" 2>/dev/null && sleep 1 || true
    rm -rf "$DEST"
    ditto "$APP" "$DEST"
    /System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST"
    echo "Terpasang → $DEST"
    ;;
  --release)
    mkdir -p dist
    ZIP="dist/$NAME-$VERSION.zip"
    rm -f "$ZIP"
    ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"
    echo "Rilis → $ZIP"
    shasum -a 256 "$ZIP"
    ;;
esac
