"""Portable integration gate; native Swift ledger and device UI run separately."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
read = lambda file, default: (Path(file) if file else root / default).read_text()
args = sys.argv[1:]
copy = read(args[0] if args else None, "SwipeGallery/ReviewMediaCopyJob.swift")
app = read(args[1] if args else None, "SwipeGallery/SwipeGalleryApp.swift")
stop = copy.partition("func stopBeforeImport")[2].partition("func dismissStatus")[0]
ledger = copy.partition("mutating func cancel(_ intent:")[2].partition("mutating func complete(")[0]
receipt = app.partition("case .stopped:")[2].partition("case .failed")[0]
checks = [
    ("only rendering may accept Stop", "guard status == .rendering, let task else { return }" in stop),
    ("stop synchronously takes control before canceling", "status = .stopping" in stop and "task.cancel()" in stop and stop.index("status = .stopping") < stop.index("task.cancel()")),
    ("stop remains separately classified from expiry", "if status == .stopping && phase.allowsExplicitRetry" in copy and "copy.user.stopped" in copy and "copy.background.expired before-import" in copy),
    ("stop confirmation awaits cleanup and precedes callback", "if status == .stopping {\n                    status = .stopped" in copy and "endLease()\n                task = nil\n                if status == .stopping" in copy and copy.index("status = .stopped") < copy.index("finished(saved)")),
    ("final cancellation gate before the Photos store preflight", "try Task.checkCancellation()\n                phase = .checkingBeforePhotos" in copy and "try await save(asset, url, selection) {" in copy),
    ("suppresses retry for explicitly stopped work", "preImportRetryAllowed = false" in stop and "entry.order = order" in ledger),
    ("scope is one exact active fingerprint and claim", "entries[intent.fingerprint]" in ledger and "entry.inFlight?.id == intent.claim" in ledger),
    ("stop resets unsaved angles to confirmed state", "entry.turns = entry.lastSavedTurns" in ledger and "entry.deadline = nil" in ledger and "entry.inFlight = nil" in ledger),
    ("progress UI exposes only one 44px safe Stop action", 'Button(action: mediaCopyJob.stopBeforeImport)' in app and 'Text("Stop copy").frame(minWidth: 44, minHeight: 44).contentShape(Rectangle())' in app and ".allowsHitTesting(canStop)" in app),
    ("overlay stays nonblocking while adding to Photos", "let canStop = mediaCopyJob.status == .rendering" in app and "Adding copy to Photos…" in app),
    ("stop gives a separate, transient completion receipt", "Copy stopped" in receipt and ".task" in app.partition("private func copyReceipt")[2].partition("private var observedGallery")[0]),
    ("coordinator settles the stopped asset and continues the rest", "quickRotation.cancel(intent)" in app and "entry.failure = nil" in ledger and "scheduleQuickRotation()" in app),
    ("copy failure still preserves original and blocks duplicate PhotoKit retry", "Your original is unchanged." in copy and "var allowsExplicitRetry: Bool { self != .addingToPhotos }" in copy),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} copy-stop integration contracts")
sys.exit(not all(x[1] for x in checks))
