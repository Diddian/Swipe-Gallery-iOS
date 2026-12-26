#!/usr/bin/env python3
"""Contract for bounded, local-only filmstrip; native gesture/layout remain separate."""
from pathlib import Path
import sys
s=(Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]/"SwipeGallery/GalleryExperienceViews.swift").read_text()
c=s.partition('struct GalleryThumbnailCarousel: View')[2]
a=c.partition('private struct GalleryCarouselThumbnail: View')[0]
cell=c.partition('private struct GalleryCarouselThumbnail: View')[2]
checks={
 "bounded authoritative caller window and stable IDs": all(x in a for x in ('let items: [GalleryMediaSource]','Array(items.prefix(15))','bounded.map(\\.localIdentifier)','ForEach(bounded, id: \\.localIdentifier)','visibleIDs.contains(selectedID)')),
 "lazy only and no fetch/enumeration owner": 'LazyHStack' in a and 'ScrollView(.horizontal)' in a and not any(x in c for x in ('PHAsset.fetchAssets','PHPhotoLibrary','PHCachingImageManager','GalleryStore','performChanges','submit(.queued','submit(.kept')),
 "small cancellable local thumbnail": 'source.image(edge: 144, download: false, fast: true)' in cell and '.task(id: source.fingerprint)' in cell and 'image = nil' in cell and 'guard !Task.isCancelled' in cell,
 "selected center without false dispatch": '.scrollPosition(id: $scrollID, anchor: .center)' in a and 'scrollID = selectedID' in a and 'userScrolling = false' in a and 'onChange(of: selectedID)' in a,
 "continuous native user scroll only, exact ID and no recenter feedback": all(x in a for x in ('if phase == .interacting { beginScrub() }','.onChange(of: scrollID) { _, id in choose(id) }','guard phase == .idle, userScrolling','guard userScrolling, let id, visibleIDs.contains(id), id != lastSentID','if id != selectedID { onSelect(id) }','onScrubChange?(true)','onScrubChange?(false)','.onDisappear { finishScrub() }','guard !userScrolling else { return }\n                    center(selected)')),
 "tap dispatch exact ID only different item": 'if !selected { onSelect(source.localIdentifier) }' in a,
 "compact stock visual widths and 44pt physical rail with disjoint native buttons": all(x in a for x in ('cellHeight: CGFloat = 44','gap: CGFloat = 2','userScrolling ? (widthAnchor ?? selectedID) : selectedID','source.localIdentifier == anchorID ? 30 : 20','width: width, height: 30','frame(width: width, height: cellHeight)','contentShape(Rectangle())')) and ".strokeBorder(" not in cell and ".opacity(selected ? 1 : 0.85)" in cell,
 "accessible current and alternate native controls": 'accessibilityAddTraits(selected ? .isSelected' in a and 'accessibilityValue(selected ? "Current"' in a and 'accessibilityIdentifier("review-carousel-item")' in a and 'accessibilityIdentifier("review-carousel")' in a,
 "reduced motion and iOS17 safe fallback": '#available(iOS 18.0, *)' in a and 'reduceMotion ? nil' in a and 'Older systems support native scroll positioning plus taps' in a,
}
for name,ok in checks.items():print(('PASS ' if ok else 'FAIL ')+name)
print(f'{sum(checks.values())}/{len(checks)} source contracts')
sys.exit(not all(checks.values()))
