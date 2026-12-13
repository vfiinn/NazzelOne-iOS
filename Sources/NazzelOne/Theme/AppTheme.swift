import SwiftUI
import UIKit

enum AppTheme {
    // Exact NazzelOne monochrome palette (Zinc Light + Pure OLED Dark)
    static let background = dynamic(light: 0xFFFFFF, dark: 0x000000)
    static let surface = dynamic(light: 0xFFFFFF, dark: 0x0A0A0C)
    static let cardBackground = dynamic(light: 0xF7F7F8, dark: 0x0E0E10)
    static let cardElevated = dynamic(light: 0xEFEFF1, dark: 0x18181B)
    static let inputBackground = dynamic(light: 0xFFFFFF, dark: 0x08080A)
    static let inputStroke = dynamic(light: 0xD4D4D8, dark: 0x2E2E33)
    static let borderSubtle = dynamic(light: 0xE4E4E7, dark: 0x26262A)
    static let divider = dynamic(light: 0xE4E4E7, dark: 0x1E1E22)
    static let chipInactiveBg = dynamic(light: 0xF2F2F5, dark: 0x1C1C1E)
    static let chipInactiveStroke = dynamic(light: 0xE4E4E7, dark: 0x2C2C30)
    static let clipboardBannerBg = dynamic(light: 0xF4F4F5, dark: 0x121214)

    static let primary = dynamic(light: 0x09090B, dark: 0xFFFFFF)
    static let onPrimary = dynamic(light: 0xFFFFFF, dark: 0x000000)
    static let primaryContainer = dynamic(light: 0xECECEF, dark: 0x1E1E22)

    static let textPrimary = dynamic(light: 0x09090B, dark: 0xFFFFFF)
    static let textSecondary = dynamic(light: 0x52525B, dark: 0xA1A1AA)
    static let textTertiary = dynamic(light: 0x71717A, dark: 0x71717A)

    static let statusSuccess = dynamic(light: 0x16A34A, dark: 0x22C55E)
    static let statusSuccessContainer = dynamic(light: 0xDCFCE7, dark: 0x0B2617)
    static let statusError = dynamic(light: 0xE11D48, dark: 0xF43F5E)
    static let statusErrorContainer = dynamic(light: 0xFFE4E8, dark: 0x2B0D14)
    static let statusWarning = dynamic(light: 0xD97706, dark: 0xF59E0B)
    static let statusWarningContainer = dynamic(light: 0xFEF3C7, dark: 0x2B1F08)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(UIColor { traitCollection in
            let hex = traitCollection.userInterfaceStyle == .dark ? dark : light
            let r = CGFloat((hex >> 16) & 0xFF) / 255.0
            let g = CGFloat((hex >> 8) & 0xFF) / 255.0
            let b = CGFloat(hex & 0xFF) / 255.0
            return UIColor(red: r, green: g, blue: b, alpha: 1.0)
        })
    }
}
