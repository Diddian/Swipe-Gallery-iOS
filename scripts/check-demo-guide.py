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
        let review: [DemoGuide.Event] = [.queue,.keep,.previous,.next,.zoom,.pan,.info,.more,.grid,.slide,.burst,.compare]
        let gallery: [DemoGuide.Event] = [.select,.rectangle,.slide,.compare]
        var guide = DemoGuide()
        check(guide.hint(among: review) == .queue,"first contextual review hint")
        guide.record(.info)
        check(guide.hint(among: review) == .queue,"out-of-order action records but never forces navigation")
        guide.record(.queue)
        check(guide.hint(among: review) == .keep,"actual queue event advances to Keep")
        guide.record(.queue)
        check(guide.hint(among: review) == .keep,"repeated queue cannot advance unrelated hint")
        check(guide.hint(among: gallery) == .select,"grid has its own contextual order")
        guide.record(.select); guide.record(.rectangle)
        check(guide.hint(among: gallery) == .slide,"real rectangle advances applicable hint")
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
