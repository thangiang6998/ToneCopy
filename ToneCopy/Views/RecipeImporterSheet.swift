import SwiftUI
import UIKit
import UniformTypeIdentifiers

struct RecipeImporterSheet: View {
    @EnvironmentObject private var store: RecipeStore
    @Environment(\.dismiss) private var dismiss

    @State private var recipeName: String = ""
    @State private var selectedCategory: RecipeCategory = .warmFilm
    @State private var snapshot: RecipePasteboardManager.ClipboardSnapshot?
    @State private var statusMessage: String?
    @State private var isError: Bool = false
    @State private var showFileImporter: Bool = false
    @State private var importedPayload: Data?
    @State private var importedFilename: String?
    @State private var importedParameters: RecipeParameters = RecipeParameters()

    var body: some View {
        NavigationStack {
            ZStack {
                AppTheme.background.ignoresSafeArea()

                ScrollView {
                    VStack(alignment: .leading, spacing: 18) {
                        introCard
                        actionsCard
                        if let statusMessage {
                            statusBanner(statusMessage, isError: isError)
                        }
                        if let snapshot {
                            clipboardDebugCard(snapshot)
                        }
                        if importedPayload != nil {
                            saveCustomRecipeCard
                        }
                        discoveredUTICard
                    }
                    .padding(AppTheme.horizontalPadding)
                    .padding(.bottom, 32)
                }
            }
            .navigationTitle("Nhập công thức")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Đóng") { dismiss() }
                        .foregroundStyle(AppTheme.accent)
                }
            }
        }
        .fileImporter(
            isPresented: $showFileImporter,
            allowedContentTypes: [
                UTType(filenameExtension: "aae"),
                .propertyList,
                .data,
                .xml
            ].compactMap { $0 },
            allowsMultipleSelection: false
        ) { result in
            handleFileImport(result)
        }
    }

    private var introCard: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Mở rộng kho công thức không giới hạn")
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)

            Text("Chỉnh một bức ảnh đẹp trong ứng dụng Ảnh iPhone → bấm (•••) → Sao chép chỉnh sửa, sau đó quay lại đây đọc trực tiếp dữ liệu PHAdjustmentData hoặc nhập file .aae / .plist.")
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

    private var actionsCard: some View {
        VStack(spacing: 10) {
            Button {
                readFromClipboard()
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "doc.on.clipboard.fill")
                        .font(.system(size: 16))
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Đọc từ Clipboard (Copy Edits)")
                            .font(.system(size: 14, weight: .semibold))
                        Text("Tự nhận diện UTI chuẩn trên phiên bản iOS của bạn")
                            .font(.system(size: 11))
                            .opacity(0.8)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                }
                .foregroundStyle(AppTheme.background)
                .padding(14)
                .background(AppTheme.accent)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            .buttonStyle(.plain)

            Button {
                showFileImporter = true
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: "folder.badge.plus")
                        .font(.system(size: 16))
                        .foregroundStyle(AppTheme.accent)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Chọn file .aae / .plist")
                            .font(.system(size: 14, weight: .semibold))
                            .foregroundStyle(AppTheme.textPrimary)
                        Text("Từ ứng dụng Tệp hoặc AirDrop")
                            .font(.system(size: 11))
                            .foregroundStyle(AppTheme.textSecondary)
                    }
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(AppTheme.textTertiary)
                }
                .padding(14)
                .background(AppTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(AppTheme.border, lineWidth: 1)
                )
            }
            .buttonStyle(.plain)
        }
    }

    private var saveCustomRecipeCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Lưu vào ToneCopy")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(AppTheme.textPrimary)

            TextField("Tên công thức (vd: Tone Da Nắng Đà Lạt)", text: $recipeName)
                .font(.system(size: 14))
                .padding(12)
                .background(AppTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(AppTheme.textPrimary)

            Picker("Danh mục", selection: $selectedCategory) {
                ForEach(RecipeCategory.allCases.filter { $0 != .all }) { cat in
                    Text(cat.displayName).tag(cat)
                }
            }
            .pickerStyle(.menu)
            .tint(AppTheme.accent)

            Button {
                saveImportedRecipe()
            } label: {
                Text("Lưu công thức mới")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(AppTheme.background)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 12)
                    .background(AppTheme.success)
                    .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .buttonStyle(.plain)
        }
        .padding(14)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .stroke(AppTheme.success.opacity(0.35), lineWidth: 1)
        )
    }

    private func clipboardDebugCard(_ snap: RecipePasteboardManager.ClipboardSnapshot) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("UTI phát hiện trong Clipboard")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(AppTheme.textPrimary)

            if snap.detectedUTIs.isEmpty {
                Text("Clipboard đang trống.")
                    .font(.system(size: 12))
                    .foregroundStyle(AppTheme.textSecondary)
            } else {
                ForEach(snap.detectedUTIs, id: \.self) { uti in
                    Text("• \(uti)")
                        .font(.system(size: 11.5, design: .monospaced))
                        .foregroundStyle(uti == snap.primaryPhotosUTI ? AppTheme.accent : AppTheme.textSecondary)
                }
            }

            if let preview = snap.decodedPreview, !preview.isEmpty {
                Divider().overlay(AppTheme.border)
                Text("Nội dung giải mã:")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(AppTheme.textSecondary)
                ScrollView(.horizontal, showsIndicators: true) {
                    Text(String(preview.prefix(1200)))
                        .font(.system(size: 10.5, design: .monospaced))
                        .foregroundStyle(AppTheme.textSecondary)
                }
                .frame(maxHeight: 160)
            }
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

    private var discoveredUTICard: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Trạng thái UTI Apple Photos")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(AppTheme.textSecondary)

            let saved = RecipePasteboardManager.shared.discoveredUTI
            Text(saved ?? "Mặc định: com.apple.photos.apple-adjustment-envelope & com.apple.photos.adjustment-data")
                .font(.system(size: 11, design: .monospaced))
                .foregroundStyle(saved != nil ? AppTheme.success : AppTheme.textTertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(AppTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func statusBanner(_ message: String, isError: Bool) -> some View {
        HStack(spacing: 8) {
            Image(systemName: isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(isError ? AppTheme.warning : AppTheme.success)
            Text(message)
                .font(.system(size: 12.5))
                .foregroundStyle(AppTheme.textPrimary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background((isError ? AppTheme.warning : AppTheme.success).opacity(0.14))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    // MARK: - Actions

    private func readFromClipboard() {
        let snap = RecipePasteboardManager.shared.inspectClipboard()
        self.snapshot = snap

        if let data = snap.rawPayload, !data.isEmpty {
            self.importedPayload = data
            self.importedFilename = "clipboard_\(Int(Date().timeIntervalSince1970)).aae"
            if let decoded = try? AAEEncoder.decodeAAE(data: data) {
                self.importedParameters = AAEEncoder.extractParameters(from: decoded)
            }
            isError = false
            statusMessage = "Đã bắt được dữ liệu chỉnh sửa (\(data.count) bytes) từ \(snap.primaryPhotosUTI ?? "Clipboard")."
        } else {
            self.importedPayload = nil
            isError = true
            statusMessage = "Chưa tìm thấy dữ liệu chỉnh sửa của Apple Photos trong Clipboard. Hãy mở app Ảnh -> bấm (•••) -> Sao chép chỉnh sửa trước."
        }
    }

    private func handleFileImport(_ result: Result<[URL], Error>) {
        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }

            do {
                let data = try Data(contentsOf: url)
                self.importedPayload = data
                self.importedFilename = url.lastPathComponent
                if recipeName.isEmpty {
                    recipeName = url.deletingPathExtension().lastPathComponent
                }
                if let decoded = try? AAEEncoder.decodeAAE(data: data) {
                    self.importedParameters = AAEEncoder.extractParameters(from: decoded)
                }
                isError = false
                statusMessage = "Đã đọc file \(url.lastPathComponent) (\(data.count) bytes). Đặt tên và nhấn Lưu."
            } catch {
                isError = true
                statusMessage = "Không thể đọc file: \(error.localizedDescription)"
            }
        case .failure(let error):
            isError = true
            statusMessage = "Lỗi chọn file: \(error.localizedDescription)"
        }
    }

    private func saveImportedRecipe() {
        guard let payload = importedPayload else { return }
        let finalName = recipeName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? "Công thức mới"
            : recipeName.trimmingCharacters(in: .whitespacesAndNewlines)

        let fileName = importedFilename ?? "custom_\(UUID().uuidString.prefix(8)).aae"
        if let dir = RecipePasteboardManager.shared.customRecipesDirectory() {
            try? payload.write(to: dir.appendingPathComponent(fileName), options: .atomic)
        }

        let newRecipe = Recipe(
            id: "custom_\(UUID().uuidString.prefix(8))",
            name: finalName,
            subtitle: "Đã nhập từ Apple Photos",
            category: selectedCategory,
            tag: "CUSTOM",
            sampleImage: selectedCategory == .stageFix ? "SampleConcert" : "SamplePortrait",
            accentHex: "#E8C382",
            notes: "Công thức chứa dữ liệu PHAdjustmentData/.aae gốc được nhập trực tiếp trên thiết bị.",
            parameters: importedParameters,
            adjustmentFile: fileName,
            customAdjustmentDataBase64: nil,
            isCustom: true
        )

        store.addCustomRecipe(newRecipe)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        dismiss()
    }
}
