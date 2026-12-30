#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-build/Midnight ASCII Ocean Settings.app}"
mkdir -p "$destination/Contents/MacOS"
cp SettingsInfo.plist "$destination/Contents/Info.plist"
xcrun swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 \
    Sources/Weather.swift Sources/OceanEvents.swift Sources/WeatherArtwork.swift Sources/OceanRenderer.swift Sources/OceanPreferences.swift Sources/OceanUpdater.swift Sources/SettingsApp.swift \
    -framework AppKit -framework ScreenSaver -framework CoreText -framework IOKit \
    -o "$destination/Contents/MacOS/MidnightASCIIOceanSettings"
codesign --force --sign - "$destination"
codesign --verify --strict "$destination"
