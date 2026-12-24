#!/usr/bin/env python3
"""Verify two contained test faults, real relaunch, and no skipped-test release receipt."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv) > 1 else Path(__file__).resolve().parents[1]
store = (root / "SwipeGallery/GalleryStore.swift").read_text()
ui = (root / "SwipeGalleryUITests/GalleryFlowTests.swift").read_text()
runner = (root / "scripts/run-disposable-simulator-qa.sh").read_text()
mock = (root / "scripts/check-disposable-simulator-harness.py").read_text()
method = "testStillCropReceiptSurvivesRelaunchWithoutPhotosWrite"
case = ui.partition(f"func {method}()")[2].partition("private func openSyntheticStillAndCrop")[0]
crop = store.partition("func saveCrop(")[2].partition("func verifyTransformSource(")[0]
before, _, photos = crop.partition("try await PHPhotoLibrary.shared().performChanges")
first = before.partition("preflight-rejected")[2].partition("#endif")[0]
second = before.partition("interrupt-before-dispatch")[2].partition("#endif")[0]
checks = {
    "runner creates only disposable simulators, not an actual or existing device": "simctl create" in runner and 'simctl delete "$uuid"' in runner and "Never pass a phone" in runner,
    "both test faults compile only inside debug simulator": before.count("#if DEBUG && targetEnvironment(simulator)") == 2,
    "both faults require explicit disposable Photos flag": before.count('fixture["SWIPE_GALLERY_TEST_DISPOSABLE_PHOTOS"] == "1"') == 2,
    "both faults can only divert before any PhotoKit write": bool(photos) and "throw CocoaError(.fileWriteUnknown)" in first and "return false" in second,
    "one fault precedes and one follows the real durable reservation without dispatch":
        "preflight-rejected" in before.partition("try persistPhotoCropReceipts(pending)")[0] and
        "interrupt-before-dispatch" in before.partition("try persistPhotoCropReceipts(pending)")[2],
    "fixture exercises actual user-visible preflight retry without popup":
        'let refused = app.staticTexts["photo-crop-preflight-feedback"]' in case and "save.isEnabled" in case and "!app.alerts" not in case and "XCTAssertFalse(app.alerts.firstMatch.exists)" in case,
    "real relaunch has no injection and is blocked on same media":
        "interrupted.terminate()" in case and "relaunched.launch()" in case and "relaunched.launchEnvironment" not in case and
        "try openSyntheticStillAndCrop(in: relaunched), identity" in case and 'XCTAssertFalse(relaunched.buttons["save-crop"].exists)' in case,
    "relaunch exercises read-only Check again and exact no-history result":
        "checkAgain.tap()" in case and 'XCTAssertFalse(relaunched.buttons["reload-crop-source"].exists' in case and
        "countCropHistory(in: relaunched), initialHistory" in case,
    "only newly generated simulator fixture media is involved":
        "try requireDisposablePhotosFixture()" in case and "openSyntheticStillAndCrop" in case and 'targetEnvironment(simulator)' in ui,
    "new named fixture is required last and cannot be skipped for pass":
        f"fixture_test StillCropReceipt {method}" in runner and
        "ui_count=10" in runner and "fixture-ui=%s passed, 0 failed, 0 skipped" in runner and
        "close_simulator" in runner.partition(f"fixture_test StillCropReceipt {method}")[2].partition("new_simulator sample")[0] and
        'expect_ui_count "$name" 1' in runner and
        "MOCK_CROP_RECEIPT_SKIP" in mock and 'self.assertNotIn("fixture-ui=", receipt)' in mock,
}
for name,x in checks.items(): print(("PASS " if x else "FAIL ") + name)
print(f"{sum(bool(x) for x in checks.values())}/{len(checks)} native crop receipt fixture wiring checks")
sys.exit(not all(checks.values()))
