# Swipe Gallery 48 — review-wide interaction coherence

Baseline: build 47, exact production ancestor `92b3081b867424d47c32a01b9f2b63e958d94227`. The owner physically tested build 47 and found differing Review/Gallery glass behavior, inconsistent Gallery toolbar placement, wrong crop color semantics, and an initially oversized raw metadata view. Repeated comparison, review, queued-deletion and native Photos safety contracts remain in scope.

## Acceptance, not just style

- One group gesture/presentation model for momentary grouped controls; preserve stable IDs and exact authorization context, preview only during hold/drag, valid release commits once, offbar/disabled/stale context cancels. Review, Gallery, kept review, selection, crop, transform, best shot, comparison and grouped receipt/toolbar actions use it. Persistent route navigation retains its selected-state lens and the same motion geometry. Native sliders, independent single actions and OS confirmation retain their appropriate interaction semantics.
- Gallery header shares Review's action grouping/size, uses Blend in place of its info slot, and keeps Select separate. Review retains Information. Crop Cancel red and locked aspect ratio yellow, with non-color labels and unchanged editing behavior.
- Metadata opens as a compact bottom overlay (at most 38% of stage; capped at 178pt); it does not resize the stage. Swipe up or More expands to a scrollable panel, Less collapses, close restores the same stage. Basic identity uses local Photos metadata; embedded originals load only when expanded, cancel on collapse/asset changes, never request network access. Human labels, exact copyable values, known duplicate aliases reduced; omit raw region/mask/decoder fields. Copy all is enabled only after local metadata receipt resolves.

## Verification

The revised metadata source gate passed 18/18 versus 14/18 on the baseline. Actual Mac Xcode host Swift passed 27/27 parser/presentation cases with exact known JPEG/TIFF metadata alias values; all seven synthetic image inputs were byte-identical. Exact native device compile, actual simulator action/metadata UI, reduced motion and physical acceptance are independent gates and must not be inferred from these source/parser results. Existing selected 11 simulator cases remain mandatory, plus the 12th shared-action case and bounded exact action receipt checks. Native generation uses only disposable synthetic media; no live Photos, metadata or clipboard values are logged.

Exact shared geometry source SHA256 `e29afe9ea7db4db0d2fa746390991630971787121ee8e3783a84f9c386dc69c7`: Mac Xcode 26.3 / Swift 6.2.4 actually compiled and executed 12/12 momentary action release checks plus inherited 453/453 navigation geometry checks. Disabled starts/targets, off-bar release, stale identity/layout/action reorder and cancellation rejected. Actual SwiftUI gesture/AX tests remain separate.
