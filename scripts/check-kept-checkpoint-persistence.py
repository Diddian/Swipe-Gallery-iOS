"""Portable integration gate for a local resume checkpoint, not a simulator result."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
paths = ["ReviewLedger", "GalleryStore", "SwipeGalleryApp"]
ledger, store, app = [
    (Path(sys.argv[i + 1]) if len(sys.argv) > 1 else root / f"SwipeGallery/{name}.swift").read_text()
    for i, name in enumerate(paths)
]
checkpoint = store.partition("func checkpointKeptReview(")[2].partition("func pendingAssets(")[0]
lifecycle = app.partition(".onChange(of: scenePhase)")[2].partition(".onChange(of: displayedAsset")[0]
kept = app.partition("private func openKeptReview(")[2].partition("private func browse(")[0]
browse = app.partition("private func browse(")[2].partition("private func activateGridItem")[0]
checks = [
    ("optional cursor lives in existing protected local review file", "private(set) var keptReviewResumeID: String?" in ledger and 'appendingPathComponent("reviews.json")' in store and ".completeFileProtectionUntilFirstUserAuthentication" in store),
    ("only an actual kept identity can be checkpointed", "decisions[$0] == .kept" in ledger.partition("mutating func setKeptReviewResumeID")[2] and "ledger.decisions[id] == .kept" in checkpoint),
    ("no duplicate write and latest ledger read after active decision work", "guard !working, let request" in checkpoint and "var update = ledger" in checkpoint and "guard update.setKeptReviewResumeID(valid)" in checkpoint),
    ("checkpoint deferral uses the post-transaction latest ledger", "if !working { flushKeptReviewCheckpoint() }" in store and "pendingKeptCheckpoint = .write(id)" in checkpoint),
    ("candidate restores only with Photos access and identity match", "guard canRead, let id = ledger.keptReviewResumeID" in checkpoint and "assets(for: [id]).first != nil" in checkpoint),
    ("opening the app hydrates persisted checkpoint and current read path", "keptResumeID = store.validSavedKeptReviewID()" in app and "store.open()" in app),
    ("background checkpoint runs only inside an active kept session", "phase == .background && route == .kept" in lifecycle and "checkpointCurrentKeptReview()" in lifecycle),
    ("both explicit exit and hold-to-Gallery checkpoint", "private func closeKeptReview() {\n        checkpointCurrentKeptReview()" in kept and "if route == .kept { checkpointCurrentKeptReview() }" in kept.partition("private func openGrid(from")[2]),
    ("completed pass clears the checkpoint; failed initial open only clears transient wording",
     "let currentID = keptPass?.current?.localIdentifier" in kept and "saveKeptReviewCheckpoint(keptResumeID)" in kept
     and "store.checkpointKeptReview(id)" in kept and "keptResumeID = nil" in kept.partition("private func advanceKeptReview")[0]
     and "saveKeptReviewCheckpoint(nil)" not in kept.partition("private func advanceKeptReview")[0]),
    ("bookmark writes fail closed against newer or divergent on-disk review content",
     "ledger.matchesReviewContent(onDisk)" in checkpoint and "Data(contentsOf: archive)" in checkpoint
     and checkpoint.index("ledger.matchesReviewContent(onDisk)") < checkpoint.index("save(update, to: archive")
     and "decisions == other.decisions && ratings == other.ratings && history == other.history" in ledger),
    ("ordinary browse has no local persistence write", "checkpointKeptReview" not in browse and "checkpointCurrentKeptReview" not in browse and "store.decide(" not in browse),
    ("updates outside kept session do not add a separate checkpoint write", "if route == .kept { saveKeptReviewCheckpoint(nil) }" in app.partition("private func reconcileLibrary")[2] and "case .deleted, .unavailable, .returned" in ledger),
    ("checkpoint updates do not append or rewind decisions/history", "record(" not in checkpoint and "history" not in ledger.partition("mutating func setKeptReviewResumeID")[2].partition("mutating func record(")[0] and "afterDeletion: true" in store),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} protected kept-checkpoint contracts")
sys.exit(not all(x[1] for x in checks))
