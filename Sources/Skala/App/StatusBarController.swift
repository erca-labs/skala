import AppKit
import Combine

/// Borderless floating panel that opens instantly beneath the menu bar icon (<5ms),
/// avoiding `NSPopover`'s synchronous Auto Layout + Liquid Glass activation stall on macOS 26.
private final class MenuBarPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

/// High-contrast popover surface that prevents dark windows behind the panel from turning Light Mode muddy grey.
private final class PanelBackgroundView: NSVisualEffectView {
    private let tintLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.addSublayer(tintLayer)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        tintLayer.frame = bounds
        CATransaction.commit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateBorderColor()
    }

    func updateBorderColor() {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            tintLayer.backgroundColor = SkalaTheme.panelSurface.cgColor
            layer?.borderColor = SkalaTheme.panelBorder.cgColor
        }
    }
}

@MainActor
final class StatusBarController: NSObject, NSWindowDelegate {
    private let statusItem: NSStatusItem
    private let panel: MenuBarPanel
    private let backgroundView: PanelBackgroundView
    private var content: PopoverContentView!
    private let monitor: SystemMonitor
    private let preferences: PreferencesStore
    private let windows: WindowControllers
    private var cancellables: Set<AnyCancellable> = []
    private var appearanceObservation: NSKeyValueObservation?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var isPanelOpen = false
    private var lastOpenTimestamp: TimeInterval = 0
    private var renderedMenuBar: MenuBarDisplayList?

    init(
        monitor: SystemMonitor,
        preferences: PreferencesStore,
        windows: WindowControllers
    ) {
        self.monitor = monitor
        self.preferences = preferences
        self.windows = windows
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.panel = MenuBarPanel(
            contentRect: NSRect(x: 0, y: 0, width: 360, height: 420),
            styleMask: [.nonactivatingPanel, .borderless],
            backing: .buffered,
            defer: false
        )
        self.backgroundView = PanelBackgroundView()

        super.init()

        content = PopoverContentView(monitor: monitor, preferences: preferences, actions: .init(
            openDashboard: { [weak self] in
                self?.closePanel()
                self?.windows.showDashboard()
            },
            openSettings: { [weak self] in
                self?.closePanel()
                self?.windows.showSettings()
            },
            quit: { NSApp.terminate(nil) },
            preferredHeightChanged: { [weak self] in
                guard let self, self.isPanelOpen else { return }
                self.resizePanelIfNeeded()
            }
        ))

        configurePanel()
        configureStatusButton()
        bindUpdates()
        renderMenuBar()
    }

    private func configurePanel() {
        panel.level = .statusBar
        panel.depthLimit = .twentyfourBitRGB
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.animationBehavior = .none
        panel.appearance = preferences.config.appearance.nsAppearance
        panel.delegate = self
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]

        backgroundView.material = .popover
        backgroundView.blendingMode = .behindWindow
        backgroundView.state = .active
        backgroundView.wantsLayer = true
        backgroundView.layer?.cornerRadius = 13
        backgroundView.layer?.cornerCurve = .continuous
        backgroundView.layer?.masksToBounds = true
        backgroundView.layer?.borderWidth = 0.75
        backgroundView.updateBorderColor()

        // Content sits beside the effect view, not inside it: descendants inherit a vibrant appearance
        // whose label colors are only legible with (costly) vibrancy blending.
        let container = NSView(frame: panel.contentRect(forFrameRect: panel.frame))
        container.wantsLayer = true
        container.layer?.cornerRadius = 13
        container.layer?.cornerCurve = .continuous
        container.layer?.masksToBounds = true
        for view in [backgroundView, content!] as [NSView] {
            view.autoresizingMask = [.width, .height]
            view.frame = container.bounds
            container.addSubview(view)
        }
        panel.contentView = container
    }

    private func configureStatusButton() {
        guard let button = statusItem.button else { return }
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(handleStatusButtonClick(_:))
        button.sendAction(on: [.leftMouseDown, .rightMouseDown])
        button.setAccessibilityLabel("Skala System Monitor")

        appearanceObservation = button.observe(\.effectiveAppearance, options: [.new]) { [weak self] _, _ in
            Task { @MainActor in
                self?.renderMenuBar()
            }
        }
    }

    private func bindUpdates() {
        monitor.onSnapshotUpdate = { [weak self] _, _ in
            self?.renderMenuBar()
        }

        preferences.$config
            .receive(on: DispatchQueue.main)
            .sink { [weak self] config in
                guard let self else { return }
                self.monitor.updateConfig(config)
                self.panel.appearance = config.appearance.nsAppearance
                self.backgroundView.updateBorderColor()
                self.renderMenuBar()
                if self.isPanelOpen {
                    self.resizePanelIfNeeded()
                }
            }
            .store(in: &cancellables)
    }

    private func renderMenuBar() {
        guard let button = statusItem.button else { return }
        let isDark = button.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let list = MenuBarImageRenderer.displayList(
            snapshot: monitor.latestState.snapshot,
            history: monitor.latestState.history,
            config: preferences.config,
            isDarkMenuBar: isDark
        )
        guard list != renderedMenuBar else { return }
        renderedMenuBar = list
        button.image = MenuBarImageRenderer.image(for: list)
        let targetLength = list.size.width
        if abs(statusItem.length - targetLength) >= 0.5 {
            statusItem.length = targetLength
        }
    }

    @objc private func handleStatusButtonClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        if event?.type == .rightMouseDown || event?.modifierFlags.contains(.control) == true {
            closePanel()
            showContextMenu(anchor: sender)
            return
        }
        togglePanel(anchor: sender)
    }

    private func togglePanel(anchor: NSStatusBarButton) {
        if isPanelOpen {
            closePanel()
        } else {
            openPanel(anchor: anchor)
        }
    }

    private func openPanel(anchor: NSStatusBarButton) {
        lastOpenTimestamp = ProcessInfo.processInfo.systemUptime
        isPanelOpen = true

        panel.appearance = preferences.config.appearance.nsAppearance
        backgroundView.updateBorderColor()
        monitor.setPopoverOpen(true)
        positionPanel(below: anchor)
        panel.orderFrontRegardless()
        panel.makeKey()
        installEventMonitors()
    }

    private func closePanel() {
        guard isPanelOpen else { return }
        isPanelOpen = false
        if let sheet = panel.attachedSheet { panel.endSheet(sheet, returnCode: .cancel) }
        panel.orderOut(nil)
        removeEventMonitors()
        monitor.setPopoverOpen(false)
    }

    private func positionPanel(below anchor: NSStatusBarButton) {
        let targetSize = computedPanelSize()
        guard let buttonWindow = anchor.window else {
            panel.setContentSize(targetSize)
            return
        }

        let buttonRectInScreen = buttonWindow.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main
        let visibleFrame = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var x = buttonRectInScreen.midX - (targetSize.width / 2)
        let maxX = visibleFrame.maxX - targetSize.width - 8
        let minX = visibleFrame.minX + 8
        x = max(minX, min(maxX, x))

        let y = buttonRectInScreen.minY - targetSize.height - 5
        panel.setFrame(NSRect(x: round(x), y: round(y), width: targetSize.width, height: targetSize.height), display: true)
    }

    private func resizePanelIfNeeded() {
        guard let anchor = statusItem.button else { return }
        let targetSize = computedPanelSize()
        let current = panel.frame.size
        if abs(current.width - targetSize.width) > 1 || abs(current.height - targetSize.height) > 1 {
            positionPanel(below: anchor)
        }
    }

    private func computedPanelSize() -> NSSize {
        let desiredWidth = CGFloat(max(SkalaConstants.minPopoverWidth, min(SkalaConstants.maxPopoverWidth, preferences.config.popoverWidth)))
        let maxHeight = (statusItem.button?.window?.screen?.visibleFrame.height ?? 800) - 24
        let height = min(maxHeight, max(220, content.preferredHeight))
        return NSSize(width: desiredWidth, height: height)
    }

    func windowDidResignKey(_ notification: Notification) {
        // Keep panel alive if a confirmation alert sheet is attached.
        guard panel.attachedSheet == nil,
              ProcessInfo.processInfo.systemUptime - lastOpenTimestamp >= 0.15 else { return }
        closePanel()
    }

    private func installEventMonitors() {
        removeEventMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isPanelOpen, self.panel.attachedSheet == nil else { return }
                if ProcessInfo.processInfo.systemUptime - self.lastOpenTimestamp < 0.12 { return }
                self.closePanel()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.isPanelOpen == true {
                self?.closePanel()
                return nil
            }
            return event
        }
    }

    private func removeEventMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }

    private func showContextMenu(anchor: NSStatusBarButton) {
        let menu = NSMenu()

        let dashboardItem = NSMenuItem(title: "Open Skala", action: #selector(openDashboardAction), keyEquivalent: "d")
        dashboardItem.target = self
        menu.addItem(dashboardItem)

        let diagItem = NSMenuItem(title: "Diagnostic Prompt…", action: #selector(openDiagnosticsAction), keyEquivalent: "")
        diagItem.target = self
        menu.addItem(diagItem)

        let copyDiagItem = NSMenuItem(title: "Copy Diagnostic Prompt", action: #selector(copyDiagnosticPromptAction), keyEquivalent: "")
        copyDiagItem.target = self
        menu.addItem(copyDiagItem)

        let pauseItem = NSMenuItem(
            title: monitor.isPaused ? "Resume Monitoring" : "Pause Monitoring",
            action: #selector(togglePauseAction),
            keyEquivalent: ""
        )
        pauseItem.target = self
        menu.addItem(pauseItem)

        menu.addItem(.separator())

        let presetsMenu = NSMenu(title: "Menu Bar Presets")
        for preset in SkalaPreset.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(applyPresetAction(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = preset.rawValue
            presetsMenu.addItem(item)
        }
        let presetsParent = NSMenuItem(title: "Presets", action: nil, keyEquivalent: "")
        presetsParent.submenu = presetsMenu
        menu.addItem(presetsParent)

        menu.addItem(.separator())

        let settingsItem = NSMenuItem(title: "Customize…", action: #selector(openSettingsAction), keyEquivalent: ",")
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "Quit Skala", action: #selector(quitAction), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        menu.popUp(
            positioning: nil,
            at: NSPoint(x: 0, y: anchor.bounds.height + 4),
            in: anchor
        )
    }

    @objc private func openDashboardAction() {
        windows.showDashboard()
    }

    @objc private func openDiagnosticsAction() {
        windows.show(section: .diagnostics)
    }

    @objc private func copyDiagnosticPromptAction() {
        monitor.copyDiagnosticPrompt(temperatureUnit: preferences.config.temperatureUnit)
    }

    @objc private func openSettingsAction() {
        windows.showSettings()
    }

    @objc private func togglePauseAction() {
        monitor.togglePause()
    }

    @objc private func applyPresetAction(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = SkalaPreset(rawValue: raw) else { return }
        preferences.apply(preset: preset)
    }

    @objc private func quitAction() {
        NSApp.terminate(nil)
    }
}
