import UIKit
import CoreGraphics

/// Result produced by analyzing a downloaded reference photo (JPEG/PNG/HEIC)
/// and estimating the closest Apple Photos adjustment recipe.
struct ImageAnalysisResult {
    let recipe: Recipe
    let summary: String
    let dominantHexColors: [String]
    let metrics: AnalysisMetrics
    let isPairedComparison: Bool
}

struct AnalysisMetrics {
    let averageLuminance: Double      // 0...1
    let contrastSpread: Double        // p90 - p10
    let averageSaturation: Double     // 0...1
    let warmthBias: Double            // -1 (cool) ... +1 (warm)
    let tintBias: Double              // -1 (green) ... +1 (magenta/purple)
    let blackLift: Double             // p2 luminance (0...1)
    let vignetteStrength: Double      // center - corner brightness
    let sharpnessScore: Double        // normalized edge energy
}

/// Real pixel-level colorimetry engine that reverse-engineers an approximate
/// Apple Photos recipe from any plain reference photo (or a Before/After pair).
enum ImageRecipeAnalyzer {
    private static let sampleDimension = 180

    private struct ImageStats {
        var meanR: Double = 0
        var meanG: Double = 0
        var meanB: Double = 0
        var lumMean: Double = 0
        var lumStd: Double = 0
        var p2: Double = 0
        var p10: Double = 0
        var p15: Double = 0
        var p50: Double = 0
        var p85: Double = 0
        var p90: Double = 0
        var p98: Double = 0
        var satMean: Double = 0
        var satP90: Double = 0
        var satP95: Double = 0
        var shadowR: Double = 0
        var shadowG: Double = 0
        var shadowB: Double = 0
        var midR: Double = 0
        var midG: Double = 0
        var midB: Double = 0
        var highR: Double = 0
        var highG: Double = 0
        var highB: Double = 0
        var warmthBias: Double = 0       // -1 ... +1
        var tintBias: Double = 0         // -1 (green) ... +1 (magenta)
        var centerLum: Double = 0
        var cornerLum: Double = 0
        var sharpnessEnergy: Double = 0
        var noiseEstimate: Double = 0
        var dominantHex: [String] = []
    }

    /// Analyzes a single filtered reference photo on a background queue.
    static func analyzeAsync(
        referenceImage: UIImage,
        baselineImage: UIImage? = nil,
        completion: @escaping (Result<ImageAnalysisResult, Error>) -> Void
    ) {
        DispatchQueue.global(qos: .userInitiated).async {
            do {
                let result = try analyze(referenceImage: referenceImage, baselineImage: baselineImage)
                DispatchQueue.main.async {
                    completion(.success(result))
                }
            } catch {
                DispatchQueue.main.async {
                    completion(.failure(error))
                }
            }
        }
    }

    static func analyze(
        referenceImage: UIImage,
        baselineImage: UIImage? = nil
    ) throws -> ImageAnalysisResult {
        guard let refStats = extractStats(from: referenceImage) else {
            throw AnalyzerError.unreadableImage
        }

        let baseStats = baselineImage.flatMap { extractStats(from: $0) }
        let isPaired = baseStats != nil

        let params: RecipeParameters
        let ciFilter: String?
        let ciIntensity: Double
        if let baseStats {
            (params, ciFilter, ciIntensity) = derivePairedParameters(from: baseStats, to: refStats)
        } else {
            (params, ciFilter, ciIntensity) = deriveSingleImageParameters(from: refStats)
        }

        let category = classifyCategory(stats: refStats, params: params)
        let suggestedName = suggestRecipeName(category: category, stats: refStats, params: params)
        let summary = buildSummary(stats: refStats, params: params, category: category, isPaired: isPaired)

        let metrics = AnalysisMetrics(
            averageLuminance: refStats.lumMean,
            contrastSpread: refStats.p90 - refStats.p10,
            averageSaturation: refStats.satMean,
            warmthBias: refStats.warmthBias,
            tintBias: refStats.tintBias,
            blackLift: refStats.p2,
            vignetteStrength: refStats.centerLum - refStats.cornerLum,
            sharpnessScore: refStats.sharpnessEnergy
        )

        let recipe = Recipe(
            id: "analyzed_\(UUID().uuidString.prefix(8))",
            name: suggestedName,
            subtitle: isPaired ? "Đọc ngược từ cặp Trước/Sau" : "Đọc ngược từ ảnh mẫu",
            category: category,
            tag: "AI SCAN",
            sampleImage: category == .stageFix ? "SampleConcert" : "SamplePortrait",
            accentHex: refStats.dominantHex.first ?? "#E8C382",
            notes: summary,
            ciFilterName: ciFilter,
            ciFilterIntensity: ciIntensity,
            parameters: params,
            isCustom: true
        )

        return ImageAnalysisResult(
            recipe: recipe,
            summary: summary,
            dominantHexColors: refStats.dominantHex,
            metrics: metrics,
            isPairedComparison: isPaired
        )
    }

    // MARK: - Single Reference Image Estimation

    private static func deriveSingleImageParameters(from s: ImageStats) -> (RecipeParameters, String?, Double) {
        func clamp(_ value: Double, min low: Int = -100, max high: Int = 100) -> Int {
            Int(max(Double(low), min(Double(high), value.rounded())))
        }

        let isMonochrome = s.satP95 < 0.075 && s.satMean < 0.035
        let dynamicSpread = s.p90 - s.p10
        let shadowGap = s.p15 - s.p2
        let highlightGap = s.p98 - s.p85

        // 1. Exposure & Brightness (compared against balanced 0.49 midtone median)
        let exposure = clamp((s.p50 - 0.49) * 145.0, min: -65, max: 65)
        let brightness = clamp((s.lumMean - 0.48) * 105.0, min: -45, max: 45)

        // 2. Contrast (compared against typical photographic spread ~0.62 and std ~0.21)
        let spreadDelta = dynamicSpread - 0.62
        let stdDelta = s.lumStd - 0.21
        let contrast = clamp(spreadDelta * 135.0 + stdDelta * 110.0, min: -45, max: 58)

        // 3. Highlights (compressed top end -> negative recovery; crisp airy high key -> slight lift)
        var highlights = 0
        if s.p98 > 0.94 && highlightGap < 0.14 {
            highlights = clamp(-35.0 - (0.14 - highlightGap) * 210.0, min: -75, max: -12)
        } else if s.p98 < 0.86 {
            highlights = clamp((s.p98 - 0.92) * 260.0, min: -55, max: 0)
        } else {
            highlights = clamp((s.p85 - 0.78) * 80.0, min: -35, max: 24)
        }

        // 4. Shadows (lifted soft film shadows vs deep moody shadows)
        var shadows = 0
        if s.p2 > 0.06 {
            shadows = clamp(18.0 + (s.p2 - 0.06) * 240.0, min: 10, max: 58)
        } else if shadowGap > 0.18 && s.p50 > 0.44 {
            shadows = clamp((shadowGap - 0.12) * 190.0, min: 0, max: 46)
        } else if s.p15 < 0.14 {
            shadows = clamp((s.p15 - 0.22) * 180.0, min: -45, max: 0)
        }

        // 5. Brilliance (overall clarity/fill balance)
        let brilliance = clamp((shadows > 0 ? 12.0 : 0.0) + (0.50 - abs(s.p50 - 0.50)) * 22.0 + (highlights < -25 ? 8.0 : 0.0), min: -25, max: 38)

        // 6. Black Point (deep crushed blacks vs faded film blacks)
        let blackPoint: Int
        if s.p2 <= 0.035 {
            blackPoint = clamp(16.0 + (0.035 - s.p2) * 700.0, min: 12, max: 46)
        } else if s.p2 >= 0.095 {
            blackPoint = clamp(-12.0 - (s.p2 - 0.095) * 160.0, min: -28, max: -6)
        } else {
            blackPoint = clamp((0.065 - s.p2) * 240.0, min: -8, max: 18)
        }

        // 7. Saturation & Vibrance
        let saturation: Int
        let vibrance: Int
        if isMonochrome {
            saturation = -100
            vibrance = 0
        } else {
            // Typical natural photo average saturation sits near ~0.28–0.32
            saturation = clamp((s.satMean - 0.29) * 165.0, min: -65, max: 48)
            let vividSpread = s.satP90 - s.satMean
            vibrance = clamp((vividSpread - 0.22) * 100.0 + (s.satMean > 0.34 ? 10.0 : 0.0), min: -20, max: 42)
        }

        // 8. Warmth & Tint (ignore for pure B&W)
        let warmth: Int
        let tint: Int
        if isMonochrome {
            warmth = 0
            tint = 0
        } else {
            // Combine midtone and highlight color bias so subject/mood drives WB accurately
            warmth = clamp(s.warmthBias * 145.0, min: -75, max: 75)
            tint = clamp(s.tintBias * 185.0, min: -70, max: 70)
        }

        // 9. Vignette (center brightness minus corners)
        let vigDelta = s.centerLum - s.cornerLum
        let vignette = vigDelta > 0.07 ? clamp((vigDelta - 0.06) * 160.0, min: 0, max: 42) : 0

        // 10. Sharpness & Noise Reduction estimates
        let sharpness = clamp((s.sharpnessEnergy - 0.035) * 320.0, min: 0, max: 36)
        let noiseReduction = clamp((s.noiseEstimate - 0.014) * 900.0, min: 0, max: 40)

        // 11. Optional CIPhotoEffect hint for closer preview character
        var ciFilter: String? = nil
        var ciIntensity: Double = 0.0
        if isMonochrome {
            if contrast >= 28 {
                ciFilter = "CIPhotoEffectNoir"
                ciIntensity = 1.0
            } else if shadows >= 18 {
                ciFilter = "CIPhotoEffectTonal"
                ciIntensity = 0.92
            } else {
                ciFilter = "CIPhotoEffectMono"
                ciIntensity = 1.0
            }
        } else if s.p2 > 0.09 && warmth > 10 {
            ciFilter = "CIPhotoEffectFade"
            ciIntensity = 0.20
        } else if warmth > 22 && contrast < 6 {
            ciFilter = "CIPhotoEffectTransfer"
            ciIntensity = 0.22
        }

        let params = RecipeParameters(
            exposure: exposure,
            brilliance: brilliance,
            highlights: highlights,
            shadows: shadows,
            contrast: contrast,
            brightness: brightness,
            blackPoint: blackPoint,
            saturation: saturation,
            vibrance: vibrance,
            warmth: warmth,
            tint: tint,
            sharpness: sharpness,
            noiseReduction: noiseReduction,
            vignette: vignette
        )

        return (params, ciFilter, ciIntensity)
    }

    // MARK: - Paired Before → After Estimation (Higher Accuracy)

    private static func derivePairedParameters(from base: ImageStats, to target: ImageStats) -> (RecipeParameters, String?, Double) {
        func clamp(_ value: Double, min low: Int = -100, max high: Int = 100) -> Int {
            Int(max(Double(low), min(Double(high), value.rounded())))
        }

        let isMonochrome = target.satP95 < 0.075 && target.satMean < 0.035

        let exposure = clamp((target.p50 - base.p50) * 190.0, min: -85, max: 85)
        let brightness = clamp((target.lumMean - base.lumMean) * 145.0, min: -65, max: 65)
        let contrast = clamp(((target.p90 - target.p10) - (base.p90 - base.p10)) * 210.0, min: -65, max: 75)
        let highlights = clamp((target.p85 - base.p85) * 180.0, min: -85, max: 65)
        let shadows = clamp((target.p15 - base.p15) * 210.0, min: -65, max: 80)
        let brilliance = clamp(((target.p50 - base.p50) * 90.0) + (shadows > 0 ? 10.0 : -4.0), min: -40, max: 55)
        let blackPoint = clamp((base.p2 - target.p2) * 360.0, min: -45, max: 65)

        let saturation = isMonochrome ? -100 : clamp((target.satMean - base.satMean) * 240.0, min: -100, max: 75)
        let vibrance = isMonochrome ? 0 : clamp((target.satP90 - base.satP90) * 165.0 - Double(saturation) * 0.25, min: -40, max: 55)

        let warmth = isMonochrome ? 0 : clamp((target.warmthBias - base.warmthBias) * 210.0, min: -90, max: 90)
        let tint = isMonochrome ? 0 : clamp((target.tintBias - base.tintBias) * 250.0, min: -85, max: 85)

        let vigDelta = (target.centerLum - target.cornerLum) - (base.centerLum - base.cornerLum)
        let vignette = clamp(vigDelta * 190.0, min: -25, max: 55)

        let sharpness = clamp((target.sharpnessEnergy - base.sharpnessEnergy) * 420.0, min: 0, max: 55)
        let noiseReduction = clamp((base.noiseEstimate - target.noiseEstimate) * 1100.0, min: 0, max: 50)

        let ciFilter: String? = isMonochrome ? (contrast > 24 ? "CIPhotoEffectNoir" : "CIPhotoEffectMono") : nil
        let ciIntensity: Double = isMonochrome ? 1.0 : 0.0

        let params = RecipeParameters(
            exposure: exposure,
            brilliance: brilliance,
            highlights: highlights,
            shadows: shadows,
            contrast: contrast,
            brightness: brightness,
            blackPoint: blackPoint,
            saturation: saturation,
            vibrance: vibrance,
            warmth: warmth,
            tint: tint,
            sharpness: sharpness,
            noiseReduction: noiseReduction,
            vignette: vignette
        )
        return (params, ciFilter, ciIntensity)
    }

    // MARK: - Classification & Human-Readable Summary

    private static func classifyCategory(stats s: ImageStats, params p: RecipeParameters) -> RecipeCategory {
        if p.saturation <= -95 {
            return .blackWhite
        }
        // Heavy magenta/purple/blue/green stage cast
        if s.lumMean < 0.36 && (abs(s.tintBias) > 0.14 || abs(s.warmthBias) > 0.28) {
            return .stageFix
        }
        if s.lumMean > 0.57 && p.saturation <= -10 && abs(p.warmth) <= 16 {
            return .cleanWhite
        }
        if s.lumMean > 0.50 && p.shadows >= 12 && p.contrast <= 0 && p.warmth >= -14 && p.warmth <= 16 {
            return .korean
        }
        if p.warmth >= 12 {
            return .warmFilm
        }
        return .street
    }

    private static func suggestRecipeName(category: RecipeCategory, stats s: ImageStats, params p: RecipeParameters) -> String {
        switch category {
        case .blackWhite:
            return p.contrast >= 24 ? "B&W Noir Quét Nhanh" : "Đen Trắng Mềm (Scan)"
        case .stageFix:
            if s.tintBias > 0.15 { return "Tone Sân Khấu Tím/Hồng" }
            if s.tintBias < -0.15 { return "Tone Đèn Xanh Lá" }
            return s.warmthBias < -0.18 ? "Tone LED Xanh Dương" : "Tone Đèn Đêm Scan"
        case .cleanWhite:
            return "Clean White (Scan)"
        case .korean:
            return p.tint >= 8 ? "Pastel Hàn Quốc (Scan)" : "Seoul Soft (Scan)"
        case .warmFilm:
            return p.blackPoint < 0 || s.p2 > 0.08 ? "Warm Film Matte (Scan)" : "Analog Warm (Scan)"
        case .street:
            return p.exposure < -8 ? "Dark Moody (Scan)" : "Street Film (Scan)"
        case .all:
            return "Công thức từ ảnh mẫu"
        }
    }

    private static func buildSummary(stats s: ImageStats, params p: RecipeParameters, category: RecipeCategory, isPaired: Bool) -> String {
        var traits: [String] = []
        if isPaired {
            traits.append("Đã tính độ lệch trực tiếp giữa ảnh gốc và ảnh mẫu")
        }

        if p.saturation <= -95 {
            traits.append("ảnh đơn sắc đen trắng")
        } else {
            if p.warmth >= 14 { traits.append("tông ấm vàng") }
            else if p.warmth <= -14 { traits.append("tông lạnh xanh") }
            else { traits.append("cân bằng trắng trung tính") }

            if p.tint >= 14 { traits.append("pha sắc hồng/tím") }
            else if p.tint <= -14 { traits.append("ngả xanh lá nhẹ") }

            if p.saturation <= -15 { traits.append("độ bão hòa dịu") }
            else if p.saturation >= 15 { traits.append("màu rực nổi bật") }
        }

        if p.contrast >= 18 { traits.append("tương phản cao") }
        else if p.contrast <= -10 { traits.append("tương phản mềm") }

        if s.p2 > 0.085 { traits.append("vùng đen nâng lì kiểu phim") }
        else if p.blackPoint >= 20 { traits.append("vùng đen sâu") }

        if p.vignette >= 12 { traits.append("viền tối nhẹ") }

        let body = traits.joined(separator: ", ")
        return "Phân tích: \(body.prefix(1).uppercased() + body.dropFirst()). Gợi ý nhóm \(category.displayName) — bạn có thể kéo chỉnh thêm thanh trượt bên dưới rồi bấm Copy công thức."
    }

    // MARK: - Pixel Extraction

    private static func extractStats(from image: UIImage) -> ImageStats? {
        let normalized = image.normalizedAndDownscaled(maxDimension: 512)
        guard let cgImage = normalized.cgImage else { return nil }
        let width = sampleDimension
        let aspect = max(0.35, min(2.8, Double(cgImage.height) / max(1.0, Double(cgImage.width))))
        let height = max(64, Int((Double(width) * aspect).rounded()))

        let bytesPerPixel = 4
        let bytesPerRow = width * bytesPerPixel
        var buffer = [UInt8](repeating: 0, count: height * bytesPerRow)

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: &buffer,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        ) else {
            return nil
        }

        ctx.interpolationQuality = .medium
        ctx.draw(cgImage, in: CGRect(x: 0, y: 0, width: width, height: height))

        let pixelCount = width * height
        var lums = [Double]()
        var sats = [Double]()
        lums.reserveCapacity(pixelCount)
        sats.reserveCapacity(pixelCount)

        var lumGrid = [Double](repeating: 0, count: pixelCount)

        var sumR = 0.0, sumG = 0.0, sumB = 0.0
        var sumLum = 0.0, sumSat = 0.0

        var shR = 0.0, shG = 0.0, shB = 0.0, shN = 0.0
        var mdR = 0.0, mdG = 0.0, mdB = 0.0, mdN = 0.0
        var hiR = 0.0, hiG = 0.0, hiB = 0.0, hiN = 0.0

        var centerSum = 0.0, centerN = 0.0
        var cornerSum = 0.0, cornerN = 0.0

        // Coarse color quantization for dominant palette (4x4x4 = 64 bins)
        var bins = [Int: (count: Int, r: Double, g: Double, b: Double)]()

        for y in 0..<height {
            let ny = Double(y) / Double(height)
            let inCenterY = ny >= 0.25 && ny <= 0.75
            let inCornerY = ny <= 0.18 || ny >= 0.82

            for x in 0..<width {
                let idx = (y * width + x) * bytesPerPixel
                let r = Double(buffer[idx]) / 255.0
                let g = Double(buffer[idx + 1]) / 255.0
                let b = Double(buffer[idx + 2]) / 255.0

                let lum = 0.2126 * r + 0.7152 * g + 0.0722 * b
                let maxC = max(r, g, b)
                let minC = min(r, g, b)
                let sat = maxC > 0.0001 ? (maxC - minC) / maxC : 0.0

                lums.append(lum)
                sats.append(sat)
                lumGrid[y * width + x] = lum

                sumR += r; sumG += g; sumB += b
                sumLum += lum
                sumSat += sat

                if lum < 0.25 {
                    shR += r; shG += g; shB += b; shN += 1
                } else if lum <= 0.75 {
                    mdR += r; mdG += g; mdB += b; mdN += 1
                } else {
                    hiR += r; hiG += g; hiB += b; hiN += 1
                }

                let nx = Double(x) / Double(width)
                if inCenterY && nx >= 0.25 && nx <= 0.75 {
                    centerSum += lum; centerN += 1
                } else if inCornerY && (nx <= 0.18 || nx >= 0.82) {
                    cornerSum += lum; cornerN += 1
                }

                // Sample every 2nd pixel into quantized bins for palette extraction
                if (x % 2 == 0) && (y % 2 == 0) {
                    let qr = min(3, Int(r * 4.0))
                    let qg = min(3, Int(g * 4.0))
                    let qb = min(3, Int(b * 4.0))
                    let key = (qr << 4) | (qg << 2) | qb
                    var entry = bins[key] ?? (0, 0, 0, 0)
                    entry.count += 1
                    entry.r += r
                    entry.g += g
                    entry.b += b
                    bins[key] = entry
                }
            }
        }

        let n = Double(max(1, pixelCount))
        let lumMean = sumLum / n
        let satMean = sumSat / n

        var lumVar = 0.0
        for v in lums {
            let d = v - lumMean
            lumVar += d * d
        }
        let lumStd = sqrt(lumVar / n)

        lums.sort()
        sats.sort()
        func pct(_ arr: [Double], _ p: Double) -> Double {
            guard !arr.isEmpty else { return 0 }
            let i = min(arr.count - 1, max(0, Int((Double(arr.count - 1) * p).rounded())))
            return arr[i]
        }

        // Edge sharpness (discrete Laplacian magnitude) and flat-region micro-noise estimate
        var edgeSum = 0.0
        var edgeCount = 0.0
        var noiseSum = 0.0
        var noiseCount = 0.0
        for y in 1..<(height - 1) {
            for x in 1..<(width - 1) {
                let c = lumGrid[y * width + x]
                let avgNeighbors = (
                    lumGrid[(y - 1) * width + x] +
                    lumGrid[(y + 1) * width + x] +
                    lumGrid[y * width + (x - 1)] +
                    lumGrid[y * width + (x + 1)]
                ) * 0.25
                let lap = abs(c - avgNeighbors)
                edgeSum += lap
                edgeCount += 1
                if lap < 0.045 {
                    noiseSum += lap
                    noiseCount += 1
                }
            }
        }

        var stats = ImageStats()
        stats.meanR = sumR / n
        stats.meanG = sumG / n
        stats.meanB = sumB / n
        stats.lumMean = lumMean
        stats.lumStd = lumStd
        stats.p2 = pct(lums, 0.02)
        stats.p10 = pct(lums, 0.10)
        stats.p15 = pct(lums, 0.15)
        stats.p50 = pct(lums, 0.50)
        stats.p85 = pct(lums, 0.85)
        stats.p90 = pct(lums, 0.90)
        stats.p98 = pct(lums, 0.98)
        stats.satMean = satMean
        stats.satP90 = pct(sats, 0.90)
        stats.satP95 = pct(sats, 0.95)

        if shN > 0 { stats.shadowR = shR / shN; stats.shadowG = shG / shN; stats.shadowB = shB / shN }
        if mdN > 0 { stats.midR = mdR / mdN; stats.midG = mdG / mdN; stats.midB = mdB / mdN }
        else { stats.midR = stats.meanR; stats.midG = stats.meanG; stats.midB = stats.meanB }
        if hiN > 0 { stats.highR = hiR / hiN; stats.highG = hiG / hiN; stats.highB = hiB / hiN }
        else { stats.highR = stats.meanR; stats.highG = stats.meanG; stats.highB = stats.meanB }

        // Weighted color temperature & tint biases across midtones + highlights
        let warmMid = stats.midR - stats.midB
        let warmHigh = stats.highR - stats.highB
        let warmAll = stats.meanR - stats.meanB
        stats.warmthBias = warmMid * 0.5 + warmHigh * 0.2 + warmAll * 0.3

        let tintMid = (stats.midR + stats.midB) * 0.5 - stats.midG
        let tintAll = (stats.meanR + stats.meanB) * 0.5 - stats.meanG
        stats.tintBias = tintMid * 0.6 + tintAll * 0.4

        stats.centerLum = centerN > 0 ? centerSum / centerN : lumMean
        stats.cornerLum = cornerN > 0 ? cornerSum / cornerN : lumMean
        stats.sharpnessEnergy = edgeCount > 0 ? edgeSum / edgeCount : 0
        stats.noiseEstimate = noiseCount > 0 ? noiseSum / noiseCount : 0

        // Extract top 4 visually distinct dominant hex colors
        let sortedBins = bins.values.sorted { $0.count > $1.count }
        var picked: [String] = []
        for bin in sortedBins {
            let r = bin.r / Double(bin.count)
            let g = bin.g / Double(bin.count)
            let b = bin.b / Double(bin.count)
            let hex = String(format: "#%02X%02X%02X", Int((r * 255).rounded()), Int((g * 255).rounded()), Int((b * 255).rounded()))
            if !picked.contains(hex) {
                picked.append(hex)
            }
            if picked.count >= 4 { break }
        }
        stats.dominantHex = picked

        return stats
    }

    enum AnalyzerError: LocalizedError {
        case unreadableImage

        var errorDescription: String? {
            "Không đọc được dữ liệu pixel của ảnh đã chọn. Hãy thử một ảnh JPEG/PNG/HEIC khác."
        }
    }
}
