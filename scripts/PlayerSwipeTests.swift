import Foundation
#if canImport(CoreGraphics)
import CoreGraphics
#endif

@main
enum PlayerSwipeTests {
    static func main() {
        let phone = CGSize(width: 390, height: 844)
        let bounds = CGRect(x: 0, y: 54, width: 390, height: 756)

        func intent(_ x: CGFloat, _ y: CGFloat, _ dx: CGFloat, _ dy: CGFloat,
                    lyrics: Bool = false, blocked: Bool = false) -> PlayerSwipe {
            PlayerSwipe.intent(start: CGPoint(x: x, y: y), delta: CGSize(width: dx, height: dy),
                               bounds: bounds,
                               artwork: CGRect(x: 0, y: -54, width: 390, height: 446),
                               rail: CGRect(x: 24, y: 545, width: 342, height: 45),
                               lyrics: lyrics, blocked: blocked)
        }

        // The artist label starts inside the edge strip. Once locked, lateral
        // distance must still drive the vertical offset on a diagonal path.
        let edge = intent(30, 530, 14, 3)
        precondition(edge == .edgeBack)
        precondition(edge.travel(CGSize(width: 80, height: 170)) == 80)
        precondition(edge.travel(CGSize(width: 18, height: 200)) == 18)
        precondition(intent(5, 340, 30, 1, lyrics: true) == .edgeBack)
        precondition(intent(10, 715, 55, 0, blocked: true) == .ignore)
        precondition(intent(6, 220, 35, 4, blocked: true) == .ignore)
        precondition(intent(125, 250, 4, 42, lyrics: true) == .ignore)
        precondition(intent(135, 660, 52, 2) == .ignore)
        precondition(intent(150, 340, 74, 2) == .skip)
        precondition(intent(150, 340, -75, 2) == .skip)
        precondition(intent(20, 230, 3, 21) == .pullDown)
        precondition(PlayerSwipe.pullDown.travel(CGSize(width: 3, height: 76)) == 76)

        // Measured controls, not a bottom-height estimate. Include the left
        // end of the rail before its own zero-distance drag has begun.
        for y: CGFloat in [460, 530, 580, 610, 660, 715, 780] {
            for x: CGFloat in [45, 96, 195, 300, 350] {
                precondition(intent(x, y, 80, 2) == .ignore)
                precondition(intent(x, y, -80, 2) == .ignore)
                precondition(intent(x, y, 2, 80) == .ignore)
            }
        }
        precondition(intent(24, 599, 72, 1) == .ignore)
        precondition(intent(30, 620, 72, 1) == .ignore)
        precondition(intent(30, 620, 72, 1, lyrics: true) == .ignore)
        precondition(intent(12, 620, 72, 1) == .edgeBack)
        precondition(intent(30, 715, 72, 1) == .edgeBack)
        precondition(intent(30, 715, 3, 74) == .ignore)
        let wide = CGRect(x: 59, y: 0, width: 726, height: 369)
        for x: CGFloat in [450, 600, 740] {
            let axis = PlayerSwipe.intent(start: CGPoint(x: x, y: 95),
                delta: CGSize(width: 75, height: 1), bounds: wide,
                artwork: CGRect(x: 0, y: 0, width: 305, height: 305),
                rail: .zero, lyrics: false, blocked: false)
            precondition(axis == .ignore)
        }
        precondition(PlayerSwipe.intent(start: CGPoint(x: 195, y: 250),
            delta: CGSize(width: -75, height: 1), bounds: wide,
            artwork: CGRect(x: 0, y: 0, width: 305, height: 305),
            rail: .zero, lyrics: false, blocked: false) == .skip)

        for distance: CGFloat in [-1, 0, 8, 32, 64, 105, 390, 844] {
            let right = edge.travel(CGSize(width: distance, height: 0))
            let down = PlayerSwipe.pullDown.travel(CGSize(width: 0, height: distance))
            let radius = PlayerSwipe.topRadius(for: right)
            precondition(radius == PlayerSwipe.topRadius(for: down))
            precondition((0...32).contains(radius))
            precondition(distance <= 0 ? radius == 0 : radius > 0)
        }
        precondition(PlayerSwipe.topRadius(for: 32) == 16)
        precondition(PlayerSwipe.topRadius(for: 105) == 32)
        precondition(PlayerSwipe.topRadius(for: PlayerSwipe.skip.travel(phone)) == 0)

        func closes(_ dx: CGFloat, _ dy: CGFloat, _ vx: CGFloat, _ vy: CGFloat) -> Bool {
            edge.shouldDismiss(translation: CGSize(width: dx, height: dy),
                               velocity: CGSize(width: vx, height: vy), viewport: phone)
        }

        precondition(!closes(55, 0, 0, 0))
        precondition(!closes(18, 1, 1100, 10))
        precondition(!closes(70, 0, 0, 1900))
        precondition(closes(55, 0, 700, -1000))
        precondition(closes(110, 0, 0, 0))
        precondition(!closes(150, 5, -600, 0))
        precondition(PlayerSwipe.pullDown.shouldDismiss(translation: CGSize(width: 0, height: 200),
                                                       velocity: .zero, viewport: phone))
        for size in [phone, CGSize(width: 844, height: 390), CGSize(width: 1024, height: 1366)] {
            for gesture in [PlayerSwipe.ignore, .skip] {
                precondition(!gesture.shouldDismiss(translation: size, velocity: size, viewport: size))
            }
            for distance in stride(from: CGFloat(0), through: size.height, by: 20) {
                for target in [CGFloat(0), size.height] {
                    for speed: CGFloat in [-3600, -500, 0, 500, 3600] {
                        let t = PlayerSwipe.timing(from: distance, to: target, velocity: speed)
                        precondition(t.duration > 0 && t.duration <= 0.34)
                        precondition((0...1).contains(t.tangent))
                    }
                }
            }
        }
        print("Player swipe, pull, reversal and release timing checks passed")
    }
}
