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
    private(set) var frameMode: CropFrameMode = .original
    private var template: Framing?
    private var freeform: CGRect?
    static let unitFrame = CGRect(x: 0, y: 0, width: 1, height: 1)
    static let minimumFrameSide: CGFloat = 0.06

    // Preserve the established programmatic preset API. The UI now uses
    // mode and template independently; no template menu represents Original.
    var framing: Framing {
        get { frameMode == .locked ? template ?? .square : .original }
        set {
            if newValue == .original { frameMode = .original }
            else { template = newValue; frameMode = .locked }
        }
    }

    var freeformRect: CGRect { freeform ?? Self.unitFrame }
    private var activeCrop: Bool {
        frameMode == .locked || (frameMode == .freeform && freeformRect != Self.unitFrame)
    }
    var isRotationOnly: Bool { quarterTurns != 0 && !activeCrop }
    var hasChanges: Bool { quarterTurns != 0 || activeCrop }

    private var nextTemplate: Framing {
        let options: [Framing] = [.square, .portrait, .landscape]
        guard let template, let index = options.firstIndex(of: template) else { return .square }
        return options[(index + 1) % options.count]
    }

    var templateControlLabel: String {
        frameMode == .locked ? framing.label : nextTemplate.label
    }

    var templateControlAccessibilityValue: String {
        frameMode == .locked ? framing.label : "\(frameMode.label); next preset \(templateControlLabel)"
    }

    mutating func cycleFraming() {
        template = nextTemplate
        frameMode = .locked
    }

    mutating func cycleFrameMode(displaySize: CGSize) {
        let next = frameMode.next
        if next == .freeform && freeform == nil {
            // The first Freeform visit starts at the currently drawn crop.
            let initial = normalizedCrop(in: displaySize) ?? Self.unitFrame
            let width = max(Self.minimumFrameSide, initial.width)
            let height = max(Self.minimumFrameSide, initial.height)
            freeform = CGRect(x: max(0, min(1 - width, initial.midX - width / 2)),
                              y: max(0, min(1 - height, initial.midY - height / 2)),
                              width: width, height: height)
        }
        if next == .locked && template == nil { template = .square }
        frameMode = next
    }

    mutating func rotateClockwise() {
        quarterTurns = (quarterTurns + 1) % 4
        if let frame = freeform {
            freeform = CGRect(x: 1 - frame.maxY, y: frame.minX, width: frame.height, height: frame.width)
        }
    }

    mutating func setFreeformRect(_ rect: CGRect) {
        guard frameMode == .freeform, rect.minX.isFinite, rect.minY.isFinite,
              rect.width.isFinite, rect.height.isFinite,
              rect.width >= Self.minimumFrameSide - 0.000001, rect.height >= Self.minimumFrameSide - 0.000001,
              rect.minX >= 0, rect.minY >= 0, rect.maxX <= 1.000001, rect.maxY <= 1.000001 else { return }
        // Preserve the supplied dimensions when the guide already fits. CGRect
        // intersection reconstructs the far edge and can introduce an ULP of
        // drift, enough to lose two pixels when an even output is floored.
        freeform = rect.maxX <= 1 && rect.maxY <= 1 ? rect.standardized : rect.intersection(Self.unitFrame)
    }

    enum Corner: String, CaseIterable, Hashable {
        case topLeft, topRight, bottomLeft, bottomRight
        var left: Bool { self == .topLeft || self == .bottomLeft }
        var top: Bool { self == .topLeft || self == .topRight }
    }

    static func resizedFreeform(_ origin: CGRect, corner: Corner, translation: CGSize) -> CGRect {
        guard translation.width.isFinite, translation.height.isFinite else { return origin }
        let minX = corner.left ? max(0, min(origin.maxX - minimumFrameSide, origin.minX + translation.width)) : origin.minX
        let minY = corner.top ? max(0, min(origin.maxY - minimumFrameSide, origin.minY + translation.height)) : origin.minY
        let maxX = corner.left ? origin.maxX : min(1, max(origin.minX + minimumFrameSide, origin.maxX + translation.width))
        let maxY = corner.top ? origin.maxY : min(1, max(origin.minY + minimumFrameSide, origin.maxY + translation.height))
        return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
    }

    static func movedFreeform(_ origin: CGRect, translation: CGSize) -> CGRect {
        guard translation.width.isFinite, translation.height.isFinite else { return origin }
        return CGRect(x: max(0, min(1 - origin.width, origin.minX + translation.width)),
                      y: max(0, min(1 - origin.height, origin.minY + translation.height)),
                      width: origin.width, height: origin.height)
    }

    /// The guide needs the full oriented source. Construct a canonical view
    /// transform so dragging its frame doesn't create a new AV composition.
    var uncroppedPresentation: Self {
        var result = Self()
        result.quarterTurns = quarterTurns
        return result
    }

    var previewPresentation: Self {
        frameMode == .freeform ? uncroppedPresentation : self
    }

    private func normalizedCrop(in size: CGSize) -> CGRect? {
        guard size.width.isFinite, size.height.isFinite, size.width >= 2, size.height >= 2 else { return nil }
        if frameMode == .freeform { return freeformRect }
        guard let ratio = framing.ratio else { return Self.unitFrame }
        let width = min(size.width, size.height * ratio) / size.width
        let height = min(size.height, size.width / ratio) / size.height
        return CGRect(x: (1 - width) / 2, y: (1 - height) / 2, width: width, height: height)
    }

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

    // Pixel flooring stays conservative for genuine fractional selections.
    // Correct only representational error around an integral coordinate: the
    // tolerance scales with the source extent to cover normalized subtraction
    // during a 90° turn, not an arbitrary geometric/pixel epsilon.
    private static func pixelFloor(_ value: CGFloat, extent: CGFloat) -> CGFloat {
        let nearest = value.rounded()
        let tolerance = max(1, max(abs(value), abs(extent))) * CGFloat.ulpOfOne * 8
        return abs(value - nearest) <= tolerance ? nearest : floor(value)
    }

    func cropRect(in size: CGSize, evenPixels: Bool = false) -> CGRect? {
        guard size.width.isFinite, size.height.isFinite, size.width >= 2, size.height >= 2 else { return nil }
        let unit: CGFloat = evenPixels ? 2 : 1
        if frameMode == .freeform {
            let frame = freeformRect
            let w = Self.pixelFloor(size.width * frame.width / unit, extent: size.width / unit) * unit
            let h = Self.pixelFloor(size.height * frame.height / unit, extent: size.height / unit) * unit
            guard w >= 2, h >= 2 else { return nil }
            let x = Self.pixelFloor(max(0, min(size.width - w, frame.minX * size.width)), extent: size.width)
            let y = Self.pixelFloor(max(0, min(size.height - h, frame.minY * size.height)), extent: size.height)
            return CGRect(x: x, y: y, width: w, height: h)
        }
        // Keep the existing centered preset rounding and rotation-only geometry.
        let ratio = framing.ratio ?? (size.width / size.height)
        let width = min(size.width, size.height * ratio)
        let height = min(size.height, size.width / ratio)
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
