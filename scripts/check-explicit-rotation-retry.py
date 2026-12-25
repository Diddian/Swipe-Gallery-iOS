"""Swipe #19: only safe, current quick-rotation failures expose retry."""
from pathlib import Path
import unittest

ROOT = Path(__file__).resolve().parents[1]
JOB = (ROOT / "SwipeGallery/ReviewMediaCopyJob.swift").read_text()
APP = (ROOT / "SwipeGallery/SwipeGalleryApp.swift").read_text()

class RetryGate(unittest.TestCase):
    def test_photokit_import_has_no_retry(self):
        self.assertIn("allowsExplicitRetry: Bool { self != .addingToPhotos }", JOB)
        self.assertIn("preImportRetryAllowed = ReviewCopyFailure.canRetry(stage: phase, sourceChanged: sourceUnavailable)", JOB)
        self.assertIn("mediaCopyJob.preImportRetryAllowed", APP)

    def test_only_exact_live_preview_can_offer_retry(self):
        visible = APP.split("private var visibleRotationRetry:", 1)[1].split("private func retryQuickRotation", 1)[0]
        self.assertIn("displayedAsset?.fingerprint == failure.intent.snapshot.fingerprint", visible)
        failure_ui = APP.split("private var visibleRotationFailure:", 1)[1].split("private var visibleRotationRetry:", 1)[0]
        self.assertIn("crop == nil, inlineMode == nil", failure_ui)
        self.assertIn("failure.retryable", visible)
        self.assertIn("quickRotation.failure(for: asset.fingerprint)", failure_ui)
        self.assertIn("entry.order == intent.claim", JOB)
        self.assertIn("entry.inFlight == nil && entry.deadline == nil", JOB)

    def test_no_retry_until_explicit_action(self):
        action = APP.split("private func retryQuickRotation", 1)[1].split("private func dismissCopyStatus", 1)[0]
        self.assertIn("quickRotation.retry(intent, at: rotationNow)", action)
        self.assertIn("visible.matches(intent)", action)
        self.assertIn('title: "Retry rotation", identifier: "media-rotation-retry") { retryQuickRotation(intent) }', APP)
        self.assertEqual(APP.count("quickRotation.retry(intent"), 1)
        self.assertIn('identifier: "media-rotation-retry"', APP)

if __name__ == "__main__":
    unittest.main()
