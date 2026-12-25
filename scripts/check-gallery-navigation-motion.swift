import Foundation

@main
struct GalleryNavigationMotionRegression {
    static func main() {
        var checked = 0
        func expect(_ condition: @autoclosure () -> Bool, _ why: String) {
            checked += 1
            precondition(condition(), why)
        }
        let m = GalleryNavigationMotion(size: CGSize(width: 234, height: 50), count: 2)
        let a = CGPoint(x: 22, y: 25), b = CGPoint(x: 212, y: 25)
        expect(m.isValid, "Measured row is valid")
        expect(m.slotWidth == 117, "Equal slots")
        expect(m.center(for: 0) == 58.5 && m.center(for: 1) == 175.5, "Rest centers")
        expect(m.sample(start: a, location: a)?.center == 58.5, "Off-center grab must not jump")
        expect(m.sample(start: a, location: CGPoint(x: 60, y: 25))?.center == 96.5, "Track point delta exactly")
        expect(m.sample(start: a, location: b)?.center == 175.5, "Clamp to last slot")
        expect(m.sample(start: b, location: a)?.center == 58.5, "Clamp reverse")
        expect(m.release(start: a, location: a) == 0, "Review tap")
        expect(m.release(start: b, location: b) == 1, "Gallery tap")
        expect(m.release(start: b, location: a) == 0, "Gallery to Review")
        expect(m.release(start: a, location: b) == 1, "Review to Gallery")
        expect(m.release(start: b, location: CGPoint(x: -1, y: 25)) == nil, "Cancel left")
        expect(m.release(start: a, location: CGPoint(x: 235, y: 25)) == nil, "Cancel right")
        expect(m.release(start: b, location: CGPoint(x: 22, y: -1)) == nil, "Cancel above")
        expect(m.release(start: a, location: CGPoint(x: 212, y: 51)) == nil, "Cancel below")
        expect(m.release(start: CGPoint(x: -1, y: 25), location: b) == nil, "No gesture captured from outside")
        expect(m.release(start: a, location: CGPoint(x: CGFloat.nan, y: 25)) == nil, "Reject nonfinite")
        expect(GalleryNavigationMotion(size: CGSize(width: 0, height: 0), count: 2).release(start: a, location: b) == nil, "Unmeasured layout cannot navigate")
        expect(GalleryNavigationMotion(size: CGSize(width: 234, height: 50), count: 0).sample(start: a, location: b) == nil, "Empty layout safe")
        expect(!GalleryNavigationMotion.moved(from: a, to: CGPoint(x: 26.9, y: 25)), "Tap is not drag")
        expect(GalleryNavigationMotion.moved(from: a, to: CGPoint(x: 27, y: 25)), "Motion threshold")
        for width in [CGFloat(112), 234, 300, 401] {
            for count in [2,3,4,5] {
                let box = GalleryNavigationMotion(size: CGSize(width: width, height: 68), count: count)
                for source in 0..<count {
                    for target in 0..<count {
                        let p = CGPoint(x: box.center(for: source), y: 34)
                        let q = CGPoint(x: box.center(for: target), y: 34)
                        expect(box.release(start: p, location: q) == target, "Every slot transition across width/count tiers")
                        expect(box.sample(start: p, location: p)?.center == box.center(for: source), "Stable origin")
                    }
                }
            }
        }
        print("\(checked) gallery navigation motion checks passed")
    }
}
