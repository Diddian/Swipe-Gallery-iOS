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
        self.assertIn("private func openGrid() { openGrid(from: displayedAsset) }", app)
        self.assertIn("showGrid: { openGrid(from: asset) }", app)
        self.assertIn("if let matchedAssetID { scrollAnchor = matchedAssetID }", app)
        self.assertIn("let asset = displayedAsset", app)

    def test_local_thumbnail_never_comes_from_previous_asset(self):
        load = source("ReviewCard").split("private func load() async", 1)[1]
        self.assertIn("asset.image(edge: 560, download: false, fast: true)", load)
        self.assertIn("case .library(let asset): return await PhotosMedia.image(asset, edge: edge, download: download, fast: fast)", source("DemoGallery"))
        self.assertIn("defer { previewTask.cancel() }", load)
        self.assertIn("!Task.isCancelled, photo == nil, player == nil", load)
        self.assertIn("asset.image(edge: 2048, download: true)", load)

if __name__ == "__main__":
    unittest.main()
