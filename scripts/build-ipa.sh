#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
build_dir="${BUILD_DIR:-$PWD/build}"
output_dir="${1:-$build_dir}"
mkdir -p "$build_dir" "$output_dir"
build_dir="$(cd "$build_dir" && pwd)"
output_dir="$(cd "$output_dir" && pwd)"

# A target/SDK build does not depend on Xcode's device destination registry.
# Keep the existing deployment target and IPA output layout.
xcodebuild -project SwipeGallery.xcodeproj -target SwipeGallery -configuration Release \
  -arch arm64 -sdk iphoneos -jobs 2 \
  "SYMROOT=$build_dir/DerivedData/Build/Products" \
  "OBJROOT=$build_dir/DerivedData/Build/Intermediates.noindex" \
  CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO CODE_SIGN_IDENTITY= ENABLE_DEBUG_DYLIB=NO build

app="$build_dir/DerivedData/Build/Products/Release-iphoneos/SwipeGallery.app"
test "$(lipo -archs "$app/SwipeGallery")" = arm64
xcrun vtool -show-build "$app/SwipeGallery" | grep -Eq 'platform[[:space:]]+IOS$'
/usr/libexec/PlistBuddy -c 'Print :NSPhotoLibraryUsageDescription' "$app/Info.plist"
temp="$(mktemp -d)"
trap 'rm -rf "$temp"' EXIT
mkdir "$temp/Payload"
ditto "$app" "$temp/Payload/SwipeGallery.app"
ipa_name=Swipe-Gallery-iOS.ipa
checksum_name="$ipa_name.sha256"
ditto -c -k --norsrc --keepParent "$temp/Payload" "$temp/$ipa_name"
unzip -tq "$temp/$ipa_name"
mv "$temp/$ipa_name" "$output_dir/$ipa_name"
(
  cd "$output_dir"
  shasum -a 256 "$ipa_name" > "$checksum_name"
  shasum -a 256 -c "$checksum_name"
)

printf '\nIPA: %s\nSHA-256: %s\n' "$output_dir/$ipa_name" "$output_dir/$checksum_name"
