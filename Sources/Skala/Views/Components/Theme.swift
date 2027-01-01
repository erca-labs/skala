import AppKit

/// Semantic palette. Everything is an `NSColor` so the live surfaces and the menu bar renderer
/// never touch SwiftUI; settings screens wrap these in `Color(nsColor:)` where needed.
struct SkalaTheme: Equatable {
    let accent: AccentPalette
    let density: DensityMode

    init(accent: AccentPalette, density: DensityMode) {
        self.accent = accent
        self.density = density
    }

    init(config: SkalaConfigData) {
        self.init(accent: config.accent, density: config.density)
    }

    var primaryAccent: NSColor {
        switch accent {
        case .monochrome: .labelColor
        case .cobalt: Self.cobalt.0
        case .mint: Self.mint.0
        case .amber: Self.amber.0
        case .rose: Self.rose.0
        case .indigo: Self.indigo.0
        }
    }

    var secondaryAccent: NSColor {
        switch accent {
        case .monochrome: .secondaryLabelColor
        case .cobalt: Self.cobalt.1
        case .mint: Self.mint.1
        case .amber: Self.amber.1
        case .rose: Self.rose.1
        case .indigo: Self.indigo.1
        }
    }

    var cardPadding: CGFloat { density == .compact ? 10 : 12 }
    var cardSpacing: CGFloat { density == .compact ? 7 : 8 }
    var cardCornerRadius: CGFloat { density == .compact ? 9 : 11 }
    var cardInnerSpacing: CGFloat { density == .compact ? 6 : 8 }

    // Tonal surface hierarchy: crisp elevated cards over a calm canvas, readable over ANY wallpaper or window.
    static let canvasSurface = dynamic(
        light: NSColor(srgbRed: 0.953, green: 0.957, blue: 0.965, alpha: 1), // #F3F4F6
        dark: NSColor(srgbRed: 0.086, green: 0.088, blue: 0.098, alpha: 1)   // #161619
    )

    static let panelSurface = dynamic(
        light: NSColor(srgbRed: 0.953, green: 0.957, blue: 0.965, alpha: 0.97),
        dark: NSColor(srgbRed: 0.102, green: 0.104, blue: 0.116, alpha: 0.97)
    )

    static let cardSurface = dynamic(
        light: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 1),
        dark: NSColor(srgbRed: 0.145, green: 0.149, blue: 0.165, alpha: 1)   // #25262A
    )

    static let cardBorder = dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.075),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.08)
    )

    static let sidebarSurface = dynamic(
        light: NSColor(srgbRed: 0.925, green: 0.930, blue: 0.942, alpha: 1),
        dark: NSColor(srgbRed: 0.070, green: 0.072, blue: 0.080, alpha: 1)
    )

    static let panelBorder = dynamic(
        light: NSColor(srgbRed: 0.0, green: 0.0, blue: 0.0, alpha: 0.14),
        dark: NSColor(srgbRed: 1.0, green: 1.0, blue: 1.0, alpha: 0.14)
    )

    // Slightly richer hues in Light Mode so colored readouts maintain crisp contrast on white cards.
    private static let cobalt = (
        dynamic(light: rgb(0.14, 0.40, 0.88), dark: rgb(0.32, 0.60, 0.99)),
        dynamic(light: rgb(0.22, 0.56, 0.90), dark: rgb(0.42, 0.74, 0.99))
    )
    private static let mint = (
        dynamic(light: rgb(0.06, 0.56, 0.41), dark: rgb(0.20, 0.78, 0.60)),
        dynamic(light: rgb(0.18, 0.52, 0.80), dark: rgb(0.36, 0.68, 0.95))
    )
    private static let amber = (
        dynamic(light: rgb(0.76, 0.46, 0.04), dark: rgb(0.95, 0.66, 0.20)),
        dynamic(light: rgb(0.84, 0.60, 0.12), dark: rgb(0.98, 0.80, 0.36))
    )
    private static let rose = (
        dynamic(light: rgb(0.78, 0.20, 0.33), dark: rgb(0.95, 0.42, 0.52)),
        dynamic(light: rgb(0.82, 0.40, 0.22), dark: rgb(0.97, 0.60, 0.38))
    )
    private static let indigo = (
        dynamic(light: rgb(0.32, 0.32, 0.82), dark: rgb(0.50, 0.50, 0.98)),
        dynamic(light: rgb(0.48, 0.34, 0.84), dark: rgb(0.66, 0.52, 0.98))
    )

    static let okColor = dynamic(light: rgb(0.09, 0.56, 0.34), dark: rgb(0.24, 0.78, 0.52))
    static let warnColor = dynamic(light: rgb(0.78, 0.48, 0.04), dark: rgb(0.95, 0.65, 0.20))
    static let seriousColor = dynamic(light: rgb(0.82, 0.32, 0.10), dark: rgb(0.96, 0.46, 0.22))
    static let criticalColor = dynamic(light: rgb(0.78, 0.18, 0.22), dark: rgb(0.94, 0.36, 0.38))
    static let memoryAppColor = dynamic(light: rgb(0.16, 0.46, 0.88), dark: rgb(0.28, 0.60, 0.98))
    static let memoryWiredColor = dynamic(light: rgb(0.80, 0.48, 0.08), dark: rgb(0.94, 0.64, 0.20))
    static let memoryCompressedColor = dynamic(light: rgb(0.56, 0.28, 0.82), dark: rgb(0.74, 0.46, 0.96))
    static let memoryCachedColor = dynamic(light: rgb(0.12, 0.56, 0.44), dark: rgb(0.24, 0.76, 0.62))

    /// Slightly softened primary text used for titles and values.
    static let primaryText = NSColor(name: nil) { appearance in
        var color = NSColor.labelColor
        appearance.performAsCurrentDrawingAppearance {
            color = NSColor.labelColor.scalingAlpha(0.92)
        }
        return color
    }

    static func statusColor(forUsagePercent percent: Double, accent: AccentPalette) -> NSColor {
        if percent >= 90 { return criticalColor }
        if percent >= 75 { return warnColor }
        return SkalaTheme(accent: accent, density: .comfortable).primaryAccent
    }

    static func pressureColor(_ pressure: MemoryPressure) -> NSColor {
        switch pressure {
        case .normal: okColor
        case .warning: warnColor
        case .critical: criticalColor
        }
    }

    static func thermalColor(_ level: ThermalLevel) -> NSColor {
        switch level {
        case .nominal: okColor
        case .fair: warnColor
        case .serious: seriousColor
        case .critical: criticalColor
        }
    }

    private static func dynamic(light: NSColor, dark: NSColor) -> NSColor {
        NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
            return isDark ? dark : light
        }
    }

    private static func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
        NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }
}

extension NSColor {
    /// Multiplies alpha (like SwiftUI's `.opacity`) after resolving against the current drawing appearance.
    /// Only call while drawing, in `updateLayer`, or with static colors.
    func scalingAlpha(_ factor: CGFloat) -> NSColor {
        guard let resolved = usingColorSpace(.sRGB) else { return withAlphaComponent(factor) }
        return resolved.withAlphaComponent(resolved.alphaComponent * factor)
    }
}

/// Process-wide font cache shared by the menu bar renderer and the live surfaces.
enum SkalaFont {
    private struct Key: Hashable {
        let size: CGFloat
        let weight: CGFloat
        let rounded: Bool
    }

    private static var cache: [Key: NSFont] = [:]

    static func system(_ size: CGFloat, _ weight: NSFont.Weight = .medium) -> NSFont {
        font(size, weight, rounded: false)
    }

    /// Rounded design with tabular digits so live values never shift horizontally.
    static func rounded(_ size: CGFloat, _ weight: NSFont.Weight = .semibold) -> NSFont {
        font(size, weight, rounded: true)
    }

    private static func font(_ size: CGFloat, _ weight: NSFont.Weight, rounded: Bool) -> NSFont {
        let key = Key(size: size, weight: weight.rawValue, rounded: rounded)
        if let cached = cache[key] { return cached }
        let base = NSFont.monospacedDigitSystemFont(ofSize: size, weight: weight)
        var result = base
        if rounded,
           let descriptor = base.fontDescriptor.withDesign(.rounded),
           let roundedFont = NSFont(descriptor: descriptor, size: size) {
            result = roundedFont
        }
        cache[key] = result
        return result
    }
}
