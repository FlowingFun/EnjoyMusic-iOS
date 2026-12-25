import SwiftUI

struct CoverImage: View {
    @Environment(\.colorScheme) private var colorScheme

    let url: URL?
    var cornerRadius: CGFloat = 11
    var isCircle: Bool = false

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
                            webPlaceholder
                        }
                    }
                } else {
                    webPlaceholder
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

    /// Exact match for Web App `.cover` placeholder (`frontend/styles.css` lines 630-632):
    /// background: var(--raised); outer circle inset 20%, inner circle inset 43%, 1px stroke var(--faint).
    private var webPlaceholder: some View {
        ZStack {
            EnjoyTheme.raised(for: colorScheme)
            Canvas { context, size in
                let side = min(size.width, size.height)
                guard side > 2 else { return }
                let cx = size.width * 0.5
                let cy = size.height * 0.5
                let strokeColor = EnjoyTheme.faint(for: colorScheme).opacity(0.62)

                let outerRadius = side * 0.30 // inset 20% -> diameter 60%
                let outerRect = CGRect(
                    x: cx - outerRadius,
                    y: cy - outerRadius,
                    width: outerRadius * 2,
                    height: outerRadius * 2
                )
                context.stroke(Path(ellipseIn: outerRect), with: .color(strokeColor), lineWidth: 1)

                let innerRadius = side * 0.07 // inset 43% -> diameter 14%
                let innerRect = CGRect(
                    x: cx - innerRadius,
                    y: cy - innerRadius,
                    width: innerRadius * 2,
                    height: innerRadius * 2
                )
                context.stroke(Path(ellipseIn: innerRect), with: .color(strokeColor), lineWidth: 1)
            }
        }
    }
}
