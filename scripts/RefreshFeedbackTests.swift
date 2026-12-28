import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
enum RefreshFeedbackTests {
    static func main() {
        for top: CGFloat in [0, 20, 59, 104] {
            for distance in -100...220 {
                let y = -top - CGFloat(distance)
                let pull = -y - top
                var state = RefreshFeedback.idle
                for _ in 0..<120 {
                    state = state.next(.drag(pull))
                    precondition(state != .refreshing)
                    precondition((state.opacity == 0) == (distance <= 52))
                    precondition((state == .ready) == (distance >= 88))
                }
                precondition(state.next(.cancel) == .idle)
                precondition(state.next(.release(pull)) == (distance >= 88 ? .refreshing : .idle))
            }
        }
        let held = RefreshFeedback.idle.next(.drag(156))
        precondition(held.next(.drag(65)).next(.release(65)) == .idle)
        precondition(held.next(.release(87)) == .idle)
        let active = held.next(.release(97))
        precondition(active == .refreshing)
        for event: RefreshFeedback.Event in [.drag(0), .release(110), .cancel] {
            precondition(active.next(event) == active)
        }
        precondition(active.next(.finish) == .idle)
        print("Pull, hold, reversal, lift-off, cancellation and single refresh checks passed")
    }
}
