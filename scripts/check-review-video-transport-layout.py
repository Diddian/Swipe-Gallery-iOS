"""Portable SwiftUI wiring checks for a stable, video-only transport slot."""
from pathlib import Path
import re
import sys
root = Path(__file__).resolve().parents[1]
p = Path(sys.argv[1]) if len(sys.argv) > 1 else root / "SwipeGallery/ReviewCard.swift"
source = p.read_text()
shell = source.partition("var body: some View")[2].partition("private var stage")[0]
slot = source.partition("private var videoTransportSlot")[2].partition("private func playbackBar")[0]
bar = source.partition("private func playbackBar")[2].partition("private func transportButton")[0]
button = source.partition("private func transportButton")[2].partition("private func videoTimeline")[0]
checks = [
    ("video reserves transport independently of player readiness", "if asset.mediaType == .video { videoTransportSlot }" in shell and "if let player { playbackBar(player) }" not in shell),
    ("reserve one fixed height outside loading, failure and ready branches", "if let player" in slot and "else if !loadingFailed" in slot and slot.rfind(".frame(height: Self.transportHeight)") > slot.index("else if !loadingFailed")) if "else if !loadingFailed" in slot else ("reserve one fixed height outside loading, failure and ready branches", False),
    ("loaded controls and reserved slot use same 44pt sizing owner", bool(re.search(r"static let transportHeight: CGFloat = 44", source)) and ".frame(height: Self.transportHeight)" in slot and "height: Self.transportHeight" in button),
    ("photo never mounts an empty video transport row", "if asset.mediaType == .video { videoTransportSlot }" in shell),
    ("placeholder is not a second or falsely accessible transport", ".accessibilityHidden(true)" in slot and ".allowsHitTesting(false)" in slot and "Slider(" not in slot and "Button(" not in slot),
    ("native playback and widest slider and far right mute are preserved", bool(bar) and bar.index('id: "video-playback"') < bar.index("videoTimeline(player).frame(maxWidth: .infinity)") < bar.index('id: "video-mute"')),
    ("load failure keeps same retry path", 'Button("Media unavailable · Retry") { loadingFailed = false; reload += 1 }' in source),
    ("Reduced Motion still gates media arrival", "reduceMotion || browseDirection == nil ? nil" in shell),
    ("same held media source and seek anchor", "hasVisibleMedia: Bool { photo != nil || player != nil || loadingPreview != nil }" in source and "self.player === player, seekQueue.acceptsCompletion(dispatch)" in source),
]
for name, passed in checks:
    if not passed: print("FAIL:", name)
print(f"{sum(passed for _, passed in checks)}/{len(checks)} video transport layout contracts")
sys.exit(not all(x[1] for x in checks))
