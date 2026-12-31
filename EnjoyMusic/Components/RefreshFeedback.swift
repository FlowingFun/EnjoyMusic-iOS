import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

/// Pages beginning below the safe area, including Home, use a zero inset.
/// Reserve extra clearance only for content extending behind the status bar.
struct RefreshLayout {
    let topInset: CGFloat
    let waveHeight: CGFloat = 22
    private let gap: CGFloat = 15

    // Position the wave relative to the moving content in every phase.
    var waveOffset: CGFloat { -(gap + waveHeight) }
    var heldDistance: CGFloat { topInset + waveHeight + 2 * gap }
    var hintDistance: CGFloat { max(52, topInset - waveOffset + 8) }
    var threshold: CGFloat { max(88, heldDistance + 12) }
}

/// Distance is the visible overscroll after rubber-banding, in points.
/// Crossing a threshold only changes the static preview. Release commits it.
enum RefreshFeedback: Equatable {
    case idle, hint, ready, refreshing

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

    func next(_ event: Event, layout: RefreshLayout = RefreshLayout(topInset: 0)) -> Self {
        if case .finish = event { return .idle }
        guard self != .refreshing else { return self }
        switch event {
        case .drag(let pull):
            if pull >= layout.threshold { return .ready }
            return pull > layout.hintDistance ? .hint : .idle
        case .release(let pull):
            // Recheck at lift-off, including a last-moment reversal.
            return pull >= layout.threshold ? .refreshing : .idle
        case .cancel, .finish: return .idle
        }
    }
}
