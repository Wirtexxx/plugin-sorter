#!/bin/bash
# Builds "Plugin Sorter.app" — universal (Apple Silicon + Intel), macOS 11+
#
#   ./build.sh               build into build/
#   ./build.sh --install     build and copy to /Applications
#   ./build.sh --screenshot  also render ../docs/screenshot.png
#   ./build.sh --dmg         also package build/PluginSorter.dmg for releases
set -euo pipefail
cd "$(dirname "$0")"

APP="build/Plugin Sorter.app"
# Built on the side and swapped in at the end: a copy may be running from build/ and needs its script
NEW="build/staging/Plugin Sorter.app"
TARGET_MACOS=11
# Loads plugins so the app doesn't have to: its own program, without a window of its own or the app's Keychain access
HELPER="$NEW/Contents/Helpers/PluginSorterHelper.app"
HELPER_SOURCES=(Helper/HelperMain.swift Sources/Helper/Helper.swift Sources/Helper/HelperModes.swift Sources/Models/PluginFormat.swift
                Sources/Helper/ProbeHelper.swift Sources/Helper/TagsHelper.swift Sources/Helper/CaptureHelper.swift
                Sources/Services/Pictures/Thumbnail.swift)
# Every Swift file under Sources, in any folder (names are unique, since this is one compiler call)
SOURCES=()
while IFS= read -r file; do SOURCES+=("$file"); done < <(find Sources -name '*.swift' | sort)

rm -rf build/staging build/AppIcon.iconset
mkdir -p "$NEW/Contents/MacOS" "$NEW/Contents/Resources" "$HELPER/Contents/MacOS" build/AppIcon.iconset

echo "› Compiling"
for arch in arm64 x86_64; do
  # Warn about slow type-checking locally: CI runs an older compiler that turns it into a hard error
  swiftc -O -parse-as-library -target "$arch-apple-macos$TARGET_MACOS" \
    -Xfrontend -warn-long-expression-type-checking=200 \
    "${SOURCES[@]}" -o "build/PluginSorter-$arch"
  swiftc -O -parse-as-library -target "$arch-apple-macos$TARGET_MACOS" \
    "${HELPER_SOURCES[@]}" -o "build/PluginSorterHelper-$arch"
done
lipo -create build/PluginSorter-arm64 build/PluginSorter-x86_64 -output "$NEW/Contents/MacOS/PluginSorter"
lipo -create build/PluginSorterHelper-arm64 build/PluginSorterHelper-x86_64 -output "$HELPER/Contents/MacOS/PluginSorterHelper"

cp scripts/sort-plugins.sh "$NEW/Contents/Resources/sort-plugins.sh"
cp Resources/halftone.png "$NEW/Contents/Resources/halftone.png"

echo "› Drawing icon"
swiftc tools/icon.swift -o build/icon && build/icon build/icon.png
for s in 16 32 128 256 512; do
  sips -z $s $s build/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}.png" >/dev/null
  sips -z $((s*2)) $((s*2)) build/icon.png --out "build/AppIcon.iconset/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns build/AppIcon.iconset -o "$NEW/Contents/Resources/AppIcon.icns"

# Newest version tag anywhere: tags sit on main, so a build from develop can't reach them through its history
VERSION=$(git tag --list 'v*' --sort=-v:refname 2>/dev/null | sed -n '1s/^v//p')
cat > "$NEW/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Plugin Sorter</string>
  <key>CFBundleDisplayName</key><string>Plugin Sorter</string>
  <key>CFBundleIdentifier</key><string>io.github.wirtexxx.plugin-sorter</string>
  <key>CFBundleExecutable</key><string>PluginSorter</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION:-1.0.0}</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleLocalizations</key><array><string>en</string><string>ru</string><string>uk</string><string>de</string></array>
  <key>LSApplicationCategoryType</key><string>public.app-category.music</string>
  <key>LSMinimumSystemVersion</key><string>$TARGET_MACOS.0</string>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

cat > "$HELPER/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Plugin Sorter Helper</string>
  <key>CFBundleIdentifier</key><string>io.github.wirtexxx.plugin-sorter.helper</string>
  <key>CFBundleExecutable</key><string>PluginSorterHelper</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION:-1.0.0}</string>
  <key>LSMinimumSystemVersion</key><string>$TARGET_MACOS.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

# Inside out: the app's signature covers the helper's
codesign --force -s - "$HELPER"
codesign --force -s - "$NEW"

if [ "${1:-}" = "--screenshot" ]; then
  echo "› Rendering screenshot"
  # every app source except the @main entry point, which the snapshot tool replaces
  SNAPSHOT_SOURCES=()
  for file in "${SOURCES[@]}"; do [ "$file" = Sources/App/PluginSorterApp.swift ] || SNAPSHOT_SOURCES+=("$file"); done
  swiftc -parse-as-library -target "$(uname -m)-apple-macos$TARGET_MACOS" \
    "${SNAPSHOT_SOURCES[@]}" tools/snapshot.swift -o build/snapshot
  mkdir -p ../docs
  build/snapshot ../docs/screenshot.png en main
  build/snapshot ../docs/screenshot-expanded.png en main-expanded
  build/snapshot ../docs/screenshot-cards.png en cards-panel
  cp build/icon.png ../docs/icon.png
fi

rm -rf "$APP"
mv "$NEW" "$APP"
rm -rf build/PluginSorter-* build/icon build/snapshot build/AppIcon.iconset build/staging
echo "✓ Built: $APP"

if [ "${1:-}" = "--dmg" ]; then
  echo "› Packaging DMG"
  # Classic drag-to-install layout: the app next to a link to /Applications
  STAGE="build/dmg"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  hdiutil create -volname "Plugin Sorter" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov build/PluginSorter.dmg >/dev/null
  rm -rf "$STAGE"
  echo "✓ DMG: build/PluginSorter.dmg"
fi

if [ "${1:-}" = "--install" ]; then
  # Copied first, so the installed app is only gone for the moment of the swap
  rm -rf "/Applications/.Plugin Sorter.new"
  cp -R "$APP" "/Applications/.Plugin Sorter.new"
  rm -rf "/Applications/Plugin Sorter.app"
  mv "/Applications/.Plugin Sorter.new" "/Applications/Plugin Sorter.app"
  echo "✓ Installed to /Applications"
fi
