#!/usr/bin/env bash
# The target is always a new simulator. Never pass a phone or existing UDID.
set -euo pipefail

if [[ "${1:-}" == "--help" ]]; then
  printf '%s\n' 'Usage: bash scripts/run-disposable-simulator-qa.sh /absolute/path/to/NEW-results-folder' \
    'Optional: SWIPE_SIM_DEVICE_TYPE, SWIPE_SIM_RUNTIME. Needs installed Xcode + iOS simulator runtime.'
  exit 0
fi
[[ "$(uname -s)" == Darwin && $# == 1 && "$1" == /* && ! -e "$1" ]] || {
  echo "Use a Mac with Xcode and provide an absolute, new output directory." >&2; exit 64;
}
requested="$1"
cd "$(dirname "$0")/.."
project="$PWD"
branch_sha="$(git rev-parse HEAD)"
[[ -z "$(git status --porcelain --untracked-files=normal)" ]] || {
  echo "Use an exact, clean candidate checkout; the harness does not consume uncommitted changes." >&2; exit 64;
}
type="${SWIPE_SIM_DEVICE_TYPE:-com.apple.CoreSimulator.SimDeviceType.iPhone-17-Pro-Max}"
runtime="${SWIPE_SIM_RUNTIME:-com.apple.CoreSimulator.SimRuntime.iOS-26-2}"
[[ "$type" == com.apple.CoreSimulator.SimDeviceType.iPhone-* && "$runtime" == com.apple.CoreSimulator.SimRuntime.iOS-* ]] || exit 64
mkdir "$requested"
output="$(cd "$requested" && pwd)"
scratch="$(mktemp -d "${TMPDIR:-/tmp}/swipeqa.XXXXXX")"
uuid=""
cleanup() {
  result=$?
  trap - EXIT
  if [[ -n "$uuid" ]]; then
    xcrun simctl shutdown "$uuid" >/dev/null 2>&1 || true
    if ! xcrun simctl delete "$uuid"; then
      printf 'Disposable simulator cleanup failed for %s\n' "$uuid" >&2
      ((result != 0)) || result=1
    fi
  fi
  rm -rf "$scratch"
  exit "$result"
}
trap cleanup EXIT
mkdir "$scratch/fixture" "$scratch/native"
printf 'source=%s\nruntime=%s\ndevice-type=%s\n' "$branch_sha" "$runtime" "$type" > "$output/receipt.txt"
xcodebuild -version | tee -a "$output/receipt.txt"
xcrun --sdk macosx swiftc -parse-as-library scripts/make-disposable-simulator-media.swift -o "$scratch/generate"
"$scratch/generate" "$scratch/fixture" | tee -a "$output/receipt.txt"

# Portable checks and native hosts tests execute before bringing up any simulator.
for check in scripts/check-*.py; do python3 "$check"; done | tee "$output/portable.log"
native() {
  local name="$1"; shift
  xcrun --sdk macosx swiftc "$@" -o "$scratch/native/$name"
  "$scratch/native/$name"
}
{
  native crop SwipeGallery/CropSession.swift SwipeGallery/ReviewStageGesture.swift scripts/check-crop-session.swift
  native guide SwipeGallery/CropSession.swift SwipeGallery/ReviewStageGesture.swift scripts/check-review-crop-guide.swift
  native copy SwipeGallery/ReviewMediaCopyJob.swift scripts/check-review-copy-failure.swift
  native rotate SwipeGallery/ReviewMediaCopyJob.swift scripts/check-review-quick-rotate.swift
  native zoom SwipeGallery/ReviewStageGesture.swift scripts/check-review-zoom.swift
  native experience SwipeGallery/ReviewExperience.swift SwipeGallery/ReviewLedger.swift SwipeGallery/ReviewSwipePolicy.swift scripts/check-review-experience.swift
  native drag SwipeGallery/GalleryDragSelection.swift scripts/check-gallery-drag-selection.swift
  native seek SwipeGallery/ReviewSwipePolicy.swift SwipeGallery/ReviewExperience.swift scripts/check-review-seek.swift
  native crop-draft SwipeGallery/ReviewMediaTransform.swift scripts/check-video-crop-draft.swift
} | tee "$output/native.log"

uuid="$(xcrun simctl create "SwipeGallery QA ${branch_sha:0:8} $$" "$type" "$runtime")"
[[ "$uuid" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]] || { uuid=""; exit 65; }
xcrun simctl boot "$uuid"
xcrun simctl bootstatus "$uuid" -b
xcrun simctl addmedia "$uuid" "$scratch/fixture/"*.jpg "$scratch/fixture/SwipeQA-Video.mov"
destination="platform=iOS Simulator,id=$uuid"
xcodebuild build-for-testing -project "$project/SwipeGallery.xcodeproj" -scheme SwipeGallery \
  -configuration Debug -destination "$destination" -derivedDataPath "$scratch/DerivedData" | tee "$output/xcodebuild.log"
app="$scratch/DerivedData/Build/Products/Debug-iphonesimulator/SwipeGallery.app"
test -d "$app"
xcrun simctl install "$uuid" "$app"
xcrun simctl privacy "$uuid" grant photos com.diddian.swipegallery
export TEST_RUNNER_SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS=1
xcodebuild test-without-building -project "$project/SwipeGallery.xcodeproj" -scheme SwipeGallery \
  -configuration Debug -destination "$destination" -derivedDataPath "$scratch/DerivedData" \
  -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 120 \
  -resultBundlePath "$output/SwipeGallery.xcresult" \
  -only-testing:SwipeGalleryUITests/GalleryFlowTests/testGalleryDragSelectsAcrossRowAndKeepsExistingSelection \
  -only-testing:SwipeGalleryUITests/GalleryFlowTests/testPhotoCropOrientationModesAndSaveStayInline \
  -only-testing:SwipeGalleryUITests/GalleryFlowTests/testVerticalFlicksScrollWithoutChangingSelection \
  -only-testing:SwipeGalleryUITests/GalleryFlowTests/testVideoTransportDoesNotResizeHeldCanvas \
  -only-testing:SwipeGalleryUITests/GalleryFlowTests/testStoppingVideoCopyDoesNotChangeOriginal \
  -only-testing:SwipeGalleryUITests/GalleryFlowTests/testReturnAvailabilityMatchesReviewHistory \
  -only-testing:SwipeGalleryUITests/GalleryFlowTests/testReviewTimelineSurvivesForegroundResume | tee "$output/xctest.log"
xcrun xcresulttool get test-results summary --path "$output/SwipeGallery.xcresult" > "$output/xctest-summary.json"
python3 - "$output/xctest-summary.json" <<'PYQA'
import json
import sys
with open(sys.argv[1]) as file:
    summary = json.load(file)
if (summary.get("passedTests"), summary.get("failedTests"), summary.get("skippedTests")) != (7, 0, 0):
    raise SystemExit("Required seven fixture tests did not all execute and pass; inspect the xcresult.")
PYQA
printf 'fixture-ui=7 passed, 0 failed, 0 skipped\n' >> "$output/receipt.txt"
printf '%s\n' "QA completed on a disposable simulator; fixture Photos, data and simulator are being removed. Results: $output"
