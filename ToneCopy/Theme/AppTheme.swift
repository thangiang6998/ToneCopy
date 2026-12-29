import SwiftUI

enum AppTheme {
    // Luxury minimal dark palette (TonePod-inspired)
    static let background = Color(hex: "#0D0D0F")
    static let surface = Color(hex: "#16161A")
    static let surfaceElevated = Color(hex: "#1E1E24")
    static let border = Color.white.opacity(0.08)
    static let subtleBorder = Color.white.opacity(0.05)

    // Accents
    static let accent = Color(hex: "#E8C382")
    static let accentPressed = Color(hex: "#CFA866")
    static let textPrimary = Color(hex: "#F5F5F7")
    static let textSecondary = Color(hex: "#9A9AA3")
    static let textTertiary = Color(hex: "#63636B")

    // Semantic
    static let positive = Color(hex: "#E8C382")
    static let negative = Color(hex: "#7FB5E8")
    static let success = Color(hex: "#6AD19E")
    static let warning = Color(hex: "#F2A65A")

    // Layout
    static let cardCornerRadius: CGFloat = 18
    static let sheetCornerRadius: CGFloat = 28
    static let horizontalPadding: CGFloat = 16
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let a, r, g, b: UInt64
        switch cleaned.count {
        case 3:
            (a, r, g, b) = (255, (int >> 8) * 17, (int >> 4 & 0xF) * 17, (int & 0xF) * 17)
        case 6:
            (a, r, g, b) = (255, int >> 16, int >> 8 & 0xFF, int & 0xFF)
        case 8:
            (a, r, g, b) = (int >> 24, int >> 16 & 0xFF, int >> 8 & 0xFF, int & 0xFF)
        default:
            (a, r, g, b) = (255, 232, 195, 130)
        }
        self.init(
            .sRGB,
            red: Double(r) / 255,
            green: Double(g) / 255,
            blue: Double(b) / 255,
            opacity: Double(a) / 255
        )
    }
}
