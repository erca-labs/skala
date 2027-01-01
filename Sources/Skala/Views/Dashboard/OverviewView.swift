import AppKit
import Combine

/// Calm Overview tab: quiet collapsed metric rows on the left, clean top processes on the right.
/// Full charts and technical breakdowns stay one click away inside each card.
final class OverviewView: FlippedView {
    private static let sidePanelWidth: CGFloat = 280

    private let preferences: PreferencesStore
    private let feed: LiveFeed
    private var cancellables: Set<AnyCancellable> = []

    private let canvasBackground = FillView { SkalaTheme.canvasSurface }
    private let scrollView = NSScrollView()
    private let document: OverviewDocumentView
    private let divider = FillView.divider(0.5)
    private let sideBackground = FillView { SkalaTheme.cardSurface }
    private let sideTitle = LineView("Top Apps", font: SkalaFont.system(13, .semibold), color: .labelColor)
    private let liveDot = StatusDotView()
    private let processes: ProcessListView

    init(monitor: SystemMonitor, preferences: PreferencesStore) {
        self.preferences = preferences
        feed = monitor.dashboardFeed
        document = OverviewDocumentView(
            defaultExpanded: Set(preferences.config.dashboardCards.filter(\.isExpandedByDefault).map(\.module))
        )
        processes = ProcessListView(monitor: monitor, showsScroller: true, maxDisplayCount: 8)
        super.init(frame: .zero)

        scrollView.documentView = document
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        document.cards.onHeightChange = { [weak self] in self?.sizeDocument() }

        [canvasBackground, scrollView, sideBackground, divider, sideTitle, liveDot, processes].forEach(addSubview)
        update(state: monitor.latestState, config: preferences.config)

        feed.$state
            .dropFirst()
            .sink { [weak self] state in
                guard let self else { return }
                self.update(state: state, config: self.preferences.config)
            }
            .store(in: &cancellables)
        preferences.$config
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] config in
                guard let self else { return }
                self.update(state: self.feed.state, config: config)
            }
            .store(in: &cancellables)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    private func update(state: LiveDataState, config: SkalaConfigData) {
        document.update(state: state, config: config)
        liveDot.color = SkalaTheme(config: config).primaryAccent
        liveDot.isActive = !state.isPaused
        processes.update(state: state, showIcons: config.showProcessIcons)
    }

    private func sizeDocument() {
        document.setFrameSize(NSSize(width: scrollView.contentSize.width, height: document.fittingHeight))
        document.needsLayout = true
    }

    static func calmStatus(for state: LiveDataState) -> (text: String, color: NSColor) {
        OverviewDocumentView.calmStatus(for: state)
    }

    override func layout() {
        super.layout()
        let sideX = max(0, bounds.width - Self.sidePanelWidth)
        canvasBackground.place(NSRect(x: 0, y: 0, width: sideX - 1, height: bounds.height))
        scrollView.place(NSRect(x: 0, y: 0, width: sideX - 1, height: bounds.height))
        divider.place(NSRect(x: sideX - 1, y: 0, width: 1, height: bounds.height))
        sideBackground.place(NSRect(x: sideX, y: 0, width: Self.sidePanelWidth, height: bounds.height))
        sideTitle.place(NSRect(x: sideX + 18, y: 20, width: 200, height: 17))
        liveDot.place(NSRect(x: bounds.width - 18 - 11, y: 23, width: 11, height: 11))
        processes.place(NSRect(x: sideX + 18, y: 48, width: Self.sidePanelWidth - 36, height: max(0, bounds.height - 60)))
        sizeDocument()
    }
}

private final class OverviewDocumentView: FlippedView {
    private static let padding: CGFloat = 22
    private static let heroHeight: CGFloat = 44

    let cards: CardStackView
    private let host = LineView()
    private let subtitle = LineView()
    private let statusDot = StatusDotView()

    init(defaultExpanded: Set<MetricModule>) {
        self.cards = CardStackView(expanded: defaultExpanded, compact: true) { $0.cardSpacing }
        super.init(frame: .zero)
        [statusDot, host, subtitle, cards].forEach(addSubview)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    var fittingHeight: CGFloat { Self.padding * 2 + Self.heroHeight + 14 + cards.fittingHeight }

    static func calmStatus(for state: LiveDataState) -> (text: String, color: NSColor) {
        if state.isPaused { return ("Paused", SkalaTheme.warnColor) }
        let snap = state.snapshot
        if snap.thermal.level == .critical || snap.memory.pressure == .critical {
            return ("Under heavy load", SkalaTheme.criticalColor)
        }
        if snap.thermal.level == .serious || snap.cpu.totalUsage >= 85 {
            return ("Working hard", SkalaTheme.seriousColor)
        }
        if snap.thermal.level == .fair || snap.memory.pressure == .warning {
            return ("Running warm", SkalaTheme.warnColor)
        }
        return ("Running smoothly", SkalaTheme.okColor)
    }

    func update(state: LiveDataState, config: SkalaConfigData) {
        let calm = Self.calmStatus(for: state)
        statusDot.isActive = !state.isPaused
        statusDot.color = calm.color
        host.set(state.snapshot.hostName, font: SkalaFont.rounded(20), color: .labelColor)
        subtitle.set(calm.text, font: SkalaFont.system(12.5, .regular), color: .secondaryLabelColor)
        layoutHero()
        cards.update(state: state, config: config)
    }

    private func layoutHero() {
        guard bounds.width > 0 else { return }
        let left = Self.padding
        let available = max(0, bounds.width - Self.padding * 2)
        host.place(NSRect(x: left, y: Self.padding, width: available, height: 24))
        statusDot.place(NSRect(x: left, y: Self.padding + 29, width: 11, height: 11))
        subtitle.place(NSRect(x: left + 16, y: Self.padding + 26, width: max(0, available - 16), height: 16))
    }

    override func layout() {
        super.layout()
        layoutHero()
        cards.place(NSRect(
            x: Self.padding, y: Self.padding + Self.heroHeight + 14,
            width: max(0, bounds.width - Self.padding * 2), height: cards.fittingHeight
        ))
    }
}
