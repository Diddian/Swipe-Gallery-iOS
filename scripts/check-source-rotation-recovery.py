"""Portable actual-path contracts for source-owned rotation failures."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
a = (root / "SwipeGallery/SwipeGalleryApp.swift").read_text()
j = (root / "SwipeGallery/ReviewMediaCopyJob.swift").read_text()
ledger = j.partition("struct ReviewQuickRotation<Snapshot>")[2].partition("#if canImport(UIKit)")[0]
complete = ledger.partition("mutating func complete(")[2]
tap = ledger.partition("mutating func tap(")[2].partition("func canRetry(")[0]
dismiss = ledger.partition("mutating func dismissFailure(")[2].partition("mutating func resolveUncertain(")[0]
resolve = ledger.partition("mutating func resolveUncertain(")[2].partition("mutating func reconcileReceipt(")[0]
finish = a.partition("finished: { saved in")[2].partition("if !started")[0]
show = a.partition("private var visibleRotationFailure:")[2].partition("private func retryQuickRotation(")[0]
checks = {
    "one source ledger owns receipt, no global reset slot": "var failure: Failure?" in ledger and "failedQuickRotation" not in a,
    "only actual completion flags create a receipt": "mediaCopyJob.preImportRetryAllowed || mediaCopyJob.didSubmitToPhotos" in finish and "retryable: mediaCopyJob.preImportRetryAllowed" in finish,
    "only exact claimed intent can settle": "entry.inFlight?.id == intent.claim" in complete and "failure.intent.matches(intent)" in complete,
    "retryable stale failure never overrides a newer rotation": "entry.deadline == nil && entry.turns == intent.turns" in complete and "entry.order == intent.claim" in complete,
    "uncertain handoff blocks same-source automatic followups": "!failure.retryable" in complete and "entry.deadline = nil" in complete and "guard entry.failure?.retryable != false else { return }" in tap,
    "uncertain receipt is not pruned from recent preview cache": "$0.value.failure == nil" in tap,
    "ordinary dismissal cannot unblock uncertain handoff": "entry.failure?.retryable == true" in dismiss,
    "checking Photos only clears its guard, without scheduling a copy": "entry.failure = nil" in resolve and "deadline" not in resolve and "entry.lastSavedTurns = intent.turns" in resolve,
    "receipt shown against source fingerprint, not most recent global job": "quickRotation.failure(for: asset.fingerprint)" in show and "failure.intent.snapshot.fingerprint == asset.fingerprint" in show,
    "native 44pt inline recovery without popups": 'title: "Copy found", identifier: "media-rotation-copy-found"' in a and 'title: "No copy found", identifier: "media-rotation-no-copy-found"' in a and 'title: "Retry rotation", identifier: "media-rotation-retry"' in a and "GallerySlidingActions(items: rotationFailureActions(failure)" in a and 'resolveRotationReceipt(failure, copyFound: true)' in a and 'resolveRotationReceipt(failure, copyFound: false)' in a,
    "other pending assets use previous single worker": "scheduleQuickRotation()" in finish and "let original = intent.snapshot" in a,
    "unchanged no duplicate PHPhotoKit import guard": "var allowsExplicitRetry: Bool { self != .addingToPhotos }" in j and "sourceUnavailable" in finish,
}
for name, pass_ in checks.items():
    print(("PASS " if pass_ else "FAIL ") + name)
print(f"{sum(checks.values())}/{len(checks)} source-scoped rotation recovery contracts")
sys.exit(not all(checks.values()))
