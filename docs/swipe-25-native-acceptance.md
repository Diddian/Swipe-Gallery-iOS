# Build 25 simulator acceptance (source-only test harness)
Exact product parent: a2733459f60a1630f99c8eced9851593024d711f. This child does not change Release-runtime behavior, bundle identity, build number, dependencies, GitHub workflow, or Photos permissions. It contains two compile-time DEBUG + simulator-only test seams, tests, and a fixture runner. Do not retry hosted Actions from this branch.

From a clean checkout of this QA child, after selecting an installed Xcode 26.3 with the iOS 26.2 simulator runtime:

```bash
bash scripts/run-disposable-simulator-qa.sh "$HOME/Desktop/Swipe-25-QA-new"
```

The runner refuses pre-existing output or a dirty checkout. It generates 72 unique, date-stamped checker JPEGs and one deterministic four-second, 320×180 H.264 silent movie from scratch; no real media, credentials, signing service, network or iPhone is used. It creates a new simulator by device type and runtime, never accepts a UDID, runs tests only against its generated UUID, and shuts down and deletes precisely that UUID on both pass and failure. Select another installed simulator device type/runtime with `SWIPE_SIM_DEVICE_TYPE` and `SWIPE_SIM_RUNTIME`. No app install on an existing simulator or actual phone. Disposable images and products are removed, while the result directory retains xcode logs, the exact source SHA and runtime receipt, XCTest result and synthetic screenshots only. Xcode's supported `TEST_RUNNER_` export is used for the fixture-only runner flag.

## Acceptance matrix

| Product slice | Deterministic evidence to collect on Mac | Remaining actual-device check |
| --- | --- | --- |
| #19, explicit rotation retry | Host quick-rotate and copy-failure tests: exact claim, explicitly tapped, no second handoff to Photos | Reproduce an actual capture/export error with disposable media; Retry only before import |
| #20, Kept review | Host review-experience ledger: last item, stale skip, kept-to-queued | Resume Kept after closing; queue one item and verify it is absent from Kept without moving others |
| #21, Select thumb-angle scroll | 72 date-distinct photos; seeded UI flicks on selected and unselected cells, then a 1.12:1 thumb-angle; no extra selections, continued scrolling | Real drag, diagonal scroll and auto-scroll gestures |
| #22, storage | Host executable nested storage error cases plus exact portable no-fallback wiring | Fault injection only; do not fill personal device. Own 4K HDR/HEVC, original intact |
| #23, Stop copy | Simulator DEBUG holds before import until Stop; checks 44pt hit target, stopped receipt, original visual orientation and no retry/saved receipt | Real long export/crop, including reopening app and post-Photos no Stop |
| #24, stable transport | DEBUG UI holds the actual local thumbnail until explicit test release; compares same canvas x/y/width/height before/after, then checks native slider order and captures synthetic images | Cold real videos, low battery, HDR, Reduced Motion, tap/drag coexistence |
| #25, original chronology | Host cursor fixture, seeded navigation, Home→foreground, compares exact prior/current displayed file/date identity, then verifies Left/Right return | Browse beyond first page and repeat after actual library update, undo and keep/filter |
| Existing app-wide gates | Eight wired host fixtures + all portable contracts; scripts require every explicitly selected UI case to pass with zero skipped | Test crop/pinch, scroll, Best Shot, undo, kept flow and queue confirmation on intended device |

Build 26 extends the same Stop UI test to assert the square crop and its 90° turn remain editable after cancelling an in-progress copy; its native host suite adds a ninth executable for exact crop draft outcomes. See the #26 checkpoint. Build 27 additionally requires native touch rectangle coverage and the complete direct Photo Crop orientation/Freeform/Rotate/Save flow (six UI cases total).

Optional long-video validation is deliberately separate from this bounded harness. If already available, pass three disposable 155-second 3840×2160 clips (rotated H.264/AAC, same with real linked timecode, rotated HEVC/AAC) to the existing `scripts/check-review-4k-passthrough.swift` fixture using local Mac Swift with `ReviewMediaRenderer.swift`, `ReviewMediaTransform.swift`, `CropFrameMode.swift`, and `ReviewMediaCopyJob.swift`. The fixture verifies passthrough/decoded dimensions, audio and timecode across four variants and unchanged sources. Record the timings per variant rather than extrapolating from a short silent simulator movie or claiming an app-wide speed gain. No real-device or native fixture result is claimed by this commit.
