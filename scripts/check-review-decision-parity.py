#!/usr/bin/env python3
"""Execute the exact production decision predicate over every state combination."""
from pathlib import Path
import re, subprocess, sys, tempfile
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).absolute().parent.parent
read=lambda file:(root/"SwipeGallery"/(file+".swift")).read_text()
card,app,gesture=map(read,("ReviewCard","SwipeGalleryApp","ReviewStageGesture"))
m=re.search(r"private var canDecideMedia: Bool\s*\{([^{}]+)\}",card)
assert m,"Decision owner missing"
expr=m.group(1).strip()
source='''import Foundation
enum Panel { case none, rating }
enum Scene { case active, inactive }
struct Zoom { let isZoomed: Bool }
struct Media {
 let disabled,editing,practiceOnly,hasVisibleMedia:Bool
 let panel:Panel
 let scenePhase:Scene
 let zoom:Zoom
 var canDecideMedia: Bool { '''+expr+''' }
}
var n=0,wrong=0
for mask in 0..<128 {
 func bit(_ i:Int)->Bool { mask & (1 << i) != 0 }
 let x=Media(disabled:bit(0),editing:bit(1),practiceOnly:bit(5),hasVisibleMedia:bit(6),
             panel:bit(2) ? .rating : .none,scenePhase:bit(3) ? .inactive : .active,
             zoom:Zoom(isZoomed:bit(4)))
 let expected = !bit(0) && !bit(1) && !bit(2) && !bit(3) && !bit(4) && (bit(5) || bit(6))
 n += 1
 if x.canDecideMedia != expected {wrong += 1}
}
print("Exact production predicate: \\(n-wrong)/\\(n) state combinations")
if wrong > 0 { exit(1) }
'''
with tempfile.TemporaryDirectory(prefix="swipe-review-decision-qa-") as tmp:
    path=Path(tmp)/"decision.swift";exe=Path(tmp)/"decision";path.write_text(source)
    subprocess.run(["swiftc",str(path),"-o",str(exe)],check=True)
    completed=subprocess.run([str(exe)],capture_output=True,text=True)
    print(completed.stdout.strip())
    if completed.returncode:
        # The baseline intentionally exits nonzero; do not print crash diagnostics.
        sys.exit(1)
checks={
 "same physical decision availability":'decisionAvailable: canDecideMedia' in card and card.count('guard canDecideMedia else')==2,
 "same named accessible actions, checked at mount and invocation":card.count('if canDecideMedia {')==3 and 'Button("Keep") { if canDecideMedia { decide(.kept, photo) } }' in card and 'Button("Queue for deletion") { if canDecideMedia { decide(.queued, photo) } }' in card,
 "same physical and accessibility callback owner":'decide(direction == .right ? .kept : .queued, photo)' in card and 'decide: { action, image in submit(action, asset: asset, image: image, practiceOnly: practiceOnly) }' in app,
 "parent rechecks exact presentation before real mutation":'guard canDecideDisplayedAsset(asset, practiceOnly: false) else { return }' in app and 'displayedAsset?.fingerprint == asset.fingerprint' in app and 'reviewPresentation.isVisible(presentationKey:' in app,
 "zoomed physical gesture does not submit":'run.acceptsSingleFingerAction(zoomed: parent.zoomed)' in gesture and 'parent.decisionAvailable' in gesture,
}
for name,ok in checks.items():print(("PASS" if ok else "FAIL"),name)
print(f"{sum(checks.values())}/{len(checks)} source ownership contracts")
sys.exit(not all(checks.values()))
