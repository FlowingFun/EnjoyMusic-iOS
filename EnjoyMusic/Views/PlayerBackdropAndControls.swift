import SwiftUI
import UIKit

// MARK: - Ambient Flowing Player Backdrop (1:1 with frontend/mobile.css + styles.css + app.js)

struct PlayerBackdropState: Equatable {
    let key: String
    let isLight: Bool
    let isImmersive: Bool
    let topHex: String
    let bottomHex: String
    let hasTexture: Bool
    let textureImage: UIImage?
    let coverImage: UIImage?

    static func == (lhs: PlayerBackdropState, rhs: PlayerBackdropState) -> Bool {
        lhs.key == rhs.key
            && lhs.isLight == rhs.isLight
            && lhs.isImmersive == rhs.isImmersive
            && lhs.topHex == rhs.topHex
            && lhs.bottomHex == rhs.bottomHex
            && lhs.hasTexture == rhs.hasTexture
            && lhs.textureImage === rhs.textureImage
            && lhs.coverImage === rhs.coverImage
    }
}

/// Replicates `.player-sky` + `.player-backdrop` with:
/// - Server-precomputed blurred color texture (`coverStyle.classic.{dark,light}.background`)
/// - Immersive mode diffused full-bleed artwork (`blur 36`, `saturation 0.83`, `opacity 0.72`)
/// - 38s `artwork-flow` drift/scale/rotation that pauses immediately when playback pauses
/// - 1100ms crossfade between songs of the same tone (`frontend/app.js` line 197)
/// - 320ms smooth veil transitions between cover view and full-screen lyrics (`mobile.css` lines 1217-1233)
struct PlayerSkyBackdrop: View {
    let current: PlayerBackdropState
    let isPlaying: Bool
    let showFullLyrics: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: PlayerBackdropState?
    @State private var outgoing: PlayerBackdropState?
    @State private var incomingOpacity: Double = 1.0
    @State private var flowSeconds: Double = 0
    @State private var lastTickDate: Date?

    var body: some View {
        let active = displayed ?? current
        TimelineView(.animation(minimumInterval: 1.0 / 30.0, paused: !isPlaying || reduceMotion)) { timeline in
            let elapsed = effectiveFlowTime(at: timeline.date)
            ZStack {
                if let outgoing {
                    backdropLayer(for: outgoing, flowTime: elapsed)
                }
                backdropLayer(for: active, flowTime: elapsed)
                    .opacity(incomingOpacity)

                // Immersive bottom control veil (`.player-sky::before`, fades out in full lyrics)
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: .clear, location: 0.26),
                        .init(color: Color(red: 10 / 255, green: 8 / 255, blue: 16 / 255).opacity(0.37), location: 0.55),
                        .init(color: Color(red: 10 / 255, green: 8 / 255, blue: 16 / 255).opacity(0.37), location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .opacity(active.isImmersive && !showFullLyrics ? 1.0 : 0.0)
                .animation(.easeOut(duration: 0.32), value: showFullLyrics)
                .animation(.easeOut(duration: 0.32), value: active.isImmersive)

                // Full-screen lyrics contrast veil (`.player-sky::after`, fades in over 320ms)
                LinearGradient(
                    stops: [
                        .init(color: Color(red: 8 / 255, green: 12 / 255, blue: 20 / 255).opacity(0.18), location: 0.0),
                        .init(color: Color(red: 8 / 255, green: 12 / 255, blue: 20 / 255).opacity(0.29), location: 0.57),
                        .init(color: Color(red: 8 / 255, green: 12 / 255, blue: 20 / 255).opacity(0.42), location: 1.0),
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
                .opacity(showFullLyrics ? 1.0 : 0.0)
                .animation(.easeOut(duration: 0.32), value: showFullLyrics)
            }
            .onChange(of: timeline.date) { _, newDate in
                guard isPlaying && !reduceMotion else {
                    lastTickDate = nil
                    return
                }
                if let prev = lastTickDate {
                    let dt = newDate.timeIntervalSince(prev)
                    if dt > 0 && dt < 0.5 {
                        flowSeconds += dt
                    }
                }
                lastTickDate = newDate
            }
        }
        .clipped()
        .onAppear {
            displayed = current
            incomingOpacity = 1.0
            lastTickDate = isPlaying ? Date() : nil
        }
        .onChange(of: isPlaying) { _, playing in
            lastTickDate = playing ? Date() : nil
        }
        .onChange(of: current) { _, next in
            let prev = displayed
            guard prev != next else { return }
            let sameTone = prev?.isLight == next.isLight
            if let prev, sameTone && !reduceMotion {
                outgoing = prev
                displayed = next
                incomingOpacity = 0.0
                withAnimation(.easeInOut(duration: 1.1)) {
                    incomingOpacity = 1.0
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 1_150_000_000)
                    if displayed == next {
                        outgoing = nil
                    }
                }
            } else {
                outgoing = nil
                displayed = next
                incomingOpacity = 1.0
            }
        }
    }

    private func effectiveFlowTime(at date: Date) -> Double {
        guard isPlaying && !reduceMotion, let prev = lastTickDate else { return flowSeconds }
        let dt = date.timeIntervalSince(prev)
        return flowSeconds + (dt > 0 && dt < 0.5 ? dt : 0)
    }

    /// Evaluates Web App `@keyframes artwork-flow` (38s ease-in-out alternate).
    private func flowTransform(at seconds: Double) -> (dx: CGFloat, dy: CGFloat, scale: CGFloat, angle: Double) {
        if reduceMotion { return (0, 0, 1.15, 0) }
        let halfPeriod = 38.0
        let cycle = seconds.truncatingRemainder(dividingBy: halfPeriod * 2.0)
        let rawT = cycle <= halfPeriod ? (cycle / halfPeriod) : (2.0 - cycle / halfPeriod)
        // Smooth ease-in-out
        let t = rawT * rawT * (3.0 - 2.0 * rawT)

        struct Keyframe { let t: Double; let dx: Double; let dy: Double; let scale: Double; let deg: Double }
        let frames: [Keyframe] = [
            Keyframe(t: 0.00, dx: -0.04, dy: -0.03, scale: 1.15, deg: -5.0),
            Keyframe(t: 0.36, dx: 0.05, dy: -0.01, scale: 1.32, deg: 6.0),
            Keyframe(t: 0.70, dx: 0.01, dy: 0.05, scale: 1.17, deg: 2.0),
            Keyframe(t: 1.00, dx: -0.05, dy: 0.02, scale: 1.28, deg: -7.0),
        ]

        var a = frames[0]
        var b = frames[1]
        for i in 0..<(frames.count - 1) {
            if t >= frames[i].t && t <= frames[i + 1].t {
                a = frames[i]
                b = frames[i + 1]
                break
            }
        }
        let span = max(0.0001, b.t - a.t)
        let local = (t - a.t) / span
        let s = local * local * (3.0 - 2.0 * local)
        return (
            dx: CGFloat(a.dx + (b.dx - a.dx) * s),
            dy: CGFloat(a.dy + (b.dy - a.dy) * s),
            scale: CGFloat(a.scale + (b.scale - a.scale) * s),
            angle: a.deg + (b.deg - a.deg) * s
        )
    }

    @ViewBuilder
    private func backdropLayer(for state: PlayerBackdropState, flowTime: Double) -> some View {
        let stageBase = state.isLight ? Color(hex: "#f5f5f8") : Color(hex: "#14121a")
        let topColor = Color(hex: state.topHex)
        let bottomColor = Color(hex: state.bottomHex)
        let f = flowTransform(at: flowTime)

        GeometryReader { geo in
            ZStack {
                stageBase

                // Base 160deg gradient: color-mix(top 80%, base) -> color-mix(bottom 48%, base)
                LinearGradient(
                    colors: [topColor.opacity(0.80), bottomColor.opacity(0.48)],
                    startPoint: UnitPoint(x: 0.25, y: 0.0),
                    endPoint: UnitPoint(x: 0.75, y: 1.0)
                )

                // Diffused artwork / server-precomputed texture layer
                if state.isImmersive, let cover = state.coverImage {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width + 112, height: geo.size.height + 112)
                        .scaleEffect(f.scale)
                        .rotationEffect(.degrees(f.angle))
                        .offset(x: f.dx * geo.size.width, y: f.dy * geo.size.height)
                        .blur(radius: 36)
                        .saturation(0.83)
                        .opacity(showFullLyrics ? 0.52 : 0.72)
                        .animation(.easeOut(duration: 0.32), value: showFullLyrics)
                } else if let tex = state.textureImage {
                    Image(uiImage: tex)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width * 1.22, height: geo.size.height * 1.22)
                        .scaleEffect(f.scale)
                        .rotationEffect(.degrees(f.angle))
                        .offset(x: f.dx * geo.size.width, y: f.dy * geo.size.height)
                        .blur(radius: 24)
                        .opacity(showFullLyrics ? 0.52 : 0.68)
                        .animation(.easeOut(duration: 0.32), value: showFullLyrics)
                } else if let cover = state.coverImage {
                    Image(uiImage: cover)
                        .resizable()
                        .scaledToFill()
                        .frame(width: geo.size.width * 1.22, height: geo.size.height * 1.22)
                        .scaleEffect(f.scale)
                        .rotationEffect(.degrees(f.angle))
                        .offset(x: f.dx * geo.size.width, y: f.dy * geo.size.height)
                        .blur(radius: 40)
                        .saturation(1.18)
                        .opacity(showFullLyrics ? 0.52 : (state.isLight ? 0.24 : 0.48))
                        .animation(.easeOut(duration: 0.32), value: showFullLyrics)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height)
            .clipped()
        }
    }
}

// MARK: - 440ms Crossfading Cover Artwork (1:1 with frontend/artwork-motion.js)

struct CrossfadeCoverArtwork: View {
    let image: UIImage?
    let fallbackURL: URL?
    let cornerRadius: CGFloat
    let immersiveFeather: Bool

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var displayed: UIImage?
    @State private var outgoing: UIImage?
    @State private var fadeOpacity: Double = 1.0

    var body: some View {
        Color.clear
            .overlay {
                ZStack {
                    if let outgoing {
                        Image(uiImage: outgoing)
                            .resizable()
                            .scaledToFill()
                    }
                    if let active = displayed ?? image {
                        Image(uiImage: active)
                            .resizable()
                            .scaledToFill()
                            .opacity(fadeOpacity)
                    } else {
                        CoverImage(url: fallbackURL, cornerRadius: cornerRadius)
                    }
                }
            }
            .clipped()
            .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .modifier(ImmersiveFeatherModifier(enabled: immersiveFeather))
        .onAppear {
            displayed = image
            fadeOpacity = 1.0
        }
        .onChange(of: image) { _, next in
            guard next !== displayed else { return }
            if let prev = displayed, let next, !reduceMotion {
                outgoing = prev
                displayed = next
                fadeOpacity = 0.0
                withAnimation(.easeInOut(duration: 0.44)) {
                    fadeOpacity = 1.0
                }
                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 480_000_000)
                    if displayed === next {
                        outgoing = nil
                    }
                }
            } else {
                outgoing = nil
                displayed = next
                fadeOpacity = 1.0
            }
        }
    }
}

private struct ImmersiveFeatherModifier: ViewModifier {
    let enabled: Bool

    func body(content: Content) -> some View {
        if enabled {
            // Exact 5-stop curve from frontend/mobile.css line 1112:
            // black 62%, rgba(0,0,0,.94) 72%, rgba(0,0,0,.48) 86%, rgba(0,0,0,.08) 96%, transparent 100%
            content.mask(
                LinearGradient(
                    stops: [
                        .init(color: .black, location: 0.0),
                        .init(color: .black, location: 0.62),
                        .init(color: .black.opacity(0.94), location: 0.72),
                        .init(color: .black.opacity(0.48), location: 0.86),
                        .init(color: .black.opacity(0.08), location: 0.96),
                        .init(color: .clear, location: 1.0),
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
        } else {
            content
        }
    }
}

// MARK: - Overflow Marquee Track Title (DESIGN.md line 274)

struct MarqueeTitleText: View {
    let text: String
    let font: Font
    let color: Color
    var tracking: CGFloat = -0.35

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var textWidth: CGFloat = 0
    @State private var containerWidth: CGFloat = 0
    @State private var offsetX: CGFloat = 0
    @State private var animTask: Task<Void, Never>?

    private var overflow: CGFloat { max(0, textWidth - containerWidth) }

    var body: some View {
        GeometryReader { geo in
            Text(text)
                .font(font)
                .tracking(tracking)
                .foregroundStyle(color)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .background(
                    GeometryReader { textGeo in
                        Color.clear
                            .onAppear { textWidth = textGeo.size.width }
                            .onChange(of: textGeo.size.width) { _, w in textWidth = w }
                    }
                )
                .offset(x: offsetX)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .onAppear { containerWidth = geo.size.width }
                .onChange(of: geo.size.width) { _, w in containerWidth = w }
        }
        .frame(height: 28)
        .clipped()
        .mask(
            HStack(spacing: 0) {
                if overflow > 2 && offsetX < -1 {
                    LinearGradient(colors: [.clear, .black], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 10)
                }
                Color.black
                if overflow > 2 && offsetX > -(overflow - 1) {
                    LinearGradient(colors: [.black, .clear], startPoint: .leading, endPoint: .trailing)
                        .frame(width: 12)
                }
            }
        )
        .onChange(of: text) { _, _ in restartMarquee() }
        .onChange(of: overflow) { _, _ in restartMarquee() }
        .onAppear { restartMarquee() }
        .onDisappear { animTask?.cancel() }
    }

    private func restartMarquee() {
        animTask?.cancel()
        offsetX = 0
        guard overflow > 4 && !reduceMotion else { return }
        let dist = overflow + 8
        let travelDuration = max(2.2, Double(dist) / 28.0)
        animTask = Task { @MainActor in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_200_000_000)
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: travelDuration)) {
                    offsetX = -dist
                }
                try? await Task.sleep(nanoseconds: UInt64((travelDuration + 1.8) * 1_000_000_000))
                guard !Task.isCancelled else { return }
                withAnimation(.linear(duration: travelDuration)) {
                    offsetX = 0
                }
                try? await Task.sleep(nanoseconds: UInt64(travelDuration * 1_000_000_000))
            }
        }
    }
}

// MARK: - Web App Exact Vector Transport & Chrome Icons

/// 36pt optical glass disc matching `frontend/mobile.css` lines 1363-1449.
struct PlayerGlassDisc: ViewModifier {
    var isLightTone: Bool = false
    var showSpecularRing: Bool = true

    func body(content: Content) -> some View {
        content
            .background {
                Circle()
                    .fill(.ultraThinMaterial)
                    .overlay(
                        Circle()
                            .fill(
                                isLightTone
                                    ? Color.white.opacity(0.45)
                                    : Color(red: 19 / 255, green: 18 / 255, blue: 24 / 255).opacity(0.34)
                            )
                    )
                    .overlay {
                        if showSpecularRing {
                            Circle()
                                .strokeBorder(
                                    LinearGradient(
                                        colors: [
                                            Color.white.opacity(isLightTone ? 0.75 : 0.45),
                                            Color.white.opacity(isLightTone ? 0.25 : 0.14),
                                        ],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    ),
                                    lineWidth: 0.7
                                )
                        }
                    }
                    .shadow(color: .black.opacity(0.14), radius: 5, y: 2)
            }
    }
}

/// Exact Web App rounded-triangle Play icon (`frontend/mobile.css` line 187).
struct WebPlayGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var p = Path()
        p.move(to: CGPoint(x: 6.2 * sx, y: 4.6 * sy))
        p.addQuadCurve(to: CGPoint(x: 8.53 * sx, y: 3.29 * sy), control: CGPoint(x: 6.2 * sx, y: 2.95 * sy))
        p.addLine(to: CGPoint(x: 20.43 * sx, y: 10.69 * sy))
        p.addQuadCurve(to: CGPoint(x: 20.43 * sx, y: 13.31 * sy), control: CGPoint(x: 21.6 * sx, y: 12.0 * sy))
        p.addLine(to: CGPoint(x: 8.53 * sx, y: 20.7 * sy))
        p.addQuadCurve(to: CGPoint(x: 6.2 * sx, y: 19.4 * sy), control: CGPoint(x: 6.2 * sx, y: 21.05 * sy))
        p.closeSubpath()
        return p
    }
}

/// Exact Web App dual-rounded-bar Pause icon (`frontend/mobile.css` line 188).
struct WebPauseGlyph: View {
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let h = geo.size.height
            HStack(spacing: w * (3.5 / 24.0)) {
                RoundedRectangle(cornerRadius: w * (1.25 / 24.0), style: .continuous)
                    .fill(color)
                    .frame(width: w * (4.45 / 24.0), height: h * (16.8 / 24.0))
                RoundedRectangle(cornerRadius: w * (1.25 / 24.0), style: .continuous)
                    .fill(color)
                    .frame(width: w * (4.45 / 24.0), height: h * (16.8 / 24.0))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }
}

/// Exact Web App double-rounded-chevron Next/Previous icon (`frontend/mobile.css` line 1029).
struct WebSkipGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let sx = rect.width / 24.0
        let sy = rect.height / 24.0
        var p = Path()
        for dx in [0.0, 9.78] {
            p.move(to: CGPoint(x: (2.4 + dx) * sx, y: 6.6 * sy))
            p.addQuadCurve(
                to: CGPoint(x: (4.09 + dx) * sx, y: 5.67 * sy),
                control: CGPoint(x: (2.4 + dx) * sx, y: 5.1 * sy)
            )
            p.addLine(to: CGPoint(x: (11.23 + dx) * sx, y: 11.08 * sy))
            p.addQuadCurve(
                to: CGPoint(x: (11.23 + dx) * sx, y: 12.92 * sy),
                control: CGPoint(x: (12.0 + dx) * sx, y: 12.0 * sy)
            )
            p.addLine(to: CGPoint(x: (4.09 + dx) * sx, y: 18.33 * sy))
            p.addQuadCurve(
                to: CGPoint(x: (2.4 + dx) * sx, y: 17.4 * sy),
                control: CGPoint(x: (2.4 + dx) * sx, y: 18.9 * sy)
            )
            p.closeSubpath()
        }
        return p
    }
}

/// Exact Web App rounded-rectangle 2-line Lyrics icon (`frontend/mobile.css` lines 1618-1623).
struct WebLyricsIcon: View {
    let color: Color

    var body: some View {
        ZStack(alignment: .topLeading) {
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(color, lineWidth: 1.8)
                .frame(width: 21, height: 18)
            Capsule()
                .fill(color)
                .frame(width: 10, height: 1.7)
                .offset(x: 5.5, y: 5.2)
            Capsule()
                .fill(color)
                .frame(width: 7, height: 1.7)
                .offset(x: 5.5, y: 10.2)
        }
        .frame(width: 21, height: 18)
    }
}

/// Exact Web App 27pt rounded frosted glass bottom sheet container (`DESIGN.md` lines 279, 286).
struct PlayerFrostedSheetContainer<Content: View>: View {
    let coverImage: UIImage?
    let onClose: () -> Void
    @ViewBuilder let content: () -> Content

    var body: some View {
        ZStack(alignment: .bottom) {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { onClose() }

            VStack(spacing: 0) {
                content()
            }
            .frame(maxWidth: 580)
            .background {
                Color(hex: "#1f2027").opacity(0.92)
                    .overlay {
                        if let coverImage {
                            Image(uiImage: coverImage)
                                .resizable()
                                .scaledToFill()
                                .blur(radius: 36)
                                .saturation(1.15)
                                .opacity(0.36)
                        }
                    }
                    .overlay { Rectangle().fill(.ultraThinMaterial) }
                    .overlay { Color(red: 22 / 255, green: 23 / 255, blue: 30 / 255).opacity(0.55) }
                    .clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 27, style: .continuous))
            }
            .overlay(
                RoundedRectangle(cornerRadius: 27, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.28), .white.opacity(0.08)],
                            startPoint: .top,
                            endPoint: .bottom
                        ),
                        lineWidth: 0.7
                    )
            )
            .shadow(color: .black.opacity(0.35), radius: 24, y: 10)
            .padding(.horizontal, 10)
            .padding(.bottom, 10)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
        .environment(\.colorScheme, .dark)
    }
}

struct PlayerSheetCloseButton: View {
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "xmark")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.white.opacity(0.88))
                .frame(width: 34, height: 34)
                .background(Color.white.opacity(0.14), in: Circle())
                .frame(width: 46, height: 46)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("关闭")
    }
}

// MARK: - In-Player Frosted Glass Sheets (Queue, Quality, More Menu)

struct PlayerQueueSheet: View {
    @Environment(PlaybackEngine.self) private var player
    let onClose: () -> Void

    var body: some View {
        PlayerFrostedSheetContainer(coverImage: player.currentCoverImage, onClose: onClose) {
            VStack(spacing: 0) {
                HStack(spacing: 10) {
                    Text("播放队列")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                    Text("\(player.queue.count)")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.58))

                    Button {
                        player.cycleMode()
                    } label: {
                        HStack(spacing: 5) {
                            Image(systemName: player.playMode.symbolName)
                                .font(.system(size: 13, weight: .semibold))
                            Text(player.playMode.label)
                                .font(.system(size: 13, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.9))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(.white.opacity(0.12), in: Capsule())
                    }
                    .buttonStyle(.plain)

                    Spacer()

                    PlayerSheetCloseButton(action: onClose)
                }
                .padding(.leading, 18)
                .padding(.trailing, 8)
                .padding(.top, 12)
                .padding(.bottom, 6)

                if player.queue.isEmpty {
                    Text("队列里还没有歌曲")
                        .font(.subheadline)
                        .foregroundStyle(.white.opacity(0.64))
                        .padding(.vertical, 48)
                } else {
                    ScrollViewReader { proxy in
                        ScrollView {
                            LazyVStack(spacing: 2) {
                                ForEach(Array(player.queue.enumerated()), id: \.offset) { idx, item in
                                    let isCurrent = idx == player.currentIndex
                                    HStack(spacing: 12) {
                                        CoverImage(url: item.thumbnailCoverURL, cornerRadius: 10)
                                            .frame(width: 40, height: 40)
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.title)
                                                .font(.system(size: 15, weight: isCurrent ? .bold : .semibold))
                                                .foregroundStyle(.white)
                                                .lineLimit(1)
                                            Text(item.artist)
                                                .font(.system(size: 13))
                                                .foregroundStyle(.white.opacity(0.66))
                                                .lineLimit(1)
                                        }
                                        Spacer()
                                        if isCurrent && player.isPlaying {
                                            AudioWaveView(color: .white, height: 14)
                                                .padding(.trailing, 8)
                                        } else if !isCurrent {
                                            Button {
                                                player.removeFromQueue(at: idx)
                                            } label: {
                                                Image(systemName: "minus.circle")
                                                    .font(.system(size: 18))
                                                    .foregroundStyle(.white.opacity(0.62))
                                                    .frame(width: 40, height: 40)
                                            }
                                            .buttonStyle(.plain)
                                        }
                                    }
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 60)
                                    .background(
                                        RoundedRectangle(cornerRadius: 15, style: .continuous)
                                            .fill(isCurrent ? Color.white.opacity(0.12) : .clear)
                                    )
                                    .contentShape(Rectangle())
                                    .onTapGesture {
                                        player.playFromQueue(index: idx)
                                    }
                                    .id(idx)
                                }
                            }
                            .padding(.horizontal, 10)
                            .padding(.bottom, 14)
                        }
                        .frame(maxHeight: 380)
                        .onAppear {
                            if player.queue.indices.contains(player.currentIndex) {
                                proxy.scrollTo(player.currentIndex, anchor: .center)
                            }
                        }
                    }
                }
            }
        }
    }
}

struct PlayerQualitySheet: View {
    @Environment(PlaybackEngine.self) private var player
    let onClose: () -> Void

    var body: some View {
        PlayerFrostedSheetContainer(coverImage: player.currentCoverImage, onClose: onClose) {
            VStack(spacing: 8) {
                HStack {
                    Text("音乐品质")
                        .font(.system(size: 21, weight: .bold))
                        .foregroundStyle(.white)
                    Spacer()
                    PlayerSheetCloseButton(action: onClose)
                }
                .padding(.leading, 18)
                .padding(.trailing, 8)
                .padding(.top, 12)

                VStack(spacing: 8) {
                    ForEach(AudioQuality.allCases, id: \.rawValue) { q in
                        let selected = player.quality == q
                        Button {
                            player.switchQuality(to: q)
                            onClose()
                        } label: {
                            HStack(spacing: 12) {
                                Image(systemName: q == .original ? "waveform" : "music.note")
                                    .font(.system(size: 17, weight: .semibold))
                                    .foregroundStyle(.white)
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(q.label)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(.white)
                                    Text(q.detail)
                                        .font(.system(size: 13))
                                        .foregroundStyle(.white.opacity(0.68))
                                }
                                Spacer()
                                if selected {
                                    Image(systemName: "checkmark")
                                        .font(.system(size: 15, weight: .bold))
                                        .foregroundStyle(.white)
                                }
                            }
                            .padding(.horizontal, 14)
                            .frame(minHeight: 60)
                            .background(
                                RoundedRectangle(cornerRadius: 17, style: .continuous)
                                    .fill(selected ? Color.white.opacity(0.16) : Color.white.opacity(0.06))
                            )
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
        }
    }
}

struct PlayerMoreSheet: View {
    @Environment(AccountStore.self) private var account
    @Environment(PlaybackEngine.self) private var player

    let track: Track
    let onAddToPlaylist: (Track) -> Void
    let onNavigateCollection: (CollectionRoute) -> Void
    let onClose: () -> Void

    private enum SubPage {
        case root
        case artists
        case info
        case appearance
    }

    @State private var subPage: SubPage = .root

    var body: some View {
        PlayerFrostedSheetContainer(coverImage: player.currentCoverImage, onClose: onClose) {
            VStack(spacing: 6) {
                HStack(spacing: 8) {
                    if subPage != .root {
                        Button {
                            withAnimation(.easeOut(duration: 0.2)) { subPage = .root }
                        } label: {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 15, weight: .semibold))
                                .foregroundStyle(.white)
                                .frame(width: 34, height: 34)
                                .background(Color.white.opacity(0.14), in: Circle())
                                .frame(width: 44, height: 44)
                        }
                        .buttonStyle(.plain)
                    }
                    Text(headerTitle)
                        .font(.system(size: 19, weight: .bold))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer()
                    PlayerSheetCloseButton(action: onClose)
                }
                .padding(.leading, subPage == .root ? 18 : 10)
                .padding(.trailing, 8)
                .padding(.top, 12)

                Group {
                    switch subPage {
                    case .root: rootOptions
                    case .artists: artistOptions
                    case .info: infoContent
                    case .appearance: appearanceOptions
                    }
                }
                .padding(.horizontal, 14)
                .padding(.bottom, 16)
            }
        }
    }

    private var headerTitle: String {
        switch subPage {
        case .root: return track.title
        case .artists: return "查看歌手"
        case .info: return "歌曲信息"
        case .appearance: return "封面样式"
        }
    }

    private var rootOptions: some View {
        let artists = track.resolvedArtists.filter { !($0.id ?? "").isEmpty }
        return VStack(spacing: 6) {
            menuRow(title: "加入歌单", systemImage: "text.badge.plus") {
                onClose()
                onAddToPlaylist(track)
            }

            if let albumId = track.resolvedAlbumId {
                menuRow(title: "查看专辑", systemImage: "square.stack") {
                    onClose()
                    onNavigateCollection(.album(source: track.catalogSource, id: albumId, title: track.album))
                }
            }

            if artists.count == 1, let first = artists.first, let aid = first.id {
                menuRow(title: "查看歌手", detail: first.name, systemImage: "person") {
                    onClose()
                    onNavigateCollection(.artist(source: track.catalogSource, id: aid, title: first.name))
                }
            } else if artists.count > 1 {
                menuRow(title: "查看歌手", systemImage: "person.2", chevron: true) {
                    withAnimation(.easeOut(duration: 0.2)) { subPage = .artists }
                }
            }

            menuRow(title: "歌曲信息", systemImage: "info.circle", chevron: true) {
                withAnimation(.easeOut(duration: 0.2)) { subPage = .info }
            }

            Divider()
                .overlay(Color.white.opacity(0.12))
                .padding(.vertical, 4)

            menuRow(
                title: "封面样式",
                detail: account.playerAppearance.label,
                systemImage: "photo.on.rectangle.angled",
                chevron: true
            ) {
                withAnimation(.easeOut(duration: 0.2)) { subPage = .appearance }
            }
        }
    }

    private var artistOptions: some View {
        let artists = track.resolvedArtists.filter { !($0.id ?? "").isEmpty }
        return VStack(spacing: 6) {
            ForEach(artists, id: \.name) { artist in
                if let aid = artist.id {
                    menuRow(title: artist.name, systemImage: "person") {
                        onClose()
                        onNavigateCollection(.artist(source: track.catalogSource, id: aid, title: artist.name))
                    }
                }
            }
        }
    }

    private var infoContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            infoRow(label: "歌曲", value: track.title)
            infoRow(label: "歌手", value: track.artist)
            infoRow(label: "专辑", value: track.album.isEmpty ? "—" : track.album)
            infoRow(label: "时长", value: track.formattedDuration)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 17, style: .continuous))
    }

    private var appearanceOptions: some View {
        VStack(spacing: 8) {
            ForEach(PlayerAppearance.allCases, id: \.rawValue) { style in
                let selected = account.playerAppearance == style
                Button {
                    Task { await account.updatePlayerAppearance(style) }
                    onClose()
                } label: {
                    HStack {
                        Text(style.label)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(.white)
                        Spacer()
                        if selected {
                            Image(systemName: "checkmark")
                                .font(.system(size: 15, weight: .bold))
                                .foregroundStyle(.white)
                        }
                    }
                    .padding(.horizontal, 16)
                    .frame(minHeight: 54)
                    .background(
                        RoundedRectangle(cornerRadius: 17, style: .continuous)
                            .fill(selected ? Color.white.opacity(0.16) : Color.white.opacity(0.06))
                    )
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func menuRow(
        title: String,
        detail: String? = nil,
        systemImage: String,
        chevron: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(0.9))
                    .frame(width: 22)
                Text(title)
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                if let detail, !detail.isEmpty {
                    Text(detail)
                        .font(.system(size: 13))
                        .foregroundStyle(.white.opacity(0.65))
                        .lineLimit(1)
                }
                if chevron {
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                }
            }
            .padding(.horizontal, 14)
            .frame(minHeight: 48)
            .background(Color.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 15, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func infoRow(label: String, value: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Text(label)
                .font(.system(size: 14))
                .foregroundStyle(.white.opacity(0.62))
                .frame(width: 40, alignment: .leading)
            Text(value)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
