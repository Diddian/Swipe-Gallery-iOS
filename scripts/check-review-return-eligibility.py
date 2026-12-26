"""Portable integration gate for Return, history and the separate Photos recovery path."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
paths = ["ReviewLedger", "GalleryStore", "SwipeGalleryApp"]
ledger, store, view = [
    (Path(sys.argv[i + 1]) if len(sys.argv) > 1 else root / f"SwipeGallery/{name}.swift").read_text()
    for i, name in enumerate(paths)
]
target = ledger.partition("var undoTarget")[2].partition("func intactBestShotUndoIDs")[0]
undo = store.partition("func undo()")[2].partition("func rate(")[0]
completion = view.partition('accessibilityIdentifier("review-kept")')[2].partition('accessibilityIdentifier("completion-actions")')[0]
dock = view.partition("private func reviewItems(for")[2].partition("private func cropItems")[0]
checks = [
    ("only live Keep and queued decisions are return targets", "entry.action.isReturnableDecision && decisions[entry.assetID] == entry.action" in target and "entry.action == .deleted" not in target),
    ("decision classification excludes deletion and other non-return events", "var isReturnableDecision: Bool { self == .kept || self == .queued }" in ledger),
    ("single store availability excludes access/working invalid states", "var canReturnLastDecision: Bool { canRead && !working && ledger.undoTarget != nil }" in store),
    ("completion does not offer a dead Return button", "if store.canReturnLastDecision" in completion and 'accessibilityIdentifier("return-last-review")' in completion),
    ("normal Review dock shares exact durable Return policy; kept pass uses previous position", "store.canReturnLastDecision" in dock and "enabled: canUndo" in dock and 'title: "Return", identifier: "undo"' in dock and 'keptPass?.canBrowse(.previous)' in dock and 'if route == .kept' in dock and '_ = browse(.previous, from: asset)' in dock and 'else if let restored = store.undo()' in dock),
    ("durable Return refresh anchors the exact returned ID", 'refresh(preferredID: first.localIdentifier)' in undo and 'let preserve = preferredID ?? current?.localIdentifier' in store and 'current = focus ?? deck.first' in store),
    ("store does not need a contradictory deleted-target error path", "guard let target = ledger.undoTarget else" in undo and "target.action != .deleted" not in undo and "message = ReviewReturnFeedback.nothingToReturn" in undo),
    ("history keeps the explicit Recently Deleted label", 'case .deleted: "Moved to Recently Deleted"' in ledger and "Text(entry.action.label)" in view),
    ("return only records original confirmed local identities and preserves group", "ledger.intactBestShotUndoIDs(for: target)" in undo and "restored.count == ids.count" in undo and "save(update, to: archive)" in undo and "record(.returned" in undo),
    ("actual delete still has separate exact confirmation and Photos write", "QueueDeletionIntent.matches(expectedIDs, current: requestIDs)" in store and "PHAssetChangeRequest.deleteAssets" in store and "deleteAssets" not in undo),
    ("no persisted history format is added for this selection policy", "struct ReviewLedger: Codable" in ledger and "private(set) var history: [Entry]" in ledger and "var undoTarget" in ledger),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} Return last review contracts")
sys.exit(not all(x[1] for x in checks))
