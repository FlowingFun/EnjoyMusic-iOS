import SwiftUI

/// Web loading.css uses four centered bars, 0.9 seconds per cycle, staggered by a quarter cycle.
struct AudioWaveView: View {
    var color: Color = .accentColor
    var height: CGFloat = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reduceMotion)) { context in
            let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
            let width = min(height * 3 / 14, 4)
            HStack(spacing: width) {
                ForEach(0..<4, id: \.self) { index in
                    let phase = cycle - Double(index) * 0.25
                    let rest = index == 1 || index == 2 ? 0.8 : 0.45
                    let scale = reduceMotion ? rest : 0.675 - 0.325 * cos(phase * 2 * .pi)
                    Capsule()
                        .fill(color)
                        .frame(width: width, height: height * CGFloat(scale))
                }
            }
            .frame(height: height)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("音频动态")
    }
}
