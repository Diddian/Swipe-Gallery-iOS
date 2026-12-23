import Foundation
import CoreGraphics

struct ReviewMediaTransform: Equatable {
    enum Framing: CaseIterable {
        case original, square, portrait, landscape

        var ratio: CGFloat? {
            switch self {
            case .original: nil
            case .square: 1
            case .portrait: 4.0 / 5.0
            case .landscape: 16.0 / 9.0
            }
        }

        var label: String {
            switch self {
            case .original: "Original"
            case .square: "1:1"
            case .portrait: "4:5"
            case .landscape: "16:9"
            }
        }
    }

    private(set) var quarterTurns = 0
    var framing: Framing = .original
    var isRotationOnly: Bool { quarterTurns != 0 && framing == .original }
    var hasChanges: Bool { quarterTurns != 0 || framing != .original }

    mutating func cycleFraming() {
        let options = Framing.allCases
        let index = options.firstIndex(of: framing) ?? 0
        framing = options[(index + 1) % options.count]
    }

    mutating func rotateClockwise() { quarterTurns = (quarterTurns + 1) % 4 }

    struct Output {
        let renderedSize: CGSize
        let transform: CGAffineTransform
    }

    /// The order matters: imported orientation first, user rotation second,
    /// then crop in the final display coordinate system.
    func videoGeometry(natural: CGSize, preferred: CGAffineTransform) -> Output? {
        guard natural.width.isFinite, natural.height.isFinite, natural.width >= 2, natural.height >= 2 else { return nil }
        let source = CGRect(origin: .zero, size: natural)
        let oriented = source.applying(preferred).standardized
        guard oriented.width.isFinite, oriented.height.isFinite, oriented.width >= 2, oriented.height >= 2 else { return nil }
        let upright = preferred.concatenating(CGAffineTransform(translationX: -oriented.minX, y: -oriented.minY))
        let rotation: CGAffineTransform
        switch quarterTurns {
        case 1: rotation = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 0, ty: 0)
        case 2: rotation = CGAffineTransform(a: -1, b: 0, c: 0, d: -1, tx: 0, ty: 0)
        case 3: rotation = CGAffineTransform(a: 0, b: -1, c: 1, d: 0, tx: 0, ty: 0)
        default: rotation = .identity
        }
        let rotated = CGRect(origin: .zero, size: oriented.size).applying(rotation).standardized
        guard let crop = cropRect(in: rotated.size, evenPixels: true) else { return nil }
        let correction = CGAffineTransform(translationX: -rotated.minX - crop.minX,
                                           y: -rotated.minY - crop.minY)
        return Output(renderedSize: crop.size, transform: upright.concatenating(rotation).concatenating(correction))
    }

    func cropRect(in size: CGSize, evenPixels: Bool = false) -> CGRect? {
        guard size.width.isFinite, size.height.isFinite, size.width >= 2, size.height >= 2 else { return nil }
        let ratio = framing.ratio ?? (size.width / size.height)
        let width = min(size.width, size.height * ratio)
        let height = min(size.height, size.width / ratio)
        let unit: CGFloat = evenPixels ? 2 : 1
        let w = floor(width / unit) * unit, h = floor(height / unit) * unit
        guard w >= 2, h >= 2 else { return nil }
        return CGRect(x: floor((size.width - w) / 2), y: floor((size.height - h) / 2), width: w, height: h)
    }
}

/// Inline preview requests belong to one edit, player item and retry only.
struct ReviewTransformPreviewDemand: Equatable {
    let sessionID: UUID?
    let itemID: ObjectIdentifier?
    let attempt: Int
    let foreground: Bool

    func owns(_ current: Self?, cancelled: Bool) -> Bool {
        !cancelled && sessionID != nil && foreground && self == current
    }
}

/// Tracks one explicit inline-edit copy, never the independent quick-rotate lane.
struct ReviewTransformDraftLifecycle {
    struct Attempt: Equatable {
        let session: UUID
        let edit: ReviewMediaTransform
    }

    enum Outcome: Equatable { case stale, close, keep, uncertain }
    private(set) var active: Attempt?
    private var blocked: [Attempt] = []

    func isBlocked(_ attempt: Attempt) -> Bool { blocked.contains(attempt) }

    mutating func begin(_ attempt: Attempt) -> Bool {
        guard active == nil, attempt.edit.hasChanges, !isBlocked(attempt) else { return false }
        active = attempt
        return true
    }

    mutating func complete(_ attempt: Attempt, currentSession: UUID?, saved: Bool, submitted: Bool) -> Outcome {
        guard active == attempt else { return .stale }
        active = nil
        guard currentSession == attempt.session else { return .stale }
        if saved { return .close }
        if submitted {
            blocked.append(attempt)
            return .uncertain
        }
        return .keep
    }

    mutating func discard(session: UUID) {
        blocked.removeAll { $0.session == session }
    }
}
