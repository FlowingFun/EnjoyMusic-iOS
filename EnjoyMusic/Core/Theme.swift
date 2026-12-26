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
}

enum EnjoyTheme {
    // Keep the cross-client keys, with a sea-glass treatment for the iOS default.
    static let accentPresets: [AccentPreset] = [
        AccentPreset(id: "blue", label: "浅海蓝", swatchHex: "#19b8c1", lightHex: "#007985", darkHex: "#69e5d8"),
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

    static let favoriteRed = Color(hex: "#e34056")

    static func pageBase(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#10181F") : Color(hex: "#F8FBFB")
    }

    static func cardSurface(for scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(hex: "#1C2831") : .white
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

struct EnjoyPageBackground: View {
    @Environment(\.colorScheme) private var scheme
    let accent: Color

    var body: some View {
        EnjoyTheme.pageBase(for: scheme)
            .overlay {
                RadialGradient(colors: [accent.opacity(0.075), .clear],
                               center: .topTrailing, startRadius: 0, endRadius: 320)
                RadialGradient(colors: [.mint.opacity(0.11), .clear],
                               center: .topLeading, startRadius: 0, endRadius: 330)
            }
            .ignoresSafeArea()
            .allowsHitTesting(false)
    }
}

struct BrandMark: View {
    let side: CGFloat

    var body: some View {
        Image("LaunchLogo")
            .resizable()
            .frame(width: side, height: side)
            .clipShape(RoundedRectangle(cornerRadius: side * 0.25, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct PageHeading: View {
    let title: String
    let accent: Color

    var body: some View {
        HStack(spacing: 12) {
            if title == "乐己" { BrandMark(side: 50) }
            Text(title)
                .font(.system(.largeTitle, design: .rounded, weight: .bold))
                .accessibilityAddTraits(.isHeader)
            if title != "乐己" {
                Circle().fill(accent).frame(width: 7, height: 7).offset(y: 9)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
    }
}

/// An iridescent disc, drawn once at the size of its sleeve.
struct RecordSleeve: View {
    let url: URL?
    let side: CGFloat
    let accent: Color

    var body: some View {
        ZStack(alignment: .leading) {
            HStack(spacing: 0) {
                Spacer(minLength: 0)
                Circle()
                    .fill(AngularGradient(colors: [
                        .white, .mint.opacity(0.62), .cyan.opacity(0.3), .white,
                        .indigo.opacity(0.32), .white, .mint.opacity(0.5), .white
                    ], center: .center))
                    .background(.white, in: Circle())
                    .overlay {
                        Circle().fill(accent).scaleEffect(0.4)
                        Circle().fill(.white).scaleEffect(0.12)
                        Circle().strokeBorder(.white.opacity(0.8), lineWidth: 2)
                        Circle().strokeBorder(.black.opacity(0.08), lineWidth: 1).scaleEffect(0.92)
                        Circle().strokeBorder(.white.opacity(0.7), lineWidth: 1).scaleEffect(0.90)
                    }
                    .frame(width: side * 0.94, height: side * 0.94)
            }
            CoverImage(url: url, cornerRadius: side * 0.085)
                .frame(width: side, height: side)
                .shadow(color: .black.opacity(0.13), radius: 9, x: 5, y: 6)
        }
        .frame(width: side * 1.38, height: side)
        .accessibilityHidden(true)
    }
}

extension View {
    func paperPanel(_ scheme: ColorScheme) -> some View {
        background(EnjoyTheme.cardSurface(for: scheme).opacity(0.88),
                   in: RoundedRectangle(cornerRadius: 24, style: .continuous))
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
            .shadow(color: .black.opacity(0.16), radius: 14, y: 6)
    }
}

struct EnjoyGlassCircle: ViewModifier {
    var interactive: Bool = true

    @Environment(\.accessibilityReduceTransparency) private var opaque
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        if opaque {
            content.background(EnjoyTheme.cardSurface(for: scheme), in: Circle())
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
    private func fallback(_ content: Content) -> some View {
        content
            .background(.ultraThinMaterial, in: Circle())
            .overlay(
                Circle()
                    .strokeBorder(.white.opacity(0.28), lineWidth: 0.75)
            )
            .shadow(color: .black.opacity(0.18), radius: 8, y: 3)
    }
}

extension View {
    func enjoyGlass(cornerRadius: CGFloat = 24, interactive: Bool = false) -> some View {
        modifier(EnjoyGlassSurface(cornerRadius: cornerRadius, interactive: interactive))
    }

    func enjoyGlassCircle(interactive: Bool = true) -> some View {
        modifier(EnjoyGlassCircle(interactive: interactive))
    }
}
