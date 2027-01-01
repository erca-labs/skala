import AppKit

/// Everything visible in the menu bar strip, as data. Two equal lists produce identical pixels, so
/// the status item can skip rasterizing and reassigning its image when nothing visible changed.
struct MenuBarDisplayList: Equatable {
    enum Op: Equatable {
        case text(String, rect: NSRect, font: NSFont, color: NSColor, alignment: NSTextAlignment)
        case symbol(String, size: CGFloat, color: NSColor, rect: NSRect)
        /// Heights are quantized to quarter points, below what the 12 pt graph can resolve.
        case sparkline([CGFloat], rect: NSRect, color: NSColor, border: NSColor)
        case fill(NSRect, radius: CGFloat, color: NSColor)
    }

    var size: NSSize
    var scale: CGFloat
    var isTemplate: Bool
    var ops: [Op] = []
}

/// CoreGraphics renderer for the live menu bar strip: snapshot → display list → bitmap.
enum MenuBarImageRenderer {
    static func displayList(
        snapshot: SystemSnapshot,
        history: MetricHistory,
        config: SkalaConfigData,
        isDarkMenuBar: Bool
    ) -> MenuBarDisplayList {
        let items = config.menuBarItems.filter { item in
            guard item.isEnabled else { return false }
            if item.module == .battery && !snapshot.battery.isPresent { return false }
            return true
        }

        let height: CGFloat = 22
        let spacing = CGFloat(max(4, min(12, config.menuBarSpacing)))
        let paddingX: CGFloat = 2.5
        let baseColor: NSColor = isDarkMenuBar ? .white : .black
        let subtleColor = baseColor.withAlphaComponent(0.62)
        let scale = max(2.0, NSScreen.main?.backingScaleFactor ?? 2.0)

        guard !items.isEmpty else {
            return MenuBarDisplayList(size: NSSize(width: 24, height: height), scale: scale, isTemplate: true, ops: [
                .symbol("waveform.path.ecg", size: 12, color: baseColor, rect: NSRect(x: 5, y: 4, width: 14, height: 14))
            ])
        }

        let widths = items.map { width(for: $0, snapshot: snapshot, config: config) }
        let totalWidth = paddingX * 2 + widths.reduce(0, +) + spacing * CGFloat(items.count - 1)
        var list = MenuBarDisplayList(
            size: NSSize(width: ceil(totalWidth), height: height), scale: scale, isTemplate: !config.colorizeMenuBar
        )
        var x = paddingX
        for (item, width) in zip(items, widths) {
            append(
                item: item, to: &list.ops, atX: x, width: width, height: height,
                snapshot: snapshot, history: history, config: config,
                baseColor: baseColor, subtleColor: subtleColor
            )
            x += width + spacing
        }
        return list
    }

    static func image(for list: MenuBarDisplayList) -> NSImage {
        let image = rasterize(size: list.size, scale: list.scale) {
            for op in list.ops {
                switch op {
                case let .text(string, rect, font, color, alignment):
                    (string as NSString).draw(in: rect, withAttributes: [
                        .font: font, .foregroundColor: color,
                        .paragraphStyle: alignment == .right ? rightParagraph : leftParagraph
                    ])
                case let .symbol(name, size, color, rect):
                    paintSymbol(name, size: size, color: color, in: rect)
                case let .sparkline(heights, rect, color, border):
                    paintSparkline(heights: heights, rect: rect, lineColor: color, borderColor: border)
                case let .fill(rect, radius, color):
                    color.setFill()
                    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                }
            }
        }
        image.isTemplate = list.isTemplate
        return image
    }

    private static let leftParagraph = paragraph(.left)
    private static let rightParagraph = paragraph(.right)

    private static func paragraph(_ alignment: NSTextAlignment) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byClipping
        return style
    }

    /// Pre-renders directly into a pixel bitmap so AppKit never re-runs text/symbol drawing inside `drawWithFrame:`.
    private static func rasterize(size: NSSize, scale: CGFloat, drawBlock: () -> Void) -> NSImage {
        let pxW = max(1, Int(ceil(size.width * scale)))
        let pxH = max(1, Int(ceil(size.height * scale)))
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil,
            pixelsWide: pxW,
            pixelsHigh: pxH,
            bitsPerSample: 8,
            samplesPerPixel: 4,
            hasAlpha: true,
            isPlanar: false,
            colorSpaceName: .deviceRGB,
            bytesPerRow: 0,
            bitsPerPixel: 0
        ) else {
            return NSImage(size: size)
        }
        rep.size = size

        NSGraphicsContext.saveGraphicsState()
        if let ctx = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = ctx
            ctx.imageInterpolation = .high
            drawBlock()
            ctx.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()

        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private static func textWidth(for value: Double, showUnits: Bool, fontSize: CGFloat = 10.5) -> CGFloat {
        let str = showUnits ? Formatters.percent(value) : Formatters.compactPercent(value)
        let font = SkalaFont.rounded(fontSize, .medium)
        let measured = ceil((str as NSString).size(withAttributes: [.font: font]).width)
        // Two-digit floor keeps steady width between 1%–99% without big dead gaps on single digits.
        return max(showUnits ? 19 : 13, measured + 1)
    }

    private static func width(for item: MenuBarItemConfig, snapshot: SystemSnapshot, config: SkalaConfigData) -> CGFloat {
        let showUnits = config.showMenuBarUnits
        switch item.module {
        case .cpu:
            let vw = textWidth(for: snapshot.cpu.totalUsage, showUnits: showUnits)
            switch item.style {
            case .iconAndValue: return 12 + 2 + vw
            case .valueOnly: return vw
            case .sparklineAndValue: return 22 + 3 + vw
            case .sparklineOnly: return 26
            case .bar: return 4 + 2.5 + vw
            default: return vw
            }
        case .memory:
            let vw = textWidth(for: snapshot.memory.usagePercent, showUnits: showUnits)
            switch item.style {
            case .iconAndValue: return 12 + 2 + vw
            case .valueOnly: return vw
            case .sparklineAndValue: return 22 + 3 + vw
            case .sparklineOnly: return 26
            case .bar: return 4 + 2.5 + vw
            default: return vw
            }
        case .disk:
            let vw = textWidth(for: snapshot.disk.usagePercent, showUnits: showUnits)
            switch item.style {
            case .stackedRates: return 32
            case .valueOnly: return vw
            case .bar: return 4 + 2.5 + vw
            default: return 12 + 2 + vw
            }
        case .network:
            switch item.style {
            case .stackedRates: return 34
            case .compactDown: return 8 + 26
            default: return 12 + 26
            }
        case .battery:
            let vw = textWidth(for: snapshot.battery.percentage, showUnits: showUnits)
            switch item.style {
            case .bar: return 4 + 2.5 + vw
            case .valueOnly: return vw
            default: return 15 + 2 + vw
            }
        case .thermal:
            switch item.style {
            case .dotOnly: return 7
            case .valueOnly: return 32
            default: return 10 + 2 + 30
            }
        }
    }

    private static func append(
        item: MenuBarItemConfig,
        to ops: inout [MenuBarDisplayList.Op],
        atX x: CGFloat,
        width: CGFloat,
        height: CGFloat,
        snapshot: SystemSnapshot,
        history: MetricHistory,
        config: SkalaConfigData,
        baseColor: NSColor,
        subtleColor: NSColor
    ) {
        switch item.module {
        case .cpu:
            let color = accentColor(percent: snapshot.cpu.totalUsage, config: config, fallback: baseColor)
            drawPercentModule(
                &ops,
                symbol: "cpu",
                value: snapshot.cpu.totalUsage,
                history: history.cpuTotal,
                style: item.style,
                x: x,
                width: width,
                height: height,
                color: color,
                baseColor: baseColor,
                subtleColor: subtleColor,
                showUnits: config.showMenuBarUnits
            )

        case .memory:
            let color = accentColor(percent: snapshot.memory.usagePercent, config: config, fallback: baseColor)
            drawPercentModule(
                &ops,
                symbol: "memorychip",
                value: snapshot.memory.usagePercent,
                history: history.memoryPercent,
                style: item.style,
                x: x,
                width: width,
                height: height,
                color: color,
                baseColor: baseColor,
                subtleColor: subtleColor,
                showUnits: config.showMenuBarUnits
            )

        case .disk:
            if item.style == .stackedRates {
                drawStackedRates(
                &ops,
                    topPrefix: "R",
                    topValue: Formatters.bytesPerSecond(snapshot.disk.readBytesPerSec, compact: true),
                    bottomPrefix: "W",
                    bottomValue: Formatters.bytesPerSecond(snapshot.disk.writeBytesPerSec, compact: true),
                    x: x,
                    width: width,
                    height: height,
                    baseColor: baseColor,
                    subtleColor: subtleColor
                )
            } else {
                let color = accentColor(percent: snapshot.disk.usagePercent, config: config, fallback: baseColor)
                drawPercentModule(
                &ops,
                    symbol: "internaldrive",
                    value: snapshot.disk.usagePercent,
                    history: [],
                    style: item.style,
                    x: x,
                    width: width,
                    height: height,
                    color: color,
                    baseColor: baseColor,
                    subtleColor: subtleColor,
                    showUnits: config.showMenuBarUnits
                )
            }

        case .network:
            switch item.style {
            case .stackedRates:
                drawStackedRates(
                &ops,
                    topPrefix: "↓",
                    topValue: Formatters.bytesPerSecond(snapshot.network.downloadBytesPerSec, compact: true),
                    bottomPrefix: "↑",
                    bottomValue: Formatters.bytesPerSecond(snapshot.network.uploadBytesPerSec, compact: true),
                    x: x,
                    width: width,
                    height: height,
                    baseColor: baseColor,
                    subtleColor: subtleColor
                )
            case .compactDown:
                drawText(&ops, "↓", x: x, y: 4.2, width: 9, fontSize: 9.5, weight: .semibold, color: subtleColor, alignment: .left)
                drawText(
                    &ops,
                    Formatters.bytesPerSecond(snapshot.network.downloadBytesPerSec, compact: true),
                    x: x + 9,
                    y: 3.8,
                    width: width - 9,
                    fontSize: 10.5,
                    weight: .medium,
                    color: baseColor,
                    alignment: .right
                )
            default:
                drawSymbol(&ops, "arrow.up.arrow.down", size: 9.5, color: subtleColor, in: NSRect(x: x, y: 5.5, width: 12, height: 11))
                drawText(
                    &ops,
                    Formatters.bytesPerSecond(snapshot.network.downloadBytesPerSec, compact: true),
                    x: x + 13,
                    y: 3.8,
                    width: width - 13,
                    fontSize: 10.5,
                    weight: .medium,
                    color: baseColor,
                    alignment: .right
                )
            }

        case .battery:
            let pct = snapshot.battery.percentage
            let batColor: NSColor
            if config.colorizeMenuBar {
                if pct <= 15 && !snapshot.battery.isCharging {
                    batColor = SkalaTheme.criticalColor
                } else if snapshot.battery.isCharging {
                    batColor = SkalaTheme.okColor
                } else {
                    batColor = baseColor
                }
            } else {
                batColor = baseColor
            }
            let text = config.showMenuBarUnits ? Formatters.percent(pct) : Formatters.compactPercent(pct)
            switch item.style {
            case .bar:
                drawMiniBar(&ops, fraction: pct / 100.0, x: x, y: 5.0, color: batColor, trackColor: baseColor.withAlphaComponent(0.22))
                drawText(&ops, text, x: x + 6.5, y: 3.8, width: width - 6.5, fontSize: 10.2, weight: .medium, color: baseColor, alignment: .right)
            case .valueOnly:
                drawText(&ops, text, x: x, y: 3.8, width: width, fontSize: 10.5, weight: .medium, color: batColor, alignment: .right)
            default:
                let sym = batterySymbol(percent: pct, charging: snapshot.battery.isCharging, pluggedIn: snapshot.battery.isPluggedIn)
                drawSymbol(&ops, sym, size: 10.5, color: batColor, in: NSRect(x: x, y: 5.0, width: 15, height: 12))
                drawText(&ops, text, x: x + 17, y: 3.8, width: width - 17, fontSize: 10.5, weight: .medium, color: baseColor, alignment: .right)
            }

        case .thermal:
            let dotColor = config.colorizeMenuBar ? SkalaTheme.thermalColor(snapshot.thermal.level) : baseColor
            switch item.style {
            case .dotOnly:
                let rect = NSRect(x: x + 0.5, y: (height - 7) / 2, width: 7, height: 7)
                ops.append(.fill(rect, radius: 3.5, color: dotColor))
            case .valueOnly:
                let label = snapshot.thermal.cpuTemperatureCelsius
                    .map { Formatters.temperature($0, unit: config.temperatureUnit) }
                    ?? String(snapshot.thermal.level.rawValue.prefix(4))
                drawText(&ops, label, x: x, y: 3.8, width: width, fontSize: 10.5, weight: .medium, color: dotColor, alignment: .right)
            default:
                drawSymbol(&ops, "thermometer.medium", size: 9.5, color: dotColor, in: NSRect(x: x, y: 5.5, width: 10, height: 11))
                let label: String
                if let temp = snapshot.thermal.cpuTemperatureCelsius {
                    label = Formatters.temperature(temp, unit: config.temperatureUnit)
                } else if let gpu = snapshot.thermal.gpuUtilization {
                    label = "\(Int(gpu.rounded()))%"
                } else {
                    label = String(snapshot.thermal.level.rawValue.prefix(3))
                }
                drawText(&ops, label, x: x + 12, y: 3.8, width: width - 12, fontSize: 10.5, weight: .medium, color: baseColor, alignment: .right)
            }
        }
    }

    private static func drawPercentModule(
        _ ops: inout [MenuBarDisplayList.Op],
        symbol: String,
        value: Double,
        history: [Double],
        style: MenuBarDisplayStyle,
        x: CGFloat,
        width: CGFloat,
        height: CGFloat,
        color: NSColor,
        baseColor: NSColor,
        subtleColor: NSColor,
        showUnits: Bool
    ) {
        let text = showUnits ? Formatters.percent(value) : Formatters.compactPercent(value)
        switch style {
        case .iconAndValue:
            drawSymbol(&ops, symbol, size: 9.5, color: color.withAlphaComponent(0.9), in: NSRect(x: x, y: 5.5, width: 12, height: 11))
            drawText(&ops, text, x: x + 14, y: 3.8, width: width - 14, fontSize: 10.5, weight: .medium, color: baseColor, alignment: .right)
        case .valueOnly:
            drawText(&ops, text, x: x, y: 3.8, width: width, fontSize: 10.5, weight: .medium, color: color, alignment: .right)
        case .sparklineAndValue:
            drawSparkline(
                &ops,
                values: history.suffix(24),
                rect: NSRect(x: x, y: 5.5, width: 22, height: 11),
                lineColor: color,
                borderColor: baseColor.withAlphaComponent(0.22)
            )
            drawText(&ops, text, x: x + 25, y: 3.8, width: width - 25, fontSize: 10.5, weight: .medium, color: baseColor, alignment: .right)
        case .sparklineOnly:
            drawSparkline(
                &ops,
                values: history.suffix(28),
                rect: NSRect(x: x, y: 5.5, width: width, height: 11),
                lineColor: color,
                borderColor: baseColor.withAlphaComponent(0.22)
            )
        case .bar:
            drawMiniBar(&ops, fraction: value / 100.0, x: x, y: 5.0, color: color, trackColor: baseColor.withAlphaComponent(0.22))
            drawText(&ops, text, x: x + 6.5, y: 3.8, width: width - 6.5, fontSize: 10.2, weight: .medium, color: baseColor, alignment: .right)
        default:
            drawText(&ops, text, x: x, y: 3.8, width: width, fontSize: 10.5, weight: .medium, color: baseColor, alignment: .right)
        }
    }

    private static func drawSparkline(
        _ ops: inout [MenuBarDisplayList.Op], values: ArraySlice<Double>, rect: NSRect, lineColor: NSColor, borderColor: NSColor
    ) {
        let insetY: CGFloat = 1.2
        let usable = max(1, rect.height - insetY * 2)
        let heights = values.map { value in
            ((insetY + usable * CGFloat(max(0, min(1, value / 100)))) * 4).rounded() / 4
        }
        ops.append(.sparkline(heights, rect: rect, color: lineColor, border: borderColor))
    }

    private static func paintSparkline(heights: [CGFloat], rect: NSRect, lineColor: NSColor, borderColor: NSColor) {
        let boxPath = NSBezierPath(roundedRect: rect, xRadius: 2.5, yRadius: 2.5)
        NSGraphicsContext.saveGraphicsState()
        boxPath.addClip()

        if heights.count >= 2 {
            let line = NSBezierPath()
            let step = rect.width / CGFloat(heights.count - 1)
            var previous = NSPoint(x: rect.minX, y: rect.minY + heights[0])
            line.move(to: previous)
            if heights.count > 2 {
                for index in 1..<heights.count {
                    let current = NSPoint(x: rect.minX + CGFloat(index) * step, y: rect.minY + heights[index])
                    let mid = NSPoint(x: (previous.x + current.x) / 2, y: (previous.y + current.y) / 2)
                    line.curve(to: mid, controlPoint1: previous, controlPoint2: previous)
                    previous = current
                }
            }
            line.line(to: NSPoint(x: rect.minX + CGFloat(heights.count - 1) * step, y: rect.minY + heights[heights.count - 1]))

            let fill = line.copy() as! NSBezierPath
            fill.line(to: NSPoint(x: rect.maxX, y: rect.minY))
            fill.line(to: NSPoint(x: rect.minX, y: rect.minY))
            fill.close()
            if let gradient = NSGradient(starting: lineColor.withAlphaComponent(0.28), ending: lineColor.withAlphaComponent(0.02)) {
                gradient.draw(in: fill, angle: 270)
            } else {
                lineColor.withAlphaComponent(0.22).setFill()
                fill.fill()
            }

            line.lineWidth = 1.2
            line.lineCapStyle = .round
            line.lineJoinStyle = .round
            lineColor.setStroke()
            line.stroke()
        } else {
            let flat = NSBezierPath()
            flat.move(to: NSPoint(x: rect.minX, y: rect.minY + 1.5))
            flat.line(to: NSPoint(x: rect.maxX, y: rect.minY + 1.5))
            flat.lineWidth = 1.0
            lineColor.withAlphaComponent(0.4).setStroke()
            flat.stroke()
        }

        NSGraphicsContext.restoreGraphicsState()

        borderColor.setStroke()
        boxPath.lineWidth = 0.6
        boxPath.stroke()
    }

    private static func drawMiniBar(
        _ ops: inout [MenuBarDisplayList.Op], fraction: Double, x: CGFloat, y: CGFloat, color: NSColor, trackColor: NSColor
    ) {
        let height = (max(1.5, 12 * CGFloat(max(0, min(1, fraction)))) * 4).rounded() / 4
        ops.append(.fill(NSRect(x: x, y: y, width: 5, height: 12), radius: 1.5, color: trackColor))
        ops.append(.fill(NSRect(x: x, y: y, width: 5, height: height), radius: 1.5, color: color))
    }

    private static func drawStackedRates(
        _ ops: inout [MenuBarDisplayList.Op],
        topPrefix: String,
        topValue: String,
        bottomPrefix: String,
        bottomValue: String,
        x: CGFloat,
        width: CGFloat,
        height: CGFloat,
        baseColor: NSColor,
        subtleColor: NSColor
    ) {
        drawText(&ops, topPrefix, x: x, y: 10.5, width: 9, fontSize: 7.5, weight: .bold, color: subtleColor, alignment: .left, rounded: false)
        drawText(&ops, topValue, x: x + 8, y: 10.3, width: width - 8, fontSize: 8.5, weight: .medium, color: baseColor, alignment: .right, rounded: false)

        drawText(&ops, bottomPrefix, x: x, y: 1.3, width: 9, fontSize: 7.5, weight: .bold, color: subtleColor, alignment: .left, rounded: false)
        drawText(&ops, bottomValue, x: x + 8, y: 1.1, width: width - 8, fontSize: 8.5, weight: .medium, color: baseColor, alignment: .right, rounded: false)
    }

    private static var symbolCache: [String: NSImage] = [:]

    private static func cachedSymbol(_ name: String, size: CGFloat, color: NSColor) -> NSImage? {
        let key = "\(name)_\(size)_\(color.description)"
        if let cached = symbolCache[key] { return cached }
        guard let base = NSImage(systemSymbolName: name, accessibilityDescription: nil) else { return nil }
        let config = NSImage.SymbolConfiguration(pointSize: size, weight: .medium)
            .applying(.init(paletteColors: [color]))
        guard let img = base.withSymbolConfiguration(config) else { return nil }
        if symbolCache.count > 64 { symbolCache.removeAll(keepingCapacity: true) }
        symbolCache[key] = img
        return img
    }

    private static func drawSymbol(
        _ ops: inout [MenuBarDisplayList.Op], _ name: String, size: CGFloat, color: NSColor, in rect: NSRect
    ) {
        ops.append(.symbol(name, size: size, color: color, rect: rect))
    }

    private static func paintSymbol(_ name: String, size: CGFloat, color: NSColor, in rect: NSRect) {
        guard let img = cachedSymbol(name, size: size, color: color) else { return }
        let imgSize = img.size
        let aspect = imgSize.width / max(1, imgSize.height)
        var targetW = rect.width
        var targetH = targetW / max(0.01, aspect)
        if targetH > rect.height {
            targetH = rect.height
            targetW = targetH * aspect
        }
        let drawRect = NSRect(
            x: rect.midX - targetW / 2,
            y: rect.midY - targetH / 2,
            width: targetW,
            height: targetH
        )
        img.draw(in: drawRect, from: .zero, operation: .sourceOver, fraction: 1.0)
    }

    private static func drawText(
        _ ops: inout [MenuBarDisplayList.Op],
        _ string: String,
        x: CGFloat,
        y: CGFloat,
        width: CGFloat,
        fontSize: CGFloat,
        weight: NSFont.Weight,
        color: NSColor,
        alignment: NSTextAlignment,
        rounded: Bool = true
    ) {
        ops.append(.text(
            string, rect: NSRect(x: x, y: y, width: width, height: fontSize + 3.5),
            font: rounded ? SkalaFont.rounded(fontSize, weight) : SkalaFont.system(fontSize, weight),
            color: color, alignment: alignment
        ))
    }

    private static func accentColor(percent: Double, config: SkalaConfigData, fallback: NSColor) -> NSColor {
        guard config.colorizeMenuBar else { return fallback }
        // Graphite follows the menu bar's own light/dark state rather than the app's.
        if config.accent == .monochrome && percent < 75 { return fallback }
        return SkalaTheme.statusColor(forUsagePercent: percent, accent: config.accent)
    }

    private static func batterySymbol(percent: Double, charging: Bool, pluggedIn: Bool) -> String {
        if charging || pluggedIn { return "battery.100percent.bolt" }
        switch percent {
        case 88...: return "battery.100percent"
        case 63..<88: return "battery.75percent"
        case 38..<63: return "battery.50percent"
        case 15..<38: return "battery.25percent"
        default: return "battery.0percent"
        }
    }
}
