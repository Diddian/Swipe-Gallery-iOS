"""Portable integration gate; native Swift cursor fixture executes separately."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
args = sys.argv[1:]
store = (Path(args[0]) if args else root / "SwipeGallery/GalleryStore.swift").read_text()
model = (Path(args[1]) if args else root / "SwipeGallery/ReviewExperience.swift").read_text()
refresh = store.partition("private func refresh(")[2].partition("private func find(")[0]
browse = store.partition("func browseReview(")[2].partition("func libraryNeighbor")[0]
decide = store.partition("private func removeFromReview(")[2].partition("var canUndoBestShotGroup")[0]
undo = store.partition("func undo(")[2].partition("func rate(")[0]
cursor = model.partition("struct ReviewLibraryWindow")[2].partition("enum ReviewBrowseDirection")[0]
checks = [
    ("refresh looks up current's true index in the new PhotoKit ordering",
     "result.index(of: focus)" in refresh and "ReviewLibraryWindow(anchor: focusIndex ?? 0, count: result.count)" in refresh),
    ("displayed current is retained without promotion", "current = focus ?? deck.first" in refresh and "deck.append(existing)" not in refresh),
    ("independent earlier/later boundaries are disjoint at the anchor",
     "nextEarlier = start - 1" in cursor and "nextLater = start" in cursor and "nextEarlier -= 1" in cursor and "nextLater += 1" in cursor),
    ("no eager whole-library backward scan", "prependEarlier(minimum: 6, scanLimit: 24)" in refresh),
    ("browse can cross either loaded boundary without losing current",
     "prependEarlier(minimum: 1)" in browse and "refill(minimum: deck.count + 1)" in browse and "from: position, count: deck.count" in browse),
    ("both window directions retain display order",
     ".next)" in refresh and ".previous)" in refresh and "deck.insert(contentsOf: accepted.reversed(), at: 0)" in refresh),
    ("decision advances from its actual position rather than jumping to first",
     "let following" in decide and "current = deck[following]" in decide and "refill(minimum: max(24" in decide),
    ("undo focuses restored item using the same refreshed chronology",
     "refresh(preferredID: first.localIdentifier)" in undo and "deck.insert(contentsOf:" not in undo),
    ("Photos access remains enforced", "guard canRead else { library = nil; deck = []; reviewDeckIDs.removeAll(); current = nil; reviewRemaining = nil; reviewDecidedIndices = []; return }" in refresh),
    ("already reviewed and duplicate media are not inserted",
     refresh.count("ledger.decisions[asset.localIdentifier] == nil") == 2 and refresh.count("included.insert(asset.localIdentifier).inserted") == 2),
    ("keep the original PhotoKit date order and include bursts",
     'NSSortDescriptor(key: "creationDate", ascending: false)' in refresh and "options.includeAllBurstAssets = true" in refresh),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} queue continuity contracts")
sys.exit(not all(x[1] for x in checks))
