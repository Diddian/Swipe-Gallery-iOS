"""Portable integration gate for one session/item-scoped inline video preparation."""
from pathlib import Path
import sys
root = Path(__file__).resolve().parents[1]
paths = ["ReviewCard", "SwipeGalleryApp", "ReviewMediaTransform"]
card, app, policy = [
    (Path(sys.argv[i + 1]) if len(sys.argv) > 1 else root / f"SwipeGallery/{name}.swift").read_text()
    for i, name in enumerate(paths)
]
body = card.partition("var body: some View")[2].partition("private var stage")[0]
prepare = card.partition("private func synchronizeTransformPreparation")[2].partition("private var toolRail")[0]
demand = card.partition("private var transformPreviewDemand")[2].partition("var body: some View")[0]
checks = [
    ("one task keyed by exact editor session, item and retry", ".task(id: transformPreviewDemand)" in body and "sessionID: transformSessionID" in demand and "ObjectIdentifier.init" in demand and "attempt: previewAttempt" in demand),
    ("player arrival cannot spawn a second unmanaged preparation", ".onChange(of: player)" not in body and body.count("await synchronizeTransformPreparation") == 1),
    ("synthetic model rejects retired sessions and cancellation", "struct ReviewTransformPreviewDemand: Equatable" in policy and "!cancelled && sessionID != nil && foreground && self == current" in policy),
    ("success and failure compare the current request and exact item", prepare.count("demand.owns(activeVideoPreparation, cancelled: Task.isCancelled)") >= 2 and prepare.count("player?.currentItem === item") >= 2),
    ("old preview asset cannot publish geometry after a retry/session change", "videoPreview = (demand, preview)" in prepare and "prepared.demand == demand" in prepare and "previewFailureDemand = nil" in prepare),
    ("real current preview failure gets inline Retry, independently of photo movie load failure", 'Button("Preview unavailable · Retry")' in card and "previewFailureDemand == transformPreviewDemand" in card and "previewAttempt &+= 1" in card and 'Button("Media unavailable · Retry")' in card),
    ("parent only accepts readiness events for the owning editor UUID", "let previewSession = transformRequest?.sessionID" in app and "transformRequest?.sessionID == previewSession" in app),
    ("preview uses same native player and never imports", "ReviewVideoPreview.prepare(item.asset, audioMix: item.audioMix)" in prepare and "item.videoComposition = previewEdit.hasChanges" in prepare and "performChanges" not in prepare and "replaceCurrentItem" not in card),
    ("background invalidates work and exact ready source can be reused on return",
     "foreground: scenePhase != .background" in demand and "guard demand.foreground else { return }" in prepare and "if videoPreview?.demand == demand" in prepare),
    ("same stage and draft closed only on actual copy receipt", 'accessibilityIdentifier("review-canvas")' in card and "if outcome == .close { closeInlineMode() }" in app),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} video crop preview-demand contracts")
sys.exit(not all(x[1] for x in checks))
