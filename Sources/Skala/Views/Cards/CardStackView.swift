import AppKit

/// Vertical stack of metric cards. Reports its exact height so hosts can size without Auto Layout.
final class CardStackView: FlippedView {
    var expanded: Set<MetricModule> {
        didSet { cards.forEach { $0.view.isExpanded = expanded.contains($0.module) } }
    }

    /// Called when the height changes for any reason (expand/collapse, card set, density).
    var onHeightChange: (() -> Void)?

    private let spacing: (SkalaTheme) -> CGFloat
    private let compact: Bool
    private var cards: [(module: MetricModule, view: MetricCardView)] = []
    private var currentSpacing: CGFloat = 9
    private(set) var fittingHeight: CGFloat = 0

    init(expanded: Set<MetricModule> = [], compact: Bool = false, spacing: @escaping (SkalaTheme) -> CGFloat) {
        self.expanded = expanded
        self.compact = compact
        self.spacing = spacing
        super.init(frame: .zero)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var isEmpty: Bool { cards.isEmpty }

    func update(state: LiveDataState, config: SkalaConfigData) {
        let context = CardContext(
            state: state,
            theme: SkalaTheme(config: config),
            temperatureUnit: config.temperatureUnit,
            compact: compact
        )
        let modules = config.dashboardCards
            .filter { $0.isEnabled && ($0.module != .battery || state.snapshot.battery.isPresent) }
            .map(\.module)
        if modules != cards.map(\.module) { rebuild(modules) }
        currentSpacing = spacing(context.theme)
        cards.forEach { $0.view.update(context) }
        refreshHeight()
    }

    private func rebuild(_ modules: [MetricModule]) {
        let existing = Dictionary(uniqueKeysWithValues: cards.map { ($0.module, $0.view) })
        for card in cards where !modules.contains(card.module) { card.view.removeFromSuperview() }
        cards = modules.map { module in
            if let view = existing[module] { return (module, view) }
            let view = MetricCardView.make(for: module)
            view.isExpanded = expanded.contains(module)
            view.onToggle = { [weak self] in self?.toggle(module) }
            addSubview(view)
            return (module, view)
        }
        needsLayout = true
    }

    private func toggle(_ module: MetricModule) {
        expanded.formSymmetricDifference([module])
        refreshHeight()
    }

    private func refreshHeight() {
        let gaps = currentSpacing * CGFloat(max(0, cards.count - 1))
        let height = cards.reduce(gaps) { $0 + $1.view.fittingHeight }
        // Card heights can shift against each other while the total stays equal.
        if zip(cards, cardFrames()).contains(where: { $0.view.frame != $1 }) { needsLayout = true }
        guard height != fittingHeight else { return }
        fittingHeight = height
        onHeightChange?()
    }

    private func cardFrames() -> [NSRect] {
        var y: CGFloat = 0
        return cards.map { card in
            let height = card.view.fittingHeight
            defer { y += height + currentSpacing }
            return NSRect(x: 0, y: y, width: bounds.width, height: height)
        }
    }

    override func layout() {
        super.layout()
        for (card, rect) in zip(cards, cardFrames()) { card.view.place(rect) }
    }
}
