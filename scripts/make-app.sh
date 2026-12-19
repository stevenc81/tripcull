#!/bin/zsh
# Builds .build/tripcull.app from the SwiftPM binary: no Xcode needed, ad-hoc signed.
set -euo pipefail
cd "${0:A:h}/.."
swift build -c release
app=.build/tripcull.app
tmp=$(mktemp -d)
rm -rf $app
mkdir -p $app/Contents/MacOS $app/Contents/Resources
cp .build/release/tripcull $app/Contents/MacOS/tripcull

# Icon: one drawing, scaled to every size macOS asks for.
swift scripts/icon.swift $tmp/icon.png
mkdir $tmp/AppIcon.iconset
for s in 16 32 128 256 512; do
  sips -z $s $s $tmp/icon.png --out $tmp/AppIcon.iconset/icon_${s}x${s}.png >/dev/null
  sips -z $((s * 2)) $((s * 2)) $tmp/icon.png --out $tmp/AppIcon.iconset/icon_${s}x${s}@2x.png >/dev/null
done
iconutil -c icns $tmp/AppIcon.iconset -o $app/Contents/Resources/AppIcon.icns
rm -rf $tmp

cat > $app/Contents/Info.plist <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>tripcull</string>
  <key>CFBundleDisplayName</key><string>tripcull</string>
  <key>CFBundleIdentifier</key><string>com.stevenc81.tripcull</string>
  <key>CFBundleExecutable</key><string>tripcull</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.photography</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDocumentTypes</key>
  <array>
    <dict>
      <key>CFBundleTypeName</key><string>Folder</string>
      <key>CFBundleTypeRole</key><string>Viewer</string>
      <key>LSHandlerRank</key><string>None</string>
      <key>LSItemContentTypes</key><array><string>public.folder</string></array>
    </dict>
  </array>
</dict>
</plist>
PLIST

codesign --force --sign - $app
echo "built $app"
