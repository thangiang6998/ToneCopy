import SwiftUI
import UIKit

struct ExploreView: View {
    @EnvironmentObject private var store: RecipeStore
    @State private var selectedRecipe: Recipe?
    @State private var showSearch: Bool = false
    @State private var showImporter: Bool = false
    @State private var showAnalyzer: Bool = false
    @State private var toastMessage: CopyToastPayload?
    @State private var toastDismissTask: Task<Void, Never>?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ZStack(alignment: .bottom) {
            AppTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                headerView
                if showSearch {
                    searchBar
                        .transition(.move(edge: .top).combined(with: .opacity))
                }
                categoryStrip
                recipeGrid
            }

            if let toast = toastMessage {
                CopyToastView(payload: toast, onOpenPhotos: {
                    RecipePasteboardManager.shared.openPhotosApp()
                }, onDismiss: {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        toastMessage = nil
                    }
                })
                .padding(.horizontal, 16)
                .padding(.bottom, 16)
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .sheet(item: $selectedRecipe) { recipe in
            RecipeDetailView(recipe: recipe)
                .environmentObject(store)
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.background)
        }
        .sheet(isPresented: $showImporter) {
            RecipeImporterSheet()
                .environmentObject(store)
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.background)
        }
        .sheet(isPresented: $showAnalyzer) {
            ImageAnalyzerView()
                .environmentObject(store)
                .presentationDragIndicator(.visible)
                .presentationBackground(AppTheme.background)
        }
    }

    // MARK: - Header

    private var headerView: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text("ToneCopy")
                        .font(.system(size: 28, weight: .bold, design: .default))
                        .tracking(-0.6)
                        .foregroundStyle(AppTheme.textPrimary)

                    Circle()
                        .fill(AppTheme.accent)
                        .frame(width: 6, height: 6)
                        .offset(y: -8)
                }

                Text("\(store.filteredRecipes.count) công thức • Nhấn giữ ảnh để xem gốc")
                    .font(.system(size: 12, weight: .regular))
                    .foregroundStyle(AppTheme.textSecondary)
            }

            Spacer()

            HStack(spacing: 6) {
                iconButton(
                    systemName: showSearch ? "xmark" : "magnifyingglass",
                    isActive: showSearch
                ) {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.85)) {
                        showSearch.toggle()
                        if !showSearch { store.searchText = "" }
                    }
                }

                iconButton(
                    systemName: store.showFavoritesOnly ? "heart.fill" : "heart",
                    isActive: store.showFavoritesOnly
                ) {
                    withAnimation(.spring(response: 0.25, dampingFraction: 0.8)) {
                        store.showFavoritesOnly.toggle()
                    }
                }

                iconButton(systemName: "wand.and.stars", isActive: false) {
                    showAnalyzer = true
                }

                iconButton(systemName: "plus.circle", isActive: false) {
                    showImporter = true
                }
            }
        }
        .padding(.horizontal, AppTheme.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 12)
    }

    private func iconButton(systemName: String, isActive: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: systemName)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(isActive ? AppTheme.background : AppTheme.textPrimary)
                .frame(width: 34, height: 34)
                .background(
                    Circle()
                        .fill(isActive ? AppTheme.accent : AppTheme.surfaceElevated)
                )
                .overlay(
                    Circle()
                        .stroke(AppTheme.border, lineWidth: isActive ? 0 : 1)
                )
        }
        .buttonStyle(.plain)
    }

    // MARK: - Search Bar

    private var searchBar: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.textTertiary)

            TextField("Tìm Portra, khử ám tím, Seoul...", text: $store.searchText)
                .font(.system(size: 14))
                .foregroundStyle(AppTheme.textPrimary)
                .autocorrectionDisabled()

            if !store.searchText.isEmpty {
                Button {
                    store.searchText = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .font(.system(size: 14))
                        .foregroundStyle(AppTheme.textTertiary)
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(AppTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
        .padding(.horizontal, AppTheme.horizontalPadding)
        .padding(.bottom, 10)
    }

    // MARK: - Category Filter Strip

    private var categoryStrip: some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(RecipeCategory.allCases) { category in
                        let isSelected = store.selectedCategory == category
                        Button {
                            withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
                                store.selectedCategory = category
                                proxy.scrollTo(category.id, anchor: .center)
                            }
                            UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: category.symbolName)
                                    .font(.system(size: 11, weight: .semibold))
                                Text(category.shortChipName)
                                    .font(.system(size: 13, weight: isSelected ? .semibold : .medium))
                            }
                            .foregroundStyle(isSelected ? AppTheme.background : AppTheme.textSecondary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 9)
                            .background(
                                Capsule()
                                    .fill(isSelected ? AppTheme.accent : AppTheme.surface)
                            )
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? Color.clear : AppTheme.border, lineWidth: 1)
                            )
                        }
                        .buttonStyle(.plain)
                        .id(category.id)
                    }
                }
                .padding(.horizontal, AppTheme.horizontalPadding)
                .padding(.vertical, 6)
            }
        }
        .padding(.bottom, 6)
    }

    // MARK: - Recipe Grid

    private var recipeGrid: some View {
        ScrollView(showsIndicators: false) {
            analyzerBanner
                .padding(.horizontal, AppTheme.horizontalPadding)
                .padding(.top, 4)
                .padding(.bottom, 10)

            if store.filteredRecipes.isEmpty {
                emptyState
            } else {
                LazyVGrid(columns: columns, spacing: 14) {
                    ForEach(store.filteredRecipes) { recipe in
                        RecipeCardView(
                            recipe: recipe,
                            isFavorite: store.isFavorite(recipe),
                            onTap: {
                                selectedRecipe = recipe
                            },
                            onToggleFavorite: {
                                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                                store.toggleFavorite(recipe)
                            },
                            onQuickCopy: {
                                let result = RecipePasteboardManager.shared.copyRecipe(recipe)
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                showToast(for: recipe, source: result.sourceDescription)
                            }
                        )
                    }
                }
                .padding(.horizontal, AppTheme.horizontalPadding)
                .padding(.top, 2)
                .padding(.bottom, 100)
            }
        }
    }

    private var analyzerBanner: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showAnalyzer = true
        } label: {
            HStack(spacing: 12) {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(AppTheme.accent.opacity(0.16))
                        .frame(width: 42, height: 42)
                    Image(systemName: "wand.and.stars")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Đọc ngược công thức từ ảnh mẫu")
                        .font(.system(size: 13.5, weight: .bold))
                        .foregroundStyle(AppTheme.textPrimary)
                    Text("Tải ảnh từ mạng để tự tách bộ chỉnh màu Apple Photos")
                        .font(.system(size: 11.5))
                        .foregroundStyle(AppTheme.textSecondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(AppTheme.accent)
            }
            .padding(12)
            .background(AppTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .stroke(AppTheme.accent.opacity(0.28), lineWidth: 1)
            )
        }
        .buttonStyle(.plain)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: store.showFavoritesOnly ? "heart.slash" : "photo.stack")
                .font(.system(size: 38, weight: .light))
                .foregroundStyle(AppTheme.textTertiary)
            Text(store.showFavoritesOnly ? "Chưa có công thức yêu thích" : "Không tìm thấy công thức phù hợp")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)
            Text("Thử đổi danh mục lọc hoặc bỏ từ khóa tìm kiếm.")
                .font(.system(size: 13))
                .foregroundStyle(AppTheme.textSecondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 80)
    }

    private func showToast(for recipe: Recipe, source: String) {
        toastDismissTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            toastMessage = CopyToastPayload(
                title: "Đã copy! Mở ứng dụng Ảnh -> Bấm biểu tượng (•••) -> Chọn Dán chỉnh sửa",
                subtitle: "\(recipe.name) • \(source)"
            )
        }
        toastDismissTask = Task {
            try? await Task.sleep(for: .seconds(4.5))
            if !Task.isCancelled {
                await MainActor.run {
                    withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
                        toastMessage = nil
                    }
                }
            }
        }
    }
}
