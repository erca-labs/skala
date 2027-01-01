import AppKit

enum ProcessSortMode: Int, CaseIterable {
    case cpu
    case memory

    var title: String { self == .cpu ? "CPU" : "Memory" }
}

/// Top-process list backed by a view-based `NSTableView`. Ticks reconfigure the visible, reused
/// cells in place; the table only reloads when the number of rows changes.
final class ProcessListView: FlippedView, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
    private static let cellID = NSUserInterfaceItemIdentifier("process")
    private static let controlHeight: CGFloat = 24

    private let monitor: SystemMonitor
    private let maxDisplayCount: Int
    private let sortControl = NSSegmentedControl(
        labels: ProcessSortMode.allCases.map(\.title), trackingMode: .selectOne, target: nil, action: nil
    )
    private let scrollView = NSScrollView()
    private let table = NSTableView()
    private let spinner = NSProgressIndicator()
    private let placeholder = LineView("Loading…", font: SkalaFont.system(11.5, .regular), color: .secondaryLabelColor, alignment: .center)

    private var sortMode: ProcessSortMode = .cpu
    private var state = LiveDataState()
    private var rows: [ProcessSample] = []
    private var showIcons = true

    init(monitor: SystemMonitor, showsScroller: Bool, maxDisplayCount: Int = 10) {
        self.monitor = monitor
        self.maxDisplayCount = maxDisplayCount
        super.init(frame: .zero)

        sortControl.selectedSegment = 0
        sortControl.target = self
        sortControl.action = #selector(changeSort)
        sortControl.segmentDistribution = .fillEqually
        sortControl.refusesFirstResponder = true
        sortControl.setAccessibilityLabel("Sort processes by")

        let column = NSTableColumn(identifier: Self.cellID)
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.headerView = nil
        table.style = .plain
        table.rowHeight = 34
        table.intercellSpacing = NSSize(width: 0, height: 3)
        table.backgroundColor = .clear
        table.selectionHighlightStyle = .none
        table.refusesFirstResponder = true
        table.allowsTypeSelect = false
        table.dataSource = self
        table.delegate = self
        table.setAccessibilityLabel("Top processes")
        let menu = NSMenu()
        menu.delegate = self
        table.menu = menu

        scrollView.documentView = table
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = showsScroller
        scrollView.autohidesScrollers = true
        scrollView.contentInsets = NSEdgeInsets()
        scrollView.automaticallyAdjustsContentInsets = false

        spinner.style = .spinning
        spinner.controlSize = .small
        spinner.isDisplayedWhenStopped = false

        [sortControl, scrollView, spinner, placeholder].forEach(addSubview)
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not supported") }

    func update(state: LiveDataState, showIcons: Bool) {
        self.state = state
        let iconsChanged = showIcons != self.showIcons
        self.showIcons = showIcons
        refresh(force: iconsChanged)
    }

    private func refresh(force: Bool = false) {
        let all = sortMode == .cpu ? state.topCPUProcesses : state.topMemoryProcesses
        let next = Array(all.prefix(maxDisplayCount))
        let isSampling = next.isEmpty
            || (sortMode == .cpu && state.isSamplingProcesses && next.allSatisfy { $0.cpuPercent == 0 })

        if scrollView.isHidden != isSampling || placeholder.isHidden == isSampling {
            scrollView.isHidden = isSampling
            placeholder.isHidden = !isSampling
        }
        // A hidden surface must not keep an animation timer alive.
        if isSampling && window?.isVisible == true { spinner.startAnimation(nil) } else { spinner.stopAnimation(nil) }

        guard force || next != rows else { return }
        let countChanged = next.count != rows.count
        rows = next
        if countChanged {
            table.reloadData()
        } else {
            table.enumerateAvailableRowViews { rowView, row in
                guard let cell = rowView.view(atColumn: 0) as? ProcessCellView, self.rows.indices.contains(row) else { return }
                self.configure(cell, row: row)
            }
        }
    }

    private func configure(_ cell: ProcessCellView, row: Int) {
        let process = rows[row]
        let cpuVal = process.normalizedCPUPercent
        let value: String
        if sortMode == .cpu {
            if cpuVal >= 0.5 {
                value = "\(Int(cpuVal.rounded()))%"
            } else if cpuVal >= 0.15 {
                value = "<1%"
            } else {
                value = "0%"
            }
        } else {
            value = Formatters.bytes(process.memoryBytes, decimals: 0)
        }

        let perCore = String(format: "%.1f%% of one core", process.cpuPercent)
        if process.processCount > 1 {
            cell.toolTip = "\(process.name) · \(process.processCount) processes · \(perCore) · PID \(process.pid)"
        } else {
            cell.toolTip = "\(perCore) · PID \(process.pid)"
        }
        cell.content = .init(
            name: process.name,
            value: value,
            isHot: sortMode == .cpu && cpuVal >= 35,
            icon: showIcons ? monitor.icon(for: process) : nil
        )
    }

    @objc private func changeSort() {
        sortMode = ProcessSortMode(rawValue: sortControl.selectedSegment) ?? .cpu
        refresh(force: true)
        table.scrollRowToVisible(0)
    }

    override func layout() {
        super.layout()
        let controlSize = sortControl.fittingSize
        sortControl.place(NSRect(x: 0, y: 0, width: bounds.width, height: controlSize.height))
        let top = max(Self.controlHeight, controlSize.height) + 10
        scrollView.place(NSRect(x: 0, y: top, width: bounds.width, height: max(0, bounds.height - top)))
        if let column = table.tableColumns.first, column.width != bounds.width { column.width = bounds.width }
        spinner.place(NSRect(x: (bounds.width - 16) / 2, y: top + 60, width: 16, height: 16))
        placeholder.place(NSRect(x: 0, y: top + 82, width: bounds.width, height: 15))
    }

    // MARK: Table

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: Self.cellID, owner: nil) as? ProcessCellView ?? {
            let cell = ProcessCellView()
            cell.identifier = Self.cellID
            return cell
        }()
        configure(cell, row: row)
        return cell
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    // MARK: Context menu

    /// Items capture the clicked process, since rows may re-sort while the menu is open.
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        guard rows.indices.contains(table.clickedRow) else { return }
        let process = rows[table.clickedRow]
        for (title, action) in [("Reveal in Finder", #selector(reveal(_:))), ("Quit Process…", #selector(confirmQuit(_:)))] {
            if !menu.items.isEmpty { menu.addItem(.separator()) }
            let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
            item.target = self
            item.representedObject = process
            menu.addItem(item)
        }
    }

    @objc private func reveal(_ sender: NSMenuItem) {
        guard let process = sender.representedObject as? ProcessSample else { return }
        let targetPath = process.appBundlePath ?? process.executablePath
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: targetPath)])
    }

    @objc private func confirmQuit(_ sender: NSMenuItem) {
        guard let process = sender.representedObject as? ProcessSample, let window else { return }
        let alert = NSAlert()
        if process.processCount > 1 {
            alert.messageText = "Quit \(process.name)?"
            alert.informativeText = "Quits the main app and its \(process.processCount - 1) helper processes (PID \(process.pid))."
        } else {
            alert.messageText = "Quit \(process.name)?"
            alert.informativeText = "PID \(process.pid) — \(process.executablePath)"
        }
        alert.addButton(withTitle: "Quit")
        alert.addButton(withTitle: "Force Quit").hasDestructiveAction = true
        alert.addButton(withTitle: "Cancel")
        alert.beginSheetModal(for: window) { [weak self] response in
            switch response {
            case .alertFirstButtonReturn: self?.quit(process, force: false)
            case .alertSecondButtonReturn: self?.quit(process, force: true)
            default: break
            }
        }
    }

    private func quit(_ process: ProcessSample, force: Bool) {
        // Recheck start time before signaling via either NSRunningApplication or kill.
        guard let start = ProcessCollector.processStartTime(pid: process.pid),
              start.sec == process.startSec,
              start.usec == process.startUsec else {
            showError(title: "Couldn't quit \(process.name)", message: "PID \(process.pid) has already exited or changed.")
            monitor.refreshManually()
            return
        }
        // For `.app` bundles, terminate via NSRunningApplication so macOS shuts down helpers cleanly.
        if process.appBundlePath != nil, let runningApp = NSRunningApplication(processIdentifier: process.pid) {
            let started = force ? runningApp.forceTerminate() : runningApp.terminate()
            if started {
                DispatchQueue.main.asyncAfter(deadline: .now() + (force ? 0.3 : 0.6)) { [weak monitor] in
                    monitor?.refreshManually()
                }
                return
            }
        }
        send(force ? SIGKILL : SIGTERM, to: process)
    }

    private func send(_ signal: Int32, to process: ProcessSample) {
        // Recheck process start time to guard against PID reuse between list render and confirmation.
        if let start = ProcessCollector.processStartTime(pid: process.pid),
              start.sec == process.startSec,
              start.usec == process.startUsec {
            // Validated
        } else {
            showError(title: "Couldn't quit \(process.name)", message: "PID \(process.pid) has already exited or changed.")
            monitor.refreshManually()
            return
        }
        if kill(process.pid, signal) != 0 {
            let reason = String(cString: strerror(errno))
            showError(title: "Couldn't quit \(process.name)", message: "PID \(process.pid): \(reason)")
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + (signal == SIGKILL ? 0.3 : 0.5)) { [weak monitor] in
            monitor?.refreshManually()
        }
    }

    private func showError(title: String, message: String) {
        // Wait for the confirmation sheet to finish closing before attaching the next one.
        DispatchQueue.main.async { [weak self] in
            guard let window = self?.window else { return }
            let alert = NSAlert()
            alert.alertStyle = .warning
            alert.messageText = title
            alert.informativeText = message
            alert.beginSheetModal(for: window)
        }
    }
}

/// One calm process row: icon, name, single rounded figure. PID & helper name live in tooltip and context menu.
final class ProcessCellView: LeafView {
    struct Content: Equatable {
        var name = ""
        var value = ""
        var isHot = false
        var icon: NSImage?
    }

    private static let valueWidth: CGFloat = 56
    private var name = NSAttributedString()
    private var value = NSAttributedString()
    private var isHovered = false
    private var tracking: NSTrackingArea?

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    var content = Content() {
        didSet {
            guard content != oldValue else { return }
            if content.value != oldValue.value || content.isHot != oldValue.isHot {
                value = LineView.attributedString([TextRun(
                    text: content.value, font: SkalaFont.rounded(12, .medium),
                    color: content.isHot ? SkalaTheme.warnColor : .secondaryLabelColor
                )], alignment: .right)
                setNeedsDisplay(valueRect)
            }
            if content.name != oldValue.name || content.icon !== oldValue.icon {
                name = LineView.attributedString([TextRun(text: content.name, font: SkalaFont.system(12), color: .labelColor)])
                needsDisplay = true
            }
        }
    }

    private var valueRect: NSRect {
        NSRect(x: bounds.width - Self.valueWidth - 6, y: 0, width: Self.valueWidth, height: bounds.height)
    }

    /// Unlike other leaves, cells must be hittable so right-clicks reach the table.
    override func hitTest(_ point: NSPoint) -> NSView? {
        frame.contains(point) ? self : nil
    }

    override func accessibilityValue() -> Any? { "\(content.name), \(content.value)" }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let tracking { removeTrackingArea(tracking) }
        let area = NSTrackingArea(rect: bounds, options: [.mouseEnteredAndExited, .activeInKeyWindow], owner: self)
        addTrackingArea(area)
        tracking = area
    }

    override func mouseEntered(with event: NSEvent) {
        isHovered = true
        needsDisplay = true
    }

    override func mouseExited(with event: NSEvent) {
        isHovered = false
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        if isHovered {
            NSColor.labelColor.scalingAlpha(0.05).setFill()
            NSBezierPath(roundedRect: bounds, xRadius: 6, yRadius: 6).fill()
        }
        if dirtyRect.intersects(valueRect) { value.drawLine(in: valueRect) }
        guard dirtyRect.minX < valueRect.minX else { return }
        var x: CGFloat = 6
        if let icon = content.icon {
            icon.draw(
                in: NSRect(x: x, y: (bounds.height - 17) / 2, width: 17, height: 17),
                from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil
            )
            x += 25
        }
        let width = valueRect.minX - 6 - x
        name.drawLine(in: NSRect(x: x, y: 0, width: width, height: bounds.height))
    }
}
