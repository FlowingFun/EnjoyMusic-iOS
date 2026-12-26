import SwiftUI

struct AudioWaveView: View {
    var color: Color = .accentColor
    var height: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var animate = false

    var body: some View {
        HStack(alignment: .bottom, spacing: 2.5) {
            ForEach(0..<3, id: \.self) { index in
                Capsule()
                    .fill(color)
                    .frame(width: 2.6, height: height)
                    .scaleEffect(y: animate || reduceMotion ? scale(index) : 0.35, anchor: .bottom)
                    .animation(
                        reduceMotion ? nil : .easeInOut(duration: 0.45 + Double(index) * 0.12)
                            .repeatForever(autoreverses: true),
                        value: animate
                    )
            }
        }
        .frame(height: height, alignment: .bottom)
        .onAppear { animate = true }
    }

    private func scale(_ index: Int) -> CGFloat {
        switch index {
        case 0: return 0.72
        case 1: return 1.0
        default: return 0.84
        }
    }
}
