import AppKit
import Combine

/// Menu bar popover content. Its height is computed directly from its parts, so the panel can be
/// sized before it is ordered in and resized in the same event as an expand/collapse click.
final class PopoverContentView: FlippedView {
    struct Actions {
        var openDashboard: () -> Void
        var openSettings: () -> Void
        var quit: () -> Void
        var preferredHeightChanged: () -> Void
    }

    private enum Tab: Int, CaseIterable {
        case overview
        case processes

        var title: String { self == .overview ? "Overview" : "Processes" }
    }

    private static let topHeight: CGFloat = 95
    private static let footerHeight: CGFloat = 32
    private static let maxCardsHeight: CGFloat = 536
    private static let processesHeight: CGFloat = 396
    private static let emptyHeight: CGFloat = 164

    private let monitor: SystemMonitor
    private let preferences: PreferencesStore
    private let actions: Actions
    private var cancellables: Set<AnyCancellable> = []
    private var tab: Tab = .overview
    private var defaultExpanded: Set<MetricModule>
    private var reportedHeight: CGFloat = 0

    private let statusDot = StatusDotView()
    private let host = LineView()
    private let pausedPill = PillView()
    private let subtitle = LineView()
    private let pauseButton = PopoverIconButton()
    private let refreshButton = PopoverIconButton()
    private let windowButton = PopoverIconButton()
    private let customizeButton = PopoverIconButton()
    private let tabTrack = RoundedFillView(radius: 9, opacity: 0.06)
    private let tabButtons = Tab.allCases.map { PillTabButton(title: $0.title) }
    private let topDivider = FillView.divider(0.45)
    private let bottomDivider = FillView.divider(0.45)

    private let scrollView = NSScrollView()
    private let document = FlippedView()
    private let cards: CardStackView
    private let emptyLabel = LineView("No cards enabled", font: SkalaFont.system(12), color: .secondaryLabelColor, alignment: .center)
    private let emptyButton = NSButton(title: "Customize Cards", target: nil, action: nil)
    private let processes: ProcessListView

    private let activityButton = PopoverTextButton("Activity Monitor")
    private let quitButton = PopoverTextButton("Quit")

    init(monitor: SystemMonitor, preferences: PreferencesStore, actions: Actions) {
        self.monitor = monitor
        self.preferences = preferences
        self.actions = actions
        defaultExpanded = Self.defaultExpanded(preferences.config)
        cards = CardStackView(expanded: defaultExpanded, compact: true) { _ in 6 }
        processes = ProcessListView(monitor: monitor, showsScroller: false, maxDisplayCount: 10)
        super.init(frame: .zero)

        refreshButton.configure("arrow.clockwise", help: "Refresh (⌘R)")
        windowButton.configure("macwindow", help: "Open Skala Window (⌘D)")
        customizeButton.configure("slider.horizontal.3", help: "Customize Menu Bar & Cards (⌘,)")
        pausedPill.set("Paused", color: SkalaTheme.warnColor)

        let targets: [(NSButton, Selector)] = [
            (pauseButton, #selector(togglePause)), (refreshButton, #selector(refresh)),
            (windowButton, #selector(openDashboard)), (customizeButton, #selector(openSettings)),
            (emptyButton, #selector(openSettings)), (activityButton, #selector(openActivityMonitor)),
            (quitButton, #selector(quit))
        ]
        for (button, action) in targets {
            button.target = self
            button.action = action
        }
        for (index, button) in tabButtons.enumerated() {
            button.tag = index
            button.target = self
            button.action = #selector(selectTab(_:))
        }

        emptyButton.controlSize = .small
        scrollView.documentView = document
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.automaticallyAdjustsContentInsets = false
        [cards, emptyLabel, emptyButton].forEach(document.addSubview)

        [statusDot, host, pausedPill, subtitle, pauseButton, refreshButton, windowButton, customizeButton, tabTrack].forEach(addSubview)
        tabButtons.forEach(addSubview)
        [topDivider, scrollView, processes, bottomDivider, activityButton, quitButton].forEach(addSubview)

        cards.onHeightChange = { [weak self] in self?.contentHeightChanged() }
        update(state: monitor.latestState, config: preferences.config)
        show(.overview)

        monitor.popoverFeed.$state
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
                self.applyDefaultExpansion(config)
                self.update(state: self.monitor.latestState, config: config)
            }
            .store(in: &cancellables)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    // MARK: Updates

    private func update(state: LiveDataState, config: SkalaConfigData) {
        let snapshot = state.snapshot
        let calm = OverviewView.calmStatus(for: state)
        statusDot.color = calm.color
        statusDot.isActive = !state.isPaused
        host.set(snapshot.hostName, font: SkalaFont.system(13.5, .semibold), color: .labelColor)
        subtitle.set(calm.text, font: SkalaFont.system(10.5), color: .secondaryLabelColor)
        if pausedPill.isHidden == state.isPaused || pauseButton.image == nil {
            pausedPill.isHidden = !state.isPaused
            pauseButton.configure(state.isPaused ? "play.fill" : "pause.fill", help: state.isPaused ? "Resume Monitoring" : "Pause Monitoring")
            needsLayout = true
        }
        cards.update(state: state, config: config)
        emptyLabel.isHidden = !cards.isEmpty
        emptyButton.isHidden = !cards.isEmpty
        if tab == .processes { processes.update(state: state, showIcons: config.showProcessIcons) }
        contentHeightChanged()
    }

    private static func defaultExpanded(_ config: SkalaConfigData) -> Set<MetricModule> {
        Set(config.dashboardCards.filter(\.isExpandedByDefault).map(\.module))
    }

    /// Follows edits to "Expanded" in settings without disturbing cards the user toggled by hand.
    private func applyDefaultExpansion(_ config: SkalaConfigData) {
        let next = Self.defaultExpanded(config)
        guard next != defaultExpanded else { return }
        cards.expanded = cards.expanded.union(next.subtracting(defaultExpanded)).subtracting(defaultExpanded.subtracting(next))
        defaultExpanded = next
    }

    // MARK: Sizing

    private var cardsHeight: CGFloat { cards.isEmpty ? Self.emptyHeight : cards.fittingHeight + 24 }

    var preferredHeight: CGFloat {
        let content = tab == .processes ? Self.processesHeight : min(Self.maxCardsHeight, cardsHeight)
        return ceil(Self.topHeight + content + 1 + Self.footerHeight)
    }

    private func contentHeightChanged() {
        sizeDocument()
        guard preferredHeight != reportedHeight else { return }
        reportedHeight = preferredHeight
        actions.preferredHeightChanged()
    }

    private func sizeDocument() {
        let size = NSSize(width: bounds.width, height: cardsHeight)
        if document.frame.size != size { document.setFrameSize(size) }
        cards.place(NSRect(x: 12, y: 12, width: max(0, size.width - 24), height: cards.fittingHeight))
        if cards.isEmpty {
            emptyLabel.place(NSRect(x: 12, y: 56, width: max(0, size.width - 24), height: 16))
            let button = emptyButton.fittingSize
            emptyButton.place(NSRect(x: ((size.width - button.width) / 2).rounded(), y: 82, width: button.width, height: button.height))
        }
    }

    override func layout() {
        super.layout()
        let width = bounds.width
        let buttons = [customizeButton, windowButton, refreshButton, pauseButton]
        for (index, button) in buttons.enumerated() {
            button.place(NSRect(x: width - 14 - 24 - CGFloat(index) * 26, y: 16, width: 24, height: 24))
        }
        let textLimit = width - 14 - 24 * 4 - 6 - 8
        statusDot.place(NSRect(x: 14, y: 14, width: 11, height: 11))
        let pillWidth = pausedPill.isHidden ? 0 : pausedPill.naturalSize.width + 6
        let hostWidth = min(host.naturalSize.width, max(0, textLimit - 31 - pillWidth))
        host.place(NSRect(x: 31, y: 11, width: hostWidth, height: 17))
        pausedPill.place(NSRect(x: 31 + hostWidth + 6, y: 11, width: pausedPill.naturalSize.width, height: 17))
        subtitle.place(NSRect(x: 14, y: 31, width: max(0, textLimit - 14), height: 14))

        tabTrack.place(NSRect(x: 14, y: 54, width: width - 28, height: 30))
        let tabWidth = ((width - 28 - 6 - 6) / 2).rounded(.down)
        for (index, button) in tabButtons.enumerated() {
            button.place(NSRect(x: 17 + CGFloat(index) * (tabWidth + 6), y: 57, width: tabWidth, height: 24))
        }

        topDivider.place(NSRect(x: 0, y: Self.topHeight - 1, width: width, height: 1))
        let footerY = bounds.height - Self.footerHeight
        let content = NSRect(x: 0, y: Self.topHeight, width: width, height: max(0, footerY - 1 - Self.topHeight))
        scrollView.place(content)
        processes.place(content.insetBy(dx: 12, dy: 12))
        bottomDivider.place(NSRect(x: 0, y: footerY - 1, width: width, height: 1))

        let activity = activityButton.fittingSize
        activityButton.place(NSRect(x: 14, y: footerY + 8, width: activity.width, height: 16))
        let quit = quitButton.fittingSize
        quitButton.place(NSRect(x: width - 14 - quit.width, y: footerY + 8, width: quit.width, height: 16))
        sizeDocument()
    }

    // MARK: Actions

    private func show(_ next: Tab) {
        tab = next
        for button in tabButtons { button.isSelected = button.tag == next.rawValue }
        scrollView.isHidden = next != .overview
        processes.isHidden = next != .processes
        monitor.setPopoverShowingProcesses(next == .processes)
        if next == .processes {
            processes.update(state: monitor.latestState, showIcons: preferences.config.showProcessIcons)
        }
        contentHeightChanged()
    }

    @objc private func selectTab(_ sender: NSButton) { show(Tab(rawValue: sender.tag) ?? .overview) }
    @objc private func togglePause() { monitor.togglePause() }
    @objc private func refresh() { monitor.refreshManually() }
    @objc private func openDashboard() { actions.openDashboard() }
    @objc private func openSettings() { actions.openSettings() }
    @objc private func quit() { actions.quit() }
    @objc private func openActivityMonitor() {
        NSWorkspace.shared.open(URL(fileURLWithPath: "/System/Applications/Utilities/Activity Monitor.app"))
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard event.modifierFlags.intersection([.command, .option, .control, .shift]) == .command else {
            return super.performKeyEquivalent(with: event)
        }
        switch event.charactersIgnoringModifiers {
        case "1": show(.overview)
        case "2": show(.processes)
        case "r": refresh()
        case "d": openDashboard()
        case ",": openSettings()
        case "q": quit()
        default: return super.performKeyEquivalent(with: event)
        }
        return true
    }
}

private final class RoundedFillView: LeafView {
    private let radius: CGFloat
    private let opacity: CGFloat

    init(radius: CGFloat, opacity: CGFloat) {
        self.radius = radius
        self.opacity = opacity
        super.init(frame: .zero)
    }

    override var wantsUpdateLayer: Bool { true }
    override func updateLayer() {
        layer?.cornerRadius = radius
        layer?.cornerCurve = .continuous
        layer?.backgroundColor = NSColor.labelColor.scalingAlpha(opacity).cgColor
    }
}

private final class PopoverIconButton: NSButton {
    init() {
        super.init(frame: .zero)
        title = ""
        isBordered = false
        imagePosition = .imageOnly
        refusesFirstResponder = true
        contentTintColor = .secondaryLabelColor
        symbolConfiguration = .init(pointSize: 11, weight: .medium)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(_ symbol: String, help: String) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        toolTip = help
        setAccessibilityLabel(help)
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class PopoverTextButton: NSButton {
    init(_ title: String) {
        super.init(frame: .zero)
        isBordered = false
        refusesFirstResponder = true
        attributedTitle = NSAttributedString(string: title, attributes: [
            .font: SkalaFont.system(10.5), .foregroundColor: NSColor.secondaryLabelColor
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class PillTabButton: NSButton {
    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            setAccessibilityValue(NSNumber(value: isSelected))
            needsDisplay = true
        }
    }

    init(title: String) {
        super.init(frame: .zero)
        self.title = title
        isBordered = false
        refusesFirstResponder = true
        setAccessibilityRole(.radioButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        if isSelected {
            SkalaTheme.cardSurface.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
            SkalaTheme.cardBorder.setStroke()
            let stroke = NSBezierPath(roundedRect: bounds.insetBy(dx: 0.3, dy: 0.3), xRadius: 6, yRadius: 6)
            stroke.lineWidth = 0.6
            stroke.stroke()
        }
        LineView.attributedString([TextRun(
            text: title,
            font: SkalaFont.system(11.5, isSelected ? .semibold : .medium),
            color: isSelected ? .labelColor : .secondaryLabelColor
        )], alignment: .center).drawLine(in: bounds)
    }
}
