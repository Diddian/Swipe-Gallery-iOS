import Foundation
import CoreGraphics

enum CropRatio: String, CaseIterable {
    case original, twoThree, fourFive, threeFour, twoOne, sixteenNine, square, fiveSeven, threeFive

    func sides(landscape: Bool) -> (width: Int, height: Int)? {
        let portrait: (Int, Int)
        switch self {
        case .original: return nil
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

struct CropPlacement: Equatable {
    var ratio: CropRatio = .twoThree
    var landscape = false
    var center = CGPoint(x: 0.5, y: 0.5)
    var zoom: CGFloat = 1
}

struct CropSession {
    let assetID: String
    let sessionID = UUID()
    var sourceSize: CGSize {
        didSet { constrainCenter() }
    }
    private(set) var placement = CropPlacement()
    private var undoStack: [CropPlacement] = []

    init(assetID: String, sourceSize: CGSize) {
        self.assetID = assetID
        self.sourceSize = sourceSize
        placement.landscape = sourceSize.width >= sourceSize.height
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canFlipOrientation: Bool { placement.ratio != .original && placement.ratio != .square }
    var orientationLabel: String { placement.landscape ? "Landscape" : "Portrait" }
    var ratioSides: (width: Int, height: Int)? {
        placement.ratio.sides(landscape: placement.landscape)
    }

    var aspect: CGFloat {
        if let ratioSides { return CGFloat(ratioSides.width) / CGFloat(ratioSides.height) }
        return sourceSize.width / sourceSize.height
    }

    var ratioLabel: String {
        if let ratioSides { return "\(ratioSides.width):\(ratioSides.height)" }
        return "Original"
    }

    var selection: CGRect {
        let size = visibleSize(zoom: placement.zoom)
        return CGRect(x: placement.center.x - size.width / 2, y: placement.center.y - size.height / 2,
                      width: size.width, height: size.height)
    }

    mutating func cycleRatio() {
        let ratios = CropRatio.allCases
        let previous = placement
        let index = ratios.firstIndex(of: placement.ratio) ?? 0
        placement.ratio = ratios[(index + 1) % ratios.count]
        constrainCenter()
        finishStep(from: previous)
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

    private func visibleSize(zoom: CGFloat) -> CGSize {
        let source = sourceSize.width / sourceSize.height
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
        let fit = ReviewZoomViewport.fittedContent(media: media, in: viewport)
        let selection = session.selection
        let factor = session.placement.zoom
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
