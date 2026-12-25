import SwiftUI

struct CoverImage: View {
    let url: URL?
    var cornerRadius: CGFloat = 10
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
                            placeholder
                        }
                    }
                } else {
                    placeholder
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

    private var placeholder: some View {
        ZStack {
            Color(.tertiarySystemFill)
            Circle()
                .strokeBorder(Color.secondary.opacity(0.28), lineWidth: 1)
                .padding(10)
            Circle()
                .strokeBorder(Color.secondary.opacity(0.28), lineWidth: 1)
                .frame(width: 10, height: 10)
        }
    }
}
