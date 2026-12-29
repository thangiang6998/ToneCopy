import UIKit
import CoreImage
import CoreImage.CIFilterBuiltins

/// Fast, cached CoreImage rendering engine that translates ToneCopy's Apple Photos
/// slider values (`-100...100`) into realistic real-time preview images.
final class CoreImageRenderer {
    static let shared = CoreImageRenderer()

    private let context: CIContext
    private let cache = NSCache<NSString, UIImage>()
    private let renderQueue = DispatchQueue(label: "com.tonecopy.coreimage", qos: .userInitiated)

    private init() {
        self.context = CIContext(options: [
            .useSoftwareRenderer: false,
            .cacheIntermediates: true
        ])
        self.cache.countLimit = 80
    }

    func clearCache() {
        cache.removeAllObjects()
    }

    /// Synchronously returns a cached preview image if available.
    func cachedImage(for recipe: Recipe, thumbnail: Bool) -> UIImage? {
        cache.object(forKey: cacheKey(for: recipe, thumbnail: thumbnail))
    }

    /// Asynchronously renders the "After" image for a recipe on a background queue.
    func renderAsync(for recipe: Recipe, baseImage: UIImage? = nil, thumbnail: Bool = true, completion: @escaping (UIImage) -> Void) {
        let key = cacheKey(for: recipe, thumbnail: thumbnail)
        if baseImage == nil, let cached = cache.object(forKey: key) {
            completion(cached)
            return
        }

        renderQueue.async { [weak self] in
            guard let self else { return }
            let source = baseImage ?? SamplePhotoGenerator.baseImage(named: recipe.sampleImage)
            let resized = thumbnail ? self.resize(source, maxPixel: 560) : source
            let rendered = self.apply(recipe: recipe, to: resized) ?? resized

            if baseImage == nil {
                self.cache.setObject(rendered, forKey: key)
            }

            DispatchQueue.main.async {
                completion(rendered)
            }
        }
    }

    func apply(recipe: Recipe, to inputImage: UIImage) -> UIImage? {
        let upright = inputImage.normalizedAndDownscaled(maxDimension: 1200)
        guard let ciInput = CIImage(image: upright) else { return nil }
        let p = recipe.parameters
        var image = ciInput
        let extent = ciInput.extent

        // 1. Exposure Adjust (EV)
        if p.exposure != 0 {
            let filter = CIFilter.exposureAdjust()
            filter.inputImage = image
            filter.ev = Float(p.exposure) / 68.0
            if let out = filter.outputImage { image = out }
        }

        // 2. Highlights & Shadows (plus subtle Brilliance contribution)
        let combinedShadows = Float(p.shadows) * 0.0085 + Float(p.brilliance) * 0.0035
        let combinedHighlights = 1.0 + Float(p.highlights) * 0.0065
        if p.shadows != 0 || p.highlights != 0 || p.brilliance != 0 {
            let filter = CIFilter.highlightShadowAdjust()
            filter.inputImage = image
            filter.highlightAmount = max(0.0, min(1.0, combinedHighlights))
            filter.shadowAmount = max(-1.0, min(1.0, combinedShadows))
            if let out = filter.outputImage { image = out }
        }

        // 3. Temperature & Tint (Warmth / Stage Light Cast Correction)
        if p.warmth != 0 || p.tint != 0 {
            let filter = CIFilter.temperatureAndTint()
            filter.inputImage = image
            filter.neutral = CIVector(x: 6500, y: 0)
            // Positive warmth => warmer output (lower targetNeutral shifts output warmer)
            let targetTemp = 6500.0 - Double(p.warmth) * 28.0
            // Positive tint => magenta/red, negative tint => green
            let targetTint = -Double(p.tint) * 1.15
            filter.targetNeutral = CIVector(x: targetTemp, y: targetTint)
            if let out = filter.outputImage { image = out }
        }

        // 4. Vibrance
        if p.vibrance != 0 {
            let filter = CIFilter.vibrance()
            filter.inputImage = image
            filter.amount = Float(p.vibrance) / 80.0
            if let out = filter.outputImage { image = out }
        }

        // 5. Color Controls (Saturation, Brightness, Contrast)
        if p.saturation != 0 || p.brightness != 0 || p.contrast != 0 {
            let filter = CIFilter.colorControls()
            filter.inputImage = image
            filter.saturation = max(0.0, 1.0 + Float(p.saturation) / 100.0)
            filter.brightness = Float(p.brightness) / 360.0
            filter.contrast = max(0.5, 1.0 + Float(p.contrast) / 180.0)
            if let out = filter.outputImage { image = out }
        }

        // 6. Black Point (subtle lift/crush via CIToneCurve)
        if p.blackPoint != 0 {
            let filter = CIFilter.toneCurve()
            filter.inputImage = image
            let shift = CGFloat(p.blackPoint) / 480.0
            filter.point0 = CGPoint(x: max(0.0, shift), y: 0.0)
            filter.point1 = CGPoint(x: 0.25, y: max(0.05, 0.25 - shift * 0.45))
            filter.point2 = CGPoint(x: 0.5, y: 0.5)
            filter.point3 = CGPoint(x: 0.75, y: 0.75)
            filter.point4 = CGPoint(x: 1.0, y: 1.0)
            if let out = filter.outputImage { image = out }
        }

        // 7. Optional CIPhotoEffect blend
        if let effectName = recipe.ciFilterName,
           let effectFilter = CIFilter(name: effectName) {
            let intensity = Float(max(0.0, min(1.0, recipe.ciFilterIntensity ?? 1.0)))
            if intensity > 0.01 {
                effectFilter.setValue(image, forKey: kCIInputImageKey)
                if let effectOut = effectFilter.outputImage {
                    image = blend(overlay: effectOut, over: image, alpha: intensity)
                }
            }
        }

        // 8. Noise Reduction
        if p.noiseReduction > 0 {
            let filter = CIFilter.noiseReduction()
            filter.inputImage = image
            filter.noiseLevel = Float(p.noiseReduction) * 0.00055
            filter.sharpness = 0.35
            if let out = filter.outputImage { image = out }
        }

        // 9. Sharpen Luminance
        if p.sharpness > 0 {
            let filter = CIFilter.sharpenLuminance()
            filter.inputImage = image
            filter.sharpness = Float(p.sharpness) / 140.0
            if let out = filter.outputImage { image = out }
        }

        // 10. Vignette
        if p.vignette != 0 {
            let filter = CIFilter.vignette()
            filter.inputImage = image
            filter.intensity = Float(p.vignette) / 60.0
            filter.radius = 1.6
            if let out = filter.outputImage { image = out }
        }

        let cropped = image.cropped(to: extent)
        guard let cgImage = context.createCGImage(cropped, from: extent) else {
            return nil
        }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    private func blend(overlay: CIImage, over base: CIImage, alpha: Float) -> CIImage {
        if alpha >= 0.99 { return overlay }
        guard let dissolve = CIFilter(name: "CIDissolveTransition") else { return overlay }
        dissolve.setValue(base, forKey: kCIInputImageKey)
        dissolve.setValue(overlay, forKey: kCIInputTargetImageKey)
        dissolve.setValue(alpha, forKey: kCIInputTimeKey)
        return dissolve.outputImage ?? overlay
    }

    private func resize(_ image: UIImage, maxPixel: CGFloat) -> UIImage {
        let size = image.size
        let longest = max(size.width, size.height)
        guard longest > maxPixel else { return image }

        let factor = maxPixel / longest
        let target = CGSize(width: (size.width * factor).rounded(), height: (size.height * factor).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        return UIGraphicsImageRenderer(size: target, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: target))
        }
    }

    private func cacheKey(for recipe: Recipe, thumbnail: Bool) -> NSString {
        "\(recipe.id)_\(thumbnail ? "thumb" : "full")" as NSString
    }
}
