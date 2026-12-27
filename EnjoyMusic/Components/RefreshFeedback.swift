import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// A pull can reveal a still hint. Only the native refresh action starts the wave.
struct RefreshFeedback: Equatable {
    let opacity: CGFloat
    let animates: Bool

    init(pull: CGFloat, dragging: Bool, refreshing: Bool) {
        animates = refreshing
        if refreshing {
            opacity = 1
        } else if dragging {
            // Leave ordinary overscroll alone. This range affects only the hint,
            // never the system's threshold for requesting data.
            let fraction = min(1, max(0, (pull - 52) / 36))
            opacity = 0.8 * fraction
        } else {
            opacity = 0
        }
    }
}
