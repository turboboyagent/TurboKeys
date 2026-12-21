#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
./Scripts/mixer.sh
if [[ ! -x "build/Turboboy Keys.app/Contents/MacOS/TurboboyKeys" ]]; then ./Scripts/build.sh; fi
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
"build/Turboboy Keys.app/Contents/MacOS/TurboboyKeys" --check-bundle
plutil -lint Info.plist
codesign --verify --strict "build/Turboboy Keys.app"
