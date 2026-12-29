import SwiftUI
import UIKit
import PhotosUI

struct RecipeDetailView: View {
    let recipe: Recipe
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss

    @State private var userSelectedItem: PhotosPickerItem?
    @State private var customBeforeImage: UIImage?
    @State private var renderedAfterImage: UIImage?
    @State private var showAllParameters: Bool = true
    @State private var toastPayload: CopyToastPayload?
    @State private var toastTask: Task<Void, Never>?
    @State private var didCopyPulse: Bool = false

    private var activeBeforeImage: UIImage {
        customBeforeImage ?? SamplePhotoGenerator.baseImage(named: recipe.sampleImage)
    }

    private var displayedParameters: [ParameterItem] {
        if showAllParameters {
            return recipe.parameters.displayItems
        }
        return recipe.parameters.displayItems.filter { $0.value != 0 }
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                topBar

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 20) {
                        previewSection
                        metaSection
                        if let notes = recipe.notes, !notes.isEmpty {
                            notesCard(notes)
                        }
                        parametersSection
                    }
                    .padding(.horizontal, AppTheme.horizontalPadding)
                    .padding(.top, 8)
                    .padding(.bottom, 120)
                }
            }

            // Floating toast + Sticky bottom CTA
            VStack(spacing: 10) {
                if let toast = toastPayload {
                    CopyToastView(
                        payload: toast,
                        onOpenPhotos: { RecipePasteboardManager.shared.openPhotosApp() },
                        onDismiss: {
                            withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                                toastPayload = nil
                            }
                        }
                    )
                    .padding(.horizontal, AppTheme.horizontalPadding)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
                }

                stickyBottomBar
            }
        }
        .task(id: customBeforeImage) {
            renderPreview()
        }
        .onChange(of: userSelectedItem) { _, newItem in
            guard let newItem else { return }
            Task {
                if let data = try? await newItem.loadTransferable(type: Data.self),
                   let rawImage = UIImage(data: data) {
                    let normalized = rawImage.normalizedAndDownscaled(maxDimension: 1200)
                    await MainActor.run {
                        self.customBeforeImage = normalized
                    }
                }
            }
        }
    }

    // MARK: - Top Bar

    private var topBar: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(recipe.name)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .lineLimit(1)

                Text(recipe.subtitle)
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.textSecondary)
                    .lineLimit(1)
            }

            Spacer()

            HStack(spacing: 8) {
                Button {
                    UIImpactFeedbackGenerator(style: .light).impactOccurred()
                    store.toggleFavorite(recipe)
                } label: {
                    Image(systemName: store.isFavorite(recipe) ? "heart.fill" : "heart")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(store.isFavorite(recipe) ? AppTheme.accent : AppTheme.textPrimary)
                        .frame(width: 36, height: 36)
                        .background(AppTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)

                if recipe.isCustom == true {
                    Button(role: .destructive) {
                        store.deleteCustomRecipe(recipe)
                        dismiss()
                    } label: {
                        Image(systemName: "trash")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(.red.opacity(0.9))
                            .frame(width: 36, height: 36)
                            .background(AppTheme.surfaceElevated)
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

                Button {
                    dismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(AppTheme.textSecondary)
                        .frame(width: 36, height: 36)
                        .background(AppTheme.surfaceElevated)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, AppTheme.horizontalPadding)
        .padding(.top, 18)
        .padding(.bottom, 10)
    }

    // MARK: - Before / After Preview

    private var previewSection: some View {
        VStack(spacing: 10) {
            BeforeAfterSliderView(
                beforeImage: activeBeforeImage,
                afterImage: renderedAfterImage ?? activeBeforeImage
            )
            .aspectRatio(0.78, contentMode: .fit)

            HStack {
                Text("Kéo thanh giữa để so sánh Trước / Sau")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.textTertiary)

                Spacer()

                HStack(spacing: 8) {
                    if customBeforeImage != nil {
                        Button {
                            customBeforeImage = nil
                            userSelectedItem = nil
                        } label: {
                            Label("Ảnh mẫu", systemImage: "arrow.counterclockwise")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundStyle(AppTheme.textSecondary)
                        }
                        .buttonStyle(.plain)
                    }

                    PhotosPicker(selection: $userSelectedItem, matching: .images) {
                        Label("Thử ảnh của bạn", systemImage: "photo.badge.plus")
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(AppTheme.accent)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(AppTheme.surfaceElevated)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(AppTheme.border, lineWidth: 1)
                            )
                    }
                }
            }
        }
    }

    // MARK: - Metadata Pills

    private var metaSection: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(icon: recipe.category.symbolName, text: recipe.category.displayName, highlighted: true)
                if let tag = recipe.tag, !tag.isEmpty {
                    chip(icon: "tag", text: tag)
                }
                chip(
                    icon: "doc.zipper",
                    text: recipe.hasEmbeddedAdjustmentPayload ? "File AAE gốc" : "com.apple.photo v1.4"
                )
                if let filter = recipe.ciFilterName, !filter.isEmpty {
                    chip(icon: "camera.filters", text: filter.replacingOccurrences(of: "CIPhotoEffect", with: ""))
                }
            }
        }
    }

    private func chip(icon: String, text: String, highlighted: Bool = false) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 11, weight: .semibold))
            Text(text)
                .font(.system(size: 12, weight: .medium))
        }
        .foregroundStyle(highlighted ? AppTheme.accent : AppTheme.textSecondary)
        .padding(.horizontal, 11)
        .padding(.vertical, 6)
        .background(AppTheme.surface)
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .stroke(highlighted ? AppTheme.accent.opacity(0.35) : AppTheme.border, lineWidth: 1)
        )
    }

    private func notesCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "lightbulb.min")
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.accent)
                .padding(.top, 1)

            Text(text)
                .font(.system(size: 13))
                .lineSpacing(3)
                .foregroundStyle(AppTheme.textSecondary)
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }

    // MARK: - Apple Photos Parameters List

    private var parametersSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Thông số Apple Photos")
                        .font(.system(size: 16, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Tham chiếu các thanh trượt gốc trên iPhone")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.textTertiary)
                }

                Spacer()

                Button {
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showAllParameters.toggle()
                    }
                } label: {
                    Text(showAllParameters ? "Chỉ thay đổi" : "Hiện tất cả")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(AppTheme.accent)
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 2) {
                ForEach(displayedParameters) { item in
                    ParameterRowView(item: item)
                    if item.id != displayedParameters.last?.id {
                        Divider()
                            .overlay(AppTheme.subtleBorder)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(AppTheme.border, lineWidth: 1)
            )
        }
    }

    // MARK: - Sticky Bottom CTA Bar

    private var stickyBottomBar: some View {
        HStack(spacing: 10) {
            Button {
                RecipePasteboardManager.shared.copyTextSummaryOnly(for: recipe)
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                showToast(
                    title: "Đã copy danh sách thông số dạng chữ",
                    subtitle: "\(recipe.name) • Dán vào Ghi chú hoặc tin nhắn"
                )
            } label: {
                Image(systemName: "text.alignleft")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                    .frame(width: 54, height: 54)
                    .background(AppTheme.surfaceElevated)
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                            .stroke(AppTheme.border, lineWidth: 1)
                    )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Copy thông số dạng chữ")

            Button {
                performCopyRecipe()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: didCopyPulse ? "checkmark.circle.fill" : "doc.on.doc.fill")
                        .font(.system(size: 16, weight: .bold))
                    Text(didCopyPulse ? "Đã copy công thức!" : "Copy công thức")
                        .font(.system(size: 16, weight: .bold))
                }
                .foregroundStyle(AppTheme.background)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(didCopyPulse ? AppTheme.success : AppTheme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .shadow(color: (didCopyPulse ? AppTheme.success : AppTheme.accent).opacity(0.28), radius: 14, x: 0, y: 6)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AppTheme.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(
            LinearGradient(
                colors: [
                    AppTheme.background.opacity(0.0),
                    AppTheme.background.opacity(0.92),
                    AppTheme.background
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    // MARK: - Actions

    private func renderPreview() {
        CoreImageRenderer.shared.renderAsync(
            for: recipe,
            baseImage: customBeforeImage,
            thumbnail: false
        ) { rendered in
            self.renderedAfterImage = rendered
        }
    }

    private func performCopyRecipe() {
        let result = RecipePasteboardManager.shared.copyRecipe(recipe, includeTextSummary: true)
        UINotificationFeedbackGenerator().notificationOccurred(.success)

        withAnimation(.spring(response: 0.25, dampingFraction: 0.7)) {
            didCopyPulse = true
        }
        showToast(
            title: "Đã copy! Mở ứng dụng Ảnh -> Bấm biểu tượng (•••) -> Chọn Dán chỉnh sửa",
            subtitle: "\(recipe.name) • \(result.sourceDescription) (\(result.byteCount) B)"
        )

        Task {
            try? await Task.sleep(for: .seconds(1.8))
            await MainActor.run {
                withAnimation(.easeInOut(duration: 0.2)) {
                    didCopyPulse = false
                }
            }
        }
    }

    private func showToast(title: String, subtitle: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            toastPayload = CopyToastPayload(title: title, subtitle: subtitle)
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(5.0))
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        toastPayload = nil
                    }
                }
            }
        }
    }
}
