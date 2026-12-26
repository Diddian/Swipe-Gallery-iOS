#!/usr/bin/env python3
"""Source-ownership gate: actual UI callbacks must use the tested preview reducer."""
from pathlib import Path
import sys
root = Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
def read(n): return (root / "SwipeGallery" / (n+".swift")).read_text()
g, a, p = map(read, ["GalleryDragSelection", "SwipeGalleryApp", "PhotoGrid"])
handler = a.partition("private func handleDraggedGridSelection(")[2].partition("private func submitSelection")[0]
preview = g.partition("struct GallerySelectionPreview")[2].partition("#if canImport(UIKit)")[0]
interrupt = g.partition("private func interruptSelection()")[2].partition("private func stopEdgeClock")[0]
select = g.partition("private func selectRectangle")[2].partition("private func updateScroll")[0]
update = g.partition("func update(_ configuration:")[2].partition("func attach(")[0]
dock = a.partition("private var bulkItems:")[2].partition("private func reviewItems")[0]
selection_dock = a.partition("private var selectionDock:")[2].partition("private func cancelLibrarySelection(")[0]
exit_selection = a.partition("private func cancelLibrarySelection(")[2].partition("private var libraryDateCaption")[0]
selection_ui = a.partition("struct GalleryLibrarySelectionDock:")[2].partition("struct GalleryLibrarySelectionCancel:")[0]
checks = {
    "geometry callbacks own no committed set or inverse rollback": "config.publish(.changed(token" in g and "applyDelta" not in g and "initialSelection" not in g,
    "only matching token finishes or discards provisional state": "current.token == token" in preview and "if draft?.token == token" in preview,
    "UI renders provisional tile ticks and counter, not bulk decisions": "selection: fadePicking ? Set(fadeAssets.map" in a and ") : displayedSelection" in a and "count: displayedSelection?.count ?? 0" in a and dock.count("enabled: canSubmitSelection") >= 4 and "let items = bulkItems" in selection_dock and "items.first(where: { $0.identifier == bulkIntent.rawValue })" in selection_dock and "primary: primary" in selection_dock and "actions: items.filter { $0.identifier != primary.identifier } + [exit]" in selection_dock and "canShowSelected: canSubmitSelection" in selection_dock and "guard primary.enabled else { return }" in selection_ui and "primary.action()" in selection_ui and ".disabled(!primary.enabled)" in selection_ui,
    "ordered comparison never owns a bulk drag": "allowsDragSelection: !fadePicking" in a and "comparisonSelection: fadePicking ? fadeAssets.map" in a and "enabled: selection != nil && isEnabled && allowsDragSelection" in p and "if !fadePicking { handleDraggedGridSelection(" in a,
    "normal lift alone publishes committed selection": "if let committed = selectionPreview.finish(token) { selection = committed }" in handler and "selectionPreview.change(token" in handler and "selectionPreview.cancel(token)" in handler,
    "delayed cancellation cannot look up indices": "previous.publish(.cancelled(token))" in interrupt and "let token = self.activeToken" in interrupt and "self.endSelection()" in interrupt and "case .cancelled(let token): return .cancelled(token)" in g,
    "source change stops old gesture before choosing new configuration": "old.sourceID != configuration.sourceID" in update and "old.itemCount != configuration.itemCount" in update and "self.interruptSelection()" in update.partition("self.configuration = configuration")[0],
    "width change or view detach cannot commit": "self.rectangleWidth == marker.bounds.width" in select and "self.interruptSelection()" in select and "func detach() {\n            self.interruptSelection()" in g,
    "reject changed library event, require active scene and no rating sheet": "let library = activeLibrary" in handler and "ObjectIdentifier(library) == source" in handler and "scenePhase == .active" in handler and "!showBatchRating" in handler,
    "calls invalidate on committed tap, mode exit, source replacement, inactive app and working": "selectionPreview.invalidate()\n        animate {\n            var selected" in a and "GalleryLibrarySelectionCancel(cancel: cancelLibrarySelection)" in a and "action: cancelLibrarySelection" in selection_dock and "selectionPreview.invalidate(); selection = nil" in exit_selection and "restoreFullSelectionView(); bulkIntent = .queue" in exit_selection and "if phase != .active { selectionPreview.invalidate(); resetReviewLayer(); invalidateCarouselScrub() }" in a and ".onChange(of: store.library) { _, _ in\n            invalidateCarouselScrub(); selectionPreview.invalidate();" in a and ".onChange(of: store.working) { _, working in if working { selectionPreview.invalidate(); invalidateCarouselScrub() } }" in a,
    "all actual bulk mutation paths protect committed selection and active preview": a.count("guard canSubmitSelection, let selection else { return }") >= 3 and "!selectionPreview.isActive" in a.partition("private var canSubmitSelection:")[2].partition("@State private var scrollAnchor")[0] and "guard canSubmitSelection, quickRotation.nextDeadline == nil, let selection" in a and "Set(requested.map(\\.localIdentifier)) == selection" in a and "guard canSubmitSelection, quickRotation.nextDeadline == nil, let selection, !requested.isEmpty" in a,
    "drag uses old library only to translate position deltas into stable IDs": "event.map { items[$0].localIdentifier }" in p and "sourceID: ObjectIdentifier(source)" in p and "source.object(at: GalleryGridChronology.sourceIndex(displayIndex: $0, count: source.count))" in p,
    "unchanged vertical-scroll handoff and bounded edge clock": "GalleryDragGrid.yieldsToScroll(translation: translation)" in g and "self.edgeClock?.invalidate()" in g and "self.selectRectangle(to: marker.convert(fixedPoint, from: scroll.window))" in g,
}
for name, passed in checks.items():
    print(("PASS " if passed else "FAIL ") + name)
print(f"{sum(checks.values())}/{len(checks)} preview transaction integration contracts")
sys.exit(not all(checks.values()))
