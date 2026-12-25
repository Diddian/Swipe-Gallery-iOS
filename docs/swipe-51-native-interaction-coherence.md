# Swipe Gallery 51 — native interaction coherence test

Base: public build 49 (3035253fe7caf7ccb7e608dadb674e60f18f5f62), with the exact source overlay of local build 50. Build 50 remains a separate unsigned local test; build 51 is not accepted until the strict native workflow passes.

## Native evidence and corrective scope

Native GitHub run 51775672350, job 160063114333, build 49: eight of fourteen selected tests passed; six failed. No failure is treated as an expected failure, ignored or skipped.

- Crop and Rotate both inherited the tool-rail container's accessibility identifier on a genuine native screen. Explicit child containment preserves the actual 44-point Crop target, and the original Back/edit safety assertions remain.
- The oldest fixture was physically above the bottom dock, but LazyVGrid does not present the entire collection as AX ordinals. Target the unique Jan 1, 2020 fixture date, require viewport and dock clearance, open it and verify SwipeQA-000.jpg; return to its anchored gallery row with the queue unchanged.
- The native rating Slider inherited its ancestor identifier. Preserve child semantics with explicit containment; no visual or rating behavior is changed.
- Metadata and comparison settings native toggles now tap the physical trailing switch in wide SwiftUI rows and await the expected actual state. Metadata independent field states survive reopening and Reset, rather than counting a label tap as success.
- Comparison timing controls require the full control inside the actual scroll viewport, then require each visible slider to change, preserving all prior actual media/export/return conditions.

The workflow retains fourteen exact native selectors, four successful invocation exits, zero failures/skips, native comparison scrub, review hold/pinch, navigation/action drag and exact synthetic clipboard receipts. Release is blocked on any failure. The version and release tag are 51; previous artifacts remain unchanged.

## Visual consistency

Review actions now use the same capsule shell, material, 3-point padding, 50-point labeled item size and momentary lens as navigation; compact top Select shares the neighboring 44-point action capsule. Icons and labels have corresponding shared weight, and the four review commands preserve their actual routes and deletion confirmation. Native screenshots/device acceptance remain required.
