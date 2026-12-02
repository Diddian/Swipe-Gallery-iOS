#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
build_dir="${BUILD_DIR:-$PWD/build}"
output_dir="${1:-$build_dir}"
mkdir -p "$output_dir"
output_dir="$(cd "$output_dir" && pwd)"

xcodebuild -project SwipeGallery.xcodeproj -scheme SwipeGallery -configuration Release \
  -destination 'generic/platform=iOS' -derivedDataPath "$build_dir/DerivedData" \
  CODE_SIGNING_ALLOWED=NO ENABLE_DEBUG_DYLIB=NO ARCHS=arm64 build

app="$build_dir/DerivedData/Build/Products/Release-iphoneos/SwipeGallery.app"
test "$(lipo -archs "$app/SwipeGallery")" = arm64
xcrun vtool -show-build "$app/SwipeGallery" | grep -Eq 'platform[[:space:]]+IOS$'
/usr/libexec/PlistBuddy -c 'Print :NSPhotoLibraryUsageDescription' "$app/Info.plist"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
mkdir "$temp/Payload"
ditto "$app" "$temp/Payload/SwipeGallery.app"
ditto -c -k --norsrc --keepParent "$temp/Payload" "$temp/Swipe-Gallery-iOS.ipa"
unzip -tq "$temp/Swipe-Gallery-iOS.ipa"
mv "$temp/Swipe-Gallery-iOS.ipa" "$output_dir/Swipe-Gallery-iOS.ipa"
(cd "$output_dir" && shasum -a 256 Swipe-Gallery-iOS.ipa > Swipe-Gallery-iOS.ipa.sha256)
