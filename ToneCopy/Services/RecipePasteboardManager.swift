import UIKit
import Photos
import UniformTypeIdentifiers

/// Manages copying ToneCopy recipes onto `UIPasteboard.general` using Apple Photos'
/// adjustment data representations (`PHAdjustmentData` / `.aae` adjustment envelope),
/// and inspecting real Apple Photos clipboard items captured via "Copy Edits".
final class RecipePasteboardManager {
    static let shared = RecipePasteboardManager()

    /// Primary Apple Photos adjustment UTIs encountered across iOS 16–18.
    static let adjustmentEnvelopeUTI = "com.apple.photos.apple-adjustment-envelope"
    static let adjustmentDataUTI = "com.apple.photos.adjustment-data"
    static let photosURLScheme = "photos-redirect://"

    /// User-configurable custom UTI discovered from a real device's "Copy Edits" action.
    private let discoveredUTIKey = "ToneCopy.DiscoveredPasteboardUTI"

    var discoveredUTI: String? {
        get { UserDefaults.standard.string(forKey: discoveredUTIKey) }
        set { UserDefaults.standard.set(newValue, forKey: discoveredUTIKey) }
    }

    private init() {}

    struct CopyResult {
        let success: Bool
        let sourceDescription: String
        let byteCount: Int
        let utisWritten: [String]
    }

    struct ClipboardSnapshot {
        let detectedUTIs: [String]
        let primaryPhotosUTI: String?
        let rawPayload: Data?
        let decodedPreview: String?
    }

    // MARK: - Copy to UIPasteboard

    @discardableResult
    func copyRecipe(_ recipe: Recipe, includeTextSummary: Bool = true) -> CopyResult {
        let resolved = resolveAdjustmentPayload(for: recipe)
        let payloadData = resolved.data

        var item: [String: Any] = [
            Self.adjustmentEnvelopeUTI: payloadData,
            Self.adjustmentDataUTI: payloadData
        ]

        // If the user previously inspected a real "Copy Edits" payload on their exact iOS version,
        // write the payload to that discovered UTI as well.
        if let customUTI = discoveredUTI, !customUTI.isEmpty {
            item[customUTI] = payloadData
        }

        if includeTextSummary {
            item[UTType.utf8PlainText.identifier] = recipe.parameters.plainTextSummary(for: recipe.name)
        }

        UIPasteboard.general.setItems([item], options: [
            .localOnly: false
        ])

        return CopyResult(
            success: true,
            sourceDescription: resolved.sourceDescription,
            byteCount: payloadData.count,
            utisWritten: Array(item.keys).sorted()
        )
    }

    /// Copies only the human-readable Apple Photos slider list (useful for notes/sharing).
    func copyTextSummaryOnly(for recipe: Recipe) {
        UIPasteboard.general.string = recipe.parameters.plainTextSummary(for: recipe.name)
    }

    /// Opens the native iOS Photos app via `photos-redirect://`.
    @MainActor
    func openPhotosApp() {
        guard let url = URL(string: Self.photosURLScheme) else { return }
        if UIApplication.shared.canOpenURL(url) {
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        } else {
            // Attempt open anyway in case of LiveContainer sandbox quirks
            UIApplication.shared.open(url, options: [:], completionHandler: nil)
        }
    }

    // MARK: - Inspect Real Clipboard Payloads (from iOS Photos "Copy Edits")

    func inspectClipboard() -> ClipboardSnapshot {
        var allUTIs: [String] = []
        var matchedUTI: String?
        var payload: Data?

        for item in UIPasteboard.general.items {
            for (uti, value) in item {
                if !allUTIs.contains(uti) {
                    allUTIs.append(uti)
                }
                if matchedUTI == nil, uti.localizedCaseInsensitiveContains("com.apple.photos") || uti.localizedCaseInsensitiveContains("adjustment") {
                    matchedUTI = uti
                    if let data = value as? Data {
                        payload = data
                    } else if let str = value as? String, let data = str.data(using: .utf8) {
                        payload = data
                    } else if let dict = value as? [String: Any] {
                        payload = try? PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
                    }
                }
            }
        }

        // Persist the real UTI name so future copies mirror this device's exact iOS version
        if let matchedUTI, matchedUTI != Self.adjustmentDataUTI, matchedUTI != Self.adjustmentEnvelopeUTI {
            discoveredUTI = matchedUTI
        }

        var decodedPreview: String?
        if let payload {
            if let decoded = try? AAEEncoder.decodeAAE(data: payload),
               let jsonBytes = try? JSONSerialization.data(withJSONObject: decoded, options: [.prettyPrinted, .sortedKeys]),
               let jsonString = String(data: jsonBytes, encoding: .utf8) {
                decodedPreview = jsonString
            } else if let text = String(data: payload, encoding: .utf8) {
                decodedPreview = String(text.prefix(4000))
            }
        }

        return ClipboardSnapshot(
            detectedUTIs: allUTIs.sorted(),
            primaryPhotosUTI: matchedUTI,
            rawPayload: payload,
            decodedPreview: decodedPreview
        )
    }

    // MARK: - Payload Resolution

    private func resolveAdjustmentPayload(for recipe: Recipe) -> (data: Data, sourceDescription: String) {
        // 1. Check custom user-imported `.aae` / `.plist` saved in Documents/CustomRecipes/
        if let fileName = recipe.adjustmentFile, !fileName.isEmpty {
            if let docsURL = customRecipesDirectory()?.appendingPathComponent(fileName),
               let data = try? Data(contentsOf: docsURL), !data.isEmpty {
                return (data, "Custom file (\(fileName))")
            }

            // 2. Check bundled `Resources/Recipes/<fileName>`
            let nsName = fileName as NSString
            let base = nsName.deletingPathExtension
            let ext = nsName.pathExtension
            if let bundledURL = Bundle.main.url(
                forResource: base,
                withExtension: ext.isEmpty ? nil : ext,
                subdirectory: "Recipes"
            ), let data = try? Data(contentsOf: bundledURL), !data.isEmpty {
                return (data, "Bundle AAE (\(fileName))")
            }
        }

        // 3. Check embedded base64 payload in Recipes.json
        if let base64 = recipe.customAdjustmentDataBase64,
           !base64.isEmpty,
           let decoded = Data(base64Encoded: base64, options: .ignoreUnknownCharacters),
           !decoded.isEmpty {
            return (decoded, "Embedded Base64 PHAdjustmentData")
        }

        // 4. Synthesize valid `com.apple.photo` v1.4 AAE XML plist dynamically
        if let synthesized = try? AAEEncoder.buildAAEData(for: recipe) {
            return (synthesized, "Generated com.apple.photo v1.4 AAE")
        }

        // Fallback plain-text UTF-8 data (should never trigger)
        let fallback = recipe.parameters.plainTextSummary(for: recipe.name).data(using: .utf8) ?? Data()
        return (fallback, "Fallback text")
    }

    func customRecipesDirectory() -> URL? {
        guard let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first else {
            return nil
        }
        let dir = docs.appendingPathComponent("CustomRecipes", isDirectory: true)
        if !FileManager.default.fileExists(atPath: dir.path) {
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        }
        return dir
    }

    /// Creates a `PHAdjustmentData` instance representing this recipe (for PhotoKit workflows).
    func makePHAdjustmentData(for recipe: Recipe) -> PHAdjustmentData {
        let resolved = resolveAdjustmentPayload(for: recipe)
        return PHAdjustmentData(
            formatIdentifier: AAEEncoder.formatIdentifier,
            formatVersion: AAEEncoder.formatVersion,
            data: resolved.data
        )
    }
}
