#!/usr/bin/env python3
"""Exercise the actual portable guide state on the host Swift compiler."""
from pathlib import Path
import sys, subprocess, tempfile
root=Path(sys.argv[1]) if len(sys.argv)>1 else Path(__file__).resolve().parents[1]
s=(root/"SwipeGallery/DemoGallery.swift").read_text()
start=s.index("struct DemoGuide: Equatable")
end=s.index("/// No GalleryStore",start)
harness=r'''
@main struct DemoGuideRegression {
    static func main() {
        var count = 0
        func check(_ actual: @autoclosure () -> Bool, _ subject: String) {
            guard actual() else { fatalError("FAIL: \(subject)") }
            count += 1
        }
        let review: [DemoGuide.Event] = [.queue,.keep,.zoom,.previous,.next,.info,.grid,.burst]
        let gallery: [DemoGuide.Event] = [.select,.rectangle,.compare]
        let fit = DemoGuide.MediaState(zoomed: false, ready: true)
        let magnified = DemoGuide.MediaState(zoomed: true, ready: true)
        let loading = DemoGuide.MediaState(zoomed: false, ready: false)
        var guide = DemoGuide()
        check(guide.reviewHint(media: fit, canPrevious: false, canNext: true, canBestShot: false) == .queue,"first contextual review hint")
        check(guide.reviewHint(media: loading, canPrevious: true, canNext: true, canBestShot: true) == nil,"do not teach unavailable media gestures")
        check(guide.showSwipeCue(.queue) && guide.showSwipeCue(.keep),"both initial swipe cues visible")
        check(DemoGuide.Event.queue.placement == .center && DemoGuide.Event.keep.placement == .center,"swipe toast center")
        check(DemoGuide.Event.zoom.placement == .center && DemoGuide.Event.pan.placement == .center,"media gestures center")
        check(DemoGuide.Event.previous.placement == .leading && DemoGuide.Event.next.placement == .trailing,"edge hints stay near edges")
        check(DemoGuide.Event.grid.placement == .bottomLeading && DemoGuide.Event.select.placement == .topTrailing,"hints near actual tool controls")
        check(guide.galleryHint(selecting:false, comparing:false) == .select && guide.galleryHint(selecting:true,comparing:false) == .rectangle && guide.galleryHint(selecting:false,comparing:true) == .compare,"gallery uses actual route mode")
        guide.record(.info)
        check(guide.hint(among: review) == .queue,"out-of-order action records but never forces navigation")
        guide.record(.queue)
        check(guide.hint(among: review) == .keep,"actual queue event advances to Keep")
        check(!guide.showSwipeCue(.queue) && guide.showSwipeCue(.keep),"queue cue retires independently")
        guide.record(.queue)
        check(guide.hint(among: review) == .keep,"repeated queue cannot advance unrelated hint")
        guide.record(.keep)
        check(!guide.showSwipeCue(.queue) && !guide.showSwipeCue(.keep),"both cues retire after actual decisions")
        check(guide.hint(among: review) == .zoom,"zoom next after swipe lesson")
        guide.record(.zoom)
        check(guide.reviewHint(media: magnified, canPrevious: false, canNext: true, canBestShot: false) == .pan,"pan only while actual viewport zoomed")
        check(guide.reviewHint(media: fit, canPrevious: false, canNext: true, canBestShot: false) == .next,"fit skips unavailable previous and pan")
        check(guide.reviewHint(media: fit, canPrevious: true, canNext: true, canBestShot: false) == .previous,"previous lesson recovers when actual neighbor exists")
        guide.record(.next); guide.record(.previous); guide.record(.grid)
        check(guide.reviewHint(media: fit, canPrevious: true, canNext: true, canBestShot: false) == nil,"completed review does not stall on off-screen burst or Blend")
        check(guide.reviewHint(media: fit, canPrevious: true, canNext: true, canBestShot: true) == .burst,"Best Shot lesson recovers on an eligible burst")
        check(DemoGuide.Event.grid.hint == "Tap Library in the bottom-left pill","gallery lesson points to new real dock")
        check(DemoGuide.Event.burst.hint == "Open Actions, choose Best Shot" && DemoGuide.Event.burst.placement == .bottomTrailing,"eligible burst teaches actual Actions menu")
        check(DemoGuide.Event.compare.hint == "Open Actions, choose Blend photos" && DemoGuide.Event.compare.placement == .bottomTrailing,"comparison teaches actual Actions menu")
        check(DemoGuide.Event.info.hint == "Hold the photo for information","information gesture retains hold")
        check(DemoGuide.Event.more.hint == "Swipe information upward for full metadata","information expansion teaches actual sheet")
        check(DemoGuide.Event.queue.hint == "Swipe left to queue deletion" && DemoGuide.Event.keep.hint == "Swipe right to keep","review actions remain swipe-led")
        check(!DemoGuide.Event.allCases.contains(where: { $0.hint.contains("slide to Keep") }),"removed dock action cannot be taught")
        check(guide.hint(among: gallery) == .select,"grid has its own contextual order")
        guide.record(.select); guide.record(.rectangle)
        check(guide.galleryHint(selecting: true, comparing: false) == nil,"rectangular selection complete without generic slide step")
        check(guide.galleryHint(selecting: false, comparing: false) == .compare && guide.galleryHint(selecting: false, comparing: true) == .compare,"Blend lesson appears only in gallery or picker")
        check(guide.comparisonInstruction(selectedCount: 0).text == "Choose photo A" && guide.comparisonInstruction(selectedCount: 0).placement == .center,"first picker lesson points at actual image")
        check(guide.comparisonInstruction(selectedCount: 1).text == "Choose photo B" && guide.comparisonInstruction(selectedCount: 1).placement == .center,"second picker lesson points at actual image")
        check(guide.comparisonInstruction(selectedCount: 2).text == "Tap Compare A and B" && guide.comparisonInstruction(selectedCount: 2).placement == .bottom,"ready picker lesson points at its actual enabled action")
        check(guide.galleryHint(selecting: false, comparing: true, selectedCount: 1, showsCTA: false) == .compare,"automatic mode still teaches the second photo")
        check(guide.galleryHint(selecting: false, comparing: true, selectedCount: 2, showsCTA: false) == nil,"automatic mode never shows absent Compare button guidance")
        check(guide.galleryHint(selecting: false, comparing: true, selectedCount: 2, showsCTA: true) == .compare,"manual mode teaches enabled Compare button")
        guide.toggle(); check(guide.hint(among: review) == nil,"guide can hide")
        guide.toggle(); check(guide.hint(among: review) == .queue && guide.attempted.isEmpty,"guide can replay without modifying ledger")
        for event in DemoGuide.Event.allCases { guide.record(event) }
        check(guide.hint(among: review) == nil && guide.hint(among: gallery) == nil,"all attempted hints retire")
        check(DemoGuide.Event.allCases.allSatisfy{ !$0.hint.isEmpty },"no blank guidance")
        print("PASS \(count) actual DemoGuide state cases")
    }
}
'''
with tempfile.TemporaryDirectory(prefix="swipe-demo-guide-") as d:
    p=Path(d)/"Guide.swift"; p.write_text("import Foundation\n"+s[start:end]+harness)
    executable=Path(d)/"test"
    subprocess.run(["swiftc","-parse-as-library",str(p),"-o",str(executable)],check=True)
    subprocess.run([str(executable)],check=True)
