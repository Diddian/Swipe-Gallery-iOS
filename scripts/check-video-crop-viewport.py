"""Portable check for #17 video composition vs review-only pinch/pan."""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "SwipeGallery"


class VideoCropViewportTest(unittest.TestCase):
    def test_video_edit_preview_uses_only_composed_geometry(self):
        card = (APP / "ReviewCard.swift").read_text()
        media = card.split("private func mountedMedia", 1)[1]
        video, photo = media.split("} else if let photo {", 1)
        self.assertIn("zoom.videoPresentation(isEditing: transformEdit != nil)", video)
        self.assertIn(".scaleEffect(videoZoom.scale)", video)
        self.assertIn(".offset(videoZoom.offset)", video)
        self.assertNotIn(".scaleEffect(zoom.scale)", video)
        self.assertIn("crop?.imageCenter.x ?? middle.x + zoom.offset.width", photo)
        renderer = (APP / "ReviewMediaRenderer.swift").read_text()
        self.assertIn("func composition(for selection: ReviewMediaTransform)", renderer)
        self.assertIn("session.videoComposition = try composition(for: selection)", renderer)
        self.assertIn("previewEdit.hasChanges ? try prepared.source.composition(for: previewEdit) : nil", card)
        self.assertIn("prepared.demand == demand, demand.itemID == ObjectIdentifier(item)", card)
        self.assertNotIn("ReviewZoomViewport", renderer)

    def test_viewport_is_a_projection_not_a_reset(self):
        owner = (APP / "ReviewStageGesture.swift").read_text()
        self.assertIn("func videoPresentation(isEditing: Bool) -> Self", owner)
        self.assertIn("isEditing ? Self() : self", owner)
        card = (APP / "ReviewCard.swift").read_text()
        changes = card.split(".onChange(of: viewport)", 1)[1].split(".accessibilityElement(children: .ignore)", 1)[0]
        self.assertEqual(changes.count("guard !editing else { return }"), 2)
        self.assertNotIn("resetZoom()", changes)

    def test_normal_review_zoom_could_hide_half_of_composed_frame(self):
        # 3840×2160 source, 16:9 export, 400pt screen, review zoom 2× and pan +200.
        width, content, zoom, pan = 400, 400, 2, 200
        left = (width - content * zoom) / 2 + pan
        right = left + content * zoom
        self.assertEqual(max(0, min(width, right) - max(0, left)) / (content * zoom), 0.5)
        # Edit scale and offset instead leave exactly the full composition visible.
        self.assertEqual(min(width, content) / content, 1)


if __name__ == "__main__":
    unittest.main()
