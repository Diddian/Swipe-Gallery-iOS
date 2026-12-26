from pathlib import Path
import unittest

root = Path(__file__).resolve().parents[1] / "SwipeGallery"
def source(name):
    return (root / f"{name}.swift").read_text()

class BrowseFeedback(unittest.TestCase):
    def test_return_without_target_does_not_change_history(self):
        undo = source("GalleryStore").split("func undo()", 1)[1].split("func rate(", 1)[0]
        self.assertIn("message = ReviewReturnFeedback.nothingToReturn", undo.split("var update = ledger")[0])
        self.assertIn('nothingToReturn = "Nothing to return."', source("ReviewExperience"))
        self.assertNotIn("Recently Deleted", undo)

    def test_edge_browse_crossfade_respects_reduce_motion(self):
        body = source("SwipeGalleryApp")
        browse = body.split("private func browse(", 1)[1].split("private func", 1)[0]
        self.assertIn("reduceMotion ? nil : .easeInOut(duration: GalleryMotion.quickFadeSeconds)", browse)
        self.assertIn("reduceMotion ? .identity : .opacity", body)
        self.assertIn("quickFadeSeconds = 0.14", source("ReviewExperience"))

    def test_only_successful_browse_moves_incoming_media(self):
        app = source("SwipeGalleryApp")
        card = source("ReviewCard")
        browse = app.split("private func browse(", 1)[1].split("private func", 1)[0]
        self.assertIn("browseArrival = (fingerprint, direction)", browse)
        self.assertIn("guard moved, let fingerprint", browse)
        self.assertIn("browseArrival?.fingerprint == asset.fingerprint", app)
        self.assertIn("GalleryMotion.arrivalOffset(for: browseDirection, reduceMotion: reduceMotion)", card)
        self.assertEqual(card.count("nudge + (hasVisibleMedia ? arrivalOffset : 0)"), 1)

    def test_header_back_and_hold_share_the_focused_grid_anchor(self):
        app = source("SwipeGalleryApp")
        grid = source("PhotoGrid")
        explicit = app.split("private func openGrid() {", 1)[1].split("private func openGrid(from", 1)[0]
        self.assertIn("if ordinaryReviewLayer, let asset = displayedAsset", explicit)
        self.assertIn("dismissReviewLayer(to: asset)", explicit)
        self.assertIn("else { openGrid(from: displayedAsset) }", explicit)
        self.assertIn("showGrid: { if ordinaryReviewLayer { dismissReviewLayer(to: asset) } else { openGrid(from: asset) } }", app)
        self.assertIn("dismissToLibrary: { handleReviewDismiss($0, asset: asset) }", app)
        anchor = app.split("private func openGrid(from asset:", 1)[1].split("private func browse(", 1)[0]
        self.assertIn("matchedAssetID = asset?.localIdentifier", anchor)
        self.assertIn("activeLibrary.index(of: asset) != NSNotFound", anchor)
        self.assertIn("if trackedTileIdentity != matchedAssetID || trackedTileFrame == nil { scrollAnchor = matchedAssetID }", anchor)
        self.assertIn("else if route == .card { openGrid() }", app)
        self.assertIn("if trackedTileID == id { onTrackedTileFrame?(id, tileFrames.isVisible(frame) ? frame : .zero) }", grid)
        self.assertIn("if trackedTileIdentity == id { trackedTileIdentity = nil; trackedTileFrame = nil }", app)
        self.assertIn("if reviewLayer.phase == .dragging { reviewLayer.target = nil }", app)
        self.assertIn("guard let frame = frames[id], isVisible(frame) else { return nil }", grid)
        close = app.split("private func dismissReviewLayer(to asset:", 1)[1].split("private func openReviewLayer(", 1)[0]
        self.assertIn("if reviewLayer.target == nil { scrollAnchor = asset.localIdentifier }", close)
        self.assertIn("reviewLayer.ticket == ticket else { return }\n            guard displayedAsset?.fingerprint == fingerprint", close)
        self.assertIn("resetReviewLayer(restoreAnchor: true)", close)
        self.assertIn("openGrid(from: asset)", close)
        self.assertIn("reduceMotion ? nil : .easeOut(duration: 0.24)", close)

    def test_local_thumbnail_never_comes_from_previous_asset(self):
        load = source("ReviewCard").split("private func load() async", 1)[1]
        self.assertIn("asset.image(edge: 560, download: false, fast: true)", load)
        self.assertIn("case .library(let asset): return await PhotosMedia.image(asset, edge: edge, download: download, fast: fast)", source("DemoGallery"))
        self.assertIn("defer { previewTask.cancel() }", load)
        self.assertIn("!Task.isCancelled, photo == nil, player == nil", load)
        self.assertIn("asset.image(edge: 2048, download: true)", load)

if __name__ == "__main__":
    unittest.main()
