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
        and "GallerySelectionPan(sourceID:" in grid and "GalleryMediaItems(count: source.count, sourceID: ObjectIdentifier(source)" in grid and "GalleryGridChronology.sourceIndex(displayIndex:" in grid and "ForEach(GalleryGridEntries(items: items))" in grid and "var id: String { asset.localIdentifier }" in grid,
    "date bands and reverse projection never alter tile geometry":
        "dateBand: items.dateBand(at: entry.index)" in grid and "Calendar.current.isDate(date, inSameDayAs: previous)" in grid
        and ".aspectRatio(1, contentMode: .fit)" in grid and "LazyVGrid(columns: columns, spacing: 0)" in grid,
    "density is one through five and selection cancels on geometry change":
        "@State private var columnCount = 5" in grid and "MagnifyGesture(minimumScaleDelta:" in grid
        and "columns: presentedColumns" in grid and "columns: columnCount" in grid and "old.columns != configuration.columns" in gesture
        and "columns: grid.columns" in gesture and "!pinching" in grid
        and "GalleryGridChronology.focusedIndex(anchor:" in grid and "sample.startAnchor" in grid and "proxy.scrollTo(anchor, anchor: focus)" in grid and "densityTicket == ticket" in grid,
    "latest repeated route preserves stable asset ID and date labels":
        ".defaultScrollAnchor(automaticDensity ? .top : .bottom)" in grid and ".onChange(of: jumpToLatest)" in grid
        and "proxy.scrollTo(latest, anchor: .bottom)" in grid and "onVisibleDateRange" in grid,
    "only enabled Select mode can update tiles": "enabled: selection != nil && isEnabled" in grid
        and "guard route == .grid, scenePhase == .active, !store.working" in app,
    "vertical scrolling fails the selection dependency before UIKit pan recognition":
        "target.panGestureRecognizer.require(toFail: self.pan)" in gesture
        and "GalleryAxisSelectionPan(target:" in gesture
        and "if state == .possible, let touch = initialTouch" in gesture
        and "if GalleryDragGrid.yieldsToScroll(translation: translation)" in gesture
        and "state = .failed" in gesture and "horizontal >= vertical * 1.25" in gesture,
    "selected badge is decorative and selected tiles share the same selection and scroll gestures":
        "let bulkSelecting = selection != nil && comparisonSelection == nil" in grid
        and all(fragment in grid.partition(".overlay(alignment: .bottomTrailing) {\n                if bulkSelecting && selected {")[2].partition(".opacity(comparisonUnavailable")[0] for fragment in (
            'Image(systemName: "checkmark")', '.foregroundStyle(.white)', '.frame(width: 17, height: 17)', '.background(Color.blue, in: Circle())', '.allowsHitTesting(false)', '.accessibilityHidden(true)'))
        and "if bulkSelecting && selected { Color.black.opacity(0.13).allowsHitTesting(false) }" in grid
        and ".overlay(alignment: bulkSelecting ? .bottomLeading : .bottomTrailing)" in grid
        and "if let comparisonIndex" in grid.partition(".overlay(alignment: .topTrailing)")[2]
        and "stroke" not in grid.partition("private func cell(")[2].partition("private func badge(")[0]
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
    "native Library context menu owns only normal enabled holds and supplied actions":
        "if selection == nil && comparisonSelection == nil" in grid.partition("private func cellInteraction")[2]
        and "if let contextActions, isEnabled, !pinching" in grid
        and ".contextMenu(menuItems:" in grid and "preview: { GalleryLibraryContextPreview(asset: asset) }" in grid
        and "asset.image(edge: 900, download: false)" in grid
        and 'Button(role: item.identifier == "library-context-queue" ? .destructive : nil, action: item.action)' in grid and ".disabled(!item.enabled)" in grid
        and ".menu(let title, let symbol, let items)" in grid
        and "onVisibleDateRange: onVisibleDateRange, contextActions: contextActions" in grid
        and "LongPressGesture" not in grid.partition("if selection == nil && comparisonSelection == nil")[2].partition("} else {\n            content.gesture")[0],
    "normal tap and assistive selection remain": "case .second: activateTile(asset)" in grid and "selectGridItem(asset)" in app
        and 'Text("Toggle selection")' in grid and "!UIAccessibility.isVoiceOverRunning" in gesture
        and "content.onTapGesture { activateTile(asset) }" in grid and ".accessibilityAction { if !backgroundLibrary && !comparisonUnavailable { activateTile(asset) } }" in grid
        and "if selection == nil, comparisonSelection == nil, let frame = tileFrames.frame(asset.localIdentifier)" in grid
        and "onTileActivation?(asset.localIdentifier, frame)" in grid and "activate(asset)" in grid.partition("private func activateTile(")[2].partition("private func cell(")[0]
        and "pendingTileActivation?.0 == asset.localIdentifier" in app and "openReviewLayer(from: asset)" in app
        and ".allowsHitTesting(route == .grid && !coverOwnsInteraction)" in app and ".accessibilityHidden(route != .grid || coverOwnsInteraction)" in app,
    "app target includes new source": "GalleryDragSelection.swift in Sources" in build,
}
for name, passed in entries.items():
    if not passed: print("FAIL:", name)
print(f"{sum(entries.values())}/{len(entries)} Gallery drag integration contracts")
sys.exit(not all(entries.values()))
