import Foundation

/// Maps a drag through the flush, fixed-column contact sheet. It emits only
/// newly crossed, occupied tiles, even if a fast event jumps a whole column.
struct GalleryDragGrid {
    static let columnCount = 3
    let width: CGFloat
    let itemCount: Int

    private var side: CGFloat { width / CGFloat(Self.columnCount) }
    private var rows: Int { (max(0, itemCount) + Self.columnCount - 1) / Self.columnCount }

    func index(at point: CGPoint) -> Int? {
        guard width.isFinite, width > 0, point.x.isFinite, point.y.isFinite,
              point.x >= 0, point.x < width, point.y >= 0, point.y < CGFloat(rows) * side else { return nil }
        let column = min(Self.columnCount - 1, Int(point.x / side))
        let index = Int(point.y / side) * Self.columnCount + column
        return index < itemCount ? index : nil
    }

    func crossed(from start: CGPoint, to end: CGPoint) -> [Int] {
        guard width.isFinite, width > 0, itemCount > 0,
              start.x.isFinite, start.y.isFinite, end.x.isFinite, end.y.isFinite else { return [] }
        var edges: [CGFloat] = [0, 1]
        func add(_ offset: CGFloat, origin: CGFloat, span: CGFloat) {
            guard span != 0 else { return }
            let t = (offset - origin) / span
            if t > 0, t < 1 { edges.append(t) }
        }
        let dx = end.x - start.x
        let dy = end.y - start.y
        guard dx.isFinite, dy.isFinite else { return [] }
        for col in 0...Self.columnCount {
            add(CGFloat(col) * side, origin: start.x, span: dx)
        }
        let bottom = CGFloat(rows) * side
        let low = min(bottom, max(0, min(start.y, end.y)))
        let high = min(bottom, max(0, max(start.y, end.y)))
        for row in min(rows, Int(low / side))...min(rows, Int(high / side) + 1) {
            add(CGFloat(row) * side, origin: start.y, span: dy)
        }
        edges.sort()
        var seen = Set<Int>()
        var hits = [Int]()
        func append(_ point: CGPoint) {
            if let index = index(at: point), seen.insert(index).inserted { hits.append(index) }
        }
        append(start)
        for (a, b) in zip(edges, edges.dropFirst()) where b - a > 0.000001 {
            let t = (a + b) / 2
            append(CGPoint(x: start.x + dx * t, y: start.y + dy * t))
        }
        append(end)
        return hits
    }

    static func startsSelection(translation: CGPoint, velocity: CGPoint) -> Bool {
        // Initial lateral intent selects; a predominantly vertical flick is
        // still owned by the scroll view. After beginning, any angle is valid.
        let direction = hypot(translation.x, translation.y) > 1 ? translation : velocity
        return abs(direction.x) > 0 && abs(direction.x) >= abs(direction.y) * 0.85
    }
}

struct GallerySelectionStroke {
    private var visited = Set<Int>()
    private var previous: CGPoint?

    mutating func extend(to point: CGPoint, in grid: GalleryDragGrid) -> [Int] {
        let start = previous ?? point
        previous = point
        return grid.crossed(from: start, to: point).filter { visited.insert($0).inserted }
    }
}

#if canImport(UIKit)
import SwiftUI
import UIKit

/// A non-interactive marker supplies grid coordinates. The actual pan lives
/// on this ScrollView, not on each photo, so the drag survives cell reuse.
struct GallerySelectionPan: UIViewRepresentable {
    let sourceID: ObjectIdentifier
    let itemCount: Int
    let enabled: Bool
    let visit: ([Int]) -> Void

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
        private var stroke: GallerySelectionStroke?
        private var strokeWidth: CGFloat?
        private var edgeClock: CADisplayLink?
        private var edgeSpeed: CGFloat = 0

        private lazy var pan: UIPanGestureRecognizer = {
            let recognizer = UIPanGestureRecognizer(target: self, action: #selector(self.paint(_:)))
            recognizer.delegate = self
            recognizer.maximumNumberOfTouches = 1
            recognizer.cancelsTouchesInView = true
            return recognizer
        }()

        func update(_ configuration: GallerySelectionPan, marker: Marker) {
            if let old = self.configuration, old.sourceID != configuration.sourceID || !configuration.enabled {
                if self.pan.isEnabled { self.pan.isEnabled = false }
                self.endStroke()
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
            self.endStroke()
            self.pan.isEnabled = false
            self.scroll?.removeGestureRecognizer(self.pan)
            self.scroll = nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let marker, let config = self.configuration, config.enabled, !UIAccessibility.isVoiceOverRunning else { return false }
            let move = self.pan.translation(in: marker)
            let current = self.pan.location(in: marker)
            let start = CGPoint(x: current.x - move.x, y: current.y - move.y)
            let grid = GalleryDragGrid(width: marker.bounds.width, itemCount: config.itemCount)
            return grid.index(at: start) != nil
                && GalleryDragGrid.startsSelection(translation: move, velocity: self.pan.velocity(in: marker))
        }

        @objc private func paint(_ pan: UIPanGestureRecognizer) {
            guard let marker else { self.endStroke(); return }
            switch pan.state {
            case .began:
                self.stroke = GallerySelectionStroke()
                self.strokeWidth = marker.bounds.width
                let move = pan.translation(in: marker)
                let current = pan.location(in: marker)
                self.paintPoint(CGPoint(x: current.x - move.x, y: current.y - move.y))
                self.paintPoint(current)
                self.updateScroll()
            case .changed:
                self.paintPoint(pan.location(in: marker))
                self.updateScroll()
            case .ended:
                self.paintPoint(pan.location(in: marker))
                self.endStroke()
            default:
                self.endStroke()
            }
        }

        private func paintPoint(_ point: CGPoint) {
            guard let marker, let config = self.configuration, config.enabled, var path = self.stroke,
                  self.strokeWidth == marker.bounds.width else {
                self.endStroke()
                return
            }
            let hits = path.extend(to: point, in: GalleryDragGrid(width: marker.bounds.width, itemCount: config.itemCount))
            self.stroke = path
            if !hits.isEmpty { config.visit(hits) }
        }

        private func updateScroll() {
            guard let scroll, self.stroke != nil else { return }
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
            guard let scroll, let marker, self.stroke != nil else { self.stopEdgeClock(); return }
            let minY = -scroll.adjustedContentInset.top
            let maxY = max(minY, scroll.contentSize.height - scroll.bounds.height + scroll.adjustedContentInset.bottom)
            let delta = self.edgeSpeed * CGFloat(min(1.0 / 30, tick.targetTimestamp - tick.timestamp))
            let target = min(maxY, max(minY, scroll.contentOffset.y + delta))
            if target == scroll.contentOffset.y { self.stopEdgeClock(); return }
            // Capture the screen point before scrolling UIKit's content view.
            // Converting after the scroll correctly accounts for its new offset.
            let fixedPoint = self.pan.location(in: scroll.window)
            scroll.setContentOffset(CGPoint(x: scroll.contentOffset.x, y: target), animated: false)
            self.paintPoint(marker.convert(fixedPoint, from: scroll.window))
        }

        private func stopEdgeClock() {
            self.edgeClock?.invalidate()
            self.edgeClock = nil
        }

        private func endStroke() {
            self.stopEdgeClock()
            self.edgeSpeed = 0
            self.stroke = nil
            self.strokeWidth = nil
        }
    }
}
#endif
