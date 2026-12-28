#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

destination="${1:-build/Midnight ASCII Ocean.saver}"
mkdir -p "$destination/Contents/MacOS" "$destination/Contents/Resources"
cp Info.plist "$destination/Contents/Info.plist"
cp Resources/thumbnail.png "$destination/Contents/Resources/thumbnail.png"

xcrun swiftc -O -swift-version 5 -target arm64-apple-macosx14.0 \
    -emit-library -module-name MidnightASCIIOcean \
    Sources/Weather.swift Sources/OceanEvents.swift Sources/WeatherArtwork.swift Sources/OceanRenderer.swift Sources/OceanPreferences.swift Sources/MidnightASCIIOceanView.swift \
    -framework AppKit -framework ScreenSaver -framework CoreText -framework IOKit -framework QuartzCore \
    -o "$destination/Contents/MacOS/MidnightASCIIOcean"

codesign --force --sign - "$destination"
codesign --verify --strict "$destination"
