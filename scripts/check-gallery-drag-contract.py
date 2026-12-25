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
        and "GallerySelectionPan(sourceID:" in grid and "GalleryMediaItems(count: source.count, sourceID: ObjectIdentifier(source)" in grid and "source.object(at: $0)" in grid and r"ForEach(items, id: \.localIdentifier)" in grid,
    "only enabled Select mode can update tiles": "enabled: selection != nil && isEnabled" in grid
        and "guard route == .grid, scenePhase == .active, !store.working" in app,
    "vertical scrolling fails the selection dependency before UIKit pan recognition":
        "target.panGestureRecognizer.require(toFail: self.pan)" in gesture
        and "GalleryAxisSelectionPan(target:" in gesture
        and "if state == .possible, let touch = initialTouch" in gesture
        and "if GalleryDragGrid.yieldsToScroll(translation: translation)" in gesture
        and "state = .failed" in gesture and "horizontal >= vertical * 1.25" in gesture,
    "selected badge is decorative and selected tiles share the same selection and scroll gestures":
        'Image(systemName: selected ? "checkmark.circle.fill" : "circle")' in grid
        and ".allowsHitTesting(false)" in grid.partition('Image(systemName: selected ?')[2].partition(".clipped()")[0]
        and "grid.index(at: start) != nil" in gesture
        and ".contains(" not in gesture.partition("func gestureRecognizerShouldBegin")[2].partition("@objc")[0],
    "current rectangle is recomputed from one fixed origin without rendering a selection box":
        "grid.region(from: start, to: corner)" in gesture and "GallerySelectionRectangle(start: start)" in gesture
        and "self.rectangle = GallerySelectionRectangle" in gesture and "shapeLayer" not in gesture,
    "only current rectangular additions persist on shrink; earlier picks are held":
        "selectionPreview.begin(token, committed: current)" in app and "removed: region?.indices(excluding: next" in gesture
        and "GallerySelectionRectangle.updatedSelection(" in gesture and "preserving: current.initial" in gesture
        and "for id in removing where !initial.contains(id)" in gesture,
    "cancellation removes new rectangle additions only":
        "previous.publish(.cancelled(token))" in gesture and "selectionPreview.cancel(token)" in app,
    "drag only edits transient selection": "store.decide(action, ids: selection.sorted())" in app
        and "save" not in app.partition("private func handleDraggedGridSelection")[2].partition("private func submitSelection")[0],
    "edge-scroll lifecycle is tied to the pan": "CADisplayLink(" in gesture and "self.edgeClock?.invalidate()" in gesture
        and "self.selectRectangle(to: marker.convert(fixedPoint, from: scroll.window))" in gesture,
    "normal tap and assistive selection remain": "case .second: activate(asset)" in grid and "selectGridItem(asset)" in app
        and 'Text("Toggle selection")' in grid and "!UIAccessibility.isVoiceOverRunning" in gesture,
    "app target includes new source": "GalleryDragSelection.swift in Sources" in build,
}
for name, passed in entries.items():
    if not passed: print("FAIL:", name)
print(f"{sum(entries.values())}/{len(entries)} Gallery drag integration contracts")
sys.exit(not all(entries.values()))
