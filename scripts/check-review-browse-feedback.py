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

    def test_local_thumbnail_never_comes_from_previous_asset(self):
        load = source("ReviewCard").split("private func load() async", 1)[1]
        self.assertIn("PhotosMedia.image(asset, edge: 560, download: false, fast: true)", load)
        self.assertIn("defer { previewTask.cancel() }", load)
        self.assertIn("!Task.isCancelled, photo == nil, player == nil", load)
        self.assertIn("PhotosMedia.image(asset, edge: 2048, download: true)", load)

if __name__ == "__main__":
    unittest.main()
