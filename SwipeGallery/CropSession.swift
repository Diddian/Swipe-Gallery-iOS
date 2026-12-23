import Foundation
import CoreGraphics

enum CropRatio: String, CaseIterable {
    case twoThree, fourFive, threeFour, twoOne, sixteenNine, square, fiveSeven, threeFive

    func sides(landscape: Bool) -> (width: Int, height: Int) {
        let portrait: (Int, Int)
        switch self {
        case .twoThree: portrait = (2, 3)
        case .fourFive: portrait = (4, 5)
        case .threeFour: portrait = (3, 4)
        case .twoOne: portrait = (1, 2)
        case .sixteenNine: portrait = (9, 16)
        case .square: portrait = (1, 1)
        case .fiveSeven: portrait = (5, 7)
        case .threeFive: portrait = (3, 5)
        }
        return landscape ? (portrait.1, portrait.0) : portrait
    }
}

enum CropFrameMode: CaseIterable {
    case locked, freeform, original

    var label: String {
        switch self {
        case .locked: "Lock ratio"
        case .freeform: "Freeform"
        case .original: "Original"
        }
    }

    var next: Self {
        switch self {
        case .locked: .freeform
        case .freeform: .original
        case .original: .locked
        }
    }
}

struct CropPlacement: Equatable {
    var ratio: CropRatio = .twoThree
    var mode: CropFrameMode = .locked
    var customAspect: CGFloat?
    var freeformImageZoom: CGFloat?
    var quarterTurns = 0
    var landscape = false
    var center = CGPoint(x: 0.5, y: 0.5)
    var zoom: CGFloat = 1
}

/// Durable dispatch guards, independent of review decisions and thumbnails.
struct PhotoCropReceipts: Codable {
    private var pending: Set<String> = []

    func blocks(_ exactSource: String) -> Bool { pending.contains(exactSource) }

    @discardableResult
    mutating func reserve(_ exactSource: String) -> Bool {
        guard !exactSource.isEmpty else { return false }
        return pending.insert(exactSource).inserted
    }

    @discardableResult
    mutating func clear(_ exactSource: String) -> Bool {
        pending.remove(exactSource) != nil
    }
}

struct CropSession {
    let assetID: String
    let sourceFingerprint: String
    let sessionID = UUID()
    var sourceSize: CGSize {
        didSet { constrainCenter() }
    }
    private(set) var placement = CropPlacement()
    private var undoStack: [CropPlacement] = []

    init(assetID: String, sourceSize: CGSize, sourceFingerprint: String = "") {
        self.assetID = assetID
        self.sourceFingerprint = sourceFingerprint
        self.sourceSize = sourceSize
        placement.landscape = sourceSize.width >= sourceSize.height
    }

    /// A Photos item can retain its identifier while its rendered source changes.
    func acceptsSource(assetID: String, fingerprint: String) -> Bool {
        self.assetID == assetID && !sourceFingerprint.isEmpty && sourceFingerprint == fingerprint
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canFlipOrientation: Bool { placement.mode == .locked && placement.ratio != .square }
    var orientationLabel: String { placement.landscape ? "Landscape" : "Portrait" }
    var ratioSides: (width: Int, height: Int)? {
        guard placement.mode == .locked else { return nil }
        return placement.ratio.sides(landscape: placement.landscape)
    }

    var mediaZoom: CGFloat { placement.mode == .freeform ? placement.freeformImageZoom ?? placement.zoom : placement.zoom }

    var aspect: CGFloat {
        aspect(for: placement)
    }

    var presetLabel: String {
        let sides = placement.ratio.sides(landscape: placement.landscape)
        return "\(sides.width):\(sides.height)"
    }

    /// For an unlocked frame the top tool previews what its next tap applies.
    /// The lower mode control continues to describe the actual frame.
    var templateControlLabel: String {
        if placement.mode == .locked { return presetLabel }
        let next = nextTemplate
        let sides = next.ratio.sides(landscape: next.landscape)
        return "\(sides.width):\(sides.height)"
    }

    var templateControlAccessibilityValue: String {
        if placement.mode == .locked { return presetLabel }
        return "\(placement.mode.label); next preset \(templateControlLabel)"
    }

    var nextOrientationLabel: String { placement.landscape ? "Portrait" : "Landscape" }

    private var nextTemplate: (ratio: CropRatio, landscape: Bool) {
        let ratios = CropRatio.allCases
        let index = ratios.firstIndex(of: placement.ratio) ?? 0
        let next = (index + 1) % ratios.count
        return (ratios[next], next == 0 ? !placement.landscape : placement.landscape)
    }

    var ratioLabel: String {
        if placement.mode == .locked { return presetLabel }
        return placement.mode == .freeform ? "Freeform" : "Original"
    }

    var selection: CGRect {
        let size = visibleSize(zoom: placement.zoom)
        return CGRect(x: placement.center.x - size.width / 2, y: placement.center.y - size.height / 2,
                      width: size.width, height: size.height)
    }

    func orientedSize(_ original: CGSize) -> CGSize {
        placement.quarterTurns.isMultiple(of: 2)
            ? original : CGSize(width: original.height, height: original.width)
    }

    mutating func cycleTemplate() {
        let previous = placement
        let next = nextTemplate
        placement.ratio = next.ratio
        placement.landscape = next.landscape
        placement.mode = .locked
        constrainCenter()
        finishStep(from: previous)
    }

    mutating func cycleFrameMode() {
        let previous = placement
        let next = placement.mode.next
        if next == .freeform {
            if placement.customAspect == nil { placement.customAspect = aspect }
            placement.freeformImageZoom = placement.zoom
        }
        placement.mode = next
        constrainCenter()
        finishStep(from: previous)
    }

    mutating func reshapeFreeform(from origin: CropPlacement, translation: CGSize, frame: CGSize) {
        guard placement.mode == .freeform, origin.mode == .freeform, origin.quarterTurns == placement.quarterTurns,
              frame.width.isFinite, frame.height.isFinite, frame.width > 0, frame.height > 0,
              translation.width.isFinite, translation.height.isFinite else { return }
        let widthScale = max(32, frame.width + 2 * translation.width) / frame.width
        let heightScale = max(32, frame.height + 2 * translation.height) / frame.height
        let initialAspect = aspect(for: origin)
        let initialSize = visibleSize(zoom: origin.zoom, aspect: initialAspect)
        placement.customAspect = min(5, max(0.2, widthScale / heightScale * initialAspect))
        let limit = visibleSize(zoom: 1)
        let desiredWidth = initialSize.width * widthScale
        let desiredHeight = initialSize.height * heightScale
        placement.zoom = min(8, max(1, min(limit.width / desiredWidth, limit.height / desiredHeight)))
        constrainCenter()
    }

    mutating func rotateClockwise() {
        let previous = placement
        placement.quarterTurns = (placement.quarterTurns + 1) % 4
        placement.center = CGPoint(x: 1 - previous.center.y, y: previous.center.x)
        placement.landscape.toggle()
        if let custom = placement.customAspect { placement.customAspect = 1 / custom }
        constrainCenter()
        finishStep(from: previous)
    }

    private func aspect(for placement: CropPlacement) -> CGFloat {
        if placement.mode == .freeform, let custom = placement.customAspect { return custom }
        if placement.mode == .locked {
            let sides = placement.ratio.sides(landscape: placement.landscape)
            return CGFloat(sides.width) / CGFloat(sides.height)
        }
        let source = orientedSize(sourceSize)
        return source.width > 0 && source.height > 0 ? source.width / source.height : 1
    }

    mutating func flipOrientation() {
        guard canFlipOrientation else { return }
        let previous = placement
        placement.landscape.toggle()
        constrainCenter()
        finishStep(from: previous)
    }

    mutating func move(from origin: CropPlacement, magnification: CGFloat, translation: CGSize, frame: CGSize) {
        guard frame.width > 0, frame.height > 0 else { return }
        placement.zoom = min(8, max(1, origin.zoom * magnification))
        if let sourceZoom = origin.freeformImageZoom, placement.mode == .freeform {
            placement.freeformImageZoom = sourceZoom * placement.zoom / origin.zoom
        }
        let visible = visibleSize(zoom: placement.zoom)
        placement.center = CGPoint(x: origin.center.x - translation.width * visible.width / frame.width,
                                   y: origin.center.y - translation.height * visible.height / frame.height)
        constrainCenter()
    }

    mutating func finishStep(from origin: CropPlacement) {
        guard origin != placement else { return }
        undoStack.append(origin)
        if undoStack.count > 30 { undoStack.removeFirst() }
    }

    mutating func undo() {
        if let previous = undoStack.popLast() {
            placement = previous
            constrainCenter()
        }
    }

    func pixelRect(in extent: CGRect) -> CGRect {
        let region = selection
        let selectedWidth = region.width * extent.width
        let selectedHeight = region.height * extent.height
        let width: CGFloat
        let height: CGFloat
        if let sides = ratioSides {
            let multiple = max(1, floor(min(selectedWidth / CGFloat(sides.width), selectedHeight / CGFloat(sides.height)) + 0.001))
            width = min(extent.width, CGFloat(sides.width) * multiple)
            height = min(extent.height, CGFloat(sides.height) * multiple)
        } else {
            width = max(1, selectedWidth.rounded())
            height = max(1, selectedHeight.rounded())
        }
        let middleX = extent.minX + region.midX * extent.width
        let middleY = extent.minY + (1 - region.midY) * extent.height
        let x = min(extent.maxX - width, max(extent.minX, (middleX - width / 2).rounded()))
        let y = min(extent.maxY - height, max(extent.minY, (middleY - height / 2).rounded()))
        return CGRect(x: x, y: y, width: width, height: height)
    }

    private func visibleSize(zoom: CGFloat, aspect: CGFloat? = nil) -> CGSize {
        let aspect = aspect ?? self.aspect
        let physical = orientedSize(sourceSize)
        let source = physical.width > 0 && physical.height > 0 ? physical.width / physical.height : 1
        return CGSize(width: min(1, aspect / source) / zoom, height: min(1, source / aspect) / zoom)
    }

    private mutating func constrainCenter() {
        let visible = visibleSize(zoom: placement.zoom)
        placement.center.x = min(1 - visible.width / 2, max(visible.width / 2, placement.center.x))
        placement.center.y = min(1 - visible.height / 2, max(visible.height / 2, placement.center.y))
    }
}

/// Crop geometry lives in the same canvas as the review image. At 1× it uses
/// the already-fitted image as its frame of reference, so entering never refits it.
struct CropGuideGeometry {
    let guide: CGRect
    let imageSize: CGSize
    let imageCenter: CGPoint

    init(session: CropSession, media: CGSize, in viewport: CGSize) {
        let fit = ReviewZoomViewport.fittedContent(media: session.orientedSize(media), in: viewport)
        let selection = session.selection
        let factor = session.mediaZoom
        let size = CGSize(width: fit.width * selection.width * factor,
                          height: fit.height * selection.height * factor)
        let center = CGPoint(x: viewport.width / 2, y: viewport.height / 2)
        guide = CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                       width: size.width, height: size.height)
        imageSize = CGSize(width: fit.width * factor, height: fit.height * factor)
        imageCenter = CGPoint(x: center.x + (0.5 - selection.midX) * imageSize.width,
                              y: center.y + (0.5 - selection.midY) * imageSize.height)
    }
}
