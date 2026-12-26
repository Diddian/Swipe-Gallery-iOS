import Foundation

/// The library fetch remains descending for the Review queue. The Library
/// displays the inverse lazily: no second materialized or sorted collection.
enum GalleryGridChronology {
    static func sourceIndex(displayIndex: Int, count: Int) -> Int {
        precondition(displayIndex >= 0 && displayIndex < count)
        return count - displayIndex - 1
    }

    /// Selected-only is a presentation projection, not a saved pinch preference.
    /// Use the actual displayed count (accessible items may differ from picks).
    static func presentationColumns(preferred: Int, selectedCount: Int?) -> Int {
        min(5, max(1, selectedCount ?? preferred))
    }

    static func columns(from baseline: Int, magnification: CGFloat) -> Int {
        guard magnification.isFinite, magnification > 0 else { return min(5, max(1, baseline)) }
        let steps = min(4, max(-4, log(Double(magnification)) / log(1.30)))
        return min(5, max(1, baseline - Int(steps.rounded(.towardZero))))
    }

    /// Map the recognizer's normalized touch origin onto the same flush
    /// contact sheet geometry as rectangular selection.
    static func focusedIndex(anchor: CGPoint, offset: CGFloat, viewport: CGSize, columns: Int, count: Int) -> Int? {
        guard anchor.x.isFinite, anchor.y.isFinite, offset.isFinite,
              anchor.x >= 0, anchor.x <= 1, anchor.y >= 0, anchor.y <= 1,
              viewport.width > 0, viewport.height > 0 else { return nil }
        let x = min(viewport.width.nextDown, anchor.x * viewport.width)
        let y = offset + anchor.y * viewport.height
        return GalleryDragGrid(width: viewport.width, itemCount: count, columns: columns).index(at: CGPoint(x: x, y: y))
    }

    static func visibleIndices(offset: CGFloat, viewport: CGSize, columns: Int, count: Int) -> ClosedRange<Int>? {
        guard (1...5).contains(columns), count > 0, viewport.width > 0, viewport.height > 0,
              viewport.width.isFinite, viewport.height.isFinite, offset.isFinite else { return nil }
        let side = viewport.width / CGFloat(columns)
        let rows = (count - 1) / columns
        let first = min(rows, max(0, Int(min(CGFloat(rows), max(0, offset) / side))))
        let end = min(rows, max(first, Int(min(CGFloat(rows), max(0, offset + viewport.height - 0.5) / side))))
        return first * columns ... min(count - 1, (end + 1) * columns - 1)
    }
}

/// Converts two corner hit cells into a rectangle on a flush contact sheet.
struct GalleryDragGrid {
    static let columnCount = 3
    let width: CGFloat
    let itemCount: Int
    var columns: Int = Self.columnCount

    private var side: CGFloat { width / CGFloat(max(1, columns)) }
    private var rows: Int { itemCount > 0 ? (itemCount - 1) / max(1, columns) + 1 : 0 }

    func index(at point: CGPoint) -> Int? {
        guard (1...5).contains(columns), width.isFinite, side > 0, point.x.isFinite, point.y.isFinite,
              point.x >= 0, point.x < width, point.y >= 0, point.y < CGFloat(rows) * side else { return nil }
        let column = min(columns - 1, Int(point.x / side))
        let index = Int(point.y / side) * columns + column
        return index < itemCount ? index : nil
    }

    struct Region: Equatable {
        let left, right, top, bottom: Int

        // Add at most four uncovered edge strips, not the whole active rectangle.
        func indices(excluding other: Self?, itemCount: Int, columns: Int = GalleryDragGrid.columnCount) -> [Int] {
            var result: [Int] = []
            func append(_ x0: Int, _ x1: Int, _ y0: Int, _ y1: Int) {
                guard x0 <= x1, y0 <= y1 else { return }
                for row in y0...y1 {
                    let rowStart = row * columns
                    let end = min(x1, itemCount - 1 - rowStart)
                    if x0 <= end {
                        for column in x0...end { result.append(rowStart + column) }
                    }
                }
            }
            guard let other else {
                append(left, right, top, bottom)
                return result
            }
            append(left, right, top, min(bottom, other.top - 1))
            append(left, right, max(top, other.bottom + 1), bottom)
            let overlapTop = max(top, other.top)
            let overlapBottom = min(bottom, other.bottom)
            append(left, min(right, other.left - 1), overlapTop, overlapBottom)
            append(max(left, other.right + 1), right, overlapTop, overlapBottom)
            return result
        }
    }

    func region(from start: CGPoint, to corner: CGPoint) -> Region? {
        guard index(at: start) != nil, corner.x.isFinite, corner.y.isFinite else { return nil }
        func cell(_ coordinate: CGFloat, count: Int) -> Int {
            if coordinate <= 0 { return 0 }
            if coordinate >= CGFloat(count) * side { return count - 1 }
            return min(count - 1, Int(coordinate / side))
        }
        let x1 = cell(start.x, count: columns)
        let x2 = cell(corner.x, count: columns)
        let y1 = cell(start.y, count: rows)
        let y2 = cell(corner.y, count: rows)
        return Region(left: min(x1, x2), right: max(x1, x2), top: min(y1, y2), bottom: max(y1, y2))
    }

    static func yieldsToScroll(translation: CGPoint) -> Bool {
        let horizontal = abs(translation.x)
        let vertical = abs(translation.y)
        let travel = hypot(horizontal, vertical)
        let lateral = acceptsSelectionDirection(horizontal: horizontal, vertical: vertical)
        // Release vertical intent immediately at five points. Slightly lateral
        // travel that cannot become selection also hands off at eight points,
        // instead of making the dependent scroll pan wait for UIKit's own slop.
        return horizontal.isFinite && vertical.isFinite && vertical >= 5 && (vertical >= horizontal || (travel >= 8 && !lateral))
    }

    static func startsSelection(translation: CGPoint, velocity: CGPoint) -> Bool {
        // Only a clearly horizontal start takes ownership. Once active, any
        // angle is valid, including vertical movement and edge auto-scroll.
        let direction = hypot(translation.x, translation.y) > 1 ? translation : velocity
        return acceptsSelectionDirection(horizontal: abs(direction.x), vertical: abs(direction.y))
    }

    private static func acceptsSelectionDirection(horizontal: CGFloat, vertical: CGFloat) -> Bool {
        return horizontal.isFinite && vertical.isFinite && horizontal > 0 && horizontal >= vertical * 1.25
    }
}

struct GallerySelectionRectangle {
    struct Delta: Equatable {
        var added: [Int] = []
        var removed: [Int] = []

        var isEmpty: Bool { added.isEmpty && removed.isEmpty }
    }

    let start: CGPoint
    private var region: GalleryDragGrid.Region?

    init(start: CGPoint) { self.start = start }

    mutating func extend(to corner: CGPoint, in grid: GalleryDragGrid) -> Delta {
        guard let next = grid.region(from: start, to: corner), next != region else { return .init() }
        let diff = Delta(
            added: next.indices(excluding: region, itemCount: grid.itemCount, columns: grid.columns),
            removed: region?.indices(excluding: next, itemCount: grid.itemCount, columns: grid.columns) ?? []
        )
        region = next
        return diff
    }

    static func updatedSelection<ID: Hashable>(
        _ current: Set<ID>, adding: Set<ID>, removing: Set<ID>, preserving initial: Set<ID>
    ) -> Set<ID> {
        var result = current
        for id in removing where !initial.contains(id) { result.remove(id) }
        result.formUnion(adding)
        return result
    }
}

/// A selection gesture is provisional until touch-up. Tokens isolate asynchronous
/// UIKit teardown from subsequent taps, batch commands and new drags.
enum GallerySelectionEvent<ID: Hashable> {
    case began(UUID)
    case changed(UUID, adding: Set<ID>, removing: Set<ID>)
    case ended(UUID)
    case cancelled(UUID)

    func map<Other: Hashable>(_ transform: (ID) -> Other) -> GallerySelectionEvent<Other> {
        switch self {
        case .began(let token): return .began(token)
        case .changed(let token, let adding, let removing):
            return .changed(token, adding: Set(adding.map(transform)), removing: Set(removing.map(transform)))
        case .ended(let token): return .ended(token)
        case .cancelled(let token): return .cancelled(token)
        }
    }
}

struct GallerySelectionPreview<ID: Hashable> {
    private struct Draft {
        let token: UUID
        let initial: Set<ID>
        var selection: Set<ID>
    }
    private var draft: Draft?
    var isActive: Bool { draft != nil }
    var selected: Set<ID>? { draft?.selection }

    mutating func begin(_ token: UUID, committed: Set<ID>) {
        draft = Draft(token: token, initial: committed, selection: committed)
    }

    mutating func change(_ token: UUID, adding: Set<ID>, removing: Set<ID>) {
        guard var current = draft, current.token == token else { return }
        current.selection = GallerySelectionRectangle.updatedSelection(
            current.selection, adding: adding, removing: removing, preserving: current.initial
        )
        draft = current
    }

    /// The caller publishes this result only for the matching valid gesture.
    mutating func finish(_ token: UUID) -> Set<ID>? {
        guard let current = draft, current.token == token else { return nil }
        draft = nil
        return current.selection
    }

    mutating func cancel(_ token: UUID) {
        if draft?.token == token { draft = nil }
    }

    /// Competing actions discard preview synchronously, not an inverse delta.
    mutating func invalidate() { draft = nil }
}

#if canImport(UIKit)
import SwiftUI
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Fail the dependent selection recognizer as soon as the touch has clear
/// scroll intent, so UIScrollView doesn't wait for a competing pan to begin.
private final class GalleryAxisSelectionPan: UIPanGestureRecognizer {
    private weak var initialTouch: UITouch?
    private var initialPoint: CGPoint?

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        if initialTouch == nil, let touch = touches.first {
            initialTouch = touch
            initialPoint = touch.location(in: nil)
        }
        super.touchesBegan(touches, with: event)
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent) {
        if state == .possible, let touch = initialTouch, touches.contains(touch), let initialPoint {
            let location = touch.location(in: nil)
            let translation = CGPoint(x: location.x - initialPoint.x, y: location.y - initialPoint.y)
            if GalleryDragGrid.yieldsToScroll(translation: translation) {
                state = .failed
                return
            }
        }
        super.touchesMoved(touches, with: event)
    }

    override func reset() {
        initialTouch = nil
        initialPoint = nil
        super.reset()
    }
}

/// A non-interactive marker supplies grid coordinates. The actual pan lives
/// on this ScrollView, not on each photo, so the drag survives cell reuse.
struct GallerySelectionPan: UIViewRepresentable {
    let sourceID: ObjectIdentifier
    let itemCount: Int
    var columns: Int = GalleryDragGrid.columnCount
    let selection: Set<String>?
    let enabled: Bool
    let publish: (GallerySelectionEvent<Int>) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> Marker {
        let marker = Marker()
        marker.isUserInteractionEnabled = false
        marker.moved = { [weak coordinator = context.coordinator, weak marker] in
            guard let marker else { return }
            coordinator?.attach(to: marker)
        }
        return marker
    }

    func updateUIView(_ marker: Marker, context: Context) { context.coordinator.update(self, marker: marker) }
    static func dismantleUIView(_ marker: Marker, coordinator: Coordinator) {
        marker.moved = nil
        coordinator.detach()
    }

    final class Marker: UIView {
        var moved: (() -> Void)?
        override func didMoveToWindow() {
            super.didMoveToWindow()
            moved?()
        }
        override func didMoveToSuperview() {
            super.didMoveToSuperview()
            moved?()
        }
    }

    @MainActor final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        private weak var marker: Marker?
        private weak var scroll: UIScrollView?
        private var configuration: GallerySelectionPan?
        private var rectangle: GallerySelectionRectangle?
        private var rectangleWidth: CGFloat?
        private var activeToken: UUID?
        private var edgeClock: CADisplayLink?
        private var edgeSpeed: CGFloat = 0

        private lazy var pan: UIPanGestureRecognizer = {
            let recognizer = GalleryAxisSelectionPan(target: self, action: #selector(self.paint(_:)))
            recognizer.delegate = self
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = true
            return recognizer
        }()

        func update(_ configuration: GallerySelectionPan, marker: Marker) {
            if let old = self.configuration, old.sourceID != configuration.sourceID || old.itemCount != configuration.itemCount || old.columns != configuration.columns || !configuration.enabled {
                self.interruptSelection()
                if self.pan.isEnabled { self.pan.isEnabled = false }
            }
            self.configuration = configuration
            self.attach(to: marker)
            self.pan.isEnabled = configuration.enabled
        }

        func attach(to marker: Marker) {
            self.marker = marker
            var ancestor = marker.superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            let target = marker.window == nil ? nil : ancestor as? UIScrollView
            guard target !== self.scroll else { return }
            self.detach()
            guard let target else { return }
            self.scroll = target
            self.pan.isEnabled = self.configuration?.enabled == true
            target.addGestureRecognizer(self.pan)
            target.panGestureRecognizer.require(toFail: self.pan)
        }

        func detach() {
            self.interruptSelection()
            self.pan.isEnabled = false
            self.scroll?.removeGestureRecognizer(self.pan)
            self.scroll = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let marker, let config = self.configuration, config.enabled, config.selection != nil,
                  !UIAccessibility.isVoiceOverRunning else { return false }
            let move = self.pan.translation(in: marker)
            let current = self.pan.location(in: marker)
            let start = CGPoint(x: current.x - move.x, y: current.y - move.y)
            let grid = GalleryDragGrid(width: marker.bounds.width, itemCount: config.itemCount, columns: config.columns)
            return grid.index(at: start) != nil
                && GalleryDragGrid.startsSelection(translation: move, velocity: self.pan.velocity(in: marker))
        }

        @objc private func paint(_ pan: UIPanGestureRecognizer) {
            guard let marker else { self.interruptSelection(); return }
            switch pan.state {
            case .began:
                guard let config = self.configuration, config.enabled, config.selection != nil else { return }
                let move = pan.translation(in: marker)
                let current = pan.location(in: marker)
                let start = CGPoint(x: current.x - move.x, y: current.y - move.y)
                let token = UUID()
                self.activeToken = token
                self.rectangle = GallerySelectionRectangle(start: start)
                self.rectangleWidth = marker.bounds.width
                config.publish(.began(token))
                self.selectRectangle(to: current)
                self.updateScroll()
            case .changed:
                self.selectRectangle(to: pan.location(in: marker))
                self.updateScroll()
            case .ended:
                self.selectRectangle(to: pan.location(in: marker))
                // selectRectangle can interrupt on a changed width; in that
                // case there is deliberately nothing left to commit.
                let token = self.activeToken
                let config = self.configuration
                self.endSelection()
                if let token, let config { config.publish(.ended(token)) }
            case .cancelled, .failed:
                self.interruptSelection()
            default:
                break
            }
        }

        private func selectRectangle(to point: CGPoint) {
            guard let marker, let config = self.configuration, config.enabled, var rectangle = self.rectangle,
                  let token = self.activeToken, self.rectangleWidth == marker.bounds.width else {
                self.interruptSelection()
                return
            }
            let grid = GalleryDragGrid(width: marker.bounds.width, itemCount: config.itemCount, columns: config.columns)
            let delta = rectangle.extend(to: point, in: grid)
            self.rectangle = rectangle
            if !delta.isEmpty { config.publish(.changed(token, adding: Set(delta.added), removing: Set(delta.removed))) }
        }

        private func updateScroll() {
            guard let scroll, self.rectangle != nil else { return }
            let viewport = scroll.bounds
            let y = self.pan.location(in: scroll).y
            let edge: CGFloat = min(45, viewport.height / 4)
            guard edge > 0 else { return }
            let top = max(0, viewport.minY + edge - y)
            let bottom = max(0, y - (viewport.maxY - edge))
            self.edgeSpeed = max(-540, min(540, (bottom - top) / edge * 540))
            if self.edgeSpeed == 0 { self.stopEdgeClock() }
            else if self.edgeClock == nil {
                let clock = CADisplayLink(target: self, selector: #selector(self.scrollEdge(_:)))
                self.edgeClock = clock
                clock.add(to: .main, forMode: .common)
            }
        }

        @objc private func scrollEdge(_ tick: CADisplayLink) {
            guard let scroll, let marker, self.rectangle != nil else { self.stopEdgeClock(); return }
            let minY = -scroll.adjustedContentInset.top
            let maxY = max(minY, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let delta = self.edgeSpeed * CGFloat(min(1.0 / 30, tick.targetTimestamp - tick.timestamp))
            let target = min(maxY, max(minY, scroll.contentOffset.y + delta))
            if target == scroll.contentOffset.y { self.stopEdgeClock(); return }
            // Capture the screen point before scrolling UIKit's content view.
            // Converting after the scroll correctly accounts for its new offset.
            let fixedPoint = self.pan.location(in: scroll.window)
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: false)
            self.selectRectangle(to: marker.convert(fixedPoint, from: scroll.window))
        }

        private func interruptSelection() {
            let token = self.activeToken
            let previous = self.configuration
            self.endSelection()
            guard let token, let previous else { return }
            // updateUIView/dismantle can be on the stack. This asynchronous
            // message may be late, but it can only discard its own preview.
            Task { @MainActor in previous.publish(.cancelled(token)) }
        }

        private func stopEdgeClock() {
            self.edgeClock?.invalidate()
            self.edgeClock = nil
        }

        private func endSelection() {
            self.stopEdgeClock()
            self.edgeSpeed = 0
            self.rectangle = nil
            self.rectangleWidth = nil
            self.activeToken = nil
        }
    }
}
#endif
