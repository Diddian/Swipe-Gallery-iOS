"""Contract coverage for the native ReviewCard wiring; no simulator substitute."""
import subprocess
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
def read(path):
    if len(sys.argv) > 1:
        return subprocess.check_output(["git", "show", f"{sys.argv[1]}:{path}"], cwd=root, text=True)
    return (root / path).read_text()

card = read("SwipeGallery/ReviewCard.swift")
app = read("SwipeGallery/SwipeGalleryApp.swift")
slider = card.partition("private func videoTimeline")[2].partition("private func videoTimeLabel")[0]
seek = card.partition("private func dispatchSeek")[2].partition("private func videoTimeLabel")[0]
contracts = {
    "only one native seek owner and the Slider does not seek directly": card.count("player.seek(") == 1
        and "player.seek(" not in slider.partition("private func updatePlayback")[0],
    "drag previews and release/assistive adjustments keep distinct accuracy":
        "precision: .preview" in slider and slider.count("precision: .exact") == 2,
    "position follows latest seek until playback catches it":
        "scrubTime ?? seekQueue.targetSeconds ?? player.currentTime().seconds" in slider,
    "completion is scoped to the current player and dispatch":
        "self.player === player, seekQueue.acceptsCompletion(dispatch)" in seek,
    "playback gates active scene, drag and outstanding work":
        "playing && scenePhase == .active && scrubTime == nil && !seekQueue.isSeeking" in slider,
    "disappearing review resets intent and cancels pending AVFoundation work":
        "seekQueue.reset()" in card and "currentItem?.cancelPendingSeeks()" in card,
    "keep native accessible transport and stable layout":
        'accessibilityIdentifier("video-scrubber")' in card
        and 'accessibilityLabel("Video playback position")' in card
        and 'videoTimeline(player).frame(maxWidth: .infinity)' in card
        and card.index('id: "video-playback"') < card.index("videoTimeline(player)") < card.index('id: "video-mute"'),
    "the same review card is fingerprint-scoped for every video entry point":
        "return ReviewCard(asset: .library(asset)" in app and '.id(presentedKey)' in app and 'presentationKey(for: asset, practiceOnly: practiceOnly)' in app and '\\(route):\\(asset.fingerprint):\\(practiceOnly)' in app,
}
for name, passed in contracts.items():
    if not passed:
        print("FAIL:", name)
print(f"{sum(contracts.values())}/{len(contracts)} video scrub wiring contracts")
sys.exit(not all(contracts.values()))
