from pathlib import Path
import sys
raw = Path(sys.argv[1]).read_text()
s = raw[raw.index("struct GalleryThumbnailCarousel: View"): ]
checks = {
    "bounded exact identity, no fetch or decision writer": "Array(items.prefix(15))" in s and "ForEach(bounded, id: \\.localIdentifier)" in s and all(x not in s for x in ["PHAsset.fetchAssets", "submit(", "performChanges("]),
    "continuous scrollID dispatch before settle": ".onChange(of: scrollID) { _, id in choose(id) }" in s and "guard userScrolling, let id, visibleIDs.contains(id), id != lastSentID" in s,
    "physical interaction only and explicit ownership release": "if phase == .interacting { beginScrub() }" in s and "onScrubChange?(true)" in s and "onScrubChange?(false)" in s and ".onDisappear { finishScrub() }" in s,
    "no programmatic recenter feedback": "guard !userScrolling else { return }\n                    center(selected)" in s and "if id != selectedID { onSelect(id) }" in s,
    "stable widths during scrub, compact stock dimensions": "userScrolling ? (widthAnchor ?? selectedID) : selectedID" in s and "? 30 : 20" in s and "private let gap: CGFloat = 2" in s and "height: 30" in s and "cellHeight: CGFloat = 44" in s,
    "true removal animation only opted-in, reduced motion respected": ".transition(.opacity)" in s and ".animation(animateRemoval && !reduceMotion && !userScrolling ?" in s,
    "no thick selection ring": ".strokeBorder(" not in s and ".opacity(selected ? 1 : 0.85)" in s,
    "local bounded cancellable thumbnails": "source.image(edge: 144, download: false, fast: true)" in s and "guard !Task.isCancelled" in s,
    "accessible native buttons and exact selected trait": "Button {" in s and ".accessibilityAddTraits(selected ? .isSelected : [])" in s and '"review-carousel-item"' in s and '"review-carousel"' in s,
    "fallback no inferred scroll selection": "if #available(iOS 18.0, *)" in s and "Older systems support native scroll positioning plus taps" in s,
}
for name, ok in checks.items(): print(("PASS " if ok else "FAIL ")+name)
print(f"{sum(checks.values())}/{len(checks)}")
sys.exit(not all(checks.values()))
