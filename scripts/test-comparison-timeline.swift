// Run from the repository root:
// swiftc SwipeGallery/ComparisonTimeline.swift scripts/test-comparison-timeline.swift -o /tmp/comparison-timeline-tests && /tmp/comparison-timeline-tests
import Foundation

@main
struct ComparisonTimelineTests {
    static func main() throws {
        var assertions = 0
        func check(_ condition: @autoclosure () -> Bool, _ label: String) {
            assertions += 1
            precondition(condition(), label)
        }
        let timeline = ComparisonTimeline()
        check(timeline.framesPerSecond == 30, "fixed cadence")
        check(timeline.frameCount == 259, "default exact frame count")
        check(abs(timeline.duration - 259.0 / 30.0) < 1e-12, "default duration")
        check(timeline.frameCount(for: .baseHold) == 27, "base hold")
        check(timeline.frameCount(for: .fadeToBlend) == 7, "fade to blend")
        check(timeline.frameCount(for: .blendHold) == 180, "middle hold")
        check(timeline.frameCount(for: .fadeToFull) == 10, "fade to full")
        check(timeline.frameCount(for: .fullHold) == 30, "full hold")
        check(timeline.frameCount(for: .fadeBack) == 5, "return fade")
        check(timeline.opacity(atFrame: 0) == 0, "starts A")
        check(timeline.opacity(atFrame: 26) == 0, "A hold last")
        check(timeline.opacity(atFrame: 33) == 0.5, "first fade exact endpoint")
        check(timeline.opacity(atFrame: 213) == 0.5, "middle hold last")
        check(timeline.opacity(atFrame: 223) == 1, "full fade exact endpoint")
        check(timeline.opacity(atFrame: 253) == 1, "full hold last")
        check(timeline.opacity(atFrame: 258) == 0, "ends A")
        check(timeline.opacity(atTime: timeline.duration) == 0, "wraps to A")
        check(timeline.opacity(atTime: -1) == 0, "negative time")
        check(timeline.opacity(atTime: .nan) == 0, "non-finite time")
        check(timeline.opacity(atTime: .infinity) == 0, "infinite time")
        check(timeline.opacity(atFrame: Int.min) == 0 && timeline.opacity(atFrame: Int.max) == 0, "out-of-range frames")
        check(timeline.opacity(atTime: .greatestFiniteMagnitude).isFinite, "huge finite clock")
        for frame in 0..<timeline.frameCount {
            let atFrame = timeline.opacity(atFrame: frame)
            check(atFrame >= 0 && atFrame <= 1, "alpha bounded")
            check(abs(timeline.opacity(atTime: timeline.time(forFrame: frame)) - atFrame) < 1e-12,
                  "preview/export exact timestamp parity")
            if frame > 0 {
                let previous = timeline.opacity(atFrame: frame - 1)
                check(timeline.phase(atFrame: frame) == .fadeBack ? atFrame <= previous : atFrame >= previous,
                      "monotonic phase")
            }
        }

        let zero = ComparisonTimeline(settings: .init(baseHold: 0, fadeToBlend: 0, blendHold: 0,
                                                       fadeToFull: 0, fullHold: 0, fadeBack: 0))
        check(zero.frameCount == 4, "mandatory A and fade endpoint frames")
        check((0..<zero.frameCount).map { zero.opacity(atFrame: $0) } == [0, 0.5, 1, 0], "zero hold bounds")
        let extreme = ComparisonTimeline(settings: .init(baseHold: .infinity, fadeToBlend: -.infinity,
            blendOpacity: .nan, blendHold: -999, fadeToFull: .greatestFiniteMagnitude,
            fullHold: 1000, fadeBack: -0.5))
        check(extreme.settings.baseHold == 0.9 && extreme.settings.fadeToBlend == 0.24, "invalid fallbacks")
        check(extreme.settings.blendOpacity == 0.5 && extreme.settings.blendHold == 0, "invalid hold/opacity")
        check(extreme.settings.fadeToFull == 30 && extreme.settings.fullHold == 30, "maximum durations")
        check(extreme.frameCount(for: .fadeBack) == 1, "minimum fade")
        check(extreme.opacity(atFrame: 0) == 0 && extreme.opacity(atFrame: extreme.frameCount - 1) == 0, "extreme endpoints")

        let old = try JSONDecoder().decode(ComparisonTimeline.Settings.self, from: Data(#"{"blendOpacity":0.6,"blendHold":3}"#.utf8))
        check(old.blendOpacity == 0.6 && old.blendHold == 3 && old.baseHold == 0.9 && old.fullHold == 1, "old settings migration")
        let malformed = try JSONDecoder().decode(ComparisonTimeline.Settings.self,
            from: Data(#"{"blendOpacity":"bad","blendHold":-8,"fullHold":999999,"fadeBack":0}"#.utf8))
        check(malformed.blendOpacity == 0.5 && malformed.blendHold == 0 && malformed.fullHold == 30, "legacy malformed fields")
        check(abs(malformed.fadeBack - 1.0 / 30.0) < 1e-12, "decode clamps fade")
        let custom = ComparisonTimeline.Settings(baseHold: 1.2, fadeToBlend: 0.6, blendOpacity: 0.4,
            blendHold: 2, fadeToFull: 0.7, fullHold: 4, fadeBack: 0.25)
        let roundTrip = try JSONDecoder().decode(ComparisonTimeline.Settings.self, from: JSONEncoder().encode(custom))
        check(roundTrip == custom, "persistence round trip")

        print("ComparisonTimeline: \(assertions) assertions passed")
    }
}
