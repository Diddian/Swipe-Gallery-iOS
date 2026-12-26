#!/usr/bin/env python3
"""Source contract for Review/Library bottom shell (native geometry/dispatch still required)."""
from pathlib import Path
import math,sys,hashlib
arg=Path(sys.argv[1]) if len(sys.argv)>1 else Path('.')
f=arg if arg.is_file() else arg/'SwipeGallery/GalleryExperienceViews.swift'
s=f.read_text()
def block(a,b):
 try:return s[s.index(a):s.index(b,s.index(a)+len(a))]
 except ValueError:return ''
shell=block('struct GalleryReviewShell<','struct GalleryReturnButton')
ret=block('struct GalleryReturnButton','/// Photos-style title')
nav=block('struct GalleryRouteDock','struct GalleryActionItem')
actions=block('struct GallerySlidingActions','struct GalleryCompletionAction')
checks={
 'shared bottom shell route and tools stable at opposite edges':all(x in shell for x in ('ViewThatFits(in: .horizontal)','HStack(spacing: 0)','VStack(spacing: 8)','routeGroup','Spacer(minLength: GalleryDockMetrics.bottomControlSpacing)','tools().fixedSize','if showsActions { actionGroup }')),
 'conditional single direct Return, no wrapper or hidden ghost': 'actions().fixedSize(horizontal: true, vertical: false)' in shell and 'GalleryControlGroup { actions() }' not in shell and 'placeholder' not in shell.split('private var actionGroup')[0],
 'native shared bottom anchor 61': 'static let bottomAnchorDiameter: CGFloat = 61' in s and 'static let bottomItemHeight = bottomAnchorDiameter - 2 * navigationPadding' in s,
 'compact nav Library with preserved stable ID': all(x in nav for x in ('item("Review", symbol: "rectangle.stack.fill", identifier: "Back to review"','item("Library", symbol: "square.grid.2x2.fill", identifier: "open-grid"','compact ? GalleryDockMetrics.compactRouteItemWidth : .infinity','minHeight: compact ? GalleryDockMetrics.bottomAnchorDiameter')),
 'noncompact nav existing label and selection': 'item("Gallery", symbol: "square.grid.2x2.fill", identifier: "open-grid"' in nav and '.accessibilityAddTraits(selected == index ? .isSelected : [])' in nav,
 'stationary same-route only reselect':all(x in nav for x in ('var onReselect: ((Int) -> Void)? = nil','if let destination { select(destination, direct: !moved) }','if index == selected {','if direct { onReselect?(index) }','guard isEnabled, !passive, scenePhase == .active else { return }')),
 'existing moved and cancellation retain release validation':all(x in nav for x in ('sameGeometry','!invalidated','geometry.release(start: value.startLocation, location: value.location)','recordFixtureDrag(destination == nil ? .cancel : .commit)','clearTouch()')),
 'standalone 61-point native glass Return circle, white glyph':all(x in ret for x in ('Image(systemName: item.symbol)','foregroundStyle(Color.white)','frame(width: GalleryDockMetrics.bottomAnchorDiameter','height: GalleryDockMetrics.bottomAnchorDiameter)','galleryGlass(in: Circle(), interactive: true)','contentShape(Circle())')),
 'Return same guarded existing callback and haptic':all(x in ret for x in ('let item: GalleryActionItem','guard item.enabled else { return }','UISelectionFeedbackGenerator().selectionChanged()','item.action()','disabled(!item.enabled)')),
 'Return native accessible label ID value hint':all(x in ret for x in ('accessibilityLabel(Text(item.accessibilityTitle ?? item.title))','accessibilityIdentifier(item.identifier)','accessibilityValue(item.value ?? "")','accessibilityHint(item.hint ?? "")')),
 'insertions honor Reduce Motion and stable row':all(x in shell for x in ('@Environment(\\.accessibilityReduceMotion)','animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: showsActions)','transition(reduceMotion ? .identity : .opacity.combined(with: .offset(x: 6)))')),
 'legacy momentary actions remain one owner with no obsolete traffic mode':actions.count('private var actionTouch: some Gesture')==1 and 'current.release(origin: origin' in actions and 'Gesture(' not in shell and 'trafficLights' not in s and 'returnAction' not in s,
 'reference dimensions and 375pt three-anchor layout, 320pt two-anchor fallback':
     all(x in s for x in ('static let bottomHorizontalInset: CGFloat = 20','static let bottomControlSpacing: CGFloat = 12','static let compactRouteItemWidth: CGFloat = 90.5'))
     and '.padding(.horizontal, GalleryDockMetrics.bottomHorizontalInset)' in shell
     and 'HStack(spacing: GalleryDockMetrics.bottomControlSpacing)' in shell
     and (2*90.5+2*3+61+61+2*12+2*20<=375)
     and (2*90.5+2*3+61+12+2*20<=320),
 'counter remaining subtitle comes only from optional actual count': all(x in s for x in ('var remaining: Int? = nil','if let remaining, remaining >= 0','Text("\\(remaining.formatted()) remaining")','accessibilityIdentifier("review-remaining")','VStack(alignment: .trailing, spacing: 2)')),

}
def luminance(rgb):
 return sum(x*y for x,y in zip((.2126,.7152,.0722),[(v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4) for v in rgb]))
ratio=1.05/(luminance((.142,.131,.160))+.05)
checks['white glyph on dark glass fallback ≥4.5:1, no yellow fill']=bool(ret) and '.foregroundStyle(Color.white)' in ret and 'background(Color(red:' not in ret and ratio>=4.5
for name,ok in checks.items():print(('PASS' if ok else 'FAIL'),name)
print(f'{sum(checks.values())}/{len(checks)} source contracts; opaque fallback contrast {ratio:.2f}:1')
raise SystemExit(0 if all(checks.values()) else 1)
