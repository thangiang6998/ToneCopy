import Foundation
import CoreGraphics
import Compression

/// Serializes and deserializes Apple Photos `.aae` adjustment envelopes
/// (`formatIdentifier: "com.apple.photo"`, `formatVersion: "1.4"`).
///
/// The inner `adjustmentData` blob in an Apple `.aae` XML plist is a JSON document
/// compressed with raw DEFLATE (RFC 1951), which maps directly to `COMPRESSION_ZLIB`
/// in Apple's Compression framework.
enum AAEEncoder {
    static let formatIdentifier = "com.apple.photo"
    static let formatVersion = "1.4"
    static let editorBundleID = "com.apple.photos"

    /// Builds a complete Apple Photos `.aae` XML plist Data payload for a given recipe.
    static func buildAAEData(for recipe: Recipe, referenceSize: CGSize = CGSize(width: 3024, height: 4032)) throws -> Data {
        let payloadJSON = buildAdjustmentJSON(for: recipe, referenceSize: referenceSize)
        let jsonData = try JSONSerialization.data(withJSONObject: payloadJSON, options: [.sortedKeys])
        let compressedData = try rawDeflate(jsonData)

        let plistDict: [String: Any] = [
            "adjustmentBaseVersion": 0,
            "adjustmentData": compressedData,
            "adjustmentEditorBundleID": editorBundleID,
            "adjustmentFormatIdentifier": formatIdentifier,
            "adjustmentFormatVersion": formatVersion,
            "adjustmentRenderTypes": 0,
            "adjustmentTimestamp": Date()
        ]

        return try PropertyListSerialization.data(
            fromPropertyList: plistDict,
            format: .xml,
            options: 0
        )
    }

    /// Builds a lightweight `PHAdjustmentData`-compatible dictionary payload
    /// matching Apple Photos' `formatIdentifier` / `formatVersion` envelope.
    static func buildAdjustmentEnvelopeDictionary(for recipe: Recipe) throws -> [String: Any] {
        let aaeData = try buildAAEData(for: recipe)
        return [
            "formatIdentifier": formatIdentifier,
            "formatVersion": formatVersion,
            "editorBundleID": editorBundleID,
            "adjustmentData": aaeData,
            "recipeName": recipe.name
        ]
    }

    /// Builds the decoded JSON structure stored inside `adjustmentData`.
    static func buildAdjustmentJSON(for recipe: Recipe, referenceSize: CGSize) -> [String: Any] {
        let p = recipe.parameters
        func norm(_ value: Int) -> Double {
            (Double(max(-100, min(100, value))) / 100.0 * 1000.0).rounded() / 1000.0
        }

        var adjustments: [[String: Any]] = []

        // 1. SmartTone (Exposure, Brilliance, Highlights, Shadows, Contrast, Brightness, Black Point)
        let hasTone = [p.exposure, p.brilliance, p.highlights, p.shadows, p.contrast, p.brightness, p.blackPoint].contains { $0 != 0 }
        if hasTone {
            let smartToneSettings: [String: Any] = [
                "auto": false,
                "inputExposure": norm(p.exposure),
                "inputLocalLight": norm(p.brilliance),
                "inputHighlights": norm(p.highlights),
                "inputShadows": norm(p.shadows),
                "inputContrast": norm(p.contrast),
                "inputBrightness": norm(p.brightness),
                "inputBlack": norm(p.blackPoint)
            ]
            adjustments.append([
                "enabled": true,
                "formatIdentifier": formatIdentifier,
                "formatVersion": 1,
                "identifier": "SmartTone",
                "settings": smartToneSettings
            ])
        }

        // 2. SmartColor (Saturation, Vibrance)
        if p.saturation != 0 || p.vibrance != 0 {
            let smartColorSettings: [String: Any] = [
                "auto": false,
                "inputColor": norm(p.saturation),
                "inputContrast": norm(p.vibrance),
                "inputCast": 0.0
            ]
            adjustments.append([
                "enabled": true,
                "formatIdentifier": formatIdentifier,
                "formatVersion": 1,
                "identifier": "SmartColor",
                "settings": smartColorSettings
            ])
        }

        // 3. WhiteBalance (Warmth / Temperature, Tint)
        if p.warmth != 0 || p.tint != 0 {
            let whiteBalanceSettings: [String: Any] = [
                "auto": false,
                "inputType": 0,
                "inputWarmth": norm(p.warmth),
                "inputTint": norm(p.tint),
                "inputTemperature": (6500.0 + Double(p.warmth) * 20.0).rounded()
            ]
            adjustments.append([
                "enabled": true,
                "formatIdentifier": formatIdentifier,
                "formatVersion": 1,
                "identifier": "WhiteBalance",
                "settings": whiteBalanceSettings
            ])
        }

        // 4. Sharpen
        if p.sharpness > 0 {
            adjustments.append([
                "enabled": true,
                "formatIdentifier": formatIdentifier,
                "formatVersion": 1,
                "identifier": "Sharpen",
                "settings": [
                    "inputIntensity": norm(p.sharpness)
                ]
            ])
        }

        // 5. NoiseReduction
        if p.noiseReduction > 0 {
            adjustments.append([
                "enabled": true,
                "formatIdentifier": formatIdentifier,
                "formatVersion": 1,
                "identifier": "NoiseReduction",
                "settings": [
                    "inputNoiseLevel": norm(p.noiseReduction),
                    "inputSharpness": 0.4
                ]
            ])
        }

        // 6. Vignette
        if p.vignette != 0 {
            adjustments.append([
                "enabled": true,
                "formatIdentifier": formatIdentifier,
                "formatVersion": 1,
                "identifier": "Vignette",
                "settings": [
                    "inputIntensity": norm(p.vignette),
                    "inputRadius": 1.0
                ]
            ])
        }

        // 7. Optional CoreImage Effect (Mono, Tonal, Noir, Fade, Transfer, etc.)
        if let effectName = recipe.ciFilterName, !effectName.isEmpty {
            let intensity = recipe.ciFilterIntensity ?? 1.0
            adjustments.append([
                "enabled": true,
                "formatIdentifier": formatIdentifier,
                "formatVersion": 1,
                "identifier": "Effect",
                "settings": [
                    "kind": effectName,
                    "intensity": (intensity * 1000.0).rounded() / 1000.0
                ]
            ])
        }

        return [
            "formatVersion": 1,
            "metadata": [
                "masterHeight": Int(referenceSize.height),
                "masterWidth": Int(referenceSize.width),
                "orientation": 1
            ],
            "versionInfo": [
                "appVersion": "1.0",
                "buildNumber": "21F90",
                "platform": "iOS",
                "schemaRevision": 0
            ],
            "adjustments": adjustments
        ]
    }

    /// Parses an Apple Photos `.aae` XML/binary plist and extracts its inner JSON dictionary (if present).
    static func decodeAAE(data: Data) throws -> [String: Any] {
        var format = PropertyListSerialization.PropertyListFormat.xml
        guard let plist = try PropertyListSerialization.propertyList(
            from: data,
            options: [],
            format: &format
        ) as? [String: Any] else {
            throw AAEError.invalidPlist
        }

        if let compressed = plist["adjustmentData"] as? Data,
           let inflated = try? rawInflate(compressed),
           let json = try? JSONSerialization.jsonObject(with: inflated) as? [String: Any] {
            return json
        }
        return plist
    }

    /// Best-effort conversion of decoded Apple `.aae` JSON into ToneCopy's `RecipeParameters`.
    static func extractParameters(from decodedJSON: [String: Any]) -> RecipeParameters {
        var params = RecipeParameters()
        guard let adjustments = decodedJSON["adjustments"] as? [[String: Any]] else {
            return params
        }

        func toSlider(_ value: Any?) -> Int {
            if let num = value as? Double {
                return max(-100, min(100, Int((num * 100.0).rounded())))
            }
            if let num = value as? NSNumber {
                return max(-100, min(100, Int((num.doubleValue * 100.0).rounded())))
            }
            return 0
        }

        for adj in adjustments {
            let identifier = (adj["identifier"] as? String ?? "").lowercased()
            let settings = adj["settings"] as? [String: Any] ?? [:]

            switch identifier {
            case "smarttone":
                params.exposure = toSlider(settings["inputExposure"])
                params.brilliance = toSlider(settings["inputLocalLight"])
                params.highlights = toSlider(settings["inputHighlights"])
                params.shadows = toSlider(settings["inputShadows"])
                params.contrast = toSlider(settings["inputContrast"])
                params.brightness = toSlider(settings["inputBrightness"])
                params.blackPoint = toSlider(settings["inputBlack"])
            case "smartcolor":
                params.saturation = toSlider(settings["inputColor"])
                params.vibrance = toSlider(settings["inputContrast"])
            case "whitebalance":
                params.warmth = toSlider(settings["inputWarmth"])
                params.tint = toSlider(settings["inputTint"])
            case "sharpen":
                params.sharpness = max(0, toSlider(settings["inputIntensity"]))
            case "noisereduction":
                params.noiseReduction = max(0, toSlider(settings["inputNoiseLevel"]))
            case "vignette":
                params.vignette = toSlider(settings["inputIntensity"])
            default:
                continue
            }
        }
        return params
    }

    // MARK: - Compression (RFC 1951 raw deflate)

    static func rawDeflate(_ data: Data) throws -> Data {
        guard !data.isEmpty else { return Data() }
        let dstCapacity = max(data.count + 256, 1024)
        var dstBuffer = Data(count: dstCapacity)

        let compressedSize = data.withUnsafeBytes { srcPtr -> Int in
            dstBuffer.withUnsafeMutableBytes { dstPtr -> Int in
                guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress,
                      let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress else {
                    return 0
                }
                return compression_encode_buffer(
                    dstBase,
                    dstCapacity,
                    srcBase,
                    data.count,
                    nil,
                    COMPRESSION_ZLIB
                )
            }
        }

        guard compressedSize > 0 else {
            throw AAEError.compressionFailed
        }
        dstBuffer.count = compressedSize
        return dstBuffer
    }

    static func rawInflate(_ data: Data) throws -> Data {
        guard !data.isEmpty else { return Data() }
        var dstCapacity = max(data.count * 8, 4096)

        for _ in 0..<4 {
            var dstBuffer = Data(count: dstCapacity)
            let decompressedSize = data.withUnsafeBytes { srcPtr -> Int in
                dstBuffer.withUnsafeMutableBytes { dstPtr -> Int in
                    guard let srcBase = srcPtr.bindMemory(to: UInt8.self).baseAddress,
                          let dstBase = dstPtr.bindMemory(to: UInt8.self).baseAddress else {
                        return 0
                    }
                    return compression_decode_buffer(
                        dstBase,
                        dstCapacity,
                        srcBase,
                        data.count,
                        nil,
                        COMPRESSION_ZLIB
                    )
                }
            }
            if decompressedSize > 0 && decompressedSize < dstCapacity {
                dstBuffer.count = decompressedSize
                return dstBuffer
            }
            dstCapacity *= 4
        }
        throw AAEError.decompressionFailed
    }

    enum AAEError: LocalizedError {
        case invalidPlist
        case compressionFailed
        case decompressionFailed

        var errorDescription: String? {
            switch self {
            case .invalidPlist: return "Không đọc được định dạng Property List (.aae / .plist)."
            case .compressionFailed: return "Lỗi nén dữ liệu PHAdjustmentData (zlib raw deflate)."
            case .decompressionFailed: return "Lỗi giải nén dữ liệu adjustmentData từ file .aae."
            }
        }
    }
}
