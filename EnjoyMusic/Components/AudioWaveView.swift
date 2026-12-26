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

// Match the final geometry before data arrives, without a timer per row.
struct LoadingRows: View {
    var count = 5
    var covers = true
    var body: some View {
        VStack(spacing: 14) {
            ForEach(0..<count, id: \.self) { i in
                HStack(spacing: EnjoyLayout.rowGap) {
                    if covers {
                        RoundedRectangle(cornerRadius: EnjoyLayout.coverRadius)
                            .frame(width: EnjoyLayout.coverSide, height: EnjoyLayout.coverSide)
                    } else {
                        Capsule().frame(width: 14, height: 12)
                    }
                    VStack(alignment: .leading, spacing: 9) {
                        Capsule().frame(maxWidth: CGFloat([152, 106, 176, 125][i % 4]), maxHeight: 13)
                            .frame(height: 13)
                        Capsule().opacity(0.65).frame(width: i.isMultiple(of: 2) ? 76 : 96, height: 10)
                    }
                    Spacer(minLength: 0)
                    Capsule().frame(width: 22, height: 6)
                }
                .frame(minHeight: 48)
            }
        }
        .foregroundStyle(Color.primary.opacity(0.085))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("正在加载")
    }
}

extension View {
    // Attach inside the scroll content so each refresh control belongs only
    // to the surrounding vertical scroll view. No competing drag recognizer.
    func waveRefresh(enabled: Bool = true, _ action: @escaping @MainActor () async -> Void) -> some View {
        background {
            if enabled { WaveRefreshAnchor(action: action).frame(width: 0, height: 0) }
        }
    }
}

private struct WaveRefreshAnchor: UIViewRepresentable {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    let action: @MainActor () async -> Void

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {
        view.action = action
        view.color = account.accentPreset.color(for: scheme)
    }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView {
        var action: (@MainActor () async -> Void)?
        var color: Color = .primary
        private weak var scroll: UIScrollView?
        private let control = UIRefreshControl()
        private var work: Task<Void, Never>?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            guard let parent = ancestor as? UIScrollView, parent !== scroll,
                  parent.refreshControl == nil else { return }
            detach()
            scroll = parent
            control.tintColor = .clear
            control.accessibilityLabel = "下拉刷新"
            control.addTarget(self, action: #selector(refresh), for: .valueChanged)
            parent.refreshControl = control
        }

        func detach() {
            work?.cancel()
            control.removeTarget(self, action: #selector(refresh), for: .valueChanged)
            if scroll?.refreshControl === control { scroll?.refreshControl = nil }
            scroll = nil
        }

        @objc private func refresh() {
            guard work == nil, let action else { return }
            let wave = UIHostingConfiguration {
                AudioWaveView(color: self.color, height: 22)
            }.margins(.all, 0).makeContentView()
            wave.backgroundColor = .clear
            wave.translatesAutoresizingMaskIntoConstraints = false
            control.addSubview(wave)
            NSLayoutConstraint.activate([
                wave.centerXAnchor.constraint(equalTo: control.centerXAnchor),
                wave.centerYAnchor.constraint(equalTo: control.centerYAnchor),
                wave.widthAnchor.constraint(equalToConstant: 44),
                wave.heightAnchor.constraint(equalToConstant: 32)
            ])
            work = Task { @MainActor [weak self] in
                let start = ContinuousClock.now
                await action()
                // Keep a cache hit perceptible without delaying the content.
                try? await Task.sleep(until: start.advanced(by: .milliseconds(350)), clock: .continuous)
                self?.control.endRefreshing()
                wave.removeFromSuperview()
                self?.work = nil
            }
        }
    }
}
