#!/usr/bin/env bash
# The target is always a new simulator. Never pass a phone or existing UDID.
set -euo pipefail

if [[ "${1:-}" == "--help" ]]; then
  printf '%s\n' 'Usage: bash scripts/run-disposable-simulator-qa.sh [--focused|--full] /absolute/path/to/NEW-results-folder' \
    'Focused (default): 9 host checks, 10 UI cases. Full: 14 host checks, all 17 UI cases, requires FFmpeg/ffprobe with H264/HEVC encoding.' \
    'Optional: SWIPE_SIM_DEVICE_TYPE, SWIPE_SIM_RUNTIME. Needs installed Xcode + iOS simulator runtime.'
  exit 0
fi
suite=focused
case "${1:-}" in
  --focused) shift ;;
  --full) suite=full; shift ;;
esac
[[ "$(uname -s)" == Darwin && $# == 1 && "$1" == /* && ! -e "$1" ]] || {
  echo "Use a Mac with Xcode and provide an absolute, new output directory." >&2; exit 64;
}
if [[ "$suite" == full ]]; then
  command -v ffmpeg >/dev/null && command -v ffprobe >/dev/null || {
    echo "Full suite requires FFmpeg and ffprobe for synthetic video fixtures. No tests were run." >&2; exit 64;
  }
fi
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
qa_passed=0
host_count=9
ui_count=10
if [[ "$suite" == full ]]; then host_count=14; ui_count=17; fi
close_simulator() {
  [[ -n "$uuid" ]] || return 0
  xcrun simctl shutdown "$uuid" >/dev/null 2>&1 || true
  if ! xcrun simctl delete "$uuid"; then
    printf 'Disposable simulator cleanup failed for %s\n' "$uuid" >&2
    return 1
  fi
  uuid=""
}
cleanup() {
  result=$?
  trap - EXIT
  if ! close_simulator; then ((result != 0)) || result=1; fi
  if ! rm -rf "$scratch"; then
    printf 'Disposable QA scratch cleanup failed for %s\n' "$scratch" >&2
    ((result != 0)) || result=1
  fi
  if ((result == 0 && qa_passed == 1)); then
    printf 'suite=%s\nhost-executables=%s passed\nfixture-ui=%s passed, 0 failed, 0 skipped\n' "$suite" "$host_count" "$ui_count" >> "$output/receipt.txt"
    printf '%s\n' "QA completed on owned disposable simulator(s); fixtures, data and scratch removed. Results: $output"
  fi
  exit "$result"
}
trap cleanup EXIT
mkdir "$scratch/fixture" "$scratch/native"
printf 'source=%s\nruntime=%s\ndevice-type=%s\nrequested-suite=%s\n' "$branch_sha" "$runtime" "$type" "$suite" > "$output/receipt.txt"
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
  native crop SwipeGallery/CropFrameMode.swift SwipeGallery/CropSession.swift SwipeGallery/ReviewStageGesture.swift scripts/check-crop-session.swift
  native guide SwipeGallery/CropFrameMode.swift SwipeGallery/CropSession.swift SwipeGallery/ReviewStageGesture.swift scripts/check-review-crop-guide.swift
  native copy SwipeGallery/ReviewMediaCopyJob.swift scripts/check-review-copy-failure.swift
  native rotate SwipeGallery/ReviewMediaCopyJob.swift scripts/check-review-quick-rotate.swift
  native zoom SwipeGallery/ReviewStageGesture.swift scripts/check-review-zoom.swift
  native experience SwipeGallery/ReviewExperience.swift SwipeGallery/ReviewLedger.swift SwipeGallery/ReviewSwipePolicy.swift scripts/check-review-experience.swift
  native drag SwipeGallery/GalleryDragSelection.swift scripts/check-gallery-drag-selection.swift
  native seek SwipeGallery/ReviewSwipePolicy.swift SwipeGallery/ReviewExperience.swift scripts/check-review-seek.swift
  native crop-draft SwipeGallery/CropFrameMode.swift SwipeGallery/ReviewMediaTransform.swift scripts/check-video-crop-draft.swift
  if [[ "$suite" == full ]]; then
    native best-shot SwipeGallery/ReviewExperience.swift SwipeGallery/ReviewLedger.swift SwipeGallery/ReviewSwipePolicy.swift scripts/check-best-shot.swift
    native swipe SwipeGallery/ReviewSwipePolicy.swift scripts/check-review-swipe.swift
    render_sources=(SwipeGallery/CropFrameMode.swift SwipeGallery/ReviewMediaTransform.swift SwipeGallery/ReviewMediaRenderer.swift SwipeGallery/ReviewMediaCopyJob.swift)
    mkdir "$scratch/video-fixture" "$scratch/short-results" "$scratch/long-results"
    bash scripts/make-disposable-video-fixtures.sh "$scratch/video-fixture"
    xcrun --sdk macosx swiftc "${render_sources[@]}" scripts/check-review-media-transform.swift -o "$scratch/native/transform"
    "$scratch/native/transform" "$scratch/video-fixture/short.mov" "$scratch/transform-copy.mov" \
      "$scratch/fixture/SwipeQA-000.jpg" "$scratch/transform-copy.jpg" 1
    xcrun --sdk macosx swiftc "${render_sources[@]}" scripts/check-review-video-export.swift -o "$scratch/native/video-export"
    "$scratch/native/video-export" "$scratch/video-fixture/short.mov" "$scratch/short-results"
    xcrun --sdk macosx swiftc "${render_sources[@]}" scripts/check-review-4k-passthrough.swift -o "$scratch/native/video-4k"
    "$scratch/native/video-4k" "$scratch/video-fixture/h264.mov" "$scratch/video-fixture/h264-timecode.mov" "$scratch/video-fixture/hevc.mov" "$scratch/long-results"
  fi
} | tee "$output/native.log"

new_simulator() {
  local phase="$1" candidate
  [[ -z "$uuid" ]] || { echo "Prior simulator still owned" >&2; return 65; }
  candidate="$(xcrun simctl create "SwipeGallery QA ${branch_sha:0:8} $$ $phase" "$type" "$runtime")"
  [[ "$candidate" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]] || return 65
  uuid="$candidate"
  [[ "$uuid" =~ ^[[:xdigit:]]{8}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{4}-[[:xdigit:]]{12}$ ]] || return 65
  printf 'simulator-%s=%s\n' "$phase" "$uuid" >> "$output/receipt.txt"
  xcrun simctl boot "$uuid"
  xcrun simctl bootstatus "$uuid" -b
  destination="platform=iOS Simulator,id=$uuid"
}
new_simulator primary
xcrun simctl addmedia "$uuid" "$scratch/fixture/"*.jpg "$scratch/fixture/SwipeQA-Video.mov"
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
expect_ui_count() {
  local name="$1" expected="$2"
  xcrun xcresulttool get test-results summary --path "$output/$name.xcresult" > "$output/$name-summary.json"
  python3 - "$output/$name-summary.json" "$expected" <<'PYQA'
import json
import sys
with open(sys.argv[1]) as file:
    summary = json.load(file)
if (summary.get("passedTests"), summary.get("failedTests"), summary.get("skippedTests")) != (int(sys.argv[2]), 0, 0):
    raise SystemExit("Required fixture tests did not all execute and pass; inspect the xcresult.")
PYQA
}
expect_ui_count SwipeGallery 7
if [[ "$suite" == full ]]; then
  xcodebuild test-without-building -project "$project/SwipeGallery.xcodeproj" -scheme SwipeGallery \
    -configuration Debug -destination "$destination" -derivedDataPath "$scratch/DerivedData" \
    -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 120 \
    -resultBundlePath "$output/VideoEditRecovery.xcresult" \
    -only-testing:SwipeGalleryUITests/GalleryFlowTests/testVideoCropModeAndTemplateStayIndependent \
    -only-testing:SwipeGalleryUITests/GalleryFlowTests/testTransformCopyReceiptSurvivesRelaunch \
    -only-testing:SwipeGalleryUITests/GalleryFlowTests/testVideoRotationFailureSurvivesAnotherAssetCopy | tee "$output/VideoEditRecovery.log"
  expect_ui_count VideoEditRecovery 3
fi


# Seed only this newly created simulator's app container. Faker IDs do not
# point to Photos files. Verify it really belongs to the owned simulator UUID
# before moving a fixture over its generated app-local reviews.json.
xcrun simctl terminate "$uuid" com.diddian.swipegallery >/dev/null 2>&1 || true
container="$(xcrun simctl get_app_container "$uuid" com.diddian.swipegallery data)"
python3 - "$container" "$uuid" <<'PYQUEUE'
import json
import os
from pathlib import Path
import sys
container = Path(sys.argv[1]).resolve(strict=True)
parts = container.parts
indices = [i for i, part in enumerate(parts) if part.upper() == sys.argv[2].upper()]
if len(indices) != 1 or parts[indices[0]+1:-1] != ("data", "Containers", "Data", "Application"):
    raise SystemExit("Refusing to seed a container not owned by the disposable simulator.")
folder = container / "Library/Application Support/Swipe Gallery"
if not folder.resolve().is_relative_to(container):
    raise SystemExit("Unexpected link outside disposable app container.")
folder.mkdir(parents=True, exist_ok=True)
target = folder / "reviews.json"
staged = folder / ("queue-fixture-" + str(os.getpid()))
with staged.open("x", encoding="utf-8") as file:
    json.dump({"decisions": {"disposable-queue-unavailable": "queued"}, "ratings": {}, "history": []}, file)
staged.replace(target)
PYQUEUE

fixture_test() {
  local name="$1" method="$2"
  xcodebuild test-without-building -project "$project/SwipeGallery.xcodeproj" -scheme SwipeGallery \
    -configuration Debug -destination "$destination" -derivedDataPath "$scratch/DerivedData" \
    -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 120 \
    -resultBundlePath "$output/$name.xcresult" \
    "-only-testing:SwipeGalleryUITests/GalleryFlowTests/$method" | tee "$output/$name.log"
  expect_ui_count "$name" 1
}
xcrun simctl privacy "$uuid" revoke photos com.diddian.swipegallery
fixture_test QueueDenied testQueueCleanupKeepsEntriesWhenPhotosAreDenied
xcrun simctl terminate "$uuid" com.diddian.swipegallery >/dev/null 2>&1 || true
xcrun simctl privacy "$uuid" grant photos com.diddian.swipegallery
fixture_test QueueFullAccess testQueueCleanupFullAccessRequiresConfirmationAndOnlyClearsMetadata

if [[ "$suite" == full ]]; then
  # The real synthetic quick rotation must finish before the interrupted still receipt.
  fixture_test QuickRotate testQuickRotateKeepsReviewDockAndCanvasOnDisposableMedia
fi

# Keep the persistent interrupted-receipt fixture last on this simulator.
fixture_test StillCropReceipt testStillCropReceiptSurvivesRelaunchWithoutPhotosWrite

if [[ "$suite" == full ]]; then
  close_simulator
  # Separate empty, never-authorized library tests the practice path.
  new_simulator sample
  xcrun simctl install "$uuid" "$app"
  xcodebuild test-without-building -project "$project/SwipeGallery.xcodeproj" -scheme SwipeGallery \
    -configuration Debug -destination "$destination" -derivedDataPath "$scratch/DerivedData" \
    -parallel-testing-enabled NO -test-timeouts-enabled YES -default-test-execution-time-allowance 120 \
    -resultBundlePath "$output/SamplePractice.xcresult" \
    -only-testing:SwipeGalleryUITests/GalleryFlowTests/testSampleBurstWorksWithoutGrantingPhotosAndLeavesQueueUnchanged \
    -only-testing:SwipeGalleryUITests/GalleryFlowTests/testPhotoPracticeUsesSwipesAndDoesNotTouchReviewQueue | tee "$output/SamplePractice.log"
  expect_ui_count SamplePractice 2
  close_simulator
  # ReviewAndReturn's completion scenario intentionally uses just two stills.
  new_simulator review
  xcrun simctl addmedia "$uuid" "$scratch/fixture/SwipeQA-000.jpg" "$scratch/fixture/SwipeQA-001.jpg"
  xcrun simctl install "$uuid" "$app"
  xcrun simctl privacy "$uuid" grant photos com.diddian.swipegallery
  fixture_test ReviewAndReturn testReviewAndReturn
fi
qa_passed=1
