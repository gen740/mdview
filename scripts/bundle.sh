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
install -m 644 packaging/Info.plist "$bundle/Contents/Info.plist"
codesign --force --sign - "$bundle"
printf '%s\n' "$bundle"
