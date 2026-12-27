import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
enum RefreshFeedbackTests {
    static func main() {
        // Include normal scrolling, a short bounce, deliberate pull, reversal,
        // release and the inset change that follows a system refresh.
        for top: CGFloat in [0, 20, 59, 104] {
            for distance in -100...220 {
                let y = -top - CGFloat(distance)
                let pull = -y - top
                let hint = RefreshFeedback(pull: pull, dragging: true, refreshing: false)
                precondition(!hint.animates)
                precondition((0...0.8).contains(hint.opacity))
                precondition((hint.opacity == 0) == (distance <= 52))
                if distance >= 88 { precondition(hint.opacity == 0.8) }

                let released = RefreshFeedback(pull: pull, dragging: false, refreshing: false)
                precondition(released.opacity == 0 && !released.animates)
                for dragging in [true, false] {
                    let active = RefreshFeedback(pull: pull, dragging: dragging, refreshing: true)
                    precondition(active.opacity == 1 && active.animates)
                }
            }
        }
        let path: [CGFloat] = [0, 4, 40, 52, 70, 88, 70, 52, 18, 0]
        let hints = path.map { RefreshFeedback(pull: $0, dragging: true, refreshing: false).opacity }
        precondition(hints == [0, 0, 0, 0, 0.4, 0.8, 0.4, 0, 0, 0])
        print("Refresh bounce, static hint, release, cancellation and loading checks passed")
    }
}
