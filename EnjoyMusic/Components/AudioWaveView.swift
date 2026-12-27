import SwiftUI

/// Web loading.css uses four centered bars, 0.9 seconds per cycle, staggered by a quarter cycle.
struct AudioWaveView: View {
    var color: Color = .accentColor
    var height: CGFloat = 14
    var animating = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let width = min(height * 3 / 14, 4)
        let still = reduceMotion || !animating
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: still)) { context in
            let cycle = context.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 0.9) / 0.9
            // Keep layout constant while the four bars animate.
            Canvas { graphics, size in
                for index in 0..<4 {
                    let phase = cycle - Double(index) * 0.25
                    let rest = index == 1 || index == 2 ? 0.8 : 0.45
                    let scale = still ? rest : 0.675 - 0.325 * cos(phase * 2 * .pi)
                    let bar = size.height * CGFloat(scale)
                    let rect = CGRect(x: CGFloat(2 * index) * width, y: (size.height - bar) / 2,
                                      width: width, height: bar)
                    graphics.fill(Path(roundedRect: rect, cornerRadius: width / 2), with: .color(color))
                }
            }
        }
        .frame(width: width * 7, height: height)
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

/// SwiftUI owns the refresh action, including scroll-view replacement when
/// switching tabs. The UIKit adapter only styles an existing system control.
struct WaveRefreshScrollView<Content: View>: View {
    var enabled = true
    var showsIndicators = false
    let onRefresh: @MainActor () async -> Void
    @ViewBuilder let content: Content
    @State private var refreshing = false

    var body: some View {
        if enabled {
            scroll.refreshable { await refresh() }
        } else {
            scroll
        }
    }

    private var scroll: some View {
        ScrollView(showsIndicators: showsIndicators) {
            content.background(alignment: .top) {
                if enabled {
                    WaveRefreshIndicator(refreshing: refreshing)
                        .frame(width: 1, height: 1)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
    }

    private func refresh() async {
        guard !refreshing else { return }
        refreshing = true
        defer { refreshing = false }
        let start = ContinuousClock.now
        await onRefresh()
        // Display even a fast cache hit without delaying the data itself.
        try? await Task.sleep(until: start.advanced(by: .milliseconds(350)), clock: .continuous)
    }
}

private struct WaveRefreshIndicator: UIViewRepresentable {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    let refreshing: Bool

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {
        view.color = account.accentPreset.color(for: scheme)
        view.refreshing = refreshing
        view.setNeedsLayout()
    }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView {
        var color: Color = .primary
        var refreshing = false
        private weak var scroll: UIScrollView?
        private weak var styledControl: UIRefreshControl?
        // UIKit can animate its spinner independently of tintColor on release.
        // Mask the system artwork only. The control still owns the gesture,
        // refresh action, inset animation and accessibility.
        private let spinnerMask = CALayer()
        private var previousMask: CALayer?
        private var wave: (UIView & UIContentView)?
        private var animating = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            if window == nil { detach() } else { setNeedsLayout() }
        }

        override func layoutSubviews() {
            super.layoutSubviews()
            guard window != nil else { return }
            var ancestor = superview
            while let view = ancestor, !(view is UIScrollView) { ancestor = view.superview }
            let parent = ancestor as? UIScrollView
            if parent !== scroll {
                detach()
                scroll = parent
                parent?.panGestureRecognizer.addTarget(self, action: #selector(updateWave))
            }
            updateWave()
        }

        // Observe the existing pan. Do not add a recognizer or send refresh events.
        @objc private func updateWave() {
            guard let scroll, let control = scroll.refreshControl else {
                resetControl()
                return
            }
            let feedback = RefreshFeedback(
                pull: -scroll.contentOffset.y - scroll.adjustedContentInset.top,
                dragging: scroll.panGestureRecognizer.state == .changed,
                refreshing: refreshing
            )
            if feedback.opacity == 0, wave == nil, styledControl === control { return }
            guard control.isDescendant(of: scroll) else {
                resetControl()
                return
            }
            if control !== styledControl {
                resetControl()
                styledControl = control
                previousMask = control.layer.mask
                control.layer.mask = spinnerMask
            }
            guard feedback.opacity > 0 else {
                wave?.removeFromSuperview()
                wave = nil
                return
            }
            // A drag updates only the opacity. Keep the hosting view and its
            // constraints when the static hint becomes the loading animation.
            if let wave, animating == feedback.animates {
                wave.alpha = feedback.opacity
                return
            }
            animating = feedback.animates
            let tint = color
            let configuration = UIHostingConfiguration {
                AudioWaveView(color: tint, height: 22, animating: feedback.animates)
            }.margins(.all, 0)
            if let wave {
                wave.configuration = configuration
                wave.alpha = feedback.opacity
                return
            }
            let bars = configuration.makeContentView()
            bars.alpha = feedback.opacity
            bars.backgroundColor = .clear
            bars.isUserInteractionEnabled = false
            bars.translatesAutoresizingMaskIntoConstraints = false
            // Siblings share a center, but the wave is outside the spinner mask.
            scroll.addSubview(bars)
            NSLayoutConstraint.activate([
                bars.centerXAnchor.constraint(equalTo: control.centerXAnchor),
                bars.centerYAnchor.constraint(equalTo: control.centerYAnchor),
                bars.widthAnchor.constraint(equalToConstant: 45),
                bars.heightAnchor.constraint(equalToConstant: 32)
            ])
            wave = bars
        }

        private func resetControl() {
            wave?.removeFromSuperview()
            wave = nil
            if let control = styledControl, control.layer.mask === spinnerMask {
                control.layer.mask = previousMask
            }
            previousMask = nil
            styledControl = nil
        }

        func detach() {
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(updateWave))
            resetControl()
            scroll = nil
        }
    }
}
