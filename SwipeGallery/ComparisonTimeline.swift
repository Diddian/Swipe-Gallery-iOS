import Foundation

/// A single, frame-quantized timing contract for preview and MP4 export.
/// Durations are expressed in seconds; export always samples at 30 fps.
struct ComparisonTimeline: Sendable {
    struct Settings: Codable, Equatable, Sendable {
        static let durationRange: ClosedRange<Double> = 0...30
        static let fadeDurationRange: ClosedRange<Double> = (1.0 / 30.0)...30
        static let opacityRange: ClosedRange<Double> = 0.4...0.6

        var baseHold: Double
        var fadeToBlend: Double
        var blendOpacity: Double
        var blendHold: Double
        var fadeToFull: Double
        var fullHold: Double
        var fadeBack: Double

        init(
            baseHold: Double = 0.9,
            fadeToBlend: Double = 0.24,
            blendOpacity: Double = 0.5,
            blendHold: Double = 6,
            fadeToFull: Double = 0.32,
            fullHold: Double = 1,
            fadeBack: Double = 0.16
        ) {
            self.baseHold = baseHold
            self.fadeToBlend = fadeToBlend
            self.blendOpacity = blendOpacity
            self.blendHold = blendHold
            self.fadeToFull = fadeToFull
            self.fullHold = fullHold
            self.fadeBack = fadeBack
        }

        private enum CodingKeys: String, CodingKey {
            case baseHold, fadeToBlend, blendOpacity, blendHold, fadeToFull, fullHold, fadeBack
        }

        // Old/incomplete settings preserve existing fields and default new fields.
        init(from decoder: Decoder) throws {
            let values = try decoder.container(keyedBy: CodingKeys.self)
            func value(_ key: CodingKeys, _ fallback: Double) -> Double {
                (try? values.decode(Double.self, forKey: key)) ?? fallback
            }
            self = Settings(
                baseHold: value(.baseHold, 0.9),
                fadeToBlend: value(.fadeToBlend, 0.24),
                blendOpacity: value(.blendOpacity, 0.5),
                blendHold: value(.blendHold, 6),
                fadeToFull: value(.fadeToFull, 0.32),
                fullHold: value(.fullHold, 1),
                fadeBack: value(.fadeBack, 0.16)
            ).normalized
        }

        var normalized: Settings {
            func bounded(_ value: Double, in range: ClosedRange<Double>, fallback: Double) -> Double {
                guard value.isFinite else { return fallback }
                return min(range.upperBound, max(range.lowerBound, value))
            }
            return Settings(
                baseHold: bounded(baseHold, in: Self.durationRange, fallback: 0.9),
                fadeToBlend: bounded(fadeToBlend, in: Self.fadeDurationRange, fallback: 0.24),
                blendOpacity: bounded(blendOpacity, in: Self.opacityRange, fallback: 0.5),
                blendHold: bounded(blendHold, in: Self.durationRange, fallback: 6),
                fadeToFull: bounded(fadeToFull, in: Self.fadeDurationRange, fallback: 0.32),
                fullHold: bounded(fullHold, in: Self.durationRange, fallback: 1),
                fadeBack: bounded(fadeBack, in: Self.fadeDurationRange, fallback: 0.16)
            )
        }
    }

    enum Phase: Int, CaseIterable, Sendable {
        case baseHold, fadeToBlend, blendHold, fadeToFull, fullHold, fadeBack
    }

    let settings: Settings
    let framesPerSecond = 30
    private let phaseFrames: [Int]

    init(settings: Settings = .init()) {
        let s = settings.normalized
        self.settings = s
        func frames(_ duration: Double, minimum: Int = 0) -> Int {
            max(minimum, Int((duration * 30).rounded()))
        }
        // Even when baseHold is zero, one frame of A is mandatory for a
        // seamless loop. Fade phases always have at least one endpoint frame.
        phaseFrames = [
            frames(s.baseHold, minimum: 1),
            frames(s.fadeToBlend, minimum: 1),
            frames(s.blendHold),
            frames(s.fadeToFull, minimum: 1),
            frames(s.fullHold),
            frames(s.fadeBack, minimum: 1)
        ]
    }

    var frameCount: Int { phaseFrames.reduce(0, +) }
    var duration: Double { Double(frameCount) / Double(framesPerSecond) }

    /// The duration of a phase as actually sampled, not its unquantized slider value.
    func frameCount(for phase: Phase) -> Int { phaseFrames[phase.rawValue] }

    func time(forFrame index: Int) -> Double {
        Double(clampedFrame(index)) / Double(framesPerSecond)
    }

    func phase(atFrame index: Int) -> Phase { position(atFrame: index).phase }

    func opacity(atFrame index: Int) -> Double {
        let p = position(atFrame: index)
        let blend = settings.blendOpacity
        switch p.phase {
        case .baseHold: return 0
        case .fadeToBlend: return interpolation(from: 0, to: blend, position: p.offset, count: p.count)
        case .blendHold: return blend
        case .fadeToFull: return interpolation(from: blend, to: 1, position: p.offset, count: p.count)
        case .fullHold: return 1
        case .fadeBack: return interpolation(from: 1, to: 0, position: p.offset, count: p.count)
        }
    }

    /// For an elapsed playback clock, repeat at exactly the exported video
    /// duration. Invalid/negative clocks resolve to the original photo.
    func opacity(atTime time: Double) -> Double {
        guard time.isFinite, time >= 0 else { return 0 }
        let wrapped = time.truncatingRemainder(dividingBy: duration)
        // The small tolerance avoids a one-frame lag at floating-point
        // representations of exact frame boundaries (e.g. 7 / 30).
        let index = min(frameCount - 1, Int((wrapped * Double(framesPerSecond) + 1e-9).rounded(.down)))
        return opacity(atFrame: index)
    }

    private func clampedFrame(_ index: Int) -> Int { min(frameCount - 1, max(0, index)) }

    private func position(atFrame index: Int) -> (phase: Phase, offset: Int, count: Int) {
        var offset = clampedFrame(index)
        for phase in Phase.allCases {
            let count = frameCount(for: phase)
            if offset < count { return (phase, offset, count) }
            offset -= count
        }
        // Unreachable with six fixed phases and positive frameCount.
        return (.fadeBack, phaseFrames[Phase.fadeBack.rawValue] - 1, phaseFrames[Phase.fadeBack.rawValue])
    }

    private func interpolation(from: Double, to: Double, position: Int, count: Int) -> Double {
        // Previous phase supplies the start, this phase supplies its exact end.
        if position + 1 >= count { return to }
        let t = Double(position + 1) / Double(count)
        let eased = t * t * (3 - 2 * t)
        return from + (to - from) * eased
    }
}


/// Local user preferences, independent of Photos and any review ledger.
enum ComparisonPreferences {
    static let timingKey = "comparisonVideoTiming.v1"
    static let skipConfirmationKey = "comparisonSkipPairConfirmation"
    // The interactive editor deliberately caps fade sliders at 2 seconds;
    // the underlying export model remains independently bounded at 30.
    static let timingFadeRange: ClosedRange<Double> = (1.0 / 30.0)...2

    private static func normalizedForControls(_ settings: ComparisonTimeline.Settings) -> ComparisonTimeline.Settings {
        var value = settings.normalized
        value.fadeToBlend = min(timingFadeRange.upperBound, value.fadeToBlend)
        value.fadeToFull = min(timingFadeRange.upperBound, value.fadeToFull)
        value.fadeBack = min(timingFadeRange.upperBound, value.fadeBack)
        return value
    }

    static func loadTiming(from defaults: UserDefaults = .standard) -> ComparisonTimeline.Settings {
        guard let data = defaults.data(forKey: timingKey),
              let settings = try? JSONDecoder().decode(ComparisonTimeline.Settings.self, from: data)
        else { return .init() }
        return normalizedForControls(settings)
    }

    static func saveTiming(_ settings: ComparisonTimeline.Settings, to defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(normalizedForControls(settings)) else { return }
        defaults.set(data, forKey: timingKey)
    }
}

/// A deliberate hold starts at B; travel in either horizontal direction from
/// that point reduces opacity, and returning toward the origin restores B.
/// At least one reachable edge reaches A even on narrow viewports or edge taps.
/// Releasing/cancelling always returns to A.
struct ComparisonScrubState: Equatable, Sendable {
    private var startX: Double?
    private var travel: Double = 1
    private var width: Double = 1
    private(set) var opacity: Double?

    /// Preserve the original quick fade on entry/release, while live
    /// horizontal changes and deterministic playback follow samples directly.
    static func shouldAnimateTransition(animationsAllowed: Bool, wasHolding: Bool, isHolding: Bool) -> Bool {
        animationsAllowed && !(wasHolding && isHolding)
    }

    mutating func begin(x: Double, viewportWidth: Double) {
        guard x.isFinite, viewportWidth.isFinite, viewportWidth > 0 else { cancel(); return }
        width = viewportWidth
        let origin = min(width, max(0, x))
        startX = origin
        let farthestEdge = max(origin, width - origin)
        travel = min(max(80, width * 0.45), farthestEdge)
        opacity = 1
    }

    mutating func move(x: Double) {
        guard let startX, x.isFinite else { return }
        let position = min(width, max(0, x))
        opacity = min(1, max(0, 1 - abs(position - startX) / travel))
    }

    mutating func cancel() {
        startX = nil
        opacity = nil
    }
}
