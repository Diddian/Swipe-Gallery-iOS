#!/usr/bin/env python3
"""Verify physical bottom inset/shape-local native glass; actual optical proof needs iOS."""
from pathlib import Path
import re,sys
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).absolute().parent.parent
ui=(root/'SwipeGallery/GalleryExperienceViews.swift').read_text()
glass=(root/'SwipeGallery/GalleryGlass.swift').read_text()
def part(s,a,b):
 try:return s[s.index(a):s.index(b,s.index(a)+len(a))]
 except ValueError:return ''
metrics=part(ui,'enum GalleryDockMetrics','struct GalleryControlGroup')
shell=part(ui,'struct GalleryReviewShell','struct GalleryReturnButton')
ret=part(ui,'struct GalleryReturnButton','struct GalleryReviewDateTitle')
nav=part(ui,'struct GalleryRouteDock','struct GalleryActionItem')
lens=part(glass,'struct GalleryNavigationLens','__never__') or glass.partition('struct GalleryNavigationLens')[2]
def val(name):
 m=re.search(r'static let '+name+r': CGFloat = ([-\d.]+)',metrics)
 return float(m.group(1)) if m else None
inset=val('bottomPhysicalInset');diam=val('bottomAnchorDiameter');width=val('compactRouteItemWidth');pad=val('navigationPadding');side=val('bottomHorizontalInset')
has=lambda s,*x:all(k in s for k in x)
checks={
 'physical bottom owner follows measured 20pt stock margin':inset==20 and has(metrics,'static func bottomPadding(safeArea: CGFloat?)','guard let safeArea, safeArea.isFinite else { return 0 }','return bottomPhysicalInset - max(0, safeArea)'),
 'one shell vertical placement and no independent offset':shell.count('.padding(.bottom, GalleryDockMetrics.bottomPadding(safeArea: bottomSafeArea))')==1 and 'var bottomSafeArea: CGFloat? = nil' in shell and '.padding(.horizontal, GalleryDockMetrics.bottomHorizontalInset)' in shell and 'ignoresSafeArea' not in shell,
 'reference 187pt nav, 61pt anchors, 20pt sides retained':diam==61 and side==20 and width is not None and pad is not None and 2*width+2*pad==187,
 'opt-in only photo-facing ordinary shell, no global dark plate':has(shell,'.environment(\\.galleryPhotoChrome, true)') and ui.count('.environment(\\.galleryPhotoChrome, true)')==1 and has(glass,'private struct GalleryPhotoChromeKey: EnvironmentKey','static let defaultValue = false','var galleryPhotoChrome: Bool'),
 'one native adaptive Glass material uses localized dark tint':glass.count('.glassEffect(')==1 and has(glass,'.regular.tint(photoChrome ? Color.black.opacity(0.42) : nil)','interactive(interactive && !reduceMotion), in: shape','if #available(iOS 26, *), !reduceTransparency, contrast != .increased'),
 'selected dark lens, no duplicate blur surface':has(lens,'photoChrome ? Color.black.opacity(lifted ? 0.62 : 0.52)','photoChrome ? Color.black.opacity(0.58)','Color.primary.opacity(lifted ? 0.14 : 0.08)') and '.glassEffect(' not in lens,
 'selected white glyph/text and strong idle white in photo chrome':has(nav,'@Environment(\\.galleryPhotoChrome) private var photoChrome','(preview == index ? Color.white : Color.white.opacity(0.92))','(preview == index ? Color(uiColor: .systemBlue) : GalleryTheme.secondary)'),
 'native navigation touch and semantic IDs preserved':has(nav,'GalleryNavigationMotion(size: rowSize, count: 2)','geometry.release(start: value.startLocation, location: value.location)','if let destination { select(destination, direct: !moved) }','if direct { onReselect?(index) }','accessibilityIdentifier(identifier)','accessibilityAddTraits(selected == index ? .isSelected : [])'),
 'white native Return same size and guarded action':has(ret,'foregroundStyle(Color.white)','frame(width: GalleryDockMetrics.bottomAnchorDiameter','height: GalleryDockMetrics.bottomAnchorDiameter','contentShape(Circle())','galleryGlass(in: Circle(), interactive: true)','guard item.enabled else { return }','item.action()'),
 'solid reduced-transparency/contrast fallback and reduced motion preserved':has(glass,'accessibilityReduceTransparency','contrast != .increased','fill: GalleryTheme.surface','interactive(interactive && !reduceMotion)'),
}
# This is source geometry math, not a simulator frame claim. The actual
# production Swift function is typechecked when the Mac SDK is available.
if checks['physical bottom owner follows measured 20pt stock margin']:
 for safe in [0,8,20,33.5,34,40,59]:
  physical=safe+(inset-max(0,safe))
  assert abs(physical-20)<1e-8
 print('SOURCE MATH: 7 safe-area sizes -> 20pt physical bottom; 33.5pt measured gap -> -13.5pt correction')
for n,ok in checks.items():print(('PASS' if ok else 'FAIL'),n)
print(f'{sum(checks.values())}/{len(checks)} source contracts; native optical geometry pending')
sys.exit(not all(checks.values()))
