import AppKit

/// Gradient-filled dual-series sparkline drawn with CoreGraphics into a small bitmap layer.
final class SparklineView: LeafView {
    struct Content: Equatable {
        var values: [Double] = []
        var secondary: [Double] = []
        var color: NSColor = .controlAccentColor
        var secondaryColor: NSColor = .secondaryLabelColor
        var maxValue: Double = 100
        var lineWidth: CGFloat = 1.5
        var fillOpacity: CGFloat = 0.2
    }

    var content = Content() {
        didSet { if content != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, bounds.width > 2, bounds.height > 2 else { return }
        let size = bounds.size

        ctx.setStrokeColor(NSColor.labelColor.scalingAlpha(0.08).cgColor)
        ctx.setLineWidth(0.75)
        ctx.move(to: CGPoint(x: 0, y: size.height - 0.5))
        ctx.addLine(to: CGPoint(x: size.width, y: size.height - 0.5))
        ctx.strokePath()

        let ceiling = max(content.maxValue, 0.001)
        if content.secondary.count >= 2 {
            drawSeries(
                content.secondary, in: ctx, size: size, ceiling: ceiling, color: content.secondaryColor,
                lineWidth: max(1, content.lineWidth - 0.35), fillOpacity: content.fillOpacity * 0.45
            )
        }
        if content.values.count >= 2 {
            drawSeries(
                content.values, in: ctx, size: size, ceiling: ceiling, color: content.color,
                lineWidth: content.lineWidth, fillOpacity: content.fillOpacity
            )
        } else {
            ctx.setStrokeColor(content.color.scalingAlpha(0.35).cgColor)
            ctx.setLineWidth(content.lineWidth)
            ctx.move(to: CGPoint(x: 0, y: size.height - 1.5))
            ctx.addLine(to: CGPoint(x: size.width, y: size.height - 1.5))
            ctx.strokePath()
        }
    }

    private func drawSeries(
        _ data: [Double], in ctx: CGContext, size: CGSize, ceiling: Double,
        color: NSColor, lineWidth: CGFloat, fillOpacity: CGFloat
    ) {
        let insetY: CGFloat = 1.5
        let usable = max(1, size.height - insetY * 2)
        let step = size.width / CGFloat(data.count - 1)
        func point(_ index: Int) -> CGPoint {
            CGPoint(x: CGFloat(index) * step, y: insetY + usable * (1 - CGFloat(max(0, min(1, data[index] / ceiling)))))
        }

        let line = CGMutablePath()
        var previous = point(0)
        line.move(to: previous)
        if data.count > 2 {
            for index in 1..<data.count {
                let current = point(index)
                line.addQuadCurve(to: CGPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2), control: previous)
                previous = current
            }
        }
        line.addLine(to: point(data.count - 1))

        let colors = [fillOpacity, fillOpacity * 0.08, 0].map { color.scalingAlpha($0).cgColor } as CFArray
        if let gradient = CGGradient(colorsSpace: CGColorSpace(name: CGColorSpace.sRGB), colors: colors, locations: nil),
           let fill = line.mutableCopy() {
            fill.addLine(to: CGPoint(x: size.width, y: size.height))
            fill.addLine(to: CGPoint(x: 0, y: size.height))
            fill.closeSubpath()
            ctx.saveGState()
            ctx.addPath(fill)
            ctx.clip()
            ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: size.height), options: [])
            ctx.restoreGState()
        }

        ctx.setStrokeColor(color.cgColor)
        ctx.setLineWidth(lineWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.addPath(line)
        ctx.strokePath()
    }
}

/// Capsule progress bar with one rounded fill, or several stacked segments.
final class BarView: LeafView {
    struct Segment: Equatable {
        var fraction: Double
        var color: NSColor
    }

    var segments: [Segment] = [] {
        didSet { if segments != oldValue { needsDisplay = true } }
    }

    func set(fraction: Double, color: NSColor) {
        segments = [Segment(fraction: fraction, color: color)]
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = bounds.height / 2
        let track = NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius)
        NSColor.labelColor.scalingAlpha(0.08).setFill()
        track.fill()

        if segments.count == 1, let segment = segments.first {
            let fraction = CGFloat(max(0, min(1, segment.fraction)))
            guard fraction > 0.002 else { return }
            let rect = NSRect(x: 0, y: 0, width: max(bounds.height, bounds.width * fraction), height: bounds.height)
            segment.color.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return
        }

        track.addClip()
        var x: CGFloat = 0
        for segment in segments where segment.fraction > 0.002 {
            let width = max(2, bounds.width * min(1, CGFloat(segment.fraction)))
            segment.color.setFill()
            NSRect(x: x, y: 0, width: max(0, width - 1), height: bounds.height).fill(using: .sourceOver)
            x += width
        }
    }
}

/// Per-core usage grid drawn in a single layer.
final class CoreGridView: LeafView {
    private static let barHeight: CGFloat = 24
    private static let rowHeight: CGFloat = 37
    private static let rowSpacing: CGFloat = 6
    private static let columnSpacing: CGFloat = 4

    private var usages: [Int] = []
    private var accent: AccentPalette = .cobalt
    private var labels: [NSAttributedString] = []

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    func set(_ values: [Double], accent: AccentPalette) {
        // Whole percents are finer than the 24 pt bars can show.
        let rounded = values.map { Int(max(0, min(100, $0)).rounded()) }
        guard rounded != usages || accent != self.accent else { return }
        if rounded.count != labels.count {
            labels = rounded.indices.map {
                LineView.attributedString([TextRun(text: "\($0 + 1)", font: SkalaFont.rounded(8.5, .medium), color: .tertiaryLabelColor)], alignment: .center)
            }
        }
        usages = rounded
        self.accent = accent
        needsDisplay = true
    }

    private var columns: Int { min(6, max(4, (usages.count + 1) / 2)) }

    var fittingHeight: CGFloat {
        guard !usages.isEmpty else { return 0 }
        let rows = CGFloat((usages.count + columns - 1) / columns)
        return rows * Self.rowHeight + (rows - 1) * Self.rowSpacing
    }

    override func accessibilityValue() -> Any? {
        usages.enumerated().map { "Core \($0.offset + 1): \($0.element)%" }.joined(separator: ", ")
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !usages.isEmpty else { return }
        let width = (bounds.width - CGFloat(columns - 1) * Self.columnSpacing) / CGFloat(columns)
        let track = NSColor.labelColor.scalingAlpha(0.08)
        for (index, usage) in usages.enumerated() {
            let x = CGFloat(index % columns) * (width + Self.columnSpacing)
            let y = CGFloat(index / columns) * (Self.rowHeight + Self.rowSpacing)
            let rect = NSRect(x: x, y: y, width: width, height: Self.barHeight)
            NSGraphicsContext.saveGraphicsState()
            NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5).addClip()
            track.setFill()
            rect.fill(using: .sourceOver)
            let height = max(2, Self.barHeight * CGFloat(usage) / 100)
            SkalaTheme.statusColor(forUsagePercent: Double(usage), accent: accent).setFill()
            NSBezierPath(roundedRect: NSRect(x: x, y: rect.maxY - height, width: width, height: height), xRadius: 2.5, yRadius: 2.5).fill()
            NSGraphicsContext.restoreGraphicsState()
            labels[index].drawLine(in: NSRect(x: x, y: rect.maxY + 1, width: width, height: 12))
        }
    }
}
