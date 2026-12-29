import SwiftUI
import UIKit
import PhotosUI

/// Interactive screen allowing users to upload any filtered reference photo from the web
/// (and optionally a neutral baseline photo), reverse-engineer an Apple Photos recipe,
/// preview Before/After live, tweak parameters, copy to Apple Photos, or save to ToneCopy.
struct ImageAnalyzerView: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss

    @State private var refPickerItem: PhotosPickerItem?
    @State private var baselinePickerItem: PhotosPickerItem?
    @State private var targetPickerItem: PhotosPickerItem?

    @State private var referenceImage: UIImage?
    @State private var baselineImage: UIImage?
    @State private var testTargetImage: UIImage?

    @State private var isAnalyzing: Bool = false
    @State private var analysisResult: ImageAnalysisResult?
    @State private var editableParams: RecipeParameters = RecipeParameters()
    @State private var recipeName: String = ""
    @State private var selectedCategory: RecipeCategory = .warmFilm
    @State private var previewAfterImage: UIImage?
    @State private var showSliderTweaks: Bool = true
    @State private var toastPayload: CopyToastPayload?
    @State private var toastTask: Task<Void, Never>?
    @State private var previewTask: Task<Void, Never>?
    @State private var errorMessage: String?

    private var activeBeforeImage: UIImage {
        if let testTargetImage { return testTargetImage }
        if let baselineImage { return baselineImage }
        let sampleName = selectedCategory == .stageFix ? "SampleConcert" : "SamplePortrait"
        return SamplePhotoGenerator.baseImage(named: sampleName)
    }

    private var liveRecipe: Recipe {
        Recipe(
            id: analysisResult?.recipe.id ?? "analyzed_preview",
            name: recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                ? (analysisResult?.recipe.name ?? "Công thức từ ảnh mẫu")
                : recipeName.trimmingCharacters(in: .whitespacesAndNewlines),
            subtitle: analysisResult?.recipe.subtitle ?? "Đọc ngược từ ảnh mẫu",
            category: selectedCategory,
            tag: "AI SCAN",
            sampleImage: selectedCategory == .stageFix ? "SampleConcert" : "SamplePortrait",
            accentHex: analysisResult?.dominantHexColors.first ?? "#E8C382",
            notes: analysisResult?.summary,
            ciFilterName: analysisResult?.recipe.ciFilterName,
            ciFilterIntensity: analysisResult?.recipe.ciFilterIntensity,
            parameters: editableParams,
            isCustom: true
        )
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottom) {
                AppTheme.background.ignoresSafeArea()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        uploadSection

                        if let errorMessage {
                            errorBanner(errorMessage)
                        }

                        if isAnalyzing {
                            analyzingCard
                        } else if let result = analysisResult {
                            paletteAndMetricsCard(result)
                            summaryCard(result.summary)
                            previewCard
                            detailsFormCard
                            parametersEditorCard
                        }
                    }
                    .padding(.horizontal, AppTheme.horizontalPadding)
                    .padding(.top, 12)
                    .padding(.bottom, analysisResult != nil ? 130 : 32)
                }

                if analysisResult != nil {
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
                        bottomActionBar
                    }
                }
            }
            .navigationTitle("Đọc công thức từ ảnh")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .onChange(of: refPickerItem) { _, newItem in
            loadImage(from: newItem) { img in
                self.referenceImage = img
                runAnalysis()
            }
        }
        .onChange(of: baselinePickerItem) { _, newItem in
            loadImage(from: newItem) { img in
                self.baselineImage = img
                if referenceImage != nil {
                    runAnalysis()
                }
            }
        }
        .onChange(of: targetPickerItem) { _, newItem in
            loadImage(from: newItem) { img in
                self.testTargetImage = img
                renderLivePreview()
            }
        }
        .onChange(of: editableParams) { _, _ in
            renderLivePreview()
        }
        .onChange(of: selectedCategory) { _, _ in
            renderLivePreview()
        }
    }

    // MARK: - Upload Section

    private var uploadSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Tải ảnh mẫu có bộ lọc")
                    .font(.system(size: 16, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)

                Text("Chọn ảnh bạn tải từ mạng (Instagram, Pinterest, Xiaohongshu...) để ToneCopy phân tích bảng màu, ánh sáng, độ ấm và xuất công thức gần nhất cho Apple Photos.")
                    .font(.system(size: 12.5))
                    .lineSpacing(3)
                    .foregroundStyle(AppTheme.textSecondary)
            }

            HStack(spacing: 12) {
                // Primary reference photo picker
                PhotosPicker(selection: $refPickerItem, matching: .images) {
                    uploadTile(
                        image: referenceImage,
                        title: referenceImage == nil ? "Chọn ảnh mẫu" : "Đổi ảnh mẫu",
                        subtitle: "Bắt buộc",
                        icon: "photo.badge.plus",
                        highlighted: true
                    )
                }
                .buttonStyle(.plain)

                // Optional baseline photo picker for paired Before/After diff
                PhotosPicker(selection: $baselinePickerItem, matching: .images) {
                    uploadTile(
                        image: baselineImage,
                        title: baselineImage == nil ? "Ảnh gốc" : "Đổi ảnh gốc",
                        subtitle: "Tùy chọn (chính xác hơn)",
                        icon: "arrow.left.arrow.right.square",
                        highlighted: false
                    )
                }
                .buttonStyle(.plain)
            }

            if baselineImage != nil {
                Button {
                    baselineImage = nil
                    baselinePickerItem = nil
                    if referenceImage != nil { runAnalysis() }
                } label: {
                    Label("Bỏ ảnh gốc đối chiếu", systemImage: "xmark.circle")
                        .font(.system(size: 12))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func uploadTile(image: UIImage?, title: String, subtitle: String, icon: String, highlighted: Bool) -> some View {
        ZStack {
            if let image {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFill()
                    .frame(height: 150)
                    .clipped()
                    .overlay(
                        LinearGradient(
                            colors: [.clear, .black.opacity(0.75)],
                            startPoint: .center,
                            endPoint: .bottom
                        )
                    )
                    .overlay(alignment: .bottomLeading) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title)
                                .font(.system(size: 12.5, weight: .semibold))
                                .foregroundStyle(.white)
                            Text(subtitle)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.white.opacity(0.75))
                        }
                        .padding(10)
                    }
            } else {
                VStack(spacing: 8) {
                    Image(systemName: icon)
                        .font(.system(size: 26, weight: .light))
                        .foregroundStyle(highlighted ? AppTheme.accent : AppTheme.textSecondary)

                    Text(title)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(AppTheme.textPrimary)

                    Text(subtitle)
                        .font(.system(size: 10.5))
                        .foregroundStyle(AppTheme.textTertiary)
                        .multilineTextAlignment(.center)
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
            }
        }
        .frame(maxWidth: .infinity)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(
                    highlighted ? AppTheme.accent.opacity(referenceImage == nil ? 0.55 : 0.25) : AppTheme.border,
                    style: StrokeStyle(lineWidth: 1.2, dash: image == nil ? [6, 5] : [])
                )
        )
    }

    // MARK: - Analyzing State

    private var analyzingCard: some View {
        HStack(spacing: 12) {
            ProgressView()
                .tint(AppTheme.accent)
            VStack(alignment: .leading, spacing: 2) {
                Text("Đang đọc ngược thông số màu...")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(AppTheme.textPrimary)
                Text("Phân tích histogram, vùng sáng/tối, nhiệt độ màu và độ sắc nét.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(AppTheme.textSecondary)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: - Palette & Metrics

    private func paletteAndMetricsCard(_ result: ImageAnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Bảng màu & chỉ số phát hiện")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                Text(result.isPairedComparison ? "So cặp Trước/Sau" : "Đọc từ 1 ảnh")
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(AppTheme.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(AppTheme.accent.opacity(0.14))
                    .clipShape(Capsule())
            }

            HStack(spacing: 8) {
                ForEach(result.dominantHexColors, id: \.self) { hex in
                    VStack(spacing: 4) {
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(Color(hex: hex))
                            .frame(height: 30)
                            .overlay(
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .stroke(Color.white.opacity(0.12), lineWidth: 1)
                            )
                        Text(hex)
                            .font(.system(size: 9.5, design: .monospaced))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    .frame(maxWidth: .infinity)
                }
            }

            HStack(spacing: 8) {
                metricPill("Độ sáng", "\(Int((result.metrics.averageLuminance * 100).rounded()))%")
                metricPill("Bão hòa", "\(Int((result.metrics.averageSaturation * 100).rounded()))%")
                metricPill("Tương phản", "\(Int((result.metrics.contrastSpread * 100).rounded()))%")
                metricPill("Độ ấm", result.metrics.warmthBias >= 0 ? "Ấm" : "Lạnh")
            }
        }
        .padding(14)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }

    private func metricPill(_ label: String, _ value: String) -> some View {
        VStack(spacing: 2) {
            Text(value)
                .font(.system(size: 12.5, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)
            Text(label)
                .font(.system(size: 10))
                .foregroundStyle(AppTheme.textTertiary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(AppTheme.surfaceElevated)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func summaryCard(_ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "wand.and.stars")
                .font(.system(size: 15))
                .foregroundStyle(AppTheme.accent)
                .padding(.top, 1)
            Text(text)
                .font(.system(size: 12.5))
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

    // MARK: - Live Preview

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Xem thử công thức vừa đọc")
                    .font(.system(size: 15, weight: .bold))
                    .foregroundStyle(AppTheme.textPrimary)
                Spacer()
                PhotosPicker(selection: $targetPickerItem, matching: .images) {
                    Label(testTargetImage == nil ? "Thử ảnh khác" : "Đổi ảnh thử", systemImage: "photo")
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(AppTheme.accent)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppTheme.surfaceElevated)
                        .clipShape(Capsule())
                }
            }

            BeforeAfterSliderView(
                beforeImage: activeBeforeImage,
                afterImage: previewAfterImage ?? activeBeforeImage
            )
            .aspectRatio(0.82, contentMode: .fit)
        }
    }

    // MARK: - Name & Category

    private var detailsFormCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Đặt tên & phân loại")
                .font(.system(size: 14, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)

            TextField("Tên công thức", text: $recipeName)
                .font(.system(size: 14))
                .padding(12)
                .background(AppTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(AppTheme.textPrimary)

            HStack {
                Text("Danh mục")
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Picker("Danh mục", selection: $selectedCategory) {
                    ForEach(RecipeCategory.allCases.filter { $0 != .all }) { cat in
                        Text(cat.displayName).tag(cat)
                    }
                }
                .pickerStyle(.menu)
                .tint(AppTheme.accent)
            }
        }
        .padding(14)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }

    // MARK: - Adjustable Parameters

    private var parametersEditorCard: some View {
        VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(.easeInOut(duration: 0.2)) {
                    showSliderTweaks.toggle()
                }
            } label: {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Tinh chỉnh thông số Apple Photos")
                            .font(.system(size: 15, weight: .bold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Kéo trực tiếp để khớp màu ưng ý nhất")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textTertiary)
                    }
                    Spacer()
                    Image(systemName: showSliderTweaks ? "chevron.up" : "chevron.down")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AppTheme.textSecondary)
                }
            }
            .buttonStyle(.plain)

            if showSliderTweaks {
                VStack(spacing: 12) {
                    sliderRow("Phơi sáng", value: $editableParams.exposure, range: -100...100)
                    sliderRow("Độ chói", value: $editableParams.brilliance, range: -100...100)
                    sliderRow("Vùng sáng", value: $editableParams.highlights, range: -100...100)
                    sliderRow("Vùng tối", value: $editableParams.shadows, range: -100...100)
                    sliderRow("Tương phản", value: $editableParams.contrast, range: -100...100)
                    sliderRow("Độ sáng", value: $editableParams.brightness, range: -100...100)
                    sliderRow("Điểm đen", value: $editableParams.blackPoint, range: -100...100)
                    sliderRow("Độ bão hòa", value: $editableParams.saturation, range: -100...100)
                    sliderRow("Độ tươi", value: $editableParams.vibrance, range: -100...100)
                    sliderRow("Độ ấm", value: $editableParams.warmth, range: -100...100)
                    sliderRow("Tông màu", value: $editableParams.tint, range: -100...100)
                    sliderRow("Độ sắc nét", value: $editableParams.sharpness, range: 0...100)
                    sliderRow("Khử nhiễu", value: $editableParams.noiseReduction, range: 0...100)
                    sliderRow("Độ mờ viền", value: $editableParams.vignette, range: -100...100)
                }
                .padding(.top, 6)
            }
        }
        .padding(14)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.border, lineWidth: 1)
        )
    }

    private func sliderRow(_ title: String, value: Binding<Int>, range: ClosedRange<Int>) -> some View {
        let doubleBinding = Binding<Double>(
            get: { Double(value.wrappedValue) },
            set: { value.wrappedValue = Int($0.rounded()) }
        )
        return VStack(spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 13))
                    .foregroundStyle(AppTheme.textSecondary)
                Spacer()
                Text(value.wrappedValue > 0 && range.lowerBound < 0 ? "+\(value.wrappedValue)" : "\(value.wrappedValue)")
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(value.wrappedValue == 0 ? AppTheme.textTertiary : (value.wrappedValue > 0 ? AppTheme.positive : AppTheme.negative))
            }
            Slider(value: doubleBinding, in: Double(range.lowerBound)...Double(range.upperBound), step: 1)
                .tint(AppTheme.accent)
        }
    }

    // MARK: - Bottom Action Bar

    private var bottomActionBar: some View {
        HStack(spacing: 10) {
            Button {
                saveToStore()
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 14, weight: .semibold))
                    Text("Lưu kho")
                        .font(.system(size: 14, weight: .semibold))
                }
                .foregroundStyle(AppTheme.textPrimary)
                .frame(height: 52)
                .padding(.horizontal, 18)
                .background(AppTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .stroke(AppTheme.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)

            Button {
                copyAnalyzedRecipe()
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "doc.on.doc.fill")
                        .font(.system(size: 15, weight: .bold))
                    Text("Copy công thức")
                        .font(.system(size: 15.5, weight: .bold))
                }
                .foregroundStyle(AppTheme.background)
                .frame(maxWidth: .infinity)
                .frame(height: 52)
                .background(AppTheme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 15, style: .continuous))
                .shadow(color: AppTheme.accent.opacity(0.28), radius: 14, x: 0, y: 6)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, AppTheme.horizontalPadding)
        .padding(.top, 10)
        .padding(.bottom, 16)
        .background(
            LinearGradient(
                colors: [
                    AppTheme.background.opacity(0),
                    AppTheme.background.opacity(0.94),
                    AppTheme.background
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea(edges: .bottom)
        )
    }

    private func errorBanner(_ message: String) -> some View {
        HStack(spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warning)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(AppTheme.textPrimary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.warning.opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Logic

    private func loadImage(from item: PhotosPickerItem?, completion: @escaping (UIImage) -> Void) {
        guard let item else { return }
        Task {
            if let data = try? await item.loadTransferable(type: Data.self),
               let rawImage = UIImage(data: data) {
                let normalized = rawImage.normalizedAndDownscaled(maxDimension: 1200)
                await MainActor.run {
                    completion(normalized)
                }
            }
        }
    }

    private func runAnalysis() {
        guard let referenceImage else { return }
        errorMessage = nil
        isAnalyzing = true

        ImageRecipeAnalyzer.analyzeAsync(referenceImage: referenceImage, baselineImage: baselineImage) { outcome in
            isAnalyzing = false
            switch outcome {
            case .success(let result):
                self.analysisResult = result
                self.editableParams = result.recipe.parameters
                self.recipeName = result.recipe.name
                self.selectedCategory = result.recipe.category
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                renderLivePreview()
            case .failure(let error):
                self.errorMessage = error.localizedDescription
                UINotificationFeedbackGenerator().notificationOccurred(.error)
            }
        }
    }

    private func renderLivePreview() {
        guard analysisResult != nil else { return }
        previewTask?.cancel()
        let recipe = liveRecipe
        let source = activeBeforeImage
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(45))
            guard !Task.isCancelled else { return }
            CoreImageRenderer.shared.renderAsync(for: recipe, baseImage: source, thumbnail: true) { img in
                self.previewAfterImage = img
            }
        }
    }

    private func copyAnalyzedRecipe() {
        let recipe = liveRecipe
        let result = RecipePasteboardManager.shared.copyRecipe(recipe, includeTextSummary: true)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        showToast(
            title: "Đã copy! Mở ứng dụng Ảnh -> Bấm biểu tượng (•••) -> Chọn Dán chỉnh sửa",
            subtitle: "\(recipe.name) • \(result.sourceDescription)"
        )
    }

    private func saveToStore() {
        let recipe = liveRecipe
        store.addCustomRecipe(recipe)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        showToast(
            title: "Đã lưu \"\(recipe.name)\" vào kho ToneCopy",
            subtitle: "Bạn có thể tìm lại trong danh mục \(recipe.category.displayName)"
        )
    }

    private func showToast(title: String, subtitle: String) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.35, dampingFraction: 0.85)) {
            toastPayload = CopyToastPayload(title: title, subtitle: subtitle)
        }
        toastTask = Task {
            try? await Task.sleep(for: .seconds(4.8))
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
