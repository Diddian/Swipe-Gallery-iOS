# Swipe Gallery 38 — Transactional rectangular selection (candidate)

INTEGRATE, source-gate only until native simulator/device. Baseline #37 ecd97e7b: the gesture directly mutates the committed selection on every delta; cancellation deletes additions, and some interruption exits (new fetch, resizing or detachment) merely discard the recognizer rectangle, leaving uncommitted IDs behind. Deferred rollback against a mutable selection is also unsafe because subsequent taps or bulk actions can independently change the selection. Preserve horizontal-first/vertical-scroll intent, selection badges, count, accessibility actions and existing bulk-action confirmation semantics. No Photos mutation from a selection gesture.

Predeclared gates (equal weight):
1. Begin / expand / shrink shows preview; committed IDs remain unchanged until normal lift (mandatory).
2. Cancellation restores only by discarding preview; no old index mapping; previously selected IDs unchanged (mandatory).
3. Asynchronous cancellation of drag A cannot affect new drag B or later tap/bulk state (mandatory).
4. Width/source/count/disabled/detach invalidations stop edge scrolling and discard preview; no stale commit (mandatory).
5. Bulk decisions, crop and ratings unavailable while provisional; handlers recheck safety (mandatory).
6. Existing rectangle geometry/partial rows and horizontal vs vertical intent regressions remain intact (mandatory).
7. Tap, long-press, accessibility selection, layout/navigation and source reconciliation remain coherent (mandatory).
8. Added XCTest disposable fixture verifies changed journey through actual Gallery UI (native run blocked until Mac runner; source only here).

## Verification and release status

- Base file Git blob SHAs checked against #37 tree `d37601f174b4f3966497857eba44e248f0b4c6f9`. QA PR #10 only changes the disposable harness and is not included or overwritten.
- Same source acceptance script: `python3 scripts/check-gallery-preview-transaction.py <baseline-directory>`: **1/12** at #37; candidate **12/12**. Existing geometry-wiring contracts **11/11**, scroll-intent policy **13/13**, exact selection-access and passive-pruning contracts **14/14** after preserving original commit ordering. All 33 remaining portable Python scripts passed (excluding the pre-existing mocked simulator orchestrator; QA PR #10 handles that independently).
- Swift regression source extends the existing exhaustive grid checks with actual `GallerySelectionPreview` reducer cancellation, invalidation, late callbacks, committing and stable-ID mapping cases. The native disposable Gallery drag test now cancels and re-enters Select, taps a tile independently, and compares unchanged queue count on returning to review. These Swift/XCTest checks require execution on the Mac; the cloud has no installed Swift/Xcode, and the staged Swift archive was incomplete.
- Untangle: native pan owns geometry and edge clock; PhotoGrid translates only changed indices to IDs; root owns the committed set and separately disposable preview; bulk actions consume only committed IDs and retain existing store access checks. Removed obsolete rectangle cancellation helper; no duplicate mutation pipeline, no new Photos writes, no second ledger. Deferred cancellation identifies a token, not old photo indices; source remapping and later user taps cannot be rolled back. No performance multiplier measured; avoids an explicit inverse-delta walk when cancelling. Rendering and actual physical thumb behavior still need native evidence.
- **TEST-ONLY source candidate, not integrated/native acceptance.** Do not install or represent it as a new verified IPA until the native reducer, simulator and device gates pass.
- Manual disposable test: enter Gallery > Select; tap one photo, cross into another row using a lateral first movement, shrink the rectangle and lift. Check selected count is the preselection plus final rectangle. Repeat, interrupt mid-drag (rotate/app deactivate), resume and tap another photo; only previously committed and the later tap may remain. Rapid vertical and near-diagonal flicks should scroll without picking new photos. Confirm queue count unchanged; Cancel/reenter Select starts empty. No deletion call or real Photos data required.
