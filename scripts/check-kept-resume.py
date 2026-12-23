"""Kept review remains a live, resumable view, not a second decision ledger."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
APP = (ROOT / "SwipeGallery/SwipeGalleryApp.swift").read_text()
PASS = (ROOT / "SwipeGallery/ReviewExperience.swift").read_text()

class KeptReview(unittest.TestCase):
    def test_explicit_queue_removes_current_without_writing_an_unrelated_item(self):
        branch = APP.split("if route == .kept {", 1)[1]
        self.assertIn("if action == .queued { keptPass?.removeCurrent(); refreshKeptCurrent() }", branch)
        self.assertIn("items.remove(at: position)", PASS)
        self.assertIn("if await store.decide(action, ids: [id], image: image)", branch)

    def test_browse_validates_current_decision_and_availability_in_both_directions(self):
        self.assertIn("guard store.ledger.decisions[id] == .kept else { return nil }", APP)
        self.assertIn("pass.browse(direction, retaining:", APP)
        self.assertIn("items.remove(at: destination)", PASS)
        self.assertIn("if destination < position { position -= 1 }", PASS)

    def test_resume_anchor_private_and_used_only_if_accessible(self):
        self.assertIn("@State private var keptResumeID: String?", APP)
        self.assertIn("resumeMatching: { $0.localIdentifier == resumeID }", APP)
        self.assertIn("keptResumeID = currentID.flatMap { currentKeptAsset($0)?.localIdentifier }", APP)
        self.assertIn('keptResumeID == nil ? "Review kept" : "Continue kept review"', APP)
        self.assertIn("keptResumeID = nil\n            inspectedAsset = nil", APP)

if __name__ == "__main__":
    unittest.main()
