# Disposable native crop receipt acceptance

QA-only child of Swipe Gallery build 36. It does not bump the build or ship new behavior. The only application edit introduces two compile-time DEBUG simulator faults, each requiring the runner's disposable Photos environment flag. The Release form of GalleryStore and all other application source are byte-identical to build 36 after stripping those test-only blocks.

The runner adds one required, non-skippable XCTest, after all existing success and denial fixtures. It uses only one of the generated disposable pictures:

1. Reject before the atomic reservation; assert the same rotated preview remains, the failure says nothing was sent, and explicit Save remains possible without a popup.
2. Interrupt after the real protected reservation, before PhotoKit; assert the exact preview remains, Save is absent, and Check again is present. This models an interrupted process with an unresolved marker; it does not simulate or claim a Photos submission.
3. Relaunch without any fault flag. Reopen the same synthetic photo, check again, assert the old source is still blocked, and explicitly Cancel. The identity and count of Crop history entries remain unchanged.

The inherited fixture still tests a successfully committed crop to synthetic Photos. The new one never writes PhotoKit. The runner must report 10 passed, zero failed, zero skipped; the fixture is last because its unresolved reservation is preserved until the newly created simulator is destroyed.

Run from a clean exact checkout on a Mac with a compatible Xcode simulator runtime:

```bash
bash scripts/run-disposable-simulator-qa.sh "$HOME/Desktop/Swipe-36-receipts-QA-new"
```

Record the exact Git SHA, output receipt and `StillCropReceipt.xcresult`. The cloud gate checks source/runner wiring and mocks; it does not run Xcode, app binary, actual photos, or device. A genuine post-dispatch ambiguous PhotoKit callback plus device recovery remains separate acceptance work.
