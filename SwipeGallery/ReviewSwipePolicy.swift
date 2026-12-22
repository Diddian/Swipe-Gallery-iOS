import Foundation

/// A horizontal review gesture can record a decision, not delete from Photos.
/// Keep the physical distance floor even if the drag's predicted endpoint is large.
enum ReviewSwipePolicy {
    enum Direction { case left, right }

    static let startDistance: CGFloat = 12
    private static let minimumFlickDistance: CGFloat = 28
    private static let minimumForwardPrediction: CGFloat = 18
    private static let extraFlickPrediction: CGFloat = 22

    static func settleDistance(width: CGFloat) -> CGFloat {
        min(64, max(50, width * 0.14))
    }

    static func displayOffset(x: CGFloat, y: CGFloat) -> CGFloat {
        isHorizontal(x: x, y: y, ratio: 1.3) ? x : 0
    }

    static func direction(width: CGFloat, x: CGFloat, y: CGFloat,
                          predictedX: CGFloat, predictedY: CGFloat) -> Direction? {
        guard isHorizontal(x: x, y: y, ratio: 1.3) else { return nil }
        let sign: CGFloat = x > 0 ? 1 : -1
        let direction: Direction = x > 0 ? .right : .left
        let settle = settleDistance(width: width)

        if abs(x) >= settle { return direction }

        // SwiftUI estimates the release endpoint from the drag's velocity. It is
        // only a supplement to a real, deliberate, same-direction thumb travel.
        let forwardPrediction = predictedX * sign
        guard abs(x) >= minimumFlickDistance,
              isHorizontal(x: predictedX, y: predictedY, ratio: 1.2),
              forwardPrediction >= settle + extraFlickPrediction,
              forwardPrediction - abs(x) >= minimumForwardPrediction else { return nil }
        return direction
    }

    private static func isHorizontal(x: CGFloat, y: CGFloat, ratio: CGFloat) -> Bool {
        x.isFinite && y.isFinite && abs(x) > abs(y) * ratio
    }
}
