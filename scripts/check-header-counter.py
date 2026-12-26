#!/usr/bin/env python3
"""Version #56 header owner gate; source only, not typography runtime proof."""
from pathlib import Path
import sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]; store=(root/'SwipeGallery/GalleryStore.swift').read_text(); a=(root/'SwipeGallery/SwipeGalleryApp.swift').read_text(); d=(root/'SwipeGallery/DemoGallery.swift').read_text(); g=(root/'SwipeGallery/GalleryExperienceViews.swift').read_text()
h=g.partition('struct GalleryReviewDateTitle: View')[2].partition('struct GalleryRouteDock: View')[0]
owner=a.partition('private func updateReviewPosition()')[2].partition('@AppStorage')[0]
live_header=a.partition('private var header: some View')[2].partition('private var gridHeaderTitle: some View')[0]
lib_header=a.partition('private func libraryHeader(topInset: CGFloat)')[2].partition('private var gridHeaderControls')[0]
demo_header=d.partition('private var header: some View')[2].partition('private func libraryHeader(topInset: CGFloat)')[0]
demo_library=d.partition('private func libraryHeader(topInset: CGFloat)')[2].partition('private var headerItems')[0]
checks={
 'one shared Review header used by live and Demo': a.count('GalleryReviewDateTitle(')==2 and d.count('GalleryReviewDateTitle(')==1,
 'large bold title and counter share optical tracking': h.count('.font(.largeTitle.weight(.bold)')==2 and h.count('tracking(-0.55)')==2,
 'title left, counter trailing, bounded no deliberate overlap': 'VStack(alignment: .leading' in h and 'HStack(alignment: .top, spacing: 10)' in h and 'multilineTextAlignment(.trailing)' in h and h.count('.lineLimit(1)')>=3 and '.minimumScaleFactor(0.5)' in h,
 'actual date is optional and localized; missing not fabricated': 'if let date {' in h and 'Text(date, format: .dateTime.day().month(.abbreviated).year())' in h and 'accessibilityIdentifier("review-date")' in h,
 'same ordinary live outer horizontal padding': '.padding(.horizontal, 20)' in live_header and '.padding(.horizontal, 20)' in lib_header,
 'same ordinary Demo outer horizontal padding': '.padding(.horizontal, 20)' in demo_header and '.padding(.horizontal, 20)' in demo_library,
 'counter uses actual undecided rank for Review and actual projected index for inspection': 'store.reviewProgress(for: asset)' in owner and 'progress.total.formatted()' in owner and 'index + 1 - lowerReviewBound(index)' in store and 'source.index(of: asset)' in owner and 'index != NSNotFound' in owner and 'source.count - index : index + 1' in owner and 'source.count.formatted()' in owner and 'firstIndex' not in owner,
 'kept uses actual local pass position and count, no global journal ordinal': 'pass.position + 1' in owner and 'pass.count.formatted()' in owner and 'counterIdentifier: "kept-review-progress"' in a,
 'counter invalidation updates on owner source/route and kept position': a.count('updateReviewPosition()')>=6 and '.onChange(of: keptPass?.position)' in a and '.onChange(of: keptPass?.count)' in a,
 'stable accessibility header/title/date/counter labels': 'accessibilityIdentifier("review-title")' in h and 'counterIdentifier = "review-position"' in h and 'accessibilityIdentifier(counterIdentifier)' in h,
}
for k,v in checks.items(): print(('PASS ' if v else 'FAIL ')+k)
print(f'{sum(checks.values())}/{len(checks)} source header contracts; native typography/RTL/large Dynamic Type gates still required')
sys.exit(not all(checks.values()))
