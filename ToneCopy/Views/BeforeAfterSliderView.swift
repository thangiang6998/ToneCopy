import SwiftUI
import UIKit

struct BeforeAfterSliderView: View {
    let beforeImage: UIImage
    let afterImage: UIImage
    @State private var splitPosition: CGFloat = 0.5
    @State private var isDragging: Bool = false

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            let height = geo.size.height
            let dividerX = width * splitPosition

            ZStack(alignment: .leading) {
                // Full "After" image underneath
                Image(uiImage: afterImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()

                // Cropped "Before" image on the left
                Image(uiImage: beforeImage)
                    .resizable()
                    .scaledToFill()
                    .frame(width: width, height: height)
                    .clipped()
                    .mask(
                        HStack(spacing: 0) {
                            Rectangle()
                                .frame(width: max(0, dividerX))
                            Spacer(minLength: 0)
                        }
                    )

                // Vertical divider line & draggable handle
                ZStack {
                    Rectangle()
                        .fill(Color.white.opacity(0.92))
                        .frame(width: 2, height: height)
                        .shadow(color: .black.opacity(0.5), radius: 3, x: 0, y: 0)

                    Circle()
                        .fill(Color.black.opacity(0.72))
                        .frame(width: isDragging ? 42 : 36, height: isDragging ? 42 : 36)
                        .overlay(
                            Circle()
                                .stroke(Color.white.opacity(0.9), lineWidth: 1.5)
                        )
                        .overlay(
                            HStack(spacing: 3) {
                                Image(systemName: "chevron.left")
                                Image(systemName: "chevron.right")
                            }
                            .font(.system(size: 10, weight: .bold))
                            .foregroundStyle(.white)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 8, x: 0, y: 2)
                }
                .position(x: dividerX, y: height / 2)

                // Corner labels
                VStack {
                    HStack {
                        labelPill("TRƯỚC")
                        Spacer()
                        labelPill("SAU", accent: true)
                    }
                    .padding(12)
                    Spacer()
                }
            }
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        if !isDragging {
                            withAnimation(.easeOut(duration: 0.12)) {
                                isDragging = true
                            }
                        }
                        let clamped = max(0.02, min(0.98, value.location.x / max(1, width)))
                        let previous = splitPosition
                        splitPosition = clamped

                        // Light haptic tick when passing center
                        if (previous < 0.5 && clamped >= 0.5) || (previous > 0.5 && clamped <= 0.5) {
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        }
                    }
                    .onEnded { _ in
                        withAnimation(.easeOut(duration: 0.18)) {
                            isDragging = false
                        }
                    }
            )
        }
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }

    private func labelPill(_ text: String, accent: Bool = false) -> some View {
        Text(text)
            .font(.system(size: 10, weight: .bold))
            .tracking(0.8)
            .foregroundStyle(accent ? AppTheme.background : .white)
            .padding(.horizontal, 9)
            .padding(.vertical, 5)
            .background(accent ? AppTheme.accent : Color.black.opacity(0.55))
            .clipShape(Capsule())
    }
}
