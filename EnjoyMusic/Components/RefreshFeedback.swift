import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Distance is the visible overscroll after rubber-banding, in points.
/// Crossing a threshold only changes the static preview. Release commits it.
enum RefreshFeedback: Equatable {
    case idle, hint, ready, refreshing

    static let threshold: CGFloat = 88

    var opacity: Double {
        switch self {
        case .idle: 0
        case .hint: 0.4
        case .ready: 0.8
        case .refreshing: 1
        }
    }

    enum Event {
        case drag(CGFloat), release(CGFloat), cancel, finish
    }

    func next(_ event: Event) -> Self {
        if case .finish = event { return .idle }
        guard self != .refreshing else { return self }
        switch event {
        case .drag(let pull):
            if pull >= Self.threshold { return .ready }
            return pull > 52 ? .hint : .idle
        case .release(let pull):
            // Recheck at lift-off, including a last-moment reversal.
            return pull >= Self.threshold ? .refreshing : .idle
        case .cancel, .finish: return .idle
        }
    }
}
