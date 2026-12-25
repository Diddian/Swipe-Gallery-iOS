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
checks = {
    "geometry callbacks own no committed set or inverse rollback": "config.publish(.changed(token" in g and "applyDelta" not in g and "initialSelection" not in g,
    "only matching token finishes or discards provisional state": "current.token == token" in preview and "if draft?.token == token" in preview,
    "UI renders provisional tile ticks and counter, not bulk decisions": "selection: fadePicking ? Set(fadeAssets.map" in a and ") : displayedSelection" in a and "displayedSelection.map" in a and dock.count("enabled: canSubmitSelection") == 4 and "GallerySlidingActions(items: bulkItems" in a,
    "ordered comparison never owns a bulk drag": "allowsDragSelection: !fadePicking" in a and "comparisonSelection: fadePicking ? fadeAssets.map" in a and "enabled: selection != nil && isEnabled && allowsDragSelection" in p and "if !fadePicking { handleDraggedGridSelection(" in a,
    "normal lift alone publishes committed selection": "if let committed = selectionPreview.finish(token) { selection = committed }" in handler and "selectionPreview.change(token" in handler and "selectionPreview.cancel(token)" in handler,
    "delayed cancellation cannot look up indices": "previous.publish(.cancelled(token))" in interrupt and "let token = self.activeToken" in interrupt and "self.endSelection()" in interrupt and "case .cancelled(let token): return .cancelled(token)" in g,
    "source change stops old gesture before choosing new configuration": "old.sourceID != configuration.sourceID" in update and "old.itemCount != configuration.itemCount" in update and "self.interruptSelection()" in update.partition("self.configuration = configuration")[0],
    "width change or view detach cannot commit": "self.rectangleWidth == marker.bounds.width" in select and "self.interruptSelection()" in select and "func detach() {\n            self.interruptSelection()" in g,
    "reject changed library event, require active scene and no rating sheet": "ObjectIdentifier(library) == source" in handler and "scenePhase == .active" in handler and "!showBatchRating" in handler,
    "calls invalidate on committed tap, mode exit, source replacement, inactive app and working": "selectionPreview.invalidate()\n        animate {\n            var selected" in a and 'headerTextButton("Cancel") { animate { selectionPreview.invalidate(); selection = nil } }' in a and "if phase != .active { selectionPreview.invalidate() }" in a and ".onChange(of: store.library) { _, _ in selectionPreview.invalidate();" in a and ".onChange(of: store.working) { _, working in if working { selectionPreview.invalidate() } }" in a,
    "all three bulk mutation paths protect against active preview": a.count("guard canSubmitSelection, let selection else { return }") == 3 and "!selectionPreview.isActive" in a,
    "drag uses old library only to translate position deltas into stable IDs": "event.map { items[$0].localIdentifier }" in p and "sourceID: ObjectIdentifier(source)" in p and "source.object(at: $0)" in p,
    "unchanged vertical-scroll handoff and bounded edge clock": "GalleryDragGrid.yieldsToScroll(translation: translation)" in g and "self.edgeClock?.invalidate()" in g and "self.selectRectangle(to: marker.convert(fixedPoint, from: scroll.window))" in g,
}
for name, passed in checks.items():
    print(("PASS " if passed else "FAIL ") + name)
print(f"{sum(checks.values())}/{len(checks)} preview transaction integration contracts")
sys.exit(not all(checks.values()))
