#!/bin/sh
set -eu

cd "$(dirname "$0")/.."
configuration=${CONFIGURATION:-release}
case "$configuration" in debug|release) ;; *) echo "Use debug or release." >&2; exit 2;; esac
swift build -c "$configuration"
bin=$(swift build -c "$configuration" --show-bin-path)/mdview
bundle="$(pwd)/.build/mdview.app"

# Build a fresh bundle in the build tree, never in Applications.
mkdir -p "$bundle/Contents/MacOS"
install -m 755 "$bin" "$bundle/Contents/MacOS/mdview"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleDisplayName</key><string>mdview</string>
  <key>CFBundleExecutable</key><string>mdview</string>
  <key>CFBundleIdentifier</key><string>com.gen740.mdview</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>mdview</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleDocumentTypes</key>
  <array><dict>
    <key>CFBundleTypeName</key><string>Markdown</string>
    <key>CFBundleTypeRole</key><string>Viewer</string>
    <key>LSHandlerRank</key><string>Alternate</string>
    <key>LSItemContentTypes</key><array><string>net.daringfireball.markdown</string></array>
  </dict></array>
</dict>
</plist>
PLIST
codesign --force --sign - "$bundle"
printf '%s\n' "$bundle"
