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
        // The safe area covered by a full-bleed poster is independent of
        // UIScrollView.adjustedContentInset. Test actual visible distances.
        for inset: CGFloat in [0, 20, 44, 47, 59, 62, 104] {
            let layout = RefreshLayout(topInset: inset)
            let waveTop = layout.heldDistance + layout.waveOffset
            precondition(waveTop - inset == 15)
            precondition(layout.heldDistance - waveTop - layout.waveHeight == 15)
            precondition(layout.threshold == max(88, inset + 64))
            for step in 0...460 {
                let pull = CGFloat(step) / 2
                let state = RefreshFeedback.idle.next(.drag(pull), layout: layout)
                precondition(state != .refreshing)
                if state != .idle {
                    let top = pull + layout.waveOffset
                    precondition(top >= inset + 8)
                    precondition(top + layout.waveHeight <= pull - 15)
                }
                let ready = pull >= layout.threshold
                precondition((state == .ready) == ready)
                precondition(state.next(.release(pull), layout: layout) == (ready ? .refreshing : .idle))
            }
            let armed = RefreshFeedback.idle.next(.drag(layout.threshold), layout: layout)
            precondition(armed.next(.release(layout.threshold - 1), layout: layout) == .idle)
            precondition(armed.next(.drag(layout.hintDistance), layout: layout) == .idle)
            precondition(armed.next(.cancel, layout: layout) == .idle)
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
