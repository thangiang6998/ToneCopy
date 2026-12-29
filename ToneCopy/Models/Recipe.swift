import Foundation

struct RecipeCatalog: Codable {
    let version: String
    let recipes: [Recipe]
}

struct Recipe: Codable, Identifiable, Hashable {
    let id: String
    let name: String
    let subtitle: String
    let category: RecipeCategory
    let tag: String?
    let sampleImage: String
    let accentHex: String
    let notes: String?
    let ciFilterName: String?
    let ciFilterIntensity: Double?
    let parameters: RecipeParameters

    /// Optional filename located inside `ToneCopy/Resources/Recipes/` (e.g. "portra400.aae" or "purple_fix.plist")
    let adjustmentFile: String?

    /// Optional Base64-encoded raw AAE plist / PHAdjustmentData payload extracted from Apple Photos
    let customAdjustmentDataBase64: String?

    /// Marks user-imported recipes created on device
    var isCustom: Bool?

    init(
        id: String,
        name: String,
        subtitle: String,
        category: RecipeCategory,
        tag: String? = nil,
        sampleImage: String = "SamplePortrait",
        accentHex: String = "#E8C382",
        notes: String? = nil,
        ciFilterName: String? = nil,
        ciFilterIntensity: Double? = nil,
        parameters: RecipeParameters,
        adjustmentFile: String? = nil,
        customAdjustmentDataBase64: String? = nil,
        isCustom: Bool? = false
    ) {
        self.id = id
        self.name = name
        self.subtitle = subtitle
        self.category = category
        self.tag = tag
        self.sampleImage = sampleImage
        self.accentHex = accentHex
        self.notes = notes
        self.ciFilterName = ciFilterName
        self.ciFilterIntensity = ciFilterIntensity
        self.parameters = parameters
        self.adjustmentFile = adjustmentFile
        self.customAdjustmentDataBase64 = customAdjustmentDataBase64
        self.isCustom = isCustom
    }

    var hasEmbeddedAdjustmentPayload: Bool {
        (adjustmentFile?.isEmpty == false) || (customAdjustmentDataBase64?.isEmpty == false)
    }
}

/// Values use the native Apple Photos slider display scale:
/// - Standard bipolar sliders: `-100 ... +100`
/// - Unipolar sliders (`sharpness`, `noiseReduction`): `0 ... +100`
struct RecipeParameters: Codable, Hashable {
    var exposure: Int          // Phơi sáng
    var brilliance: Int        // Độ chói
    var highlights: Int        // Vùng sáng
    var shadows: Int           // Vùng tối
    var contrast: Int          // Tương phản
    var brightness: Int        // Độ sáng
    var blackPoint: Int        // Điểm đen
    var saturation: Int        // Độ bão hòa
    var vibrance: Int          // Độ tươi
    var warmth: Int            // Độ ấm
    var tint: Int              // Tông màu
    var sharpness: Int         // Độ sắc nét
    var noiseReduction: Int    // Khử nhiễu
    var vignette: Int          // Độ mờ viền (tùy chọn)

    init(
        exposure: Int = 0,
        brilliance: Int = 0,
        highlights: Int = 0,
        shadows: Int = 0,
        contrast: Int = 0,
        brightness: Int = 0,
        blackPoint: Int = 0,
        saturation: Int = 0,
        vibrance: Int = 0,
        warmth: Int = 0,
        tint: Int = 0,
        sharpness: Int = 0,
        noiseReduction: Int = 0,
        vignette: Int = 0
    ) {
        self.exposure = exposure
        self.brilliance = brilliance
        self.highlights = highlights
        self.shadows = shadows
        self.contrast = contrast
        self.brightness = brightness
        self.blackPoint = blackPoint
        self.saturation = saturation
        self.vibrance = vibrance
        self.warmth = warmth
        self.tint = tint
        self.sharpness = sharpness
        self.noiseReduction = noiseReduction
        self.vignette = vignette
    }

    var displayItems: [ParameterItem] {
        [
            ParameterItem(key: "exposure", title: "Phơi sáng", symbol: "plusminus.circle", value: exposure, isUnipolar: false),
            ParameterItem(key: "brilliance", title: "Độ chói", symbol: "sparkle", value: brilliance, isUnipolar: false),
            ParameterItem(key: "highlights", title: "Vùng sáng", symbol: "circle.dotted", value: highlights, isUnipolar: false),
            ParameterItem(key: "shadows", title: "Vùng tối", symbol: "moon.circle", value: shadows, isUnipolar: false),
            ParameterItem(key: "contrast", title: "Tương phản", symbol: "circle.lefthalf.filled", value: contrast, isUnipolar: false),
            ParameterItem(key: "brightness", title: "Độ sáng", symbol: "sun.max", value: brightness, isUnipolar: false),
            ParameterItem(key: "blackPoint", title: "Điểm đen", symbol: "circle.inset.filled", value: blackPoint, isUnipolar: false),
            ParameterItem(key: "saturation", title: "Độ bão hòa", symbol: "paintpalette", value: saturation, isUnipolar: false),
            ParameterItem(key: "vibrance", title: "Độ tươi", symbol: "wand.and.stars", value: vibrance, isUnipolar: false),
            ParameterItem(key: "warmth", title: "Độ ấm", symbol: "thermometer.medium", value: warmth, isUnipolar: false),
            ParameterItem(key: "tint", title: "Tông màu", symbol: "drop.halffull", value: tint, isUnipolar: false),
            ParameterItem(key: "sharpness", title: "Độ sắc nét", symbol: "triangle", value: sharpness, isUnipolar: true),
            ParameterItem(key: "noiseReduction", title: "Khử nhiễu", symbol: "checkerboard.rectangle", value: noiseReduction, isUnipolar: true),
            ParameterItem(key: "vignette", title: "Độ mờ viền", symbol: "viewfinder.circle", value: vignette, isUnipolar: false)
        ]
    }

    /// Plain-text summary mirroring Apple Photos slider names
    func plainTextSummary(for recipeName: String) -> String {
        var lines: [String] = ["ToneCopy • \(recipeName)"]
        for item in displayItems where item.value != 0 {
            lines.append("\(item.title): \(item.formattedValue)")
        }
        return lines.joined(separator: "\n")
    }
}

struct ParameterItem: Identifiable, Hashable {
    let key: String
    let title: String
    let symbol: String
    let value: Int
    let isUnipolar: Bool

    var id: String { key }

    var formattedValue: String {
        if isUnipolar {
            return "\(value)"
        }
        return value > 0 ? "+\(value)" : "\(value)"
    }

    /// Normalized progress for slider visualization in `[-1.0, 1.0]` (or `[0.0, 1.0]` if unipolar)
    var normalizedValue: Double {
        let clamped = max(isUnipolar ? 0 : -100, min(100, value))
        return Double(clamped) / 100.0
    }
}
