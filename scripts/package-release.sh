#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

tag="${1:?Usage: package-release.sh vMAJOR.MINOR.PATCH BUILD_NUMBER [OUTPUT_DIRECTORY]}"
build_number="${2:?Provide a numeric build number}"
output_directory="${3:-build/release}"

if [[ ! "$tag" =~ ^v([0-9]+\.[0-9]+\.[0-9]+)(-[0-9A-Za-z]+([.-][0-9A-Za-z]+)*)?$ ]]; then
    echo "Invalid version tag: $tag (expected vMAJOR.MINOR.PATCH or a prerelease)" >&2
    exit 1
fi
version="${BASH_REMATCH[1]}"
if [[ ! "$build_number" =~ ^[1-9][0-9]*$ ]]; then
    echo "Build number must be a positive integer." >&2
    exit 1
fi

staging="$(mktemp -d "${TMPDIR:-/tmp}/midnight-ascii-ocean.XXXXXXXX")"
trap 'rm -rf -- "$staging"' EXIT
package="$staging/package"
mkdir -p "$package" "$output_directory"
output_directory="$(cd "$output_directory" && pwd)"

saver="$package/Midnight ASCII Ocean.saver"
settings="$package/Midnight ASCII Ocean Settings.app"
./build.sh "$saver"
./build-settings.sh "$settings"

# Apply the tag version to both distributed bundles. Editing a signed plist
# invalidates the signature, so re-sign after stamping.
for bundle in "$saver" "$settings"; do
    plist="$bundle/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $version" "$plist"
    /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $build_number" "$plist"
    plutil -lint "$plist"
    codesign --force --sign - "$bundle"
    codesign --verify --strict "$bundle"
done

test "$(lipo -archs "$saver/Contents/MacOS/MidnightASCIIOcean")" = arm64
test "$(lipo -archs "$settings/Contents/MacOS/MidnightASCIIOceanSettings")" = arm64
cp LICENSE "$package/"

archive="midnight-ascii-ocean-$tag-macos-arm64.zip"
ditto -c -k --norsrc "$package" "$output_directory/$archive"
(cd "$output_directory" && shasum -a 256 "$archive" > SHA256SUMS.txt)

# Confirm both code signatures survive the archive round trip.
ditto -x -k "$output_directory/$archive" "$staging/verified"
codesign --verify --strict "$staging/verified/Midnight ASCII Ocean.saver"
codesign --verify --strict "$staging/verified/Midnight ASCII Ocean Settings.app"
echo "Packaged $output_directory/$archive"
