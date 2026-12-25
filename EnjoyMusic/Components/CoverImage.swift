import SwiftUI

struct CoverImage: View {
    @Environment(AccountStore.self) private var account: AccountStore?
    @Environment(\.colorScheme) private var colorScheme

    let url: URL?
    var cornerRadius: CGFloat = 11
    var isCircle: Bool = false

    private var accentColor: Color {
        (account?.accentPreset ?? EnjoyTheme.accentPresets[0]).color(for: colorScheme)
    }

    var body: some View {
        Color.clear
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let url {
                    AsyncImage(url: url, transaction: Transaction(animation: .easeInOut(duration: 0.2))) { phase in
                        switch phase {
                        case .success(let image):
                            image
                                .resizable()
                                .scaledToFill()
                        default:
                            webVinylPlaceholder
                        }
                    }
                } else {
                    webVinylPlaceholder
                }
            }
            .clipped()
            .clipShape(shape)
            .contentShape(shape)
    }

    private var shape: AnyShape {
        if isCircle {
            return AnyShape(Circle())
        }
        return AnyShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }

    /// Exact match for Mobile Web App & Miniprogram `.cover` placeholder (`frontend/mobile.css` lines 269-276):
    /// 135° gradient (selection -> raised 55% -> rule), 8% solid spindle, 38% inner groove, 56% outer record ring.
    private var webVinylPlaceholder: some View {
        let selectionTint = accentColor.opacity(colorScheme == .dark ? 0.14 : 0.09)
        let raised = EnjoyTheme.raised(for: colorScheme)
        let rule = EnjoyTheme.cardBorder(for: colorScheme)

        return ZStack {
            raised
            LinearGradient(
                stops: [
                    .init(color: selectionTint, location: 0.0),
                    .init(color: raised, location: 0.55),
                    .init(color: rule, location: 1.0),
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            Canvas { context, size in
                let side = min(size.width, size.height)
                guard side > 4 else { return }
                let cx = size.width * 0.5
                let cy = size.height * 0.5
                let grooveColor = colorScheme == .dark ? Color(hex: "#424248") : Color(hex: "#d8d8df")

                // Solid 8% radius center spindle
                let spindleR = side * 0.04
                let spindleRect = CGRect(x: cx - spindleR, y: cy - spindleR, width: spindleR * 2, height: spindleR * 2)
                context.fill(Path(ellipseIn: spindleRect), with: .color(grooveColor))

                // 38% inner groove ring
                let innerR = side * 0.19
                let innerRect = CGRect(x: cx - innerR, y: cy - innerR, width: innerR * 2, height: innerR * 2)
                context.stroke(Path(ellipseIn: innerRect), with: .color(grooveColor), lineWidth: 1)

                // 56% outer vinyl record ring
                let outerR = side * 0.28
                let outerRect = CGRect(x: cx - outerR, y: cy - outerR, width: outerR * 2, height: outerR * 2)
                context.stroke(Path(ellipseIn: outerRect), with: .color(grooveColor), lineWidth: 1)
            }
        }
    }
}
