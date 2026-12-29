import UIKit

/// Provides the neutral "Before" sample images from the asset catalog, with a lightweight
/// procedural fallback so CoreImage previews always render cleanly.
enum SamplePhotoGenerator {
    private static let cache = NSCache<NSString, UIImage>()

    static func baseImage(named name: String) -> UIImage {
        if let cached = cache.object(forKey: name as NSString) {
            return cached
        }

        if let assetImage = UIImage(named: name) {
            let normalized = assetImage.normalizedAndDownscaled(maxDimension: 960)
            cache.setObject(normalized, forKey: name as NSString)
            return normalized
        }

        let fallback = generateProceduralSample(isConcert: name.localizedCaseInsensitiveContains("concert"))
        cache.setObject(fallback, forKey: name as NSString)
        return fallback
    }

    private static func generateProceduralSample(isConcert: Bool) -> UIImage {
        let size = CGSize(width: 900, height: 1200)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let renderer = UIGraphicsImageRenderer(size: size, format: format)

        return renderer.image { ctx in
            let cg = ctx.cgContext
            let colorSpace = CGColorSpaceCreateDeviceRGB()

            let colors: [CGColor]
            if isConcert {
                colors = [
                    UIColor(red: 0.16, green: 0.06, blue: 0.28, alpha: 1).cgColor,
                    UIColor(red: 0.52, green: 0.12, blue: 0.48, alpha: 1).cgColor,
                    UIColor(red: 0.14, green: 0.24, blue: 0.62, alpha: 1).cgColor,
                    UIColor(red: 0.05, green: 0.04, blue: 0.09, alpha: 1).cgColor
                ]
            } else {
                colors = [
                    UIColor(red: 0.90, green: 0.87, blue: 0.82, alpha: 1).cgColor,
                    UIColor(red: 0.72, green: 0.65, blue: 0.58, alpha: 1).cgColor,
                    UIColor(red: 0.38, green: 0.35, blue: 0.31, alpha: 1).cgColor,
                    UIColor(red: 0.18, green: 0.16, blue: 0.15, alpha: 1).cgColor
                ]
            }

            if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors as CFArray, locations: [0, 0.35, 0.7, 1]) {
                cg.drawLinearGradient(
                    gradient,
                    start: .zero,
                    end: CGPoint(x: size.width, y: size.height),
                    options: []
                )
            }

            // Soft bokeh light circles to make color shifts immediately visible
            let circles: [(CGPoint, CGFloat, UIColor)] = isConcert ? [
                (CGPoint(x: 240, y: 260), 260, UIColor(red: 0.86, green: 0.25, blue: 0.76, alpha: 0.45)),
                (CGPoint(x: 680, y: 360), 220, UIColor(red: 0.22, green: 0.55, blue: 0.98, alpha: 0.42)),
                (CGPoint(x: 450, y: 560), 190, UIColor(red: 0.98, green: 0.78, blue: 0.68, alpha: 0.36))
            ] : [
                (CGPoint(x: 680, y: 260), 280, UIColor(red: 1.0, green: 0.97, blue: 0.91, alpha: 0.55)),
                (CGPoint(x: 260, y: 660), 200, UIColor(red: 0.35, green: 0.52, blue: 0.36, alpha: 0.35)),
                (CGPoint(x: 460, y: 510), 180, UIColor(red: 0.90, green: 0.74, blue: 0.62, alpha: 0.65))
            ]

            for (center, radius, color) in circles {
                cg.setFillColor(color.cgColor)
                cg.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
            }
        }
    }
}

extension UIImage {
    /// Normalizes EXIF orientation to `.up` and caps the longest pixel edge
    /// to prevent CoreImage rotation bugs and high-RAM crashes on 12–48MP photos.
    func normalizedAndDownscaled(maxDimension: CGFloat = 1200) -> UIImage {
        let longest = max(size.width, size.height)
        let needsResize = longest > maxDimension
        if imageOrientation == .up && !needsResize && cgImage != nil {
            return self
        }

        let scaleFactor = needsResize ? (maxDimension / longest) : 1.0
        let targetSize = CGSize(
            width: max(1, (size.width * scaleFactor).rounded()),
            height: max(1, (size.height * scaleFactor).rounded())
        )

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: targetSize, format: format).image { _ in
            draw(in: CGRect(origin: .zero, size: targetSize))
        }
    }
}
