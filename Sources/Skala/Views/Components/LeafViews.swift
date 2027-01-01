import AppKit

/// A view with a known natural size, laid out by frame math instead of Auto Layout.
protocol NaturallySized: NSView {
    var naturalSize: NSSize { get }
}

extension NSView {
    /// Assigns a frame only when it actually changed, so steady-state ticks never dirty layout.
    func place(_ rect: NSRect) {
        if frame != rect { frame = rect }
    }
}

/// Base for small display-only views: flipped, click-through, and redrawn only when its content changes.
class LeafView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        clipsToBounds = true
        // Wide-gamut displays otherwise default to 16-bit float backing stores: twice the memory and slower fills.
        layer?.contentsFormat = .RGBA8Uint
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func setFrameSize(_ newSize: NSSize) {
        let changed = newSize != frame.size
        super.setFrameSize(newSize)
        if changed { needsDisplay = true }
    }
}

struct TextRun: Equatable {
    var text: String
    var font: NSFont
    var color: NSColor
    /// Extra trailing space before the next run.
    var gap: CGFloat = 0
}

/// Single-line, multi-style text. Replaces `NSTextField` on hot paths: changing the text redraws
/// this layer only and never invalidates intrinsic sizes or constraints.
final class LineView: LeafView, NaturallySized {
    var runs: [TextRun] = [] {
        didSet {
            guard runs != oldValue else { return }
            attributed = Self.attributedString(runs, alignment: alignment)
            measured = nil
            needsDisplay = true
        }
    }

    private let alignment: NSTextAlignment
    private var attributed = NSAttributedString()
    private var measured: NSSize?

    init(alignment: NSTextAlignment = .left) {
        self.alignment = alignment
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    convenience init(_ text: String, font: NSFont, color: NSColor, alignment: NSTextAlignment = .left) {
        self.init(alignment: alignment)
        set(text, font: font, color: color)
    }

    func set(_ text: String, font: NSFont, color: NSColor) {
        runs = [TextRun(text: text, font: font, color: color)]
    }

    var naturalSize: NSSize {
        if let measured { return measured }
        let size = attributed.size()
        let result = NSSize(width: ceil(size.width) + 1, height: ceil(size.height))
        measured = result
        return result
    }

    override func draw(_ dirtyRect: NSRect) {
        attributed.drawLine(in: bounds)
    }

    override func accessibilityValue() -> Any? {
        runs.map(\.text).joined(separator: " ")
    }

    static func attributedString(_ runs: [TextRun], alignment: NSTextAlignment = .left) -> NSAttributedString {
        let result = NSMutableAttributedString()
        let paragraph = alignment == .right ? rightParagraph : (alignment == .center ? centerParagraph : leftParagraph)
        for run in runs where !run.text.isEmpty {
            let piece = NSMutableAttributedString(string: run.text, attributes: [
                .font: run.font,
                .foregroundColor: run.color,
                .paragraphStyle: paragraph
            ])
            if run.gap > 0 {
                let last = (run.text as NSString).rangeOfComposedCharacterSequence(at: (run.text as NSString).length - 1)
                piece.addAttribute(.kern, value: run.gap, range: last)
            }
            result.append(piece)
        }
        return result
    }

    private static let leftParagraph = paragraph(.left)
    private static let centerParagraph = paragraph(.center)
    private static let rightParagraph = paragraph(.right)

    private static func paragraph(_ alignment: NSTextAlignment) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.alignment = alignment
        style.lineBreakMode = .byTruncatingTail
        return style
    }
}

extension NSAttributedString {
    /// Draws one truncated line, vertically centered in `rect` (flipped coordinates).
    func drawLine(in rect: NSRect) {
        guard length > 0 else { return }
        let height = ceil(size().height)
        let y = rect.minY + max(0, ((rect.height - height) / 2).rounded(.down))
        draw(
            with: NSRect(x: rect.minX, y: y, width: rect.width, height: height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
        )
    }
}

/// Solid fill resolved per appearance. Uses the layer background, so it needs no backing store.
final class FillView: LeafView {
    private let fill: () -> NSColor

    init(_ fill: @escaping () -> NSColor) {
        self.fill = fill
        super.init(frame: .zero)
    }

    static func divider(_ opacity: CGFloat) -> FillView {
        FillView { NSColor.separatorColor.scalingAlpha(opacity) }
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.backgroundColor = fill().cgColor
    }
}

/// Tinted SF Symbol.
final class SymbolView: LeafView {
    private let pointSize: CGFloat
    private let weight: NSFont.Weight
    private let color: NSColor

    var name: String {
        didSet { if name != oldValue { needsDisplay = true } }
    }

    init(_ name: String, size: CGFloat, weight: NSFont.Weight = .semibold, color: NSColor) {
        self.name = name
        self.pointSize = size
        self.weight = weight
        self.color = color
        super.init(frame: .zero)
    }

    override func draw(_ dirtyRect: NSRect) {
        NSImage.drawSkalaSymbol(name, size: pointSize, weight: weight, color: color, centeredAt: NSPoint(x: bounds.midX, y: bounds.midY))
    }
}

extension NSImage {
    /// The name of Skala's own mark, for everything that takes the name of an SF Symbol.
    static let skalaMark = "skala.mark"

    static func skalaSymbol(_ name: String, size: CGFloat, weight: NSFont.Weight, color: NSColor) -> NSImage? {
        if name == skalaMark { return drawnMark(size: size, color: color) }
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: size, weight: weight).applying(.init(paletteColors: [color])))
    }

    /// Three marks on a scale and one reading, on the 24-point grid of brand/mark.svg.
    private static func drawnMark(size: CGFloat, color: NSColor) -> NSImage {
        let side = (size * 1.3).rounded()
        return NSImage(size: NSSize(width: side, height: side), flipped: true) { rect in
            let unit = rect.width / 24
            let path = NSBezierPath()
            path.lineWidth = 2.8 * unit
            path.lineCapStyle = .round
            for (x, end) in [(3.5, 11.0), (9.2, 11.0), (14.8, 20.0), (20.5, 11.0)] {
                path.move(to: NSPoint(x: x * unit, y: 4 * unit))
                path.line(to: NSPoint(x: x * unit, y: end * unit))
            }
            color.setStroke()
            path.stroke()
            return true
        }
    }

    /// Draws with the color's alpha applied once; palette rendering would otherwise compound it.
    static func drawSkalaSymbol(_ name: String, size: CGFloat, weight: NSFont.Weight, color: NSColor, centeredAt center: NSPoint) {
        guard let resolved = color.usingColorSpace(.sRGB),
              let image = skalaSymbol(name, size: size, weight: weight, color: resolved.withAlphaComponent(1)) else { return }
        let extent = image.size
        image.draw(
            in: NSRect(x: center.x - extent.width / 2, y: center.y - extent.height / 2, width: extent.width, height: extent.height),
            from: .zero, operation: .sourceOver, fraction: resolved.alphaComponent, respectFlipped: true, hints: nil
        )
    }
}

/// Status dot with an optional soft halo.
final class StatusDotView: LeafView, NaturallySized {
    var isActive = true { didSet { if isActive != oldValue { needsDisplay = true } } }
    var color: NSColor = SkalaTheme.okColor { didSet { if color != oldValue { needsDisplay = true } } }

    var naturalSize: NSSize { NSSize(width: 11, height: 11) }

    override func draw(_ dirtyRect: NSRect) {
        if isActive {
            color.scalingAlpha(0.24).setFill()
            NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: 11, height: 11)).fill()
        }
        (isActive ? color : SkalaTheme.warnColor).setFill()
        NSBezierPath(ovalIn: NSRect(x: 2.5, y: 2.5, width: 6, height: 6)).fill()
    }
}

/// Capsule status label ("Normal", "Live · 2s").
final class PillView: LeafView, NaturallySized {
    private var label = ""
    private var color: NSColor = SkalaTheme.okColor
    private var text = NSAttributedString()
    private(set) var naturalSize = NSSize(width: 40, height: 17)

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    func set(_ label: String, color: NSColor) {
        guard label != self.label || color != self.color else { return }
        self.label = label
        self.color = color
        text = LineView.attributedString([TextRun(text: label, font: SkalaFont.system(10), color: .secondaryLabelColor)])
        naturalSize = NSSize(width: ceil(text.size().width) + 23.5, height: 17)
        needsDisplay = true
    }

    override func accessibilityValue() -> Any? { label }

    override func draw(_ dirtyRect: NSRect) {
        // Keep healthy states quiet; only badge exceptions or active status indicators.
        let isQuiet = label == "Normal" || label == "Nominal"
        if !isQuiet {
            let capsule = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.25, dy: 0.25), xRadius: bounds.height / 2, yRadius: bounds.height / 2)
            color.scalingAlpha(0.11).setFill()
            capsule.fill()
            color.scalingAlpha(0.22).setStroke()
            capsule.lineWidth = 0.5
            capsule.stroke()
        }

        color.setFill()
        NSBezierPath(ovalIn: NSRect(x: 6.5, y: (bounds.height - 5.5) / 2, width: 5.5, height: 5.5)).fill()
        text.drawLine(in: NSRect(x: 16, y: 0, width: bounds.width - 21, height: bounds.height))
    }
}

/// Label-over-value pair used in expanded card details.
final class StatCellView: LeafView {
    static let height: CGFloat = 29

    private let label: String
    private let labelText: NSAttributedString
    private var valueText = NSAttributedString()
    private var value = ""
    private var dotColor: NSColor?

    init(_ label: String, dot: NSColor? = nil) {
        self.label = label
        self.dotColor = dot
        self.labelText = LineView.attributedString([TextRun(text: label, font: SkalaFont.system(10), color: .secondaryLabelColor)])
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    func set(_ value: String, dot: NSColor? = nil) {
        if let dot, dot != dotColor {
            dotColor = dot
            needsDisplay = true
        }
        guard value != self.value else { return }
        self.value = value
        valueText = LineView.attributedString([TextRun(text: value, font: SkalaFont.rounded(11.5), color: SkalaTheme.primaryText)])
        needsDisplay = true
    }

    override func accessibilityValue() -> Any? { "\(label): \(value)" }

    override func draw(_ dirtyRect: NSRect) {
        var x: CGFloat = 0
        if let dotColor {
            dotColor.setFill()
            NSBezierPath(ovalIn: NSRect(x: 0, y: 4, width: 5.5, height: 5.5)).fill()
            x = 9.5
        }
        labelText.drawLine(in: NSRect(x: x, y: 0, width: bounds.width - x, height: 13))
        valueText.drawLine(in: NSRect(x: 0, y: 14, width: bounds.width, height: 15))
    }
}
