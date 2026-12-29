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

/// Observe the scroll view's own pan. A system refresh control may fire
/// before lift-off, so it must not be installed alongside this observer.
struct WaveRefreshScrollView<Content: View>: View {
    var enabled = true
    var showsIndicators = false
    var refreshInset: CGFloat = 0
    let onRefresh: @MainActor () async -> Void
    @ViewBuilder let content: Content
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var feedback: RefreshFeedback = .idle
    private var layout: RefreshLayout { RefreshLayout(topInset: refreshInset) }
    private var refreshing: Bool { feedback == .refreshing }

    var body: some View {
        ScrollView(showsIndicators: showsIndicators) {
            if enabled {
                content
                    .overlay(alignment: .top) {
                        if feedback != .idle {
                            AudioWaveView(color: account.accentPreset.color(for: scheme),
                                          height: layout.waveHeight, animating: refreshing)
                                .opacity(feedback.opacity)
                                .offset(y: layout.waveOffset)
                                .transition(.opacity)
                                .accessibilityLabel(refreshing ? "正在刷新" :
                                    (feedback == .ready ? "松开刷新" : "继续下拉"))
                                .allowsHitTesting(false)
                        }
                    }
                    .padding(.top, refreshing ? layout.heldDistance : 0)
                    .background(alignment: .top) {
                        RefreshPanObserver(refreshing: refreshing, send: update)
                            .frame(width: 1, height: 1)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
            } else {
                content
            }
        }
        .scrollBounceBehavior(.always, axes: .vertical)
        .accessibilityActions {
            if enabled {
                Button("刷新") { update(.release(layout.threshold)) }
            }
        }
        .task(id: refreshing) {
            guard refreshing, !Task.isCancelled else { return }
            let start = ContinuousClock.now
            await onRefresh()
            try? await Task.sleep(until: start.advanced(by: .milliseconds(400)), clock: .continuous)
            if !Task.isCancelled { update(.finish) }
        }
        .onDisappear { feedback = .idle }
    }

    private func update(_ event: RefreshFeedback.Event) {
        let next = feedback.next(event, layout: layout)
        guard next != feedback else { return }
        let duration = refreshing || next == .refreshing ? 0.26 : 0.12
        withAnimation(reduceMotion ? nil : .easeOut(duration: duration)) { feedback = next }
    }
}

private struct RefreshPanObserver: UIViewRepresentable {
    let refreshing: Bool
    let send: @MainActor (RefreshFeedback.Event) -> Void

    func makeUIView(context: Context) -> Anchor { Anchor() }
    func updateUIView(_ view: Anchor, context: Context) {
        view.send = send
        view.refreshing = refreshing
        view.setNeedsLayout()
    }
    static func dismantleUIView(_ view: Anchor, coordinator: ()) { view.detach() }

    final class Anchor: UIView {
        var send: (@MainActor (RefreshFeedback.Event) -> Void)?
        private weak var scroll: UIScrollView?
        private var tracking = false
        var refreshing = false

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
            guard parent !== scroll else { return }
            detach()
            scroll = parent
            parent?.panGestureRecognizer.addTarget(self, action: #selector(pan(_:)))
        }

        @objc private func pan(_ gesture: UIPanGestureRecognizer) {
            guard let scroll, gesture === scroll.panGestureRecognizer else { return }
            let pull = -scroll.contentOffset.y - scroll.adjustedContentInset.top
            switch gesture.state {
            case .began:
                let velocity = gesture.velocity(in: scroll)
                tracking = !refreshing && abs(velocity.y) >= abs(velocity.x)
            case .changed where tracking:
                send?(.drag(pull))
            case .ended where tracking:
                tracking = false
                send?(.release(pull))
            case .cancelled, .failed:
                tracking = false
                send?(.cancel)
            default: break
            }
        }

        func detach() {
            scroll?.panGestureRecognizer.removeTarget(self, action: #selector(pan(_:)))
            scroll = nil
            tracking = false
        }
    }
}
