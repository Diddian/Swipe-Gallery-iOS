import Foundation

@main
struct ReviewVideoSeekRegression {
    static func main() {
        var passed = 0
        func check(_ condition: @autoclosure () -> Bool, _ subject: String) {
            guard condition() else {
                FileHandle.standardError.write(Data("FAIL: \(subject)\n".utf8))
                exit(1)
            }
            passed += 1
        }

        // Baseline dispatches all 120 updates + one exact release, cancelling
        // earlier AVPlayer seeks when decoding is slower than finger motion.
        var queue = ReviewVideoSeekQueue()
        let first = queue.request(0.5, precision: .preview)!
        var dispatched = 1
        for n in 2...120 {
            if queue.request(Double(n) / 2, precision: .preview) != nil { dispatched += 1 }
        }
        check(queue.targetSeconds == 60, "display follows the newest drag target")
        check(queue.request(60, precision: .exact) == nil, "release does not interrupt the active seek")
        let final = queue.finish(first)!
        dispatched += 1
        check(final.target.seconds == 60 && final.target.precision == .exact, "exact latest release follows the active seek")
        check(queue.isSeeking && queue.targetSeconds == 60, "release stays visible until exact seek finishes")
        check(queue.finish(final) == nil && !queue.isSeeking && queue.targetSeconds == nil, "exact completion clears the transport latch")
        check(dispatched == 2, "held-flight 120-sample drag does not fan out decoder calls")

        let preview = queue.request(8, precision: .preview)!
        check(queue.request(8, precision: .exact) == nil, "end at the same time does not cancel preview")
        let exact = queue.finish(preview)!
        check(exact.target.precision == .exact && exact.target.seconds == 8,
              "an in-flight approximate seek cannot satisfy exact release")
        check(queue.request(8, precision: .preview) == nil && queue.finish(exact) == nil,
              "an in-flight exact seek already satisfies same-time preview")

        let drag = queue.request(1, precision: .preview)!
        _ = queue.request(4, precision: .exact)
        _ = queue.request(6, precision: .preview)
        _ = queue.request(10, precision: .exact)
        let latest = queue.finish(drag)!
        check(latest.target.seconds == 10 && latest.target.precision == .exact,
              "re-entry and accessibility inputs supersede stale positions")
        check(!queue.acceptsCompletion(drag) && queue.finish(drag) == nil && queue.isSeeking,
              "duplicate and out-of-order callback cannot alter newer work")

        queue.reset()
        let newCard = queue.request(4, precision: .exact)!
        check(!queue.acceptsCompletion(latest) && queue.finish(latest) == nil && queue.targetSeconds == 4,
              "callback from a departed card cannot affect a new seek")
        check(queue.finish(newCard) == nil && !queue.isSeeking, "a standalone native adjustment settles")

        let start = queue.request(3, precision: .preview)!
        _ = queue.request(7, precision: .preview)
        _ = queue.request(3, precision: .preview)
        check(queue.finish(start) == nil && !queue.isSeeking, "return to in-flight target discards stale work")

        check(queue.request(-0.2, precision: .preview) == nil, "negative seek cannot dispatch")
        check(queue.request(.nan, precision: .exact) == nil, "NaN cannot reach AVFoundation")
        check(queue.request(.infinity, precision: .exact) == nil, "infinite time cannot reach AVFoundation")
        check(ReviewVideoSeekQueue.clampedTime(-2, duration: 7) == 0, "negative timeline label is clamped")
        check(ReviewVideoSeekQueue.clampedTime(9, duration: 7) == 7, "seek cannot exceed playback duration")
        check(ReviewVideoSeekQueue.clampedTime(2, duration: .nan) == 0, "invalid asset duration is harmless")
        check(GalleryMotion.arrivalOffset(for: .previous, reduceMotion: false) == -12, "previous raster arrives from left")
        check(GalleryMotion.arrivalOffset(for: .next, reduceMotion: false) == 12, "next raster arrives from right")
        check(GalleryMotion.arrivalOffset(for: .next, reduceMotion: true) == 0, "Reduce Motion does not translate media")
        check(GalleryMotion.arrivalOffset(for: nil, reduceMotion: false) == 0, "initial loads and edits do not translate media")
        check(GalleryMotion.quickFadeSeconds == 0.14, "side browse uses the shared short timing")
        print("PASS: \(passed) native seek and directional media fixtures")
        print("Synthetic held-flight workload: 121 → \(dispatched) seek calls (60.5× fewer); not playback wall time.")
    }
}
