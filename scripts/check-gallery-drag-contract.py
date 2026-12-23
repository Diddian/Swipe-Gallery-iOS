"""Integration contracts for drag selection without changing decisions or tap behavior."""
import subprocess
import sys
from pathlib import Path
root = Path(__file__).resolve().parents[1]
def read(path):
    if len(sys.argv) > 1:
        result = subprocess.run(["git", "show", f"{sys.argv[1]}:{path}"], cwd=root, text=True, capture_output=True)
        return result.stdout
    return (root / path).read_text()
grid = read("SwipeGallery/PhotoGrid.swift")
app = read("SwipeGallery/SwipeGalleryApp.swift")
gesture = read("SwipeGallery/GalleryDragSelection.swift")
build = read("SwipeGallery.xcodeproj/project.pbxproj")
entries = {
    "one pan for the ScrollView, not per thumbnail": "target.addGestureRecognizer(self.pan)" in gesture
        and "GallerySelectionPan(sourceID:" in grid and "LibraryAssets(items: library)" in grid,
    "only Select mode can add tiles": "enabled: selection != nil" in grid
        and "guard route == .grid, !store.working, let current = selection" in app,
    "vertical scrolling wins without lateral intent": "target.panGestureRecognizer.require(toFail: self.pan)" in gesture
        and "abs(direction.x) >= abs(direction.y) * 0.85" in gesture,
    "fast movement crosses intervening tiles without toggling back": "grid.crossed(from: start, to: point)" in gesture
        and "visited.insert($0).inserted" in gesture and "selection = current.union(ids)" in app,
    "drag only edits transient selection": "store.decide(action, ids: selection.sorted())" in app
        and "save" not in app.partition("private func addDraggedGridItems")[2].partition("private func submitSelection")[0],
    "edge-scroll lifecycle is tied to the pan": "CADisplayLink(" in gesture and "self.edgeClock?.invalidate()" in gesture
        and "self.paintPoint(marker.convert(fixedPoint, from: scroll.window))" in gesture,
    "normal tap and assistive selection remain": "case .second: activate(asset)" in grid and "selectGridItem(asset)" in app
        and 'Text("Toggle selection")' in grid and "!UIAccessibility.isVoiceOverRunning" in gesture,
    "app target includes new source": "GalleryDragSelection.swift in Sources" in build,
}
for name, passed in entries.items():
    if not passed: print("FAIL:", name)
print(f"{sum(entries.values())}/{len(entries)} Gallery drag integration contracts")
sys.exit(not all(entries.values()))
