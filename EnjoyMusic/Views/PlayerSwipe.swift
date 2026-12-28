import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// The player is presented from below. An edge swipe drives that same vertical
/// transition using horizontal travel, while a pull uses vertical travel.
enum PlayerSwipe: Equatable {
    case edgeBack, pullDown, skip, ignore

    static func intent(start: CGPoint, delta: CGSize, bounds: CGRect,
                       artwork: CGRect, rail: CGRect, lyrics: Bool, blocked: Bool) -> Self {
        guard !blocked else { return .ignore }
        // The drag is global, but the two frames are in the stationary
        // coordinate system of the stage, before safe-area padding.
        let point = CGPoint(x: start.x - bounds.minX, y: start.y - bounds.minY)
        // The rail owns its entire hit target, even inside the back strip.
        // Never depend on which simultaneous recognizer delivered first.
        guard !rail.contains(point) else { return .ignore }
        let horizontal = abs(delta.width) > abs(delta.height) * 1.15
        let edge = point.x < 44
        if horizontal && edge && delta.width > 0 { return .edgeBack }
        guard !lyrics, artwork.contains(point) else { return .ignore }
        if horizontal && !edge { return .skip }
        return delta.height > abs(delta.width) ? .pullDown : .ignore
    }

    func travel(_ vector: CGSize) -> CGFloat {
        switch self {
        case .edgeBack: vector.width
        case .pullDown: vector.height
        case .skip, .ignore: 0
        }
    }

    // At rest the sleeve is full bleed. As the page moves away, round just
    // the exposed edge, with the same curve for a pull and a side swipe.
    static func topRadius(for travel: CGFloat) -> CGFloat {
        min(32, max(0, travel) * 0.5)
    }

    func shouldDismiss(translation: CGSize, velocity: CGSize, viewport: CGSize) -> Bool {
        let distance = travel(translation)
        let speed = travel(velocity)
        // A deliberate reversal cancels even after crossing the threshold.
        guard speed > -350 else { return false }
        switch self {
        case .edgeBack:
            return distance >= min(96, viewport.width / 4) || (distance >= 38 && speed >= 550)
        case .pullDown:
            return distance >= min(175, viewport.height * 0.20) || (distance >= 50 && speed >= 650)
        case .skip, .ignore:
            return false
        }
    }

    struct Timing {
        let duration: Double
        let tangent: Double
    }

    /// With the first Bézier control point at x = 0.2, match its slope to
    /// the release velocity. Bound the tangent so the curve cannot overshoot.
    static func timing(from start: CGFloat, to end: CGFloat, velocity: CGFloat) -> Timing {
        let span = max(1, abs(end - start))
        let speed = max(0, end > start ? velocity : -velocity)
        let duration = min(0.34, 0.10 + sqrt(span) * 0.012) / (1 + min(speed, 2400) / 4400)
        return Timing(duration: duration, tangent: min(0.88, 0.2 * speed * duration / span))
    }
}
