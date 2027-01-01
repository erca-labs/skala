import AppKit

struct CardContext {
    var state: LiveDataState
    var theme: SkalaTheme
    var temperatureUnit: TemperatureUnit
    var compact: Bool = false
    var showChartOnCollapse: Bool { !compact }
}

/// Card chrome (rounded background, clickable header, divider, collapsible detail) shared by the
/// popover and the Overview window. Subclasses only mutate their leaf views in `apply`.
class MetricCardView: NSView {
    static let headerHeight: CGFloat = 18

    private(set) var theme = SkalaTheme(accent: .cobalt, density: .comfortable)
    private(set) var isCompact = false
    var onToggle: (() -> Void)?

    var isExpanded = false {
        didSet {
            guard isExpanded != oldValue else { return }
            syncDetailVisibility()
            needsLayout = true
        }
    }

    /// Cards with nothing to expand hide their chevron and ignore clicks.
    var isExpandable = true {
        didSet {
            guard isExpandable != oldValue else { return }
            syncDetailVisibility()
            needsLayout = true
        }
    }

    let header: CardHeaderView
    private let divider = FillView.divider(0.5)
    private let detailContainer = FlippedView()

    init(title: String, symbol: String, trailing: [NaturallySized]) {
        header = CardHeaderView(title: title, symbol: symbol, trailing: trailing)
        super.init(frame: .zero)
        wantsLayer = true
        header.onClick = { [weak self] in
            guard let self, self.isExpandable else { return }
            self.onToggle?()
        }
        addSubview(header)
        addSubview(divider)
        addSubview(detailContainer)
        syncDetailVisibility()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func addContent(_ views: NSView...) { views.forEach(addSubview) }
    func addDetail(_ views: NSView...) { views.forEach(detailContainer.addSubview) }

    // MARK: Subclass hooks

    func apply(_ context: CardContext) {}
    var contentHeight: CGFloat { 0 }
    var detailHeight: CGFloat { 0 }
    func layoutContent(in rect: NSRect) {}
    func layoutDetail(in rect: NSRect) {}

    // MARK: Layout

    final func update(_ context: CardContext) {
        if context.theme != theme || context.compact != isCompact {
            theme = context.theme
            isCompact = context.compact
            needsDisplay = true
            needsLayout = true
        }
        apply(context)
        header.layoutTrailing()
    }

    private var showsDetail: Bool { isExpanded && isExpandable }

    var fittingHeight: CGFloat {
        let gap = theme.cardInnerSpacing
        let body = contentHeight > 0 ? gap + contentHeight : 0
        var height = theme.cardPadding * 2 + Self.headerHeight + body
        if showsDetail { height += gap * 2 + 2 + detailHeight }
        return height
    }

    private func syncDetailVisibility() {
        divider.isHidden = !showsDetail
        detailContainer.isHidden = !showsDetail
        header.setDisclosure(isExpandable ? isExpanded : nil)
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        let gap = theme.cardInnerSpacing
        let area = bounds.insetBy(dx: theme.cardPadding, dy: theme.cardPadding)
        header.place(NSRect(x: area.minX, y: area.minY, width: area.width, height: Self.headerHeight))
        var y = area.minY + Self.headerHeight + gap
        layoutContent(in: NSRect(x: area.minX, y: y, width: area.width, height: contentHeight))
        guard showsDetail else { return }
        y += contentHeight + gap + 1
        divider.place(NSRect(x: area.minX, y: y, width: area.width, height: 1))
        y += 1 + gap
        detailContainer.place(NSRect(x: area.minX, y: y, width: area.width, height: detailHeight))
        layoutDetail(in: detailContainer.bounds)
    }

    static func columns(_ views: [NSView], in rect: NSRect, spacing: CGFloat = 8) {
        guard !views.isEmpty else { return }
        let width = ((rect.width - spacing * CGFloat(views.count - 1)) / CGFloat(views.count)).rounded(.down)
        for (index, view) in views.enumerated() {
            view.place(NSRect(x: rect.minX + CGFloat(index) * (width + spacing), y: rect.minY, width: width, height: rect.height))
        }
    }

    // MARK: Background (elevated crisp surface; layer properties only, no backing store)

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        guard let layer else { return }
        layer.cornerRadius = theme.cardCornerRadius
        layer.cornerCurve = .continuous
        layer.backgroundColor = SkalaTheme.cardSurface.cgColor
        layer.borderColor = SkalaTheme.cardBorder.cgColor
        layer.borderWidth = 0.75
    }
}

class FlippedView: NSView {
    override var isFlipped: Bool { true }
}

/// Icon + title on the left, metric values on the right, optional disclosure chevron.
final class CardHeaderView: FlippedView {
    var onClick: (() -> Void)?

    private let icon: SymbolView
    private let title: LineView
    private let trailing: [NaturallySized]
    private let chevron = SymbolView("chevron.right", size: 9.5, color: .tertiaryLabelColor)
    private var disclosure: Bool?

    init(title: String, symbol: String, trailing: [NaturallySized]) {
        icon = SymbolView(symbol, size: 11, color: .secondaryLabelColor)
        self.title = LineView(title, font: SkalaFont.system(11.5, .semibold), color: SkalaTheme.primaryText)
        self.trailing = trailing
        super.init(frame: .zero)
        addSubview(icon)
        addSubview(self.title)
        trailing.forEach(addSubview)
        addSubview(chevron)
        setAccessibilityElement(true)
        setAccessibilityRole(.disclosureTriangle)
        setAccessibilityLabel(title)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func setSymbol(_ name: String) { icon.name = name }

    /// `nil` hides the chevron.
    func setDisclosure(_ expanded: Bool?) {
        disclosure = expanded
        chevron.isHidden = expanded == nil
        chevron.name = expanded == true ? "chevron.down" : "chevron.right"
        layoutTrailing()
    }

    func layoutTrailing() {
        guard bounds.width > 0 else { return }
        var x = bounds.width - (disclosure == nil ? 0 : 16)
        for view in trailing.reversed() where !view.isHidden {
            let size = view.naturalSize
            let width = min(size.width, max(0, x - title.frame.maxX - 6))
            x -= width
            view.place(NSRect(x: x, y: ((bounds.height - size.height) / 2).rounded(.down), width: width, height: size.height))
            x -= 7
        }
    }

    override func layout() {
        super.layout()
        icon.place(NSRect(x: 0, y: 1, width: 15, height: 16))
        let size = title.naturalSize
        title.place(NSRect(x: 20, y: ((bounds.height - size.height) / 2).rounded(), width: size.width, height: size.height))
        chevron.place(NSRect(x: bounds.width - 11, y: 3, width: 12, height: 12))
        layoutTrailing()
    }

    private var isHovered = false
    private var tracking: NSTrackingArea?

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        guard disclosure != nil else { return }
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        if isHovered { isHovered = false; needsDisplay = true }
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            NSColor.labelColor.scalingAlpha(0.045).setFill()
            NSBezierPath(roundedRect: bounds.insetBy(dx: -4, dy: -2), xRadius: 5, yRadius: 5).fill()
        }
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {}
    override func mouseUp(with event: NSEvent) {
        if bounds.contains(convert(event.locationInWindow, from: nil)) { onClick?() }
    }

    override func isAccessibilityExpanded() -> Bool { disclosure ?? false }
    override func accessibilityValue() -> Any? { disclosure.map { NSNumber(value: $0) } }
    override func accessibilityPerformPress() -> Bool {
        guard disclosure != nil else { return false }
        onClick?()
        return true
    }
}
