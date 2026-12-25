"""Synthetic contrast oracle and exact passive header source contract.

This proves the mathematical fallback and source intent, not the compositor's
private photo pixels or actual native accessibility geometry.
"""
import argparse
from pathlib import Path

def relative_channel(c):
    return c / 12.92 if c <= .04045 else ((c + .055) / 1.055) ** 2.4

def luminance(rgb):
    return sum(a * relative_channel(b) for a,b in zip((.2126,.7152,.0722),rgb))

def contrast(a,b):
    x,y=sorted((luminance(a),luminance(b)))
    return (y+.05)/(x+.05)

p=argparse.ArgumentParser();p.add_argument('source',type=Path);args=p.parse_args()
s=args.source.read_text();start=s.index('// The centered title is passive');end=s.index('.padding(.horizontal, 12).padding(.top, 8)',start);title=s[start:end]
checks={
 'actual difference over rendered photo': 'title.foregroundStyle(.white).blendMode(.difference)' in title,
 'independent hollow edge': '.blendMode(.destinationOut)' in title and '.compositingGroup()' in title,
 'black and white glyph outlines': 'title.foregroundStyle(.black)' in title and 'title.foregroundStyle(.white)' in title,
 'no opaque backplate': not any(key in title for key in ['.background(', '.galleryGlass(', 'Capsule(', 'RoundedRectangle(']),
 'existing passive position': '.position(x: centerX, y: proxy.size.height / 2)' in title,
 'no new hit or AX target': title.count('.accessibilityHidden(true)') >= 2 and title.count('.allowsHitTesting(false)') >= 2,
 'original state labels': all(label in title for label in ('"A"','"B"','"Blend"','"Preview"')),
 'no photo access or sampling': not any(key in title for key in ['UIImage','CGImage','CIImage','pixelBuffer','GalleryDiagnostics.record']),
 'existing font and narrow geometry': 'min(CGFloat(84), max(1, proxy.size.width - 214))' in title and '.font(.headline.monospaced())' in title,
}
for name,passed in checks.items():print(('PASS' if passed else 'FAIL')+': '+name)
black=(0,0,0);white=(1,1,1)
# Difference adapts at both extreme values but alone has zero contrast at
# exact mid-gray. Independent edge colors are the necessary fallback.
assert contrast(black,white)==21
assert contrast((.5,.5,.5),(.5,.5,.5))==1
samples=[(i/1000,)*3 for i in range(1001)] + [(r,g,b) for r in (0,.25,.5,.75,1) for g in (0,.25,.5,.75,1) for b in (0,.25,.5,.75,1)]
worst=min(max(contrast(rgb,black),contrast(rgb,white)) for rgb in samples)
assert worst >=4.58
for rgb in (black,white,(.5,.5,.5),(.93,.91,.86)):
    diff=tuple(1-c for c in rgb)
    print(f'Synthetic {rgb}: difference contrast {contrast(rgb,diff):.2f}:1; stronger edge {max(contrast(rgb,black),contrast(rgb,white)):.2f}:1')
print(f'PASS {len(samples)} synthetic backgrounds, ideal black/white edge guarantee {worst:.3f}:1 (not actual pixel rendering)')
if not all(checks.values()):raise SystemExit(1)
