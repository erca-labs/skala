import AppKit
import Combine
import SwiftUI

enum AppSection: String, CaseIterable {
    case overview
    case diagnostics
    case menuBar
    case cards
    case appearance
    case general

    var title: String {
        switch self {
        case .overview: "Overview"
        case .diagnostics: "Diagnostics"
        case .menuBar: "Menu Bar"
        case .cards: "Cards"
        case .appearance: "Appearance"
        case .general: "General & Config"
        }
    }

    var symbolName: String {
        switch self {
        case .overview: "waveform.path.ecg"
        case .diagnostics: "doc.text.magnifyingglass"
        case .menuBar: "menubar.rectangle"
        case .cards: "rectangle.grid.2x2"
        case .appearance: "paintpalette"
        case .general: "gearshape"
        }
    }
}

/// AppKit shell of the unified window: sidebar, header, and one content tab at a time.
/// The live Overview is pure AppKit; the static settings forms are SwiftUI, hosted on first visit
/// and released together with the window.
final class MainWindowView: FlippedView {
    private static let sidebarWidth: CGFloat = 192
    private static let headerHeight: CGFloat = 46

    private(set) var section: AppSection
    private let monitor: SystemMonitor
    private let preferences: PreferencesStore
    private let onSectionChange: () -> Void
    private var tabs: [AppSection: NSView] = [:]
    private var cancellables: Set<AnyCancellable> = []

    private let rows: [SidebarRow]
    private let sidebarBackground = FillView { TaktTheme.sidebarSurface }
    private let headerBackground = FillView { TaktTheme.cardSurface }
    private let monitorLabel = MainWindowView.groupLabel("Monitor")
    private let customizeLabel = MainWindowView.groupLabel("Customize")
    private let brandIcon = SymbolView("waveform.path.ecg", size: 11, color: .secondaryLabelColor)
    private let brand = LineView("Takt", font: TaktFont.rounded(11.5), color: .secondaryLabelColor)
    private let sidebarDivider = FillView.divider(0.55)
    private let headerDivider = FillView.divider(0.45)
    private let title = LineView()
    private let pauseButton = HeaderIconButton()
    private let refreshButton = HeaderIconButton()

    init(section: AppSection, monitor: SystemMonitor, preferences: PreferencesStore, onSectionChange: @escaping () -> Void) {
        self.section = section
        self.monitor = monitor
        self.preferences = preferences
        self.onSectionChange = onSectionChange
        rows = AppSection.allCases.map(SidebarRow.init)
        super.init(frame: .zero)

        let initialAccent = TaktTheme(config: preferences.config).primaryAccent
        for row in rows {
            row.accentColor = initialAccent
            row.target = self
            row.action = #selector(selectRow(_:))
        }
        pauseButton.target = self
        pauseButton.action = #selector(togglePause)
        refreshButton.configure("arrow.clockwise", help: "Refresh Now (⌘R)")
        refreshButton.keyEquivalent = "r"
        refreshButton.keyEquivalentModifierMask = .command
        refreshButton.target = self
        refreshButton.action = #selector(refresh)

        [sidebarBackground, headerBackground, monitorLabel, customizeLabel, brandIcon, brand, sidebarDivider, headerDivider, title, pauseButton, refreshButton].forEach(addSubview)
        rows.forEach(addSubview)

        monitor.$isPaused.sink { [weak self] paused in
            let help = paused ? "Resume Monitoring" : "Pause Monitoring"
            self?.pauseButton.configure(paused ? "play.fill" : "pause.fill", help: help)
        }.store(in: &cancellables)

        preferences.$config
            .map(\.accent)
            .removeDuplicates()
            .sink { [weak self] accent in
                let color = TaktTheme(accent: accent, density: .comfortable).primaryAccent
                self?.rows.forEach { $0.accentColor = color }
            }
            .store(in: &cancellables)

        show(section)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func show(_ next: AppSection) {
        section = next
        for row in rows { row.isSelected = row.section == next }
        title.set(next.title, font: TaktFont.system(14, .semibold), color: .labelColor)

        let tab = tabs[next] ?? makeTab(next)
        if tab.superview == nil {
            tabs[next] = tab
            addSubview(tab)
        }
        for (key, view) in tabs { view.isHidden = key != next }
        tab.place(contentFrame)
        onSectionChange()
    }

    private func makeTab(_ section: AppSection) -> NSView {
        switch section {
        case .overview: OverviewView(monitor: monitor, preferences: preferences)
        case .diagnostics: Self.host(DiagnosticsView(feed: monitor.dashboardFeed, monitor: monitor, preferences: preferences))
        case .menuBar: Self.host(MenuBarSettingsView(preferences: preferences, monitor: monitor))
        case .cards: Self.host(DashboardSettingsView(preferences: preferences))
        case .appearance: Self.host(AppearanceSettingsView(preferences: preferences))
        case .general: Self.host(GeneralSettingsView(preferences: preferences))
        }
    }

    private static func host(_ view: some View) -> NSView {
        let hosting = NSHostingView(rootView: view)
        hosting.sizingOptions = []
        return hosting
    }

    private static func groupLabel(_ text: String) -> LineView {
        LineView(text, font: TaktFont.system(11, .medium), color: .tertiaryLabelColor)
    }

    private var contentFrame: NSRect {
        let x = Self.sidebarWidth + 1
        let y = Self.headerHeight + 1
        return NSRect(x: x, y: y, width: max(0, bounds.width - x), height: max(0, bounds.height - y))
    }

    override func layout() {
        super.layout()
        let rowWidth = Self.sidebarWidth - 20
        sidebarBackground.place(NSRect(x: 0, y: 0, width: Self.sidebarWidth, height: bounds.height))
        monitorLabel.place(NSRect(x: 20, y: 14, width: 150, height: 15))
        customizeLabel.place(NSRect(x: 20, y: 104, width: 150, height: 15))
        for (index, row) in rows.enumerated() {
            let y = index < 2 ? 33 + CGFloat(index) * 30 : 123 + CGFloat(index - 2) * 30
            row.place(NSRect(x: 10, y: y, width: rowWidth, height: 27))
        }
        let footerY = bounds.height - 29
        brandIcon.place(NSRect(x: 19, y: footerY, width: 16, height: 16))
        brand.place(NSRect(x: 39, y: footerY, width: 60, height: 16))
        sidebarDivider.place(NSRect(x: Self.sidebarWidth, y: 0, width: 1, height: bounds.height))

        let left = Self.sidebarWidth + 1
        headerBackground.place(NSRect(x: left, y: 0, width: max(0, bounds.width - left), height: Self.headerHeight))
        title.place(NSRect(x: left + 20, y: 14, width: 300, height: 18))
        refreshButton.place(NSRect(x: bounds.width - 18 - 28, y: 10, width: 28, height: 26))
        pauseButton.place(NSRect(x: bounds.width - 18 - 28 - 4 - 28, y: 10, width: 28, height: 26))
        headerDivider.place(NSRect(x: left, y: Self.headerHeight, width: max(0, bounds.width - left), height: 1))
        for (key, view) in tabs where key == section { view.place(contentFrame) }
    }

    @objc private func selectRow(_ sender: NSButton) {
        guard let row = sender as? SidebarRow else { return }
        show(row.section)
    }

    @objc private func togglePause() { monitor.togglePause() }
    @objc private func refresh() { monitor.refreshManually() }
}

private final class HeaderIconButton: NSButton {
    private var isHovered = false
    private var tracking: NSTrackingArea?

    init() {
        super.init(frame: .zero)
        title = ""
        isBordered = false
        imagePosition = .imageOnly
        refusesFirstResponder = true
        contentTintColor = .secondaryLabelColor
        symbolConfiguration = .init(pointSize: 12, weight: .medium)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func configure(_ symbol: String, help: String) {
        image = NSImage(systemSymbolName: symbol, accessibilityDescription: help)
        toolTip = help
        setAccessibilityLabel(help)
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered || isHighlighted {
            NSColor.labelColor.scalingAlpha(isHighlighted ? 0.12 : 0.06).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        super.draw(dirtyRect)
    }
}

private final class SidebarRow: NSButton {
    let section: AppSection
    private var isHovered = false
    private var tracking: NSTrackingArea?

    var accentColor: NSColor = .controlAccentColor {
        didSet { if isSelected { needsDisplay = true } }
    }

    var isSelected = false {
        didSet {
            guard isSelected != oldValue else { return }
            setAccessibilityValue(NSNumber(value: isSelected))
            needsDisplay = true
        }
    }

    init(_ section: AppSection) {
        self.section = section
        super.init(frame: .zero)
        title = section.title
        isBordered = false
        setAccessibilityRole(.radioButton)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true; needsDisplay = true }
    override func mouseExited(with event: NSEvent) { isHovered = false; needsDisplay = true }

    override func draw(_ dirtyRect: NSRect) {
        let isFocused = window?.isKeyWindow ?? true
        if isSelected {
            let fill = isFocused ? accentColor.scalingAlpha(0.14) : NSColor.labelColor.scalingAlpha(0.07)
            fill.setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        } else if isHovered {
            NSColor.labelColor.scalingAlpha(0.05).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 7, yRadius: 7).fill()
        }

        let iconColor = isSelected ? (isFocused ? accentColor : .labelColor) : .secondaryLabelColor
        let textColor = isSelected ? NSColor.labelColor : TaktTheme.primaryText

        NSImage.drawTaktSymbol(
            section.symbolName, size: 12.5, weight: isSelected ? .semibold : .medium, color: iconColor,
            centeredAt: NSPoint(x: 19, y: bounds.midY)
        )
        LineView.attributedString([TextRun(
            text: title,
            font: TaktFont.system(12.5, isSelected ? .semibold : .medium),
            color: textColor
        )]).drawLine(in: NSRect(x: 36, y: 0, width: bounds.width - 46, height: bounds.height))
    }
}
