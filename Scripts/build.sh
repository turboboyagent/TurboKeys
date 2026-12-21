#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./Scripts/mixer.sh
Scripts/sounds.sh
mkdir -p .build build
stage="$(mktemp -d .build/bundle.XXXXXX)"
app="$stage/TurboKeys.app"
target="build/TurboKeys.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build
xcrun swiftc -import-objc-header Sources/Mixer.h .build/mixer.o -lc++ -swift-version 5 -target arm64-apple-macosx14.0 -O -whole-module-optimization -warnings-as-errors Sources/*.swift -o .build/TurboKeys
cp Examples/*.tbkeys "$app/Contents/Resources/"
for note in LICENSE THIRD_PARTY.md; do
    if [[ -f "$note" ]]; then cp "$note" "$app/Contents/Resources/"; fi
done
cp Info.plist "$app/Contents/"
cp .build/TurboKeys "$app/Contents/MacOS/TurboKeys"
ditto references/vendor/FreePats "$app/Contents/Resources/FreePats"
swift Scripts/Icon.swift
iconutil -c icns .build/TurboKeys.iconset -o "$app/Contents/Resources/TurboKeys.icns"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
swift Scripts/Replace.swift "$app" "$target"
printf 'Ready: %s/%s\n' "$PWD" "$target"
