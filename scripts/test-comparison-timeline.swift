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

        // UserDefaults round trip uses a disposable, uniquely named suite.
        let suite = "comparison-test-" + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        check(ComparisonPreferences.loadTiming(from: defaults) == .init(), "fresh defaults")
        check(!defaults.bool(forKey: ComparisonPreferences.skipConfirmationKey), "optional confirmation defaults on")
        ComparisonPreferences.saveTiming(custom, to: defaults)
        check(ComparisonPreferences.loadTiming(from: defaults) == custom, "all seven values survive reopening")
        let reopened = UserDefaults(suiteName: suite)!
        check(ComparisonPreferences.loadTiming(from: reopened) == custom, "second preference reader sees saved timing")
        ComparisonPreferences.saveTiming(.init(), to: reopened)
        check(ComparisonPreferences.loadTiming(from: defaults) == .init(), "Reset restores all seven defaults durably")
        defaults.set(Data([0xff, 0x00]), forKey: ComparisonPreferences.timingKey)
        check(ComparisonPreferences.loadTiming(from: defaults) == .init(), "invalid stored preferences safely default")
        defaults.set(Data(#"{"blendOpacity":0.55,"blendHold":8}"#.utf8), forKey: ComparisonPreferences.timingKey)
        let migrated = ComparisonPreferences.loadTiming(from: defaults)
        check(migrated.blendOpacity == 0.55 && migrated.blendHold == 8 && migrated.baseHold == 0.9,
              "partial preference migration")
        ComparisonPreferences.saveTiming(.init(baseHold: .nan, blendOpacity: 2), to: defaults)
        let normalized = ComparisonPreferences.loadTiming(from: defaults)
        check(normalized.baseHold == 0.9 && normalized.blendOpacity == 0.6, "serialize only bounded finite settings")
        defaults.set(Data(#"{"fadeToBlend":28,"fadeToFull":7,"fadeBack":3,"baseHold":24}"#.utf8), forKey: ComparisonPreferences.timingKey)
        let bounded = ComparisonPreferences.loadTiming(from: defaults)
        check(bounded.fadeToBlend == 2 && bounded.fadeToFull == 2 && bounded.fadeBack == 2 && bounded.baseHold == 24,
              "migrated values fit slider bounds without changing holds")
        ComparisonPreferences.saveTiming(.init(fadeToBlend: 19, fadeToFull: 4, fadeBack: 8), to: defaults)
        let boundedSaved = ComparisonPreferences.loadTiming(from: defaults)
        check(boundedSaved.fadeToBlend == 2 && boundedSaved.fadeToFull == 2 && boundedSaved.fadeBack == 2,
              "persisted values fit interactive limits")
        check(ComparisonTimeline(settings: .init(fadeToFull: 30)).settings.fadeToFull == 30,
              "external timeline duration contract unchanged")

        check(ComparisonScrubState.shouldAnimateTransition(animationsAllowed: true, wasHolding: false, isHolding: true), "quick fade into hold")
        check(!ComparisonScrubState.shouldAnimateTransition(animationsAllowed: true, wasHolding: true, isHolding: true), "continuous scrub direct")
        check(ComparisonScrubState.shouldAnimateTransition(animationsAllowed: true, wasHolding: true, isHolding: false), "quick return to A")
        check(ComparisonScrubState.shouldAnimateTransition(animationsAllowed: true, wasHolding: false, isHolding: false), "accessible toggle fade")
        check(!ComparisonScrubState.shouldAnimateTransition(animationsAllowed: false, wasHolding: false, isHolding: true), "reduced motion or timeline direct")

        var scrub = ComparisonScrubState()
        check(scrub.opacity == nil, "idle displays A")
        scrub.move(x: 10)
        check(scrub.opacity == nil, "movement without hold does not preview")
        scrub.begin(x: 300, viewportWidth: 400)
        check(scrub.opacity == 1, "hold displays B")
        scrub.move(x: 210)
        check(scrub.opacity == 0.5, "left drag previews 50 percent")
        scrub.move(x: 120)
        check(scrub.opacity == 0, "left drag reaches A")
        scrub.move(x: 390)
        check(scrub.opacity == 0.5, "right drag symmetrically previews 50 percent")
        scrub.move(x: 300)
        check(scrub.opacity == 1, "return to hold origin restores B")
        scrub.move(x: 255)
        check(scrub.opacity == 0.75, "reverse drag is continuous")
        scrub.move(x: .nan)
        check(scrub.opacity == 0.75, "nonfinite move cannot corrupt opacity")
        scrub.cancel()
        check(scrub.opacity == nil, "release/cancel returns to A")
        scrub.move(x: 300)
        check(scrub.opacity == nil, "cancelled gesture cannot revive on late movement")
        scrub.begin(x: .infinity, viewportWidth: 400)
        check(scrub.opacity == nil, "invalid origin rejected")
        scrub.begin(x: 0, viewportWidth: 0)
        check(scrub.opacity == nil, "unlaid viewport rejected")
        scrub.begin(x: 20, viewportWidth: 400)
        scrub.move(x: 200)
        check(scrub.opacity == 0, "near left edge can reach A by dragging right")
        scrub.move(x: 20)
        check(scrub.opacity == 1, "left-edge hold can restore B")
        scrub.begin(x: 380, viewportWidth: 400)
        scrub.move(x: 200)
        check(scrub.opacity == 0, "near right edge can reach A by dragging left")
        scrub.begin(x: 20, viewportWidth: 40)
        scrub.move(x: 10)
        check(scrub.opacity == 0.5, "narrow viewport still has usable relative travel")
        scrub.move(x: 0)
        check(scrub.opacity == 0, "narrow viewport can reach A")
        scrub.move(x: 500)
        check(scrub.opacity == 0, "offscreen motion clamps to viewport")
        scrub.cancel()
        scrub.cancel()
        check(scrub.opacity == nil, "duplicate cancellation idempotent")

        print("ComparisonTimeline: \(assertions) assertions passed")
    }
}
