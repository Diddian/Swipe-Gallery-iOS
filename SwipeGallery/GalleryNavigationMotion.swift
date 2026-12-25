import Foundation
import CoreGraphics

/// Pure geometry for the single, movable selection lens. No route or persistence ownership.
/// All coordinates use the unpadded navigation row's local point space.
struct GalleryNavigationMotion: Equatable {
    struct Sample: Equatable {
        let center: CGFloat
        let candidate: Int
        let isInside: Bool
    }

    let size: CGSize
    let count: Int

    var isValid: Bool {
        count > 0 && size.width.isFinite && size.height.isFinite && size.width > 0 && size.height > 0
    }

    var slotWidth: CGFloat { isValid ? size.width / CGFloat(count) : 0 }

    func center(for index: Int) -> CGFloat {
        guard isValid else { return 0 }
        return (CGFloat(min(max(index, 0), count - 1)) + 0.5) * slotWidth
    }

    private func index(at x: CGFloat) -> Int {
        guard isValid, x.isFinite else { return 0 }
        let bounded = min(max(x, 0), size.width)
        return min(Int(bounded / slotWidth), count - 1)
    }

    /// Keep the point originally grabbed inside the capsule. Clamp its center
    /// at the two end slots while dragging outside the row.
    func sample(start: CGPoint, location: CGPoint) -> Sample? {
        guard isValid, start.x.isFinite, start.y.isFinite,
              location.x.isFinite, location.y.isFinite,
              start.x >= 0, start.x <= size.width, start.y >= 0, start.y <= size.height else { return nil }
        let origin = center(for: index(at: start.x))
        let offset = start.x - origin
        let x = min(max(location.x - offset, center(for: 0)), center(for: count - 1))
        let inside = location.x >= 0 && location.x <= size.width && location.y >= 0 && location.y <= size.height
        return Sample(center: x, candidate: index(at: x), isInside: inside)
    }

    /// Only a completed release inside the real row may request navigation.
    func release(start: CGPoint, location: CGPoint) -> Int? {
        guard let value = sample(start: start, location: location), value.isInside else { return nil }
        return value.candidate
    }

    static func moved(from start: CGPoint, to location: CGPoint) -> Bool {
        max(abs(location.x - start.x), abs(location.y - start.y)) >= 5
    }
}


/// Immutable authorization snapshot for a momentary action group. Layout or
/// action availability changes during touch invalidate the complete gesture.
struct GalleryActionReleaseContext: Equatable {
    let identity: String
    let geometry: GalleryNavigationMotion
    let enabled: [Bool]
    let identifiers: [String]

    func release(origin: Self?, start: CGPoint, location: CGPoint) -> Int? {
        guard origin == self,
              enabled.count == geometry.count, identifiers.count == geometry.count,
              let originIndex = geometry.release(start: start, location: start),
              enabled.indices.contains(originIndex), enabled[originIndex],
              let index = geometry.release(start: start, location: location),
              enabled.indices.contains(index), enabled[index] else { return nil }
        return index
    }
}
