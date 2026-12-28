import AppKit
import SwiftUI

/// Shared physical paper geometry contract used by both StickyNoteView and StickyNotePanel / StickyNoteWindowManager.
/// Tight outer transparent margins keep photographic paper shadows soft while preventing invisible outer pixels
/// from intercepting clicks meant for neighboring desktop windows.
enum PaperCanvasMetrics {
    static let topInset: CGFloat = 48
    static let sideInset: CGFloat = 34
    static let bottomInset: CGFloat = 38
    static let paperCornerRadius: CGFloat = 16
}

struct PaperStockPalette: Sendable {
    let topLight: Color
    let bodyMid: Color
    let bottomShade: Color
    let cutEdgeHighlight: Color
    let cutEdgeShade: Color
    let dimpleShade: Color
}

enum PinMetalFinish: Sendable {
    case satinBrass
    case brushedTitanium
    case roseBronze
}

struct PinPBRMaterialSpec: Sendable {
    let crownRed: CGFloat
    let crownGreen: CGFloat
    let crownBlue: CGFloat
    let crownMetalness: CGFloat
    let crownRoughness: CGFloat
    let crownClearCoat: CGFloat
    let metalRed: CGFloat
    let metalGreen: CGFloat
    let metalBlue: CGFloat
    let metalRoughness: CGFloat
}

struct PinEnamelPalette: Sendable {
    /// Luminous studio softbox highlight tint on the lacquer/metal dome (fallback renderer & accents).
    let softboxTint: Color
    let highlight: Color
    let midtone: Color
    let deepShadow: Color
    let reflected: Color
    let metalFinish: PinMetalFinish
    let pbr: PinPBRMaterialSpec
}

enum NoteTint: String, CaseIterable, Codable, Identifiable, Sendable {
    case neutral
    case warm
    case butter
    case apricot
    case terracotta
    case blush
    case lavender
    case sky
    case cobalt
    case mint
    case sage
    case sand
    case charcoal
    case midnight
    case espresso
    case forest
    case burgundy
    case plum

    var id: String { rawValue }

    /// True for deep dark archival paper stocks that require luminous light ink even in macOS Light Mode.
    var prefersLightInk: Bool {
        switch self {
        case .charcoal, .midnight, .espresso, .forest, .burgundy, .plum:
            return true
        default:
            return false
        }
    }

    var displayName: String {
        switch self {
        case .neutral: "Ivory"
        case .warm: "Manila"
        case .butter: "Buttercup"
        case .apricot: "Apricot"
        case .terracotta: "Terracotta"
        case .blush: "Blush"
        case .lavender: "Lavender"
        case .sky: "Airmail Blue"
        case .cobalt: "Slate Indigo"
        case .mint: "Vintage Mint"
        case .sage: "Sage"
        case .sand: "Warm Stone"
        case .charcoal: "Charcoal"
        case .midnight: "Midnight"
        case .espresso: "Espresso"
        case .forest: "Forest"
        case .burgundy: "Burgundy"
        case .plum: "Plum"
        }
    }

    /// Archival stationery color retained for AppKit compatibility.
    var glassTintColor: NSColor? {
        switch self {
        case .neutral:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.145, green: 0.138, blue: 0.128, alpha: 0.98) : NSColor(srgbRed: 0.982, green: 0.969, blue: 0.938, alpha: 0.99) }
        case .warm:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.175, green: 0.148, blue: 0.112, alpha: 0.98) : NSColor(srgbRed: 0.974, green: 0.935, blue: 0.835, alpha: 0.99) }
        case .butter:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.184, green: 0.168, blue: 0.108, alpha: 0.98) : NSColor(srgbRed: 0.986, green: 0.962, blue: 0.824, alpha: 0.99) }
        case .apricot:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.194, green: 0.142, blue: 0.112, alpha: 0.98) : NSColor(srgbRed: 0.982, green: 0.916, blue: 0.858, alpha: 0.99) }
        case .terracotta:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.196, green: 0.130, blue: 0.112, alpha: 0.98) : NSColor(srgbRed: 0.958, green: 0.882, blue: 0.844, alpha: 0.99) }
        case .blush:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.168, green: 0.124, blue: 0.138, alpha: 0.98) : NSColor(srgbRed: 0.973, green: 0.928, blue: 0.932, alpha: 0.99) }
        case .lavender:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.148, green: 0.132, blue: 0.184, alpha: 0.98) : NSColor(srgbRed: 0.946, green: 0.928, blue: 0.974, alpha: 0.99) }
        case .sky:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.115, green: 0.140, blue: 0.178, alpha: 0.98) : NSColor(srgbRed: 0.914, green: 0.941, blue: 0.969, alpha: 0.99) }
        case .cobalt:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.112, green: 0.128, blue: 0.188, alpha: 0.98) : NSColor(srgbRed: 0.902, green: 0.920, blue: 0.964, alpha: 0.99) }
        case .mint:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.108, green: 0.158, blue: 0.148, alpha: 0.98) : NSColor(srgbRed: 0.896, green: 0.954, blue: 0.938, alpha: 0.99) }
        case .sage:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.118, green: 0.152, blue: 0.132, alpha: 0.98) : NSColor(srgbRed: 0.916, green: 0.949, blue: 0.922, alpha: 0.99) }
        case .sand:
            return NSColor(name: nil) { $0.isDark ? NSColor(srgbRed: 0.156, green: 0.148, blue: 0.136, alpha: 0.98) : NSColor(srgbRed: 0.942, green: 0.928, blue: 0.902, alpha: 0.99) }
        case .charcoal:
            return NSColor(srgbRed: 0.133, green: 0.125, blue: 0.118, alpha: 0.99)
        case .midnight:
            return NSColor(srgbRed: 0.106, green: 0.137, blue: 0.212, alpha: 0.99)
        case .espresso:
            return NSColor(srgbRed: 0.173, green: 0.129, blue: 0.106, alpha: 0.99)
        case .forest:
            return NSColor(srgbRed: 0.110, green: 0.180, blue: 0.149, alpha: 0.99)
        case .burgundy:
            return NSColor(srgbRed: 0.227, green: 0.110, blue: 0.137, alpha: 0.99)
        case .plum:
            return NSColor(srgbRed: 0.169, green: 0.122, blue: 0.212, alpha: 0.99)
        }
    }

    /// Muted dot color used in menus and popover list rows.
    var swatchColor: Color {
        Color(nsColor: swatchNSColor)
    }

    /// AppKit color for native NSMenu color swatch rendering.
    var swatchNSColor: NSColor {
        switch self {
        case .neutral: NSColor(srgbRed: 0.86, green: 0.82, blue: 0.74, alpha: 1)
        case .warm: NSColor(srgbRed: 0.85, green: 0.74, blue: 0.50, alpha: 1)
        case .butter: NSColor(srgbRed: 0.90, green: 0.81, blue: 0.45, alpha: 1)
        case .apricot: NSColor(srgbRed: 0.88, green: 0.65, blue: 0.48, alpha: 1)
        case .terracotta: NSColor(srgbRed: 0.80, green: 0.50, blue: 0.41, alpha: 1)
        case .blush: NSColor(srgbRed: 0.83, green: 0.62, blue: 0.67, alpha: 1)
        case .lavender: NSColor(srgbRed: 0.69, green: 0.61, blue: 0.82, alpha: 1)
        case .sky: NSColor(srgbRed: 0.55, green: 0.69, blue: 0.83, alpha: 1)
        case .cobalt: NSColor(srgbRed: 0.46, green: 0.56, blue: 0.76, alpha: 1)
        case .mint: NSColor(srgbRed: 0.50, green: 0.76, blue: 0.67, alpha: 1)
        case .sage: NSColor(srgbRed: 0.56, green: 0.72, blue: 0.60, alpha: 1)
        case .sand: NSColor(srgbRed: 0.72, green: 0.68, blue: 0.61, alpha: 1)
        case .charcoal: NSColor(srgbRed: 0.16, green: 0.15, blue: 0.14, alpha: 1)
        case .midnight: NSColor(srgbRed: 0.13, green: 0.17, blue: 0.26, alpha: 1)
        case .espresso: NSColor(srgbRed: 0.21, green: 0.15, blue: 0.12, alpha: 1)
        case .forest: NSColor(srgbRed: 0.13, green: 0.22, blue: 0.18, alpha: 1)
        case .burgundy: NSColor(srgbRed: 0.28, green: 0.13, blue: 0.17, alpha: 1)
        case .plum: NSColor(srgbRed: 0.21, green: 0.15, blue: 0.27, alpha: 1)
        }
    }

    /// Subtle silk-ribbon accent color for the sleek half-tucked docked bookmark tab.
    func bookmarkAccentColor(for colorScheme: ColorScheme) -> Color {
        let dark = (colorScheme == .dark)
        switch self {
        case .neutral: return dark ? Color(red: 0.76, green: 0.40, blue: 0.36).opacity(0.85) : Color(red: 0.62, green: 0.24, blue: 0.22).opacity(0.65)
        case .warm: return dark ? Color(red: 0.84, green: 0.71, blue: 0.44).opacity(0.85) : Color(red: 0.66, green: 0.52, blue: 0.26).opacity(0.65)
        case .butter: return dark ? Color(red: 0.86, green: 0.76, blue: 0.40).opacity(0.85) : Color(red: 0.68, green: 0.56, blue: 0.20).opacity(0.62)
        case .apricot: return dark ? Color(red: 0.85, green: 0.58, blue: 0.40).opacity(0.85) : Color(red: 0.70, green: 0.42, blue: 0.24).opacity(0.65)
        case .terracotta: return dark ? Color(red: 0.82, green: 0.48, blue: 0.38).opacity(0.85) : Color(red: 0.64, green: 0.32, blue: 0.23).opacity(0.68)
        case .blush: return dark ? Color(red: 0.82, green: 0.54, blue: 0.60).opacity(0.85) : Color(red: 0.64, green: 0.35, blue: 0.42).opacity(0.65)
        case .lavender: return dark ? Color(red: 0.72, green: 0.62, blue: 0.86).opacity(0.85) : Color(red: 0.48, green: 0.38, blue: 0.66).opacity(0.65)
        case .sky: return dark ? Color(red: 0.56, green: 0.72, blue: 0.88).opacity(0.85) : Color(red: 0.32, green: 0.48, blue: 0.66).opacity(0.65)
        case .cobalt: return dark ? Color(red: 0.54, green: 0.66, blue: 0.88).opacity(0.85) : Color(red: 0.26, green: 0.38, blue: 0.62).opacity(0.68)
        case .mint: return dark ? Color(red: 0.52, green: 0.80, blue: 0.70).opacity(0.85) : Color(red: 0.26, green: 0.54, blue: 0.45).opacity(0.65)
        case .sage: return dark ? Color(red: 0.56, green: 0.76, blue: 0.62).opacity(0.85) : Color(red: 0.30, green: 0.48, blue: 0.36).opacity(0.65)
        case .sand: return dark ? Color(red: 0.74, green: 0.68, blue: 0.58).opacity(0.85) : Color(red: 0.52, green: 0.46, blue: 0.38).opacity(0.65)
        case .charcoal: return Color(red: 0.86, green: 0.76, blue: 0.52).opacity(0.88)
        case .midnight: return Color(red: 0.64, green: 0.78, blue: 0.96).opacity(0.88)
        case .espresso: return Color(red: 0.88, green: 0.70, blue: 0.50).opacity(0.88)
        case .forest: return Color(red: 0.64, green: 0.84, blue: 0.72).opacity(0.88)
        case .burgundy: return Color(red: 0.92, green: 0.66, blue: 0.70).opacity(0.88)
        case .plum: return Color(red: 0.80, green: 0.70, blue: 0.94).opacity(0.88)
        }
    }

    /// Refined 12-color Midori MD / G. Lalo archival cotton-laid stationery stocks adapted to Light & Dark modes.
    func paperStock(for colorScheme: ColorScheme) -> PaperStockPalette {
        switch (self, colorScheme) {
        case (.neutral, .light):
            PaperStockPalette(
                topLight: Color(red: 0.992, green: 0.982, blue: 0.956),
                bodyMid: Color(red: 0.980, green: 0.966, blue: 0.932),
                bottomShade: Color(red: 0.962, green: 0.944, blue: 0.902),
                cutEdgeHighlight: Color(red: 1.0, green: 0.998, blue: 0.990),
                cutEdgeShade: Color(red: 0.84, green: 0.805, blue: 0.740),
                dimpleShade: Color(red: 0.62, green: 0.56, blue: 0.46)
            )
        case (.neutral, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.172, green: 0.164, blue: 0.152),
                bodyMid: Color(red: 0.148, green: 0.140, blue: 0.130),
                bottomShade: Color(red: 0.128, green: 0.120, blue: 0.112),
                cutEdgeHighlight: Color(red: 0.30, green: 0.285, blue: 0.262),
                cutEdgeShade: Color(red: 0.075, green: 0.070, blue: 0.064),
                dimpleShade: Color.black
            )

        case (.warm, .light):
            PaperStockPalette(
                topLight: Color(red: 0.988, green: 0.958, blue: 0.878),
                bodyMid: Color(red: 0.972, green: 0.930, blue: 0.822),
                bottomShade: Color(red: 0.948, green: 0.896, blue: 0.764),
                cutEdgeHighlight: Color(red: 1.0, green: 0.990, blue: 0.955),
                cutEdgeShade: Color(red: 0.82, green: 0.745, blue: 0.585),
                dimpleShade: Color(red: 0.58, green: 0.47, blue: 0.28)
            )
        case (.warm, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.204, green: 0.174, blue: 0.132),
                bodyMid: Color(red: 0.176, green: 0.148, blue: 0.110),
                bottomShade: Color(red: 0.150, green: 0.126, blue: 0.094),
                cutEdgeHighlight: Color(red: 0.34, green: 0.292, blue: 0.222),
                cutEdgeShade: Color(red: 0.088, green: 0.072, blue: 0.052),
                dimpleShade: Color.black
            )

        case (.butter, .light):
            PaperStockPalette(
                topLight: Color(red: 0.996, green: 0.978, blue: 0.882),
                bodyMid: Color(red: 0.986, green: 0.958, blue: 0.822),
                bottomShade: Color(red: 0.966, green: 0.928, blue: 0.758),
                cutEdgeHighlight: Color(red: 1.0, green: 0.995, blue: 0.960),
                cutEdgeShade: Color(red: 0.84, green: 0.78, blue: 0.55),
                dimpleShade: Color(red: 0.60, green: 0.52, blue: 0.24)
            )
        case (.butter, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.212, green: 0.194, blue: 0.126),
                bodyMid: Color(red: 0.184, green: 0.166, blue: 0.106),
                bottomShade: Color(red: 0.156, green: 0.140, blue: 0.088),
                cutEdgeHighlight: Color(red: 0.35, green: 0.32, blue: 0.21),
                cutEdgeShade: Color(red: 0.092, green: 0.082, blue: 0.050),
                dimpleShade: Color.black
            )

        case (.apricot, .light):
            PaperStockPalette(
                topLight: Color(red: 0.994, green: 0.948, blue: 0.904),
                bodyMid: Color(red: 0.980, green: 0.914, blue: 0.854),
                bottomShade: Color(red: 0.958, green: 0.874, blue: 0.800),
                cutEdgeHighlight: Color(red: 1.0, green: 0.988, blue: 0.972),
                cutEdgeShade: Color(red: 0.83, green: 0.71, blue: 0.61),
                dimpleShade: Color(red: 0.60, green: 0.42, blue: 0.28)
            )
        case (.apricot, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.222, green: 0.164, blue: 0.130),
                bodyMid: Color(red: 0.192, green: 0.138, blue: 0.108),
                bottomShade: Color(red: 0.162, green: 0.116, blue: 0.090),
                cutEdgeHighlight: Color(red: 0.36, green: 0.275, blue: 0.22),
                cutEdgeShade: Color(red: 0.094, green: 0.066, blue: 0.052),
                dimpleShade: Color.black
            )

        case (.terracotta, .light):
            PaperStockPalette(
                topLight: Color(red: 0.976, green: 0.918, blue: 0.888),
                bodyMid: Color(red: 0.954, green: 0.876, blue: 0.838),
                bottomShade: Color(red: 0.926, green: 0.830, blue: 0.784),
                cutEdgeHighlight: Color(red: 0.996, green: 0.978, blue: 0.968),
                cutEdgeShade: Color(red: 0.79, green: 0.65, blue: 0.59),
                dimpleShade: Color(red: 0.56, green: 0.34, blue: 0.26)
            )
        case (.terracotta, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.224, green: 0.150, blue: 0.130),
                bodyMid: Color(red: 0.192, green: 0.126, blue: 0.108),
                bottomShade: Color(red: 0.160, green: 0.104, blue: 0.090),
                cutEdgeHighlight: Color(red: 0.365, green: 0.255, blue: 0.225),
                cutEdgeShade: Color(red: 0.095, green: 0.060, blue: 0.052),
                dimpleShade: Color.black
            )

        case (.blush, .light):
            PaperStockPalette(
                topLight: Color(red: 0.986, green: 0.956, blue: 0.960),
                bodyMid: Color(red: 0.968, green: 0.924, blue: 0.930),
                bottomShade: Color(red: 0.944, green: 0.888, blue: 0.896),
                cutEdgeHighlight: Color(red: 1.0, green: 0.990, blue: 0.992),
                cutEdgeShade: Color(red: 0.82, green: 0.72, blue: 0.745),
                dimpleShade: Color(red: 0.56, green: 0.38, blue: 0.42)
            )
        case (.blush, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.194, green: 0.142, blue: 0.158),
                bodyMid: Color(red: 0.164, green: 0.118, blue: 0.132),
                bottomShade: Color(red: 0.138, green: 0.098, blue: 0.110),
                cutEdgeHighlight: Color(red: 0.324, green: 0.244, blue: 0.268),
                cutEdgeShade: Color(red: 0.082, green: 0.056, blue: 0.064),
                dimpleShade: Color.black
            )

        case (.lavender, .light):
            PaperStockPalette(
                topLight: Color(red: 0.968, green: 0.954, blue: 0.988),
                bodyMid: Color(red: 0.942, green: 0.922, blue: 0.972),
                bottomShade: Color(red: 0.912, green: 0.886, blue: 0.950),
                cutEdgeHighlight: Color(red: 0.995, green: 0.990, blue: 1.0),
                cutEdgeShade: Color(red: 0.77, green: 0.72, blue: 0.84),
                dimpleShade: Color(red: 0.44, green: 0.36, blue: 0.56)
            )
        case (.lavender, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.174, green: 0.154, blue: 0.214),
                bodyMid: Color(red: 0.146, green: 0.128, blue: 0.182),
                bottomShade: Color(red: 0.122, green: 0.106, blue: 0.154),
                cutEdgeHighlight: Color(red: 0.295, green: 0.265, blue: 0.355),
                cutEdgeShade: Color(red: 0.072, green: 0.062, blue: 0.092),
                dimpleShade: Color.black
            )

        case (.sky, .light):
            PaperStockPalette(
                topLight: Color(red: 0.944, green: 0.964, blue: 0.986),
                bodyMid: Color(red: 0.910, green: 0.938, blue: 0.968),
                bottomShade: Color(red: 0.874, green: 0.910, blue: 0.950),
                cutEdgeHighlight: Color(red: 0.990, green: 0.995, blue: 1.0),
                cutEdgeShade: Color(red: 0.71, green: 0.785, blue: 0.86),
                dimpleShade: Color(red: 0.34, green: 0.45, blue: 0.58)
            )
        case (.sky, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.130, green: 0.160, blue: 0.204),
                bodyMid: Color(red: 0.110, green: 0.136, blue: 0.174),
                bottomShade: Color(red: 0.092, green: 0.114, blue: 0.148),
                cutEdgeHighlight: Color(red: 0.232, green: 0.280, blue: 0.348),
                cutEdgeShade: Color(red: 0.054, green: 0.068, blue: 0.090),
                dimpleShade: Color.black
            )

        case (.cobalt, .light):
            PaperStockPalette(
                topLight: Color(red: 0.934, green: 0.948, blue: 0.980),
                bodyMid: Color(red: 0.896, green: 0.916, blue: 0.962),
                bottomShade: Color(red: 0.854, green: 0.882, blue: 0.938),
                cutEdgeHighlight: Color(red: 0.988, green: 0.992, blue: 1.0),
                cutEdgeShade: Color(red: 0.68, green: 0.73, blue: 0.84),
                dimpleShade: Color(red: 0.30, green: 0.38, blue: 0.56)
            )
        case (.cobalt, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.130, green: 0.148, blue: 0.214),
                bodyMid: Color(red: 0.108, green: 0.124, blue: 0.184),
                bottomShade: Color(red: 0.090, green: 0.104, blue: 0.156),
                cutEdgeHighlight: Color(red: 0.232, green: 0.262, blue: 0.362),
                cutEdgeShade: Color(red: 0.054, green: 0.062, blue: 0.094),
                dimpleShade: Color.black
            )

        case (.mint, .light):
            PaperStockPalette(
                topLight: Color(red: 0.930, green: 0.974, blue: 0.962),
                bodyMid: Color(red: 0.890, green: 0.950, blue: 0.934),
                bottomShade: Color(red: 0.848, green: 0.922, blue: 0.902),
                cutEdgeHighlight: Color(red: 0.986, green: 0.998, blue: 0.995),
                cutEdgeShade: Color(red: 0.67, green: 0.80, blue: 0.76),
                dimpleShade: Color(red: 0.28, green: 0.48, blue: 0.42)
            )
        case (.mint, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.122, green: 0.180, blue: 0.168),
                bodyMid: Color(red: 0.102, green: 0.152, blue: 0.142),
                bottomShade: Color(red: 0.086, green: 0.128, blue: 0.120),
                cutEdgeHighlight: Color(red: 0.222, green: 0.312, blue: 0.292),
                cutEdgeShade: Color(red: 0.050, green: 0.076, blue: 0.070),
                dimpleShade: Color.black
            )

        case (.sage, .light):
            PaperStockPalette(
                topLight: Color(red: 0.944, green: 0.970, blue: 0.948),
                bodyMid: Color(red: 0.912, green: 0.946, blue: 0.918),
                bottomShade: Color(red: 0.876, green: 0.920, blue: 0.884),
                cutEdgeHighlight: Color(red: 0.988, green: 0.998, blue: 0.990),
                cutEdgeShade: Color(red: 0.72, green: 0.80, blue: 0.74),
                dimpleShade: Color(red: 0.36, green: 0.50, blue: 0.40)
            )
        case (.sage, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.134, green: 0.174, blue: 0.150),
                bodyMid: Color(red: 0.114, green: 0.148, blue: 0.128),
                bottomShade: Color(red: 0.096, green: 0.126, blue: 0.108),
                cutEdgeHighlight: Color(red: 0.238, green: 0.302, blue: 0.264),
                cutEdgeShade: Color(red: 0.056, green: 0.076, blue: 0.064),
                dimpleShade: Color.black
            )

        case (.sand, .light):
            PaperStockPalette(
                topLight: Color(red: 0.958, green: 0.948, blue: 0.928),
                bodyMid: Color(red: 0.934, green: 0.920, blue: 0.894),
                bottomShade: Color(red: 0.904, green: 0.888, blue: 0.858),
                cutEdgeHighlight: Color(red: 0.992, green: 0.988, blue: 0.978),
                cutEdgeShade: Color(red: 0.77, green: 0.745, blue: 0.695),
                dimpleShade: Color(red: 0.48, green: 0.44, blue: 0.38)
            )
        case (.sand, .dark):
            PaperStockPalette(
                topLight: Color(red: 0.184, green: 0.174, blue: 0.160),
                bodyMid: Color(red: 0.156, green: 0.148, blue: 0.136),
                bottomShade: Color(red: 0.134, green: 0.126, blue: 0.116),
                cutEdgeHighlight: Color(red: 0.312, green: 0.296, blue: 0.274),
                cutEdgeShade: Color(red: 0.078, green: 0.074, blue: 0.068),
                dimpleShade: Color.black
            )

        // 6 Rich Dark Archival Stationery Stocks (stay deep tactile dark paper in BOTH Light & Dark macOS modes)
        case (.charcoal, _):
            PaperStockPalette(
                topLight: Color(red: 0.165, green: 0.157, blue: 0.149),
                bodyMid: Color(red: 0.133, green: 0.125, blue: 0.118),
                bottomShade: Color(red: 0.106, green: 0.100, blue: 0.094),
                cutEdgeHighlight: Color(red: 0.295, green: 0.282, blue: 0.268),
                cutEdgeShade: Color(red: 0.055, green: 0.052, blue: 0.048),
                dimpleShade: Color.black
            )
        case (.midnight, _):
            PaperStockPalette(
                topLight: Color(red: 0.134, green: 0.172, blue: 0.258),
                bodyMid: Color(red: 0.106, green: 0.137, blue: 0.212),
                bottomShade: Color(red: 0.082, green: 0.108, blue: 0.172),
                cutEdgeHighlight: Color(red: 0.245, green: 0.305, blue: 0.435),
                cutEdgeShade: Color(red: 0.042, green: 0.056, blue: 0.096),
                dimpleShade: Color.black
            )
        case (.espresso, _):
            PaperStockPalette(
                topLight: Color(red: 0.212, green: 0.160, blue: 0.132),
                bodyMid: Color(red: 0.173, green: 0.129, blue: 0.106),
                bottomShade: Color(red: 0.138, green: 0.102, blue: 0.084),
                cutEdgeHighlight: Color(red: 0.355, green: 0.278, blue: 0.232),
                cutEdgeShade: Color(red: 0.072, green: 0.052, blue: 0.042),
                dimpleShade: Color.black
            )
        case (.forest, _):
            PaperStockPalette(
                topLight: Color(red: 0.138, green: 0.220, blue: 0.184),
                bodyMid: Color(red: 0.110, green: 0.180, blue: 0.149),
                bottomShade: Color(red: 0.086, green: 0.144, blue: 0.118),
                cutEdgeHighlight: Color(red: 0.245, green: 0.365, blue: 0.312),
                cutEdgeShade: Color(red: 0.044, green: 0.076, blue: 0.062),
                dimpleShade: Color.black
            )
        case (.burgundy, _):
            PaperStockPalette(
                topLight: Color(red: 0.275, green: 0.138, blue: 0.170),
                bodyMid: Color(red: 0.227, green: 0.110, blue: 0.137),
                bottomShade: Color(red: 0.182, green: 0.086, blue: 0.108),
                cutEdgeHighlight: Color(red: 0.435, green: 0.245, blue: 0.288),
                cutEdgeShade: Color(red: 0.096, green: 0.042, blue: 0.056),
                dimpleShade: Color.black
            )
        case (.plum, _):
            PaperStockPalette(
                topLight: Color(red: 0.208, green: 0.152, blue: 0.258),
                bodyMid: Color(red: 0.169, green: 0.122, blue: 0.212),
                bottomShade: Color(red: 0.136, green: 0.096, blue: 0.172),
                cutEdgeHighlight: Color(red: 0.345, green: 0.268, blue: 0.415),
                cutEdgeShade: Color(red: 0.070, green: 0.048, blue: 0.094),
                dimpleShade: Color.black
            )

        @unknown default:
            paperStock(for: .light)
        }
    }

    /// Whisper-crisp archival ruling ink for Lined, Grid, Cornell, Ledger, and Crosshair patterns.
    func ruleInkColor(for colorScheme: ColorScheme) -> Color {
        switch (self, colorScheme) {
        case (.neutral, .light): Color(red: 0.46, green: 0.40, blue: 0.32).opacity(0.15)
        case (.warm, .light): Color(red: 0.50, green: 0.39, blue: 0.22).opacity(0.16)
        case (.butter, .light): Color(red: 0.50, green: 0.42, blue: 0.18).opacity(0.15)
        case (.apricot, .light): Color(red: 0.54, green: 0.36, blue: 0.22).opacity(0.15)
        case (.terracotta, .light): Color(red: 0.52, green: 0.30, blue: 0.24).opacity(0.15)
        case (.blush, .light): Color(red: 0.50, green: 0.32, blue: 0.38).opacity(0.15)
        case (.lavender, .light): Color(red: 0.38, green: 0.30, blue: 0.52).opacity(0.15)
        case (.sky, .light): Color(red: 0.26, green: 0.38, blue: 0.52).opacity(0.15)
        case (.cobalt, .light): Color(red: 0.24, green: 0.32, blue: 0.52).opacity(0.15)
        case (.mint, .light): Color(red: 0.22, green: 0.42, blue: 0.36).opacity(0.15)
        case (.sage, .light): Color(red: 0.28, green: 0.41, blue: 0.32).opacity(0.15)
        case (.sand, .light): Color(red: 0.40, green: 0.37, blue: 0.32).opacity(0.16)
        case (.neutral, .dark): Color(red: 0.94, green: 0.90, blue: 0.82).opacity(0.085)
        case (.warm, .dark): Color(red: 0.96, green: 0.87, blue: 0.70).opacity(0.095)
        case (.butter, .dark): Color(red: 0.98, green: 0.92, blue: 0.68).opacity(0.095)
        case (.apricot, .dark): Color(red: 0.97, green: 0.84, blue: 0.72).opacity(0.090)
        case (.terracotta, .dark): Color(red: 0.96, green: 0.80, blue: 0.74).opacity(0.090)
        case (.blush, .dark): Color(red: 0.96, green: 0.82, blue: 0.86).opacity(0.085)
        case (.lavender, .dark): Color(red: 0.88, green: 0.83, blue: 0.98).opacity(0.090)
        case (.sky, .dark): Color(red: 0.80, green: 0.89, blue: 0.98).opacity(0.085)
        case (.cobalt, .dark): Color(red: 0.78, green: 0.84, blue: 0.98).opacity(0.090)
        case (.mint, .dark): Color(red: 0.76, green: 0.94, blue: 0.88).opacity(0.085)
        case (.sage, .dark): Color(red: 0.82, green: 0.92, blue: 0.85).opacity(0.085)
        case (.sand, .dark): Color(red: 0.90, green: 0.87, blue: 0.82).opacity(0.090)
        case (.charcoal, _): Color(red: 0.95, green: 0.92, blue: 0.86).opacity(0.11)
        case (.midnight, _): Color(red: 0.82, green: 0.89, blue: 0.99).opacity(0.12)
        case (.espresso, _): Color(red: 0.96, green: 0.88, blue: 0.78).opacity(0.115)
        case (.forest, _): Color(red: 0.82, green: 0.95, blue: 0.88).opacity(0.115)
        case (.burgundy, _): Color(red: 0.98, green: 0.85, blue: 0.88).opacity(0.115)
        case (.plum, _): Color(red: 0.91, green: 0.85, blue: 0.99).opacity(0.115)
        @unknown default: Color.primary.opacity(0.11)
        }
    }

    /// Whisper-subtle archival carmine vertical margin rule for Lined, Cornell, and Ledger stationery.
    func marginRuleColor(for colorScheme: ColorScheme) -> Color {
        if prefersLightInk || colorScheme == .dark {
            return Color(red: 0.88, green: 0.50, blue: 0.49).opacity(0.20)
        }
        return Color(red: 0.72, green: 0.31, blue: 0.30).opacity(0.17)
    }

    /// Refined low-contrast archival micro-dot & crosshair ink.
    func dotInkColor(for colorScheme: ColorScheme) -> Color {
        switch (self, colorScheme) {
        case (.neutral, .light): Color(red: 0.44, green: 0.38, blue: 0.30).opacity(0.24)
        case (.warm, .light): Color(red: 0.48, green: 0.37, blue: 0.21).opacity(0.25)
        case (.butter, .light): Color(red: 0.48, green: 0.40, blue: 0.16).opacity(0.24)
        case (.apricot, .light): Color(red: 0.52, green: 0.34, blue: 0.20).opacity(0.24)
        case (.terracotta, .light): Color(red: 0.50, green: 0.28, blue: 0.22).opacity(0.24)
        case (.blush, .light): Color(red: 0.48, green: 0.30, blue: 0.36).opacity(0.24)
        case (.lavender, .light): Color(red: 0.36, green: 0.29, blue: 0.50).opacity(0.24)
        case (.sky, .light): Color(red: 0.25, green: 0.37, blue: 0.50).opacity(0.24)
        case (.cobalt, .light): Color(red: 0.22, green: 0.30, blue: 0.50).opacity(0.24)
        case (.mint, .light): Color(red: 0.20, green: 0.40, blue: 0.34).opacity(0.24)
        case (.sage, .light): Color(red: 0.26, green: 0.40, blue: 0.31).opacity(0.24)
        case (.sand, .light): Color(red: 0.38, green: 0.35, blue: 0.30).opacity(0.24)
        case (.neutral, .dark): Color(red: 0.94, green: 0.89, blue: 0.82).opacity(0.16)
        case (.warm, .dark): Color(red: 0.96, green: 0.86, blue: 0.68).opacity(0.17)
        case (.butter, .dark): Color(red: 0.98, green: 0.90, blue: 0.66).opacity(0.17)
        case (.apricot, .dark): Color(red: 0.97, green: 0.82, blue: 0.70).opacity(0.16)
        case (.terracotta, .dark): Color(red: 0.96, green: 0.78, blue: 0.72).opacity(0.16)
        case (.blush, .dark): Color(red: 0.95, green: 0.82, blue: 0.86).opacity(0.16)
        case (.lavender, .dark): Color(red: 0.87, green: 0.82, blue: 0.97).opacity(0.16)
        case (.sky, .dark): Color(red: 0.79, green: 0.88, blue: 0.98).opacity(0.16)
        case (.cobalt, .dark): Color(red: 0.76, green: 0.82, blue: 0.98).opacity(0.16)
        case (.mint, .dark): Color(red: 0.75, green: 0.93, blue: 0.87).opacity(0.16)
        case (.sage, .dark): Color(red: 0.80, green: 0.91, blue: 0.84).opacity(0.16)
        case (.sand, .dark): Color(red: 0.89, green: 0.86, blue: 0.80).opacity(0.16)
        case (.charcoal, _): Color(red: 0.95, green: 0.92, blue: 0.86).opacity(0.20)
        case (.midnight, _): Color(red: 0.82, green: 0.89, blue: 0.99).opacity(0.21)
        case (.espresso, _): Color(red: 0.96, green: 0.88, blue: 0.78).opacity(0.20)
        case (.forest, _): Color(red: 0.82, green: 0.95, blue: 0.88).opacity(0.20)
        case (.burgundy, _): Color(red: 0.98, green: 0.85, blue: 0.88).opacity(0.20)
        case (.plum, _): Color(red: 0.91, green: 0.85, blue: 0.99).opacity(0.20)
        @unknown default: Color.primary.opacity(0.17)
        }
    }

    /// Understated luxury Japanese/French stationery finishes for all 12 stocks (SceneKit Metal PBR).
    var pinPalette: PinEnamelPalette {
        switch self {
        case .neutral:
            // Deep oxblood urushi lacquer + satin brushed brass
            PinEnamelPalette(
                softboxTint: Color(red: 0.88, green: 0.64, blue: 0.60),
                highlight: Color(red: 0.68, green: 0.24, blue: 0.22),
                midtone: Color(red: 0.49, green: 0.14, blue: 0.14),
                deepShadow: Color(red: 0.26, green: 0.06, blue: 0.07),
                reflected: Color(red: 0.88, green: 0.72, blue: 0.62),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.52, crownGreen: 0.12, crownBlue: 0.12,
                    crownMetalness: 0.10, crownRoughness: 0.16, crownClearCoat: 1.0,
                    metalRed: 0.86, metalGreen: 0.74, metalBlue: 0.46,
                    metalRoughness: 0.23
                )
            )
        case .warm:
            // Solid turned satin antique brass (YSTUDIO brass tack)
            PinEnamelPalette(
                softboxTint: Color(red: 0.99, green: 0.95, blue: 0.82),
                highlight: Color(red: 0.84, green: 0.72, blue: 0.46),
                midtone: Color(red: 0.67, green: 0.54, blue: 0.31),
                deepShadow: Color(red: 0.36, green: 0.27, blue: 0.14),
                reflected: Color(red: 0.94, green: 0.85, blue: 0.64),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.84, crownGreen: 0.70, crownBlue: 0.41,
                    crownMetalness: 0.92, crownRoughness: 0.20, crownClearCoat: 0.25,
                    metalRed: 0.87, metalGreen: 0.75, metalBlue: 0.47,
                    metalRoughness: 0.22
                )
            )
        case .butter:
            // Warm honey-amber lacquer + satin champagne brass
            PinEnamelPalette(
                softboxTint: Color(red: 0.98, green: 0.88, blue: 0.68),
                highlight: Color(red: 0.82, green: 0.60, blue: 0.24),
                midtone: Color(red: 0.64, green: 0.43, blue: 0.14),
                deepShadow: Color(red: 0.34, green: 0.21, blue: 0.06),
                reflected: Color(red: 0.94, green: 0.82, blue: 0.56),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.68, crownGreen: 0.45, crownBlue: 0.14,
                    crownMetalness: 0.16, crownRoughness: 0.16, crownClearCoat: 0.98,
                    metalRed: 0.88, metalGreen: 0.77, metalBlue: 0.50,
                    metalRoughness: 0.22
                )
            )
        case .apricot:
            // Burnished persimmon-copper enamel + warm rose-bronze
            PinEnamelPalette(
                softboxTint: Color(red: 0.96, green: 0.76, blue: 0.64),
                highlight: Color(red: 0.78, green: 0.42, blue: 0.26),
                midtone: Color(red: 0.58, green: 0.28, blue: 0.16),
                deepShadow: Color(red: 0.30, green: 0.13, blue: 0.07),
                reflected: Color(red: 0.92, green: 0.72, blue: 0.58),
                metalFinish: .roseBronze,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.64, crownGreen: 0.31, crownBlue: 0.18,
                    crownMetalness: 0.22, crownRoughness: 0.18, crownClearCoat: 0.92,
                    metalRed: 0.86, metalGreen: 0.66, metalBlue: 0.54,
                    metalRoughness: 0.23
                )
            )
        case .terracotta:
            // Deep kiln-fired sienna lacquer + matte satin brass
            PinEnamelPalette(
                softboxTint: Color(red: 0.90, green: 0.68, blue: 0.60),
                highlight: Color(red: 0.66, green: 0.30, blue: 0.22),
                midtone: Color(red: 0.46, green: 0.18, blue: 0.13),
                deepShadow: Color(red: 0.24, green: 0.08, blue: 0.06),
                reflected: Color(red: 0.86, green: 0.66, blue: 0.56),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.48, crownGreen: 0.19, crownBlue: 0.14,
                    crownMetalness: 0.12, crownRoughness: 0.20, crownClearCoat: 0.90,
                    metalRed: 0.84, metalGreen: 0.71, metalBlue: 0.44,
                    metalRoughness: 0.25
                )
            )
        case .blush:
            // Dusty rose-bronze lacquer + warm rose-bronze metal
            PinEnamelPalette(
                softboxTint: Color(red: 0.92, green: 0.78, blue: 0.80),
                highlight: Color(red: 0.68, green: 0.42, blue: 0.47),
                midtone: Color(red: 0.50, green: 0.27, blue: 0.33),
                deepShadow: Color(red: 0.26, green: 0.12, blue: 0.16),
                reflected: Color(red: 0.86, green: 0.70, blue: 0.73),
                metalFinish: .roseBronze,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.54, crownGreen: 0.26, crownBlue: 0.33,
                    crownMetalness: 0.14, crownRoughness: 0.17, crownClearCoat: 0.95,
                    metalRed: 0.86, metalGreen: 0.67, metalBlue: 0.64,
                    metalRoughness: 0.24
                )
            )
        case .lavender:
            // Deep aubergine-plum lacquer + brushed titanium
            PinEnamelPalette(
                softboxTint: Color(red: 0.84, green: 0.78, blue: 0.92),
                highlight: Color(red: 0.48, green: 0.38, blue: 0.62),
                midtone: Color(red: 0.32, green: 0.23, blue: 0.44),
                deepShadow: Color(red: 0.16, green: 0.11, blue: 0.24),
                reflected: Color(red: 0.76, green: 0.70, blue: 0.86),
                metalFinish: .brushedTitanium,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.34, crownGreen: 0.24, crownBlue: 0.47,
                    crownMetalness: 0.14, crownRoughness: 0.17, crownClearCoat: 0.95,
                    metalRed: 0.84, metalGreen: 0.85, metalBlue: 0.89,
                    metalRoughness: 0.23
                )
            )
        case .sky:
            // Precision anodized slate-steel + brushed titanium
            PinEnamelPalette(
                softboxTint: Color(red: 0.78, green: 0.85, blue: 0.92),
                highlight: Color(red: 0.40, green: 0.51, blue: 0.64),
                midtone: Color(red: 0.24, green: 0.33, blue: 0.45),
                deepShadow: Color(red: 0.12, green: 0.17, blue: 0.25),
                reflected: Color(red: 0.70, green: 0.79, blue: 0.88),
                metalFinish: .brushedTitanium,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.23, crownGreen: 0.33, crownBlue: 0.46,
                    crownMetalness: 0.32, crownRoughness: 0.22, crownClearCoat: 0.85,
                    metalRed: 0.85, metalGreen: 0.87, metalBlue: 0.91,
                    metalRoughness: 0.23
                )
            )
        case .cobalt:
            // Deep Prussian indigo lacquer + brushed titanium
            PinEnamelPalette(
                softboxTint: Color(red: 0.74, green: 0.80, blue: 0.94),
                highlight: Color(red: 0.30, green: 0.40, blue: 0.62),
                midtone: Color(red: 0.16, green: 0.24, blue: 0.42),
                deepShadow: Color(red: 0.08, green: 0.12, blue: 0.24),
                reflected: Color(red: 0.64, green: 0.72, blue: 0.88),
                metalFinish: .brushedTitanium,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.16, crownGreen: 0.24, crownBlue: 0.44,
                    crownMetalness: 0.18, crownRoughness: 0.16, crownClearCoat: 0.98,
                    metalRed: 0.85, metalGreen: 0.87, metalBlue: 0.92,
                    metalRoughness: 0.22
                )
            )
        case .mint:
            // Classic studio vintage mint ceramic enamel + brushed titanium
            PinEnamelPalette(
                softboxTint: Color(red: 0.82, green: 0.94, blue: 0.90),
                highlight: Color(red: 0.40, green: 0.66, blue: 0.58),
                midtone: Color(red: 0.22, green: 0.46, blue: 0.39),
                deepShadow: Color(red: 0.10, green: 0.24, blue: 0.20),
                reflected: Color(red: 0.72, green: 0.86, blue: 0.80),
                metalFinish: .brushedTitanium,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.24, crownGreen: 0.49, crownBlue: 0.42,
                    crownMetalness: 0.10, crownRoughness: 0.15, crownClearCoat: 1.0,
                    metalRed: 0.86, metalGreen: 0.88, metalBlue: 0.90,
                    metalRoughness: 0.22
                )
            )
        case .sage:
            // Muted heritage forest enamel + brushed titanium
            PinEnamelPalette(
                softboxTint: Color(red: 0.74, green: 0.84, blue: 0.78),
                highlight: Color(red: 0.36, green: 0.52, blue: 0.43),
                midtone: Color(red: 0.21, green: 0.34, blue: 0.27),
                deepShadow: Color(red: 0.10, green: 0.18, blue: 0.14),
                reflected: Color(red: 0.66, green: 0.78, blue: 0.70),
                metalFinish: .brushedTitanium,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.18, crownGreen: 0.34, crownBlue: 0.26,
                    crownMetalness: 0.12, crownRoughness: 0.18, crownClearCoat: 0.95,
                    metalRed: 0.83, metalGreen: 0.85, metalBlue: 0.88,
                    metalRoughness: 0.24
                )
            )
        case .sand:
            // Espresso umber lacquer + satin brushed brass
            PinEnamelPalette(
                softboxTint: Color(red: 0.84, green: 0.78, blue: 0.70),
                highlight: Color(red: 0.48, green: 0.40, blue: 0.32),
                midtone: Color(red: 0.31, green: 0.25, blue: 0.20),
                deepShadow: Color(red: 0.16, green: 0.12, blue: 0.10),
                reflected: Color(red: 0.78, green: 0.72, blue: 0.62),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.33, crownGreen: 0.27, crownBlue: 0.21,
                    crownMetalness: 0.16, crownRoughness: 0.19, crownClearCoat: 0.92,
                    metalRed: 0.85, metalGreen: 0.73, metalBlue: 0.46,
                    metalRoughness: 0.24
                )
            )
        case .charcoal:
            // Champagne satin brass on sumi charcoal
            PinEnamelPalette(
                softboxTint: Color(red: 0.99, green: 0.95, blue: 0.84),
                highlight: Color(red: 0.88, green: 0.76, blue: 0.48),
                midtone: Color(red: 0.70, green: 0.56, blue: 0.32),
                deepShadow: Color(red: 0.38, green: 0.28, blue: 0.14),
                reflected: Color(red: 0.96, green: 0.88, blue: 0.68),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.88, crownGreen: 0.75, crownBlue: 0.46,
                    crownMetalness: 0.90, crownRoughness: 0.20, crownClearCoat: 0.30,
                    metalRed: 0.88, metalGreen: 0.76, metalBlue: 0.48,
                    metalRoughness: 0.22
                )
            )
        case .midnight:
            // Brushed silver-pearl titanium on deep indigo
            PinEnamelPalette(
                softboxTint: Color(red: 0.92, green: 0.95, blue: 1.0),
                highlight: Color(red: 0.76, green: 0.82, blue: 0.92),
                midtone: Color(red: 0.54, green: 0.62, blue: 0.76),
                deepShadow: Color(red: 0.26, green: 0.32, blue: 0.44),
                reflected: Color(red: 0.88, green: 0.92, blue: 0.98),
                metalFinish: .brushedTitanium,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.76, crownGreen: 0.82, crownBlue: 0.92,
                    crownMetalness: 0.82, crownRoughness: 0.18, crownClearCoat: 0.50,
                    metalRed: 0.88, metalGreen: 0.90, metalBlue: 0.94,
                    metalRoughness: 0.20
                )
            )
        case .espresso:
            // Warm burnished copper-gold on espresso cocoa
            PinEnamelPalette(
                softboxTint: Color(red: 0.99, green: 0.88, blue: 0.76),
                highlight: Color(red: 0.86, green: 0.62, blue: 0.42),
                midtone: Color(red: 0.68, green: 0.44, blue: 0.26),
                deepShadow: Color(red: 0.36, green: 0.22, blue: 0.12),
                reflected: Color(red: 0.94, green: 0.78, blue: 0.64),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.84, crownGreen: 0.58, crownBlue: 0.36,
                    crownMetalness: 0.82, crownRoughness: 0.20, crownClearCoat: 0.40,
                    metalRed: 0.88, metalGreen: 0.74, metalBlue: 0.48,
                    metalRoughness: 0.22
                )
            )
        case .forest:
            // Heritage antique brass + sage enamel on deep pine
            PinEnamelPalette(
                softboxTint: Color(red: 0.96, green: 0.94, blue: 0.82),
                highlight: Color(red: 0.82, green: 0.74, blue: 0.48),
                midtone: Color(red: 0.62, green: 0.54, blue: 0.32),
                deepShadow: Color(red: 0.32, green: 0.28, blue: 0.15),
                reflected: Color(red: 0.90, green: 0.84, blue: 0.64),
                metalFinish: .satinBrass,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.82, crownGreen: 0.72, crownBlue: 0.44,
                    crownMetalness: 0.88, crownRoughness: 0.21, crownClearCoat: 0.35,
                    metalRed: 0.86, metalGreen: 0.74, metalBlue: 0.46,
                    metalRoughness: 0.22
                )
            )
        case .burgundy:
            // Luminous rose-gold enamel on Bordeaux velvet
            PinEnamelPalette(
                softboxTint: Color(red: 0.99, green: 0.90, blue: 0.88),
                highlight: Color(red: 0.88, green: 0.66, blue: 0.62),
                midtone: Color(red: 0.70, green: 0.46, blue: 0.44),
                deepShadow: Color(red: 0.38, green: 0.22, blue: 0.22),
                reflected: Color(red: 0.94, green: 0.80, blue: 0.78),
                metalFinish: .roseBronze,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.86, crownGreen: 0.62, crownBlue: 0.58,
                    crownMetalness: 0.84, crownRoughness: 0.19, crownClearCoat: 0.45,
                    metalRed: 0.88, metalGreen: 0.68, metalBlue: 0.64,
                    metalRoughness: 0.22
                )
            )
        case .plum:
            // Soft lilac-silver pearl + brushed titanium on twilight aubergine
            PinEnamelPalette(
                softboxTint: Color(red: 0.94, green: 0.90, blue: 1.0),
                highlight: Color(red: 0.78, green: 0.70, blue: 0.90),
                midtone: Color(red: 0.58, green: 0.48, blue: 0.72),
                deepShadow: Color(red: 0.30, green: 0.24, blue: 0.42),
                reflected: Color(red: 0.88, green: 0.84, blue: 0.96),
                metalFinish: .brushedTitanium,
                pbr: PinPBRMaterialSpec(
                    crownRed: 0.74, crownGreen: 0.64, crownBlue: 0.88,
                    crownMetalness: 0.50, crownRoughness: 0.18, crownClearCoat: 0.85,
                    metalRed: 0.86, metalGreen: 0.87, metalBlue: 0.92,
                    metalRoughness: 0.21
                )
            )
        }
    }
}

enum PaperPattern: String, CaseIterable, Codable, Identifiable, Sendable {
    case plain
    case lined
    case dotted
    case grid
    case cornell
    case checklist
    case crosshair

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .plain: "Plain"
        case .lined: "Lined"
        case .dotted: "Dotted"
        case .grid: "Grid"
        case .cornell: "Cornell"
        case .checklist: "Ledger"
        case .crosshair: "Crosshair"
        }
    }

    var symbolName: String {
        switch self {
        case .plain: "rectangle"
        case .lined: "line.3.horizontal"
        case .dotted: "circle.grid.3x3"
        case .grid: "grid"
        case .cornell: "sidebar.left"
        case .checklist: "list.bullet.rectangle"
        case .crosshair: "plus"
        }
    }
}

enum NoteFastener: String, CaseIterable, Codable, Identifiable, Sendable {
    case pin
    case clearTape
    case washiTape
    case patternedTape
    case cornerTape
    case paperclip
    case binderClip
    case bulldogClip
    case safetyPin

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .pin: "Push-Pin"
        case .clearTape: "Clear Tape"
        case .washiTape: "Washi Tape"
        case .patternedTape: "Patterned Tape"
        case .cornerTape: "Corner Tape"
        case .paperclip: "Paperclip"
        case .binderClip: "Binder Clip"
        case .bulldogClip: "Bulldog Clip"
        case .safetyPin: "Safety Pin"
        }
    }

    var symbolName: String {
        switch self {
        case .pin: "pin"
        case .clearTape: "rectangle.dashed"
        case .washiTape: "rectangle.fill"
        case .patternedTape: "sparkles"
        case .cornerTape: "square.dashed"
        case .paperclip: "paperclip"
        case .binderClip: "paperclip.circle"
        case .bulldogClip: "rectangle.topthird.inset.filled"
        case .safetyPin: "link"
        }
    }
}

enum PaperTextureKind: String, Sendable {
    case laidCotton
    case smoothArchival
    case coldPressWatercolor
    case recycledKraft
    case linenWeave
    case vellumParchment
}

enum PaperStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case rounded
    case sharp
    case deckle
    case tornBottom
    case perforated
    case looseLeaf
    case scalloped
    case ticket
    case stacked
    case kraft
    case watercolor
    case linen
    case gingham
    case stitched
    case collage
    case spiral

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .rounded: "Rounded Archival"
        case .sharp: "Square Cut"
        case .deckle: "Handmade Deckle"
        case .tornBottom: "Torn Pad"
        case .perforated: "Perforated Pad"
        case .looseLeaf: "Loose-Leaf"
        case .scalloped: "Postage Stamp"
        case .ticket: "Vintage Ticket"
        case .stacked: "Sticky Stack"
        case .kraft: "Raw Kraft"
        case .watercolor: "Watercolor Rag"
        case .linen: "Woven Linen"
        case .gingham: "Gingham Plaid"
        case .stitched: "Stitched Card"
        case .collage: "Layered Collage"
        case .spiral: "Spiral Tear"
        }
    }

    var symbolName: String {
        switch self {
        case .rounded: "rectangle.roundedtop"
        case .sharp: "rectangle"
        case .deckle: "doc.plaintext"
        case .tornBottom: "receipt"
        case .perforated: "list.clipboard"
        case .looseLeaf: "book.pages"
        case .scalloped: "seal"
        case .ticket: "ticket"
        case .stacked: "square.stack"
        case .kraft: "shippingbox"
        case .watercolor: "paintbrush.pointed"
        case .linen: "square.grid.3x3"
        case .gingham: "checkerboard.rectangle"
        case .stitched: "rectangle.dashed"
        case .collage: "square.on.square.dashed"
        case .spiral: "list.bullet.indent"
        }
    }

    var textureKind: PaperTextureKind {
        switch self {
        case .rounded, .tornBottom, .stacked, .stitched:
            return .laidCotton
        case .sharp, .perforated, .looseLeaf, .spiral:
            return .smoothArchival
        case .deckle, .watercolor, .collage:
            return .coldPressWatercolor
        case .kraft, .ticket:
            return .recycledKraft
        case .linen, .gingham:
            return .linenWeave
        case .scalloped:
            return .vellumParchment
        }
    }

    /// Extra leading text inset needed for styles with left punch holes (e.g. Loose-Leaf, Spiral Tear).
    var extraLeadingContentInset: CGFloat {
        switch self {
        case .looseLeaf: return 18
        case .spiral: return 14
        case .scalloped, .deckle, .collage: return 4
        default: return 0
        }
    }

    /// Extra top header clearance for styles with top perforation holes.
    var extraTopContentInset: CGFloat {
        switch self {
        case .perforated: return 10
        case .scalloped, .deckle, .collage: return 4
        default: return 0
        }
    }

    /// Whether the bottom-right page curl fits cleanly on this edge geometry.
    var supportsPageCurl: Bool {
        switch self {
        case .rounded, .sharp, .perforated, .looseLeaf, .stacked, .kraft, .watercolor, .linen, .gingham, .stitched, .spiral:
            return true
        case .deckle, .tornBottom, .scalloped, .ticket, .collage:
            return false
        }
    }
}

/// Curated archival typography styles with paired Latin + CJK macOS system font cascades.
enum NoteFontStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case system
    case rounded
    case handwritten
    case serif
    case mono

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: "Clean"
        case .rounded: "Rounded"
        case .handwritten: "Handwritten"
        case .serif: "Editorial"
        case .mono: "Typewriter"
        }
    }

    /// Resolves a paired Latin + CJK `NSFont` using CoreText cascade lists so both English and Chinese
    /// render with matching typographic character (never falling back to plain PingFang on Handwritten/Editorial).
    func nsFont(size: CGFloat, weight: NSFont.Weight = .regular, italic: Bool = false) -> NSFont {
        let isHeavy = weight.rawValue >= NSFont.Weight.medium.rawValue
        let baseFont: NSFont
        let cjkFallbacks: [String]

        switch self {
        case .system:
            baseFont = NSFont.systemFont(ofSize: size, weight: weight)
            cjkFallbacks = []
        case .rounded:
            let sys = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = sys.fontDescriptor.withDesign(.rounded),
               let rounded = NSFont(descriptor: desc, size: size) {
                baseFont = rounded
            } else {
                baseFont = sys
            }
            cjkFallbacks = isHeavy
                ? ["STYuanti-SC-Bold", "STYuanti-SC-Regular", "HiraMaruProN-W4"]
                : ["STYuanti-SC-Regular", "HiraMaruProN-W4"]
        case .handwritten:
            let latinCandidates = isHeavy
                ? ["Noteworthy-Bold", "BradleyHandITCTT-Bold", "ChalkboardSE-Bold"]
                : ["Noteworthy-Light", "Noteworthy-Bold", "ChalkboardSE-Regular"]
            baseFont = latinCandidates.compactMap { NSFont(name: $0, size: size) }.first
                ?? NSFont.systemFont(ofSize: size, weight: weight)
            cjkFallbacks = isHeavy
                ? ["HanziPenSC-W5", "HannotateSC-W7", "Klee-Demibold", "STKaitiSC-Bold"]
                : ["HanziPenSC-W3", "HannotateSC-W5", "Klee-Medium", "STKaitiSC-Regular"]
        case .serif:
            let sys = NSFont.systemFont(ofSize: size, weight: weight)
            if let desc = sys.fontDescriptor.withDesign(.serif),
               let serif = NSFont(descriptor: desc, size: size) {
                baseFont = serif
            } else {
                baseFont = NSFont(name: isHeavy ? "Georgia-Bold" : "Georgia", size: size) ?? sys
            }
            cjkFallbacks = isHeavy
                ? ["STSongti-SC-Bold", "STSongti-SC-Regular", "STSong"]
                : ["STSongti-SC-Regular", "STSong"]
        case .mono:
            baseFont = NSFont.monospacedSystemFont(ofSize: size, weight: weight)
            cjkFallbacks = isHeavy
                ? ["PingFangSC-Semibold", "PingFangSC-Regular"]
                : ["PingFangSC-Regular"]
        }

        let cascadeDescriptors: [NSFontDescriptor] = cjkFallbacks.compactMap { name in
            guard NSFont(name: name, size: size) != nil else { return nil }
            return NSFontDescriptor(name: name, size: size)
        }

        var resolved = baseFont
        if italic {
            resolved = NSFontManager.shared.convert(resolved, toHaveTrait: .italicFontMask)
        }

        if !cascadeDescriptors.isEmpty {
            let cascadedDesc = resolved.fontDescriptor.addingAttributes([
                .cascadeList: cascadeDescriptors
            ])
            if let cascaded = NSFont(descriptor: cascadedDesc, size: size) {
                resolved = cascaded
            }
        }

        return resolved
    }

    /// SwiftUI `Font` matching `nsFont(size:weight:)` (preserves CJK cascade via `Font(nsFont)`).
    func swiftUIFont(size: CGFloat, weight: Font.Weight = .regular) -> Font {
        let nsWeight: NSFont.Weight
        switch weight {
        case .ultraLight: nsWeight = .ultraLight
        case .thin: nsWeight = .thin
        case .light: nsWeight = .light
        case .medium: nsWeight = .medium
        case .semibold: nsWeight = .semibold
        case .bold: nsWeight = .bold
        case .heavy: nsWeight = .heavy
        case .black: nsWeight = .black
        default: nsWeight = .regular
        }
        return Font(nsFont(size: size, weight: nsWeight))
    }
}

private extension NSAppearance {
    var isDark: Bool {
        bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
    }
}
