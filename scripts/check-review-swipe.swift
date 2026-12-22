import Foundation

@main
struct ReviewSwipeRegression {
    static func main() {
        typealias Direction = ReviewSwipePolicy.Direction
        let examples: [(String, CGFloat, CGFloat, CGFloat, CGFloat, CGFloat, Direction?)] = [
            ("compact right thumb queues with a deliberate 52 pt swipe", 363, -52, 4, -52, 4, .left),
            ("large right thumb queues with a deliberate 61 pt swipe", 428, -61, 8, -61, 8, .left),
            ("fast 30 pt right thumb flick queues", 428, -30, 8, -86, 10, .left),
            ("mirrored short flick keeps", 428, 30, -8, 86, -10, .right),
            ("large deliberate swipe still queues", 428, -105, 8, -105, 8, .left),
            ("large deliberate swipe still keeps", 428, 105, -8, 105, -8, .right),
            ("short slow brush cancels", 428, -40, 4, -47, 4, nil),
            ("very short fast brush cancels", 428, -20, 2, -105, 2, nil),
            ("exact minimum flick has to travel horizontally", 428, -28, 8, -88, 8, .left),
            ("prediction that does not reach the commit gate cancels", 428, -40, 9, -80, 9, nil),
            ("reversing a short flick cancels", 428, -33, 6, 90, 8, nil),
            ("backtracking within the same direction is not a flick", 428, -35, 4, -30, 4, nil),
            ("diagonal brush cancels even with horizontal momentum", 428, -36, 34, -104, 35, nil),
            ("vertical release momentum cancels a short flick", 428, -35, 8, -92, 82, nil),
            ("long vertical movement cancels", 428, -28, 140, -40, 160, nil),
            ("zero movement retains tap behavior", 428, 0, 0, 0, 0, nil)
        ]
        var failures = 0
        for (label, width, x, y, predictedX, predictedY, expected) in examples {
            let actual = ReviewSwipePolicy.direction(width: width, x: x, y: y,
                                                     predictedX: predictedX, predictedY: predictedY)
            if actual != expected {
                failures += 1
                print("FAIL: \(label): expected \(String(describing: expected)), got \(String(describing: actual))")
            }
        }
        guard failures == 0 else { exit(1) }
        print("PASS: \(examples.count) review swipe fixtures")
    }
}
