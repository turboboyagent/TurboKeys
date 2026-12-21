#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./Scripts/mixer.sh
if [[ ! -x "build/TurboKeys.app/Contents/MacOS/TurboKeys" ]]; then ./Scripts/build.sh; fi
mkdir -p .build
base=(Sources/Localization.swift Sources/Recovery.swift Sources/Studio.swift Sources/Sound.swift Sources/Instrument.swift Sources/Recording.swift)
check() {
    local name="$1"
    shift
    xcrun swiftc -import-objc-header Sources/Mixer.h .build/mixer.o -lc++ -swift-version 5 -target arm64-apple-macosx14.0 -suppress-warnings "${base[@]}" "$@" "Tests/$name.swift" -o ".build/$name"
    ".build/$name"
}
check ControlsCheck
check StudioCheck
check ReleaseCheck
check DemoCheck
check SessionCheck
check GlassCheck
check TakeCheck
check VoicesCheck
check AudioCheck
check PressureCheck Sources/Finish.swift Sources/Hardware.swift Sources/Lettering.swift
check Preview Sources/Finish.swift Sources/Hardware.swift Sources/Lettering.swift Sources/Panel.swift
check DeckCheck Sources/Finish.swift Sources/Hardware.swift Sources/Lettering.swift Sources/Panel.swift Sources/Deck.swift Sources/Assignments.swift
"build/TurboKeys.app/Contents/MacOS/TurboKeys" --check-bundle
plutil -lint Info.plist
bundle=build/TurboKeys.app/Contents
for key in CFBundleExecutable CFBundleName; do
    test "$(plutil -extract "$key" raw "$bundle/Info.plist")" = TurboKeys
done
test "$(plutil -extract CFBundleIconFile raw "$bundle/Info.plist")" = TurboKeys.icns
test -s "$bundle/Resources/TurboKeys.icns"
echo "PASS TurboKeys app name, executable and icon"
codesign --verify --strict "build/TurboKeys.app"
