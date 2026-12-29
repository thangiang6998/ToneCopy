import SwiftUI
import UIKit

struct RecipeCardView: View {
    let recipe: Recipe
    let isFavorite: Bool
    let onTap: () -> Void
    let onToggleFavorite: () -> Void
    let onQuickCopy: () -> Void

    @State private var afterImage: UIImage?
    @State private var isShowingBefore: Bool = false

    private var beforeImage: UIImage {
        SamplePhotoGenerator.baseImage(named: recipe.sampleImage)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            ZStack(alignment: .top) {
                // Sample image container (3:4 vertical portrait ratio)
                GeometryReader { geo in
                    ZStack {
                        Image(uiImage: isShowingBefore ? beforeImage : (afterImage ?? beforeImage))
                            .resizable()
                            .scaledToFill()
                            .frame(width: geo.size.width, height: geo.size.height)
                            .clipped()
                            .animation(.easeInOut(duration: 0.16), value: isShowingBefore)

                        if afterImage == nil {
                            Color.black.opacity(0.18)
                        }
                    }
                }
                .aspectRatio(0.75, contentMode: .fit)
                .clipShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous)
                        .stroke(AppTheme.border, lineWidth: 1)
                )

                // Top badges & favorite button
                HStack(alignment: .top) {
                    if isShowingBefore {
                        badgePill(text: "GỐC", background: Color.black.opacity(0.78), foreground: AppTheme.accent)
                            .transition(.scale(scale: 0.9).combined(with: .opacity))
                    } else if let tag = recipe.tag, !tag.isEmpty {
                        badgePill(text: tag, background: Color.black.opacity(0.58), foreground: .white)
                    } else if recipe.isCustom == true {
                        badgePill(text: "CUSTOM", background: AppTheme.accent.opacity(0.9), foreground: AppTheme.background)
                    }

                    Spacer()

                    Button(action: onToggleFavorite) {
                        Image(systemName: isFavorite ? "heart.fill" : "heart")
                            .font(.system(size: 13, weight: .semibold))
                            .foregroundStyle(isFavorite ? AppTheme.accent : .white)
                            .frame(width: 28, height: 28)
                            .background(.ultraThinMaterial.opacity(0.85))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }
                .padding(8)

                // Subtle hold-to-compare hint in bottom-left
                VStack {
                    Spacer()
                    HStack {
                        HStack(spacing: 4) {
                            Circle()
                                .fill(Color(hex: recipe.accentHex))
                                .frame(width: 6, height: 6)
                            Text(recipe.category.shortChipName)
                                .font(.system(size: 10, weight: .medium))
                                .foregroundStyle(.white.opacity(0.92))
                        }
                        .padding(.horizontal, 7)
                        .padding(.vertical, 4)
                        .background(Color.black.opacity(0.52))
                        .clipShape(Capsule())

                        Spacer()
                    }
                    .padding(8)
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: AppTheme.cardCornerRadius, style: .continuous))
            .onTapGesture {
                onTap()
            }
            .onLongPressGesture(minimumDuration: 0.16, maximumDistance: 14, pressing: { pressing in
                if pressing != isShowingBefore {
                    withAnimation(.easeInOut(duration: 0.14)) {
                        isShowingBefore = pressing
                    }
                    if pressing {
                        UIImpactFeedbackGenerator(style: .soft).impactOccurred()
                    }
                }
            }, perform: {})
            .contextMenu {
                Button {
                    onQuickCopy()
                } label: {
                    Label("Copy công thức nhanh", systemImage: "doc.on.doc")
                }

                Button {
                    onToggleFavorite()
                } label: {
                    Label(isFavorite ? "Bỏ yêu thích" : "Thêm vào yêu thích", systemImage: isFavorite ? "heart.slash" : "heart")
                }

                Button {
                    onTap()
                } label: {
                    Label("Xem chi tiết thông số", systemImage: "slider.horizontal.3")
                }
            }

            // Title & subtitle
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.name)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)

                Text(recipe.subtitle)
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }
            .padding(.horizontal, 2)
            .onTapGesture {
                onTap()
            }
        }
        .task(id: recipe.id) {
            if let cached = CoreImageRenderer.shared.cachedImage(for: recipe, thumbnail: true) {
                self.afterImage = cached
                return
            }
            CoreImageRenderer.shared.renderAsync(for: recipe, thumbnail: true) { rendered in
                self.afterImage = rendered
            }
        }
    }

    private func badgePill(text: String, background: Color, foreground: Color) -> some View {
        Text(text)
            .font(.system(size: 9.5, weight: .bold))
            .tracking(0.5)
            .foregroundStyle(foreground)
            .padding(.horizontal, 7)
            .padding(.vertical, 4)
            .background(background)
            .clipShape(Capsule())
    }
}
