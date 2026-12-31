import AppKit

extension MetricCardView {
    static func make(for module: MetricModule) -> MetricCardView {
        switch module {
        case .cpu: CPUCard()
        case .memory: MemoryCard()
        case .network: NetworkCard()
        case .disk: DiskCard()
        case .battery: BatteryCard()
        case .thermal: ThermalCard()
        }
    }
}

private func calmBarColor(percent: Double, accent: AccentPalette) -> NSColor {
    if percent >= 90 { return TaktTheme.criticalColor }
    if percent >= 75 { return TaktTheme.warnColor }
    return TaktTheme(accent: accent, density: .comfortable).primaryAccent
}

private final class CPUCard: MetricCardView {
    private let values = LineView(alignment: .right)
    private let compactBar = BarView()
    private let chart = SparklineView()
    private let grid = CoreGridView()
    private let cores = StatCellView("Cores")
    private let load = StatCellView("Load Avg")
    private let split = StatCellView("User / Sys")
    private let model = LineView()

    init() {
        super.init(title: "CPU", symbol: "cpu", trailing: [values])
        addContent(compactBar, chart)
        addDetail(grid, cores, split, load, model)
    }

    override func apply(_ context: CardContext) {
        let cpu = context.state.snapshot.cpu
        let color = calmBarColor(percent: cpu.totalUsage, accent: theme.accent)
        let textColor = cpu.totalUsage >= 75 ? color : NSColor.labelColor

        if isCompact && !isExpanded {
            values.set(Formatters.percent(cpu.totalUsage), font: TaktFont.rounded(14), color: textColor)
        } else {
            let sysColor = TaktTheme.warnColor.withAlphaComponent(0.9)
            values.runs = [
                TextRun(text: "User \(Int(cpu.userUsage.rounded()))%", font: TaktFont.rounded(10.5, .medium), color: .secondaryLabelColor, gap: 6),
                TextRun(text: "Sys \(Int(cpu.systemUsage.rounded()))%", font: TaktFont.rounded(10.5, .medium), color: sysColor, gap: 10),
                TextRun(text: Formatters.percent(cpu.totalUsage), font: TaktFont.rounded(15), color: textColor)
            ]
        }

        compactBar.isHidden = !isCompact
        chart.isHidden = isCompact
        split.isHidden = !isCompact
        compactBar.set(fraction: cpu.totalUsage / 100, color: color)
        chart.content = .init(
            values: context.state.history.cpuTotal, secondary: context.state.history.cpuSystem,
            color: color, secondaryColor: TaktTheme.warnColor.withAlphaComponent(0.75),
            maxValue: 100, lineWidth: 1.6, fillOpacity: 0.22
        )
        grid.set(cpu.coreUsages, accent: theme.accent)
        cores.set("\(cpu.physicalCores)P / \(cpu.logicalCores)T")
        split.set("\(Int(cpu.userUsage.rounded()))% / \(Int(cpu.systemUsage.rounded()))%")
        load.set(String(format: "%.2f · %.2f · %.2f", cpu.loadAverage.one, cpu.loadAverage.five, cpu.loadAverage.fifteen))
        model.set(cpu.modelName, font: TaktFont.system(10, .regular), color: .tertiaryLabelColor)
    }

    override var contentHeight: CGFloat { isCompact ? 4.5 : (theme.density == .compact ? 32 : 40) }
    override func layoutContent(in rect: NSRect) {
        if isCompact {
            compactBar.place(rect)
        } else {
            chart.place(rect)
        }
    }

    private var gridBlock: CGFloat { grid.fittingHeight > 0 ? grid.fittingHeight + 8 : 0 }
    override var detailHeight: CGFloat { gridBlock + StatCellView.height + 8 + 13 }
    override func layoutDetail(in rect: NSRect) {
        grid.place(NSRect(x: 0, y: 0, width: rect.width, height: grid.fittingHeight))
        let cols: [NSView] = isCompact ? [cores, split, load] : [cores, load]
        Self.columns(cols, in: NSRect(x: 0, y: gridBlock, width: rect.width, height: StatCellView.height))
        model.place(NSRect(x: 0, y: rect.height - 13, width: rect.width, height: 13))
    }
}

private final class MemoryCard: MetricCardView {
    private let pill = PillView()
    private let values = LineView(alignment: .right)
    private let bar = BarView()
    private let used = LineView()
    private let free = LineView(alignment: .right)
    private let app = StatCellView("App", dot: TaktTheme.memoryAppColor)
    private let wired = StatCellView("Wired", dot: TaktTheme.memoryWiredColor)
    private let compressed = StatCellView("Compressed", dot: TaktTheme.memoryCompressedColor)
    private let cached = StatCellView("Cached", dot: TaktTheme.memoryCachedColor.withAlphaComponent(0.7))
    private let swap = StatCellView("Swap Used")
    private let freeCell = StatCellView("Free")

    init() {
        super.init(title: "Memory", symbol: "memorychip", trailing: [pill, values])
        addContent(bar, used, free)
        addDetail(app, wired, compressed, cached, swap, freeCell)
    }

    override func apply(_ context: CardContext) {
        let memory = context.state.snapshot.memory
        let total = max(1, Double(memory.totalBytes))
        let isHealthy = memory.pressure == .normal

        pill.isHidden = isCompact && isHealthy
        pill.set(memory.pressure.rawValue, color: TaktTheme.pressureColor(memory.pressure))

        if isCompact && !isExpanded {
            values.set(
                Formatters.bytes(memory.usedBytes),
                font: TaktFont.rounded(14),
                color: isHealthy ? .labelColor : TaktTheme.pressureColor(memory.pressure)
            )
            bar.set(
                fraction: memory.usageFraction,
                color: isHealthy ? theme.primaryAccent : TaktTheme.pressureColor(memory.pressure)
            )
        } else {
            values.set(
                "\(Formatters.bytes(memory.usedBytes)) / \(Formatters.bytes(memory.totalBytes, decimals: 0))",
                font: TaktFont.rounded(12), color: .labelColor
            )
            bar.segments = [
                .init(fraction: Double(memory.appBytes) / total, color: TaktTheme.memoryAppColor),
                .init(fraction: Double(memory.wiredBytes) / total, color: TaktTheme.memoryWiredColor),
                .init(fraction: Double(memory.compressedBytes) / total, color: TaktTheme.memoryCompressedColor),
                .init(fraction: Double(memory.cachedBytes) / total, color: TaktTheme.memoryCachedColor.withAlphaComponent(0.55))
            ]
        }

        used.isHidden = isCompact
        free.isHidden = isCompact
        used.set("\(Formatters.percent(memory.usagePercent)) used", font: TaktFont.system(10), color: .secondaryLabelColor)
        free.set("\(Formatters.bytes(memory.freeBytes)) free", font: TaktFont.rounded(10, .medium), color: .secondaryLabelColor)

        app.set(Formatters.bytes(memory.appBytes))
        wired.set(Formatters.bytes(memory.wiredBytes))
        compressed.set(Formatters.bytes(memory.compressedBytes))
        cached.set(Formatters.bytes(memory.cachedBytes))
        swap.set(memory.swapTotalBytes > 0
            ? "\(Formatters.bytes(memory.swapUsedBytes)) / \(Formatters.bytes(memory.swapTotalBytes, decimals: 0))"
            : "None")
        freeCell.set(Formatters.bytes(memory.freeBytes))
    }

    override var contentHeight: CGFloat { isCompact ? 4.5 : 26 }
    override func layoutContent(in rect: NSRect) {
        if isCompact {
            bar.place(rect)
        } else {
            bar.place(NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 7))
            Self.columns([used, free], in: NSRect(x: rect.minX, y: rect.minY + 13, width: rect.width, height: 13))
        }
    }

    override var detailHeight: CGFloat { StatCellView.height * 2 + 8 }
    override func layoutDetail(in rect: NSRect) {
        Self.columns([app, wired, compressed], in: NSRect(x: 0, y: 0, width: rect.width, height: StatCellView.height))
        Self.columns([cached, swap, freeCell], in: NSRect(x: 0, y: StatCellView.height + 8, width: rect.width, height: StatCellView.height))
    }
}

private final class NetworkCard: MetricCardView {
    private let values = LineView(alignment: .right)
    private let chart = SparklineView()
    private let interface = StatCellView("Interface")
    private let address = StatCellView("Local IP")
    private let session = StatCellView("Session")

    init() {
        super.init(title: "Network", symbol: "network", trailing: [values])
        addContent(chart)
        addDetail(chart, interface, address, session)
    }

    override func apply(_ context: CardContext) {
        let network = context.state.snapshot.network
        let history = context.state.history
        let arrow = TaktFont.system(10, .bold)
        let font = TaktFont.rounded(11.5)

        if isCompact && !isExpanded {
            let down = network.downloadBytesPerSec
            if !network.isConnected {
                values.set("Offline", font: TaktFont.system(12, .medium), color: .secondaryLabelColor)
            } else if down < 1024 && network.uploadBytesPerSec < 1024 {
                values.set("Idle", font: TaktFont.system(12, .medium), color: .secondaryLabelColor)
            } else {
                values.runs = [
                    TextRun(text: "↓", font: arrow, color: theme.primaryAccent, gap: 2.5),
                    TextRun(text: Formatters.bytesPerSecond(down), font: TaktFont.rounded(13), color: .labelColor)
                ]
            }
        } else {
            values.runs = [
                TextRun(text: "↓", font: arrow, color: theme.primaryAccent, gap: 2.5),
                TextRun(text: Formatters.bytesPerSecond(network.downloadBytesPerSec), font: font, color: .labelColor, gap: 10),
                TextRun(text: "↑", font: arrow, color: TaktTheme.warnColor, gap: 2.5),
                TextRun(text: Formatters.bytesPerSecond(network.uploadBytesPerSec), font: font, color: .labelColor)
            ]
        }

        // In compact mode, show the sparkline only when expanded.
        chart.isHidden = isCompact && !isExpanded
        if isCompact && chart.superview !== interface.superview {
            addDetail(chart)
        } else if !isCompact && chart.superview !== self {
            addContent(chart)
        }

        chart.content = .init(
            values: history.netDown, secondary: history.netUp,
            color: theme.primaryAccent, secondaryColor: TaktTheme.warnColor.withAlphaComponent(0.85),
            maxValue: max(16_384, history.netDown.max() ?? 0, history.netUp.max() ?? 0), lineWidth: 1.5, fillOpacity: 0.2
        )
        interface.set(network.interfaceName)
        address.set(network.localIP ?? "—")
        session.set("↓\(Formatters.bytes(network.sessionDownloadBytes, decimals: 1))")
    }

    override var contentHeight: CGFloat { isCompact ? 0 : (theme.density == .compact ? 26 : 34) }
    override func layoutContent(in rect: NSRect) {
        if !isCompact { chart.place(rect) }
    }

    override var detailHeight: CGFloat { isCompact ? (28 + 8 + StatCellView.height) : StatCellView.height }
    override func layoutDetail(in rect: NSRect) {
        if isCompact {
            chart.place(NSRect(x: 0, y: 0, width: rect.width, height: 28))
            Self.columns([interface, address, session], in: NSRect(x: 0, y: 36, width: rect.width, height: StatCellView.height))
        } else {
            Self.columns([interface, address, session], in: rect)
        }
    }
}

private final class DiskCard: MetricCardView {
    private let values = LineView(alignment: .right)
    private let bar = BarView()
    private let used = LineView()
    private let rates = LineView(alignment: .right)
    private let chart = SparklineView()
    private let volume = StatCellView("Volume")
    private let read = StatCellView("Read", dot: TaktTheme.memoryAppColor)
    private let write = StatCellView("Write", dot: TaktTheme.memoryCompressedColor)

    init() {
        super.init(title: "Disk", symbol: "internaldrive", trailing: [values])
        addContent(bar, used, rates)
        addDetail(chart, volume, read, write)
    }

    override func apply(_ context: CardContext) {
        let disk = context.state.snapshot.disk
        let history = context.state.history
        let barColor = disk.usagePercent >= 90 ? TaktTheme.criticalColor
            : disk.usagePercent >= 85 ? TaktTheme.warnColor
            : theme.primaryAccent

        if isCompact && !isExpanded {
            values.set(
                "\(Formatters.diskBytes(disk.availableBytes)) free",
                font: TaktFont.rounded(13.5),
                color: disk.usagePercent >= 85 ? barColor : .labelColor
            )
        } else {
            values.set(
                "\(Formatters.diskBytes(disk.usedBytes)) / \(Formatters.diskBytes(disk.totalBytes))",
                font: TaktFont.rounded(12), color: .labelColor
            )
        }

        bar.set(fraction: disk.usageFraction, color: barColor)
        used.isHidden = isCompact
        rates.isHidden = isCompact
        used.set(
            "\(Formatters.percent(disk.usagePercent)) used · \(Formatters.diskBytes(disk.availableBytes)) free",
            font: TaktFont.system(10), color: .secondaryLabelColor
        )
        rates.set(
            "Read \(Formatters.bytesPerSecond(disk.readBytesPerSec))   Write \(Formatters.bytesPerSecond(disk.writeBytesPerSec))",
            font: TaktFont.rounded(10, .medium), color: .secondaryLabelColor
        )
        chart.content = .init(
            values: history.diskRead, secondary: history.diskWrite,
            color: theme.primaryAccent, secondaryColor: TaktTheme.memoryCompressedColor.withAlphaComponent(0.85),
            maxValue: max(1_048_576, history.diskRead.max() ?? 0, history.diskWrite.max() ?? 0), lineWidth: 1.4, fillOpacity: 0.18
        )
        volume.set(disk.volumeName)
        read.set(Formatters.bytesPerSecond(disk.readBytesPerSec), dot: theme.primaryAccent)
        write.set(Formatters.bytesPerSecond(disk.writeBytesPerSec))
    }

    override var contentHeight: CGFloat { isCompact ? 4.5 : 25.5 }
    override func layoutContent(in rect: NSRect) {
        if isCompact {
            bar.place(rect)
        } else {
            bar.place(NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 6.5))
            Self.columns([used, rates], in: NSRect(x: rect.minX, y: rect.minY + 12.5, width: rect.width, height: 13))
        }
    }

    override var detailHeight: CGFloat { 28 + 6 + StatCellView.height }
    override func layoutDetail(in rect: NSRect) {
        chart.place(NSRect(x: 0, y: 0, width: rect.width, height: 28))
        Self.columns([volume, read, write], in: NSRect(x: 0, y: 34, width: rect.width, height: StatCellView.height))
    }
}

private final class BatteryCard: MetricCardView {
    private let values = LineView(alignment: .right)
    private let bar = BarView()
    private let power = StatCellView("Power")
    private let cycles = StatCellView("Cycles")
    private let health = StatCellView("Health")
    private let temperature = StatCellView("Temp")

    init() {
        super.init(title: "Battery", symbol: "battery.75percent", trailing: [values])
        addContent(bar)
        addDetail(power, cycles, health, temperature)
    }

    private func barColor(_ battery: BatteryMetrics) -> NSColor {
        if battery.isCharging || battery.isPluggedIn { return TaktTheme.okColor }
        if battery.percentage <= 15 { return TaktTheme.criticalColor }
        if battery.percentage <= 30 { return TaktTheme.warnColor }
        return theme.primaryAccent
    }

    private func statusText(_ battery: BatteryMetrics) -> String {
        if battery.isFullyCharged && battery.isPluggedIn { return "Full" }
        if battery.isCharging {
            return battery.timeRemainingMinutes.map { "Charging · \(Formatters.duration(minutes: $0))" } ?? "Charging"
        }
        if battery.isPluggedIn { return "AC Power" }
        return battery.timeRemainingMinutes.map { "\(Formatters.duration(minutes: $0)) left" } ?? "Battery"
    }

    override func apply(_ context: CardContext) {
        let battery = context.state.snapshot.battery
        let color = barColor(battery)
        let isNotable = battery.isCharging || battery.percentage <= 20
        header.setSymbol(battery.isCharging || battery.isPluggedIn ? "battery.100percent.bolt" : "battery.75percent")
        values.runs = [
            TextRun(text: statusText(battery), font: TaktFont.system(10.5), color: .secondaryLabelColor, gap: 7),
            TextRun(text: Formatters.percent(battery.percentage), font: TaktFont.rounded(isCompact ? 14 : 15), color: isNotable ? color : .labelColor)
        ]
        bar.set(fraction: battery.percentage / 100, color: color)
        power.set(battery.powerWatts.map { Formatters.watts($0) } ?? "—")
        cycles.set(battery.cycleCount.map { "\($0)" } ?? "—")
        health.set(battery.healthPercent.map { Formatters.percent($0) } ?? "—")
        temperature.set(battery.temperatureCelsius.map { Formatters.temperature($0, unit: context.temperatureUnit) } ?? "—")
    }

    override var contentHeight: CGFloat { isCompact ? 4.5 : 6.5 }
    override func layoutContent(in rect: NSRect) { bar.place(rect) }
    override var detailHeight: CGFloat { StatCellView.height }
    override func layoutDetail(in rect: NSRect) { Self.columns([power, cycles, health, temperature], in: rect) }
}

private final class ThermalCard: MetricCardView {
    private let temperature = LineView(alignment: .right)
    private let pill = PillView()
    private let caption = LineView()
    private let gpuValue = LineView(alignment: .right)
    private let bar = BarView()
    private let chart = SparklineView()
    private let gpuCell = StatCellView("GPU")
    private let stateCell = StatCellView("State")
    private let temperatureCell = StatCellView("CPU Temp")
    private var hasGPU = false
    private var hasGPUHistory = false

    init() {
        super.init(title: "Thermal", symbol: "thermometer.medium", trailing: [pill, temperature])
        addContent(caption, gpuValue, bar)
        addDetail(chart, gpuCell, stateCell, temperatureCell)
        syncVisibility()
    }

    override func apply(_ context: CardContext) {
        let thermal = context.state.snapshot.thermal
        let history = context.state.history.gpu
        let degrees = thermal.cpuTemperatureCelsius.map { Formatters.temperature($0, unit: context.temperatureUnit) }

        pill.isHidden = isCompact && thermal.level == .nominal
        pill.set(thermal.level.rawValue, color: TaktTheme.thermalColor(thermal.level))
        temperature.isHidden = degrees == nil
        temperature.set(degrees ?? "", font: TaktFont.rounded(isCompact ? 14 : 12), color: .labelColor)

        if let gpu = thermal.gpuUtilization {
            caption.set("GPU Utilization", font: TaktFont.system(10.5), color: .secondaryLabelColor)
            gpuValue.set(Formatters.percent(gpu), font: TaktFont.rounded(11), color: .labelColor)
            bar.set(fraction: gpu / 100, color: calmBarColor(percent: gpu, accent: theme.accent))
            gpuCell.set(Formatters.percent(gpu))
        } else {
            gpuCell.set("—")
        }

        chart.content = .init(values: history, color: theme.secondaryAccent, maxValue: 100, lineWidth: 1.4, fillOpacity: 0.18)
        stateCell.set(thermal.level.rawValue)
        temperatureCell.set(degrees ?? "Unavailable")

        isExpandable = thermal.gpuUtilization != nil || degrees != nil
        let gpuPresent = thermal.gpuUtilization != nil
        let historyPresent = history.count >= 2
        if gpuPresent != hasGPU || historyPresent != hasGPUHistory {
            hasGPU = gpuPresent
            hasGPUHistory = historyPresent
            needsLayout = true
        }
        syncVisibility()
    }

    private func syncVisibility() {
        let showGPUInline = hasGPU && !isCompact
        caption.isHidden = !showGPUInline
        gpuValue.isHidden = !showGPUInline
        bar.isHidden = !showGPUInline
        chart.isHidden = !hasGPUHistory
        gpuCell.isHidden = !isCompact || !hasGPU
        stateCell.isHidden = !isCompact && hasGPUHistory
        temperatureCell.isHidden = !isCompact && hasGPUHistory
    }

    override var contentHeight: CGFloat { (hasGPU && !isCompact) ? 24.5 : 0 }
    override func layoutContent(in rect: NSRect) {
        guard hasGPU && !isCompact else { return }
        let row = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: 14)
        caption.place(NSRect(x: row.minX, y: row.minY, width: row.width - 60, height: 14))
        gpuValue.place(NSRect(x: row.maxX - 56, y: row.minY, width: 56, height: 14))
        bar.place(NSRect(x: rect.minX, y: rect.minY + 19, width: rect.width, height: 5.5))
    }

    override var detailHeight: CGFloat {
        if isCompact {
            return (hasGPUHistory ? 28 + 8 : 0) + StatCellView.height
        }
        return hasGPUHistory ? 28 : StatCellView.height
    }

    override func layoutDetail(in rect: NSRect) {
        if isCompact {
            var y: CGFloat = 0
            if hasGPUHistory {
                chart.place(NSRect(x: 0, y: 0, width: rect.width, height: 28))
                y = 36
            }
            let cols: [NSView] = hasGPU ? [gpuCell, stateCell, temperatureCell] : [stateCell, temperatureCell]
            Self.columns(cols, in: NSRect(x: 0, y: y, width: rect.width, height: StatCellView.height))
        } else if hasGPUHistory {
            chart.place(rect)
        } else {
            Self.columns([stateCell, temperatureCell], in: rect)
        }
    }
}
