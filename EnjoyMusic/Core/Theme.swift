import SwiftUI

struct AccentPreset: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let swatchHex: String
    let lightHex: String
    let darkHex: String

    var swatchColor: Color { Color(hex: swatchHex) }
    var lightColor: Color { Color(hex: lightHex) }
    var darkColor: Color { Color(hex: darkHex) }

    func color(for scheme: ColorScheme) -> Color {
        scheme == .dark ? darkColor : lightColor
    }

    // Pair the selected theme with a neighbouring hue for the ends of gradients.
    var companion: Color {
        switch id {
        case "blue": Color(hex: "#E99A86")
        case "iris", "imac_purple": AccentTone.sky.wash
        case "imac_pink", "imac_orange": AccentTone.apricot.wash
        case "imac_yellow": Color(hex: "#ABD954")
        default: AccentTone.mint.wash
        }
    }
}

/// Stable category colours. Use the deeper ink for small symbols and digits,
/// reserving the brighter swatch for translucent fills on neutral surfaces.
struct AccentTone {
    let wash: Color
    let light: Color
    let dark: Color

    private init(_ wash: String, _ light: String, _ dark: String) {
        self.wash = Color(hex: wash)
        self.light = Color(hex: light)
        self.dark = Color(hex: dark)
    }

    func ink(_ scheme: ColorScheme) -> Color { scheme == .dark ? dark : light }

    static let rose = AccentTone("#FF809B", "#AD315B", "#FFAAC1")
    static let mint = AccentTone("#42D8B2", "#066851", "#83EACE")
    static let sky = AccentTone("#63B9FF", "#155FA3", "#9ED6FF")
    static let violet = AccentTone("#AD94FA", "#6341AD", "#D0BAFF")
    static let apricot = AccentTone("#FFB453", "#945107", "#FFD093")
}

// Use semantic styles so text roles scale together with the user's preferred size.
enum EnjoyType {
    static let page = Font.title2.weight(.medium)
    static let detail = Font.title3.weight(.medium)
    static let section = Font.headline.weight(.medium)
    #if targetEnvironment(macCatalyst)
    static let title = Font.system(size: 15, weight: .medium)
    static let row = Font.system(size: 15)
    static let caption = Font.system(size: 14)
    static let metadata = Font.system(size: 13)
    static let counter = Font.system(size: 13).monospacedDigit()
    #else
    static let title = Font.callout.weight(.medium)
    static let row = Font.subheadline
    static let caption = Font.footnote
    static let metadata = Font.footnote
    static let counter = Font.system(.caption, design: .rounded).monospacedDigit()
    #endif
}

enum EnjoyTheme {
    static let accentPresets: [AccentPreset] = [
        // The server stores the default accent under the shared "blue" key.
        AccentPreset(id: "blue", label: "暮光紫", swatchHex: "#a46b9e", lightHex: "#75437f", darkHex: "#e2b9ed"),
        AccentPreset(id: "iris", label: "鸢尾花紫", swatchHex: "#a25bff", lightHex: "#6e00ff", darkHex: "#d1adff"),
        AccentPreset(id: "matcha", label: "抹茶绿", swatchHex: "#b6d80b", lightHex: "#526105", darkHex: "#cfe55e"),
        AccentPreset(id: "avocado", label: "牛油果绿", swatchHex: "#92b21e", lightHex: "#506211", darkHex: "#b7cc6b"),
        AccentPreset(id: "imac_blue", label: "海洋蓝", swatchHex: "#4781c2", lightHex: "#305d91", darkHex: "#a6c2e2"),
        AccentPreset(id: "imac_purple", label: "薰衣草紫", swatchHex: "#756ec4", lightHex: "#554cb6", darkHex: "#bebae4"),
        AccentPreset(id: "imac_pink", label: "玫瑰粉", swatchHex: "#de5f7d", lightHex: "#ac2444", darkHex: "#eeabb9"),
        AccentPreset(id: "imac_orange", label: "暖橙", swatchHex: "#e3704b", lightHex: "#9f3a19", darkHex: "#efad97"),
        AccentPreset(id: "imac_yellow", label: "向日葵黄", swatchHex: "#edd142", lightHex: "#6a5a0a", darkHex: "#f3e182"),
        AccentPreset(id: "imac_green", label: "森林绿", swatchHex: "#3e935c", lightHex: "#2b6640", darkHex: "#87cca0"),
    ]

    // Keep metadata legible on both the page and the floating controls.
    static func ink(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#F5F5F7") : Color(hex: "#202126")
    }

    static func secondaryInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#C1C2CB") : Color(hex: "#5B5D67")
    }

    // The filled heart is a large symbol. Small destructive labels need
    // a deeper red on pale glass and a lighter red on dark surfaces.
    static func destructiveInk(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#FF8790") : Color(hex: "#B32638")
    }

    static let favoriteRed = Color(hex: "#e34056")

    static func pageBase(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#101010") : .white
    }

    static func cardSurface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1d1d1f") : Color(hex: "#f6f6f7")
    }

    static func raised(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#303034") : Color(hex: "#ececef")
    }

    static func faint(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#aaaab3") : Color(hex: "#6c6c72")
    }

    static func cardBorder(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#424248").opacity(0.65) : Color(hex: "#e5e5ea")
    }

    static func preset(for value: String?) -> AccentPreset {
        accentPresets.first { $0.id == value } ?? accentPresets[0]
    }
}

// One light source at the top of the tabs, independent of the player.
// Pushed views keep their own artwork and theme.
struct EnjoyTabBackground: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        ZStack {
            EnjoyTheme.pageBase(for: scheme)
            #if !targetEnvironment(macCatalyst)
            if contrast != .increased {
                let dark = scheme == .dark
                let accent = account.accentPreset.swatchColor
                let dusk = account.accentPreset.id == "blue"
                let top = dusk ? (dark ? "#241F29" : "#F8F2F7") : (dark ? "#202125" : "#F2F3F6")
                LinearGradient(colors: [Color(hex: top),
                                        EnjoyTheme.pageBase(for: scheme)],
                               startPoint: .top, endPoint: UnitPoint(x: 0.5, y: 0.62))
                RadialGradient(colors: [(dusk ? account.accentPreset.companion : accent).opacity(dark ? 0.15 : 0.12), .clear],
                               center: UnitPoint(x: 0.83, y: 0.02), startRadius: 0, endRadius: 345)
            }
            #endif
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

struct EnjoyPageBackground: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            EnjoyTheme.pageBase(for: scheme)
            #if !targetEnvironment(macCatalyst)
            let accent = account.accentPreset
            let dark = scheme == .dark
            RadialGradient(colors: [accent.swatchColor.opacity(dark ? 0.16 : 0.105), .clear],
                           center: UnitPoint(x: 0.16, y: 0),
                           startRadius: 0, endRadius: 460)
            RadialGradient(colors: [accent.companion.opacity(dark ? 0.095 : 0.065), .clear],
                           center: .bottomTrailing, startRadius: 0, endRadius: 350)
            #endif
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// A title and optional credit below square artwork. Keep credits out of
// the layout when the catalog supplies no artist or year.
struct CoverCaption: View {
    let title: String
    var credit: String? = nil
    var lines = 1
    var reserveLines = false
    var artistSlotEnabled = false
    var titleColor: Color? = nil
    @Environment(\.colorScheme) private var scheme
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title)
                .font(EnjoyType.row.weight(.medium))
                .foregroundStyle(titleColor ?? EnjoyTheme.ink(scheme))
                .lineLimit(typeSize.isAccessibilitySize ? max(2, lines) : lines, reservesSpace: reserveLines)
            if let credit, !credit.isEmpty {
                Group {
                    if artistSlotEnabled { Text(credit).artistSlot() }
                    else { Text(credit) }
                }
                .font(EnjoyType.metadata)
                .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
                .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
            }
        }
        .multilineTextAlignment(.leading)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct ShelfHeading: View {
    let title: String
    @ScaledMetric(relativeTo: .headline) private var size: CGFloat = 19
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        #if targetEnvironment(macCatalyst)
        Text(title).font(.system(size: 21, weight: .semibold)).accessibilityAddTraits(.isHeader)
        #else
        Text(title)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(EnjoyTheme.ink(scheme))
            .accessibilityAddTraits(.isHeader)
        #endif
    }
}

/// Compact text navigation shared by discovery, collections and listening history.
struct MusicTabs: View {
    let labels: [String]
    @Binding var selection: Int
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @Namespace private var underline

    var body: some View {
        ViewThatFits(in: .horizontal) {
            options.fixedSize(horizontal: true, vertical: false)
            ScrollViewReader { proxy in
                ScrollView(.horizontal, showsIndicators: false) { options }
                    .onChange(of: selection, initial: true) { previous, index in
                        let motion = reduceMotion || previous == index ? nil : Animation.easeOut(duration: 0.20)
                        withAnimation(motion) { proxy.scrollTo(index, anchor: .center) }
                    }
            }
        }
    }

    private var options: some View {
        HStack(spacing: labels.count > 3 ? 16 : 22) {
            ForEach(labels.indices, id: \.self) { index in
                let active = index == selection
                Button {
                    selection = index
                } label: {
                    // Reserve the bold width so the neighbours never jump on selection.
                    Text(labels[index]).font(.callout.weight(.semibold)).hidden()
                        .overlay {
                            Text(labels[index])
                                .font(.callout.weight(active ? .semibold : .regular))
                                .foregroundStyle(active ? EnjoyTheme.ink(scheme) : EnjoyTheme.secondaryInk(scheme))
                                .fixedSize()
                        }
                        .fixedSize()
                        .padding(.vertical, 9)
                        .frame(minWidth: EnjoyLayout.buttonSide, minHeight: EnjoyLayout.buttonSide)
                        .overlay(alignment: .bottom) {
                            if active {
                                Capsule().fill(account.accentPreset.color(for: scheme))
                                    .frame(width: 22, height: 3)
                                    .matchedGeometryEffect(id: "active", in: underline)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(EnjoyPressStyle(compact: true))
                .id(index)
                .accessibilityLabel(labels[index])
                .accessibilityAddTraits(active ? .isSelected : [])
            }
        }
        // Animate the tab labels and underline only. A transaction on the binding
        // also fades navigation items and the entire incoming page.
        .animation(reduceMotion ? nil : .easeOut(duration: 0.18), value: selection)
    }
}

struct VinylDisc: View {
    var lifted = false

    var body: some View {
        let glint = Color(white: lifted ? 0.48 : 0.29)
        let charcoal = Color(white: lifted ? 0.19 : 0.075)
        let shade = lifted ? Color(white: 0.13) : .black
        return Circle()
            .fill(AngularGradient(colors: [charcoal, glint, charcoal, shade, charcoal, glint, charcoal, shade, charcoal],
                                  center: .center))
            .overlay {
                Canvas { context, size in
                    let rect = CGRect(origin: .zero, size: size)
                    for inset in stride(from: CGFloat(2), to: size.width * 0.34, by: 2) {
                        context.stroke(Path(ellipseIn: rect.insetBy(dx: inset, dy: inset)),
                                       with: .color(.white.opacity(lifted ? 0.19 : 0.12)), lineWidth: 0.5)
                    }
                }
            }
            .overlay {
                if lifted {
                    Circle().strokeBorder(.white.opacity(0.32), lineWidth: 0.75)
                }
            }
    }
}

struct AccountAvatar: View {
    @Environment(AccountStore.self) private var account
    @Environment(\.colorScheme) private var scheme
    let side: CGFloat

    var body: some View {
        let accent = account.accentPreset.color(for: scheme)
        Group {
            if let image = account.avatarImage {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                Text(account.user?.initial ?? "轻")
                    .font(.system(size: side / 3 + 2, weight: .bold))
                    .foregroundStyle(accent)
                    .frame(width: side, height: side)
                    .background(accent.opacity(0.15))
            }
        }
        .frame(width: side, height: side)
        .clipShape(Circle())
    }
}

/// Reuse the system launch layout while the session is restored.
struct LaunchBrandView: UIViewControllerRepresentable {
    func makeUIViewController(context: Context) -> UIViewController {
        let screen = UIStoryboard(name: "LaunchScreen", bundle: .main)
        let controller = screen.instantiateInitialViewController() ?? UIViewController()
        controller.view.isAccessibilityElement = true
        controller.view.accessibilityLabel = "听屿，在音乐里，找到自己的岛。"
        return controller
    }

    func updateUIViewController(_ controller: UIViewController, context: Context) {}
}

/// Keep the system glyph's intrinsic aspect ratio. The surrounding button
/// supplies a separate hit target, independent of the optical glyph size.
enum EnjoyIcon: CGFloat {
    case small = 12
    case compact = 15
    case action = 18
    case category = 21
    case skip = 22
    case play = 26
    case placeholder = 30
}

extension Image {
    @ViewBuilder
    func enjoyIcon(_ role: EnjoyIcon = .action) -> some View {
        switch role {
        case .skip, .play:
            self.resizable()
                .symbolRenderingMode(.monochrome)
                .scaledToFit()
                .frame(width: role.rawValue, height: role.rawValue)
                .fixedSize()
        default:
            self.symbolRenderingMode(.monochrome)
                .font(.system(size: role.rawValue, weight: .medium))
                .imageScale(.medium)
                .fixedSize()
        }
    }
}

extension View {
    /// Apply to the label so the entire square responds, including the clear margin.
    func enjoyButtonTarget() -> some View {
        frame(width: EnjoyLayout.buttonSide, height: EnjoyLayout.buttonSide)
            .contentShape(Rectangle())
    }
}

/// Keep the outlined and filled heart at the same optical size.
struct FavoriteHeart: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let isSaved: Bool
    let ink: Color
    var inPlayer = false

    var body: some View {
        Image(systemName: isSaved ? "heart.fill" : "heart")
            .symbolRenderingMode(.monochrome)
            .font(.system(size: inPlayer ? 23 : 21, weight: .semibold))
            .imageScale(.medium)
            .fixedSize()
            .foregroundStyle(isSaved ? EnjoyTheme.favoriteRed : ink)
            .contentTransition(.opacity)
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: isSaved)
    }
}

struct BrandMark: View {
    let side: CGFloat

    var body: some View {
        Image("LaunchNote")
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: side, height: side)
    }
}

enum EnjoyLayout {
    #if targetEnvironment(macCatalyst)
    static let margin: CGFloat = 32
    static let sectionGap: CGFloat = 28
    #else
    static let margin: CGFloat = 20
    static let sectionGap: CGFloat = 20
    #endif
    static let buttonSide: CGFloat = 45
    static let playSide: CGFloat = 68
    static let avatarSide: CGFloat = 36
    static let coverSide: CGFloat = 52
    static let coverRadius: CGFloat = 12
    static let rowGap: CGFloat = 12
    static let actionHeight: CGFloat = 52
}

struct PageHeading: View {
    #if targetEnvironment(macCatalyst)
    @ScaledMetric(relativeTo: .title2) private var headingSize: CGFloat = 24
    #else
    @ScaledMetric(relativeTo: .title) private var headingSize: CGFloat = 30
    #endif
    @Environment(\.colorScheme) private var scheme
    let tab: MainTab
    var onOpenProfile: (() -> Void)? = nil

    var body: some View {
        HStack(spacing: 12) {
            Text(tab.title)
                #if targetEnvironment(macCatalyst)
                .font(.system(size: headingSize, weight: .semibold))
                #else
                .font(.system(size: headingSize, weight: .bold))
                #endif
                .foregroundStyle(EnjoyTheme.ink(scheme))
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityAddTraits(.isHeader)
            if let onOpenProfile {
                Button(action: onOpenProfile) {
                    AccountAvatar(side: EnjoyLayout.avatarSide)
                        .enjoyButtonTarget()
                }
                .buttonStyle(EnjoyPressStyle(compact: true))
                .accessibilityLabel("个人设置")
            }
        }
        .frame(minHeight: EnjoyLayout.buttonSide)
        .padding(.leading, EnjoyLayout.margin)
        .padding(.trailing, EnjoyLayout.margin - (EnjoyLayout.buttonSide - EnjoyLayout.avatarSide) / 2)
        .padding(.top, 8)
    }
}

extension View {
    // Render the rim and shadow once per group, never per row.
    func contentSurface(_ scheme: ColorScheme, radius: CGFloat = 20) -> some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return background {
            shape.fill(LinearGradient(
                colors: dark ? [Color(hex: "#28292C"), Color(hex: "#1B1C1E")]
                             : [.white, Color(hex: "#F8F9FA")],
                startPoint: .topLeading, endPoint: .bottomTrailing))
                .shadow(color: .black.opacity(dark ? 0.17 : 0.055), radius: 10, y: 4)
                .overlay {
                    shape.strokeBorder(LinearGradient(
                        colors: [.white.opacity(dark ? 0.14 : 0.95),
                                 .primary.opacity(dark ? 0.03 : 0.065)],
                        startPoint: .topLeading, endPoint: .bottomTrailing), lineWidth: 0.8)
                }
        }
    }

    func listeningPanel(_ accent: AccentPreset, scheme: ColorScheme) -> some View {
        let dark = scheme == .dark
        let shape = RoundedRectangle(cornerRadius: 24, style: .continuous)
        return background {
            shape.fill(EnjoyTheme.pageBase(for: scheme))
            shape.fill(LinearGradient(colors: [accent.swatchColor.opacity(dark ? 0.16 : 0.13),
                                               accent.companion.opacity(dark ? 0.21 : 0.23)],
                                      startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r, g, b, a: UInt64
        switch cleaned.count {
        case 6:
            (r, g, b, a) = ((int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF, 255)
        case 8:
            (r, g, b, a) = ((int >> 24) & 0xFF, (int >> 16) & 0xFF, (int >> 8) & 0xFF, int & 0xFF)
        default:
            (r, g, b, a) = (46, 81, 195, 255)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}

/// Use Button's own tracking so a cancelled scroll or swipe releases the
/// highlight without adding another gesture recognizer to the control.
struct EnjoyPressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.isEnabled) private var enabled
    @Environment(\.accessibilityReduceTransparency) private var opaque
    var compact = false
    var hasGlass = false

    func makeBody(configuration: Configuration) -> some View {
        let pressed = enabled && configuration.isPressed
        let radius: CGFloat = compact ? 999 : 16
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        return configuration.label
            .background {
                // Resting list rows stay cheap. Only the tracked control needs
                // refraction, and a permanent glass label already provides it.
                if pressed && !hasGlass {
                    Color.clear
                        .enjoyGlass(cornerRadius: radius, interactive: true)
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .overlay {
                // The rim also reads on opaque artwork where a backdrop is hidden.
                if pressed && !hasGlass {
                    shape.fill(.primary.opacity(opaque ? 0.15 : 0.055))
                        .overlay {
                            shape.strokeBorder(
                                LinearGradient(colors: [.white.opacity(0.58), .clear, .white.opacity(0.32)],
                                               startPoint: .topLeading, endPoint: .bottomTrailing),
                                lineWidth: 0.8)
                        }
                        .allowsHitTesting(false)
                        .transition(.opacity)
                }
            }
            .opacity(enabled ? (pressed ? 0.90 : 1) : 0.45)
            .scaleEffect(pressed && !reduceMotion ? (compact ? 0.93 : 0.985) : 1)
            .animation(pressed || reduceMotion ? nil : .snappy(duration: 0.22), value: pressed)
    }
}

// MARK: - Native Liquid Glass Modifier (iOS 26+ Native .glassEffect, iOS 17-25 Material Fallback)

struct EnjoyGlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 24
    var interactive: Bool = false

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if opaque {
            content.background(EnjoyTheme.cardSurface(for: scheme), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if interactive {
                    content
                        .glassEffect(.regular.interactive(), in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                } else {
                    content
                        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                }
            } else {
                fallback(content)
            }
            #else
            fallback(content)
            #endif
        }
    }

    @ViewBuilder
    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: [.white.opacity(0.32), .white.opacity(0.08), .black.opacity(0.12)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        ),
                        lineWidth: 0.75
                    )
            )
            .shadow(color: .black.opacity(scheme == .dark ? 0.16 : 0.07), radius: 10, y: 4)
    }
}

struct EnjoyGlassCircle: ViewModifier {
    var overArtwork = false
    var interactive: Bool = true

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if opaque {
            content.background(EnjoyTheme.cardSurface(for: scheme), in: Circle())
        } else if overArtwork {
            // Clear glass still adds a strong white wash on pale artwork.
            // Attenuate only the lens, keeping the symbol at full contrast.
            content
                .background {
                    Circle().fill(.black.opacity(scheme == .light ? 0.095 : 0.14))
                    lens
                }
                .overlay {
                    Circle().strokeBorder(
                        LinearGradient(stops: [
                            .init(color: .white.opacity(0.90), location: 0),
                            .init(color: .white.opacity(0.28), location: 0.30),
                            .init(color: .black.opacity(0.10), location: 0.57),
                            .init(color: .white.opacity(0.65), location: 1)
                        ], startPoint: .topLeading, endPoint: .bottomTrailing),
                        lineWidth: 0.9
                    ).allowsHitTesting(false)
                }
                .shadow(color: .black.opacity(0.09), radius: 5, y: 2)
        } else {
            #if compiler(>=6.2)
            if #available(iOS 26.0, *) {
                if interactive {
                    content.glassEffect(.regular.interactive(), in: Circle())
                } else {
                    content.glassEffect(.regular, in: Circle())
                }
            } else {
                fallback(content)
            }
            #else
            fallback(content)
            #endif
        }
    }

    @ViewBuilder
    private var lens: some View {
        #if compiler(>=6.2)
        if #available(iOS 26.0, *) {
            Color.clear.glassEffect(.clear.interactive(), in: Circle())
                .opacity(scheme == .light ? 0.32 : 0.68)
        } else {
            Circle().fill(.ultraThinMaterial).opacity(0.32)
        }
        #else
        Circle().fill(.ultraThinMaterial).opacity(0.32)
        #endif
    }

    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Circle())
            .overlay(Circle().strokeBorder(.white.opacity(0.28), lineWidth: 0.75))
    }
}

extension View {
    func enjoyGlass(cornerRadius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(EnjoyGlassSurface(cornerRadius: cornerRadius, interactive: interactive))
    }

    func enjoyGlassCircle(interactive: Bool = true) -> some View {
        modifier(EnjoyGlassCircle(interactive: interactive))
            .contentShape(Circle())
    }

    // Keep the optical diameter and the circular hit area identical.
    func mediaDisc(_ diameter: CGFloat = EnjoyLayout.buttonSide, overArtwork: Bool = false) -> some View {
        frame(width: diameter, height: diameter)
            .fixedSize()
            .modifier(EnjoyGlassCircle(overArtwork: overArtwork))
            .contentShape(Circle())
    }
}

struct RetryButton: View {
    @Environment(\.colorScheme) private var scheme
    @Environment(AccountStore.self) private var account
    var overArtwork = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label("重试", systemImage: "arrow.clockwise")
                .font(EnjoyType.row.weight(.medium))
                .foregroundStyle(overArtwork ? Color.white : account.accentPreset.color(for: scheme))
                .padding(.horizontal, 6)
                .frame(minHeight: EnjoyLayout.buttonSide)
                .contentShape(Rectangle())
        }
        .buttonStyle(EnjoyPressStyle(compact: true))
    }
}

struct MoreActionsLabel: View {
    let color: Color

    var body: some View {
        Image(systemName: "ellipsis")
            .enjoyIcon(.action)
            .foregroundStyle(color)
            .enjoyButtonTarget()
    }
}

struct SeeAllLabel: View {
    var body: some View { ShelfActionLabel(title: "查看全部") }
}

struct ShelfActionLabel: View {
    let title: String
    @ScaledMetric(relativeTo: .footnote) private var size: CGFloat = 14
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Text(title)
            .font(.system(size: size, weight: .medium))
            .multilineTextAlignment(.trailing)
            .foregroundStyle(EnjoyTheme.secondaryInk(scheme))
            .frame(minWidth: EnjoyLayout.buttonSide, minHeight: EnjoyLayout.buttonSide, alignment: .trailing)
            .contentShape(Rectangle())
    }
}
