import AppKit
import Combine
import Foundation
import SystemConfiguration

struct LiveDataState {
    var snapshot: SystemSnapshot = SystemSnapshot()
    var history: MetricHistory = MetricHistory(capacity: 60)
    var topCPUProcesses: [ProcessSample] = []
    var topMemoryProcesses: [ProcessSample] = []
    var isSamplingProcesses: Bool = false
    var isPaused: Bool = false
}

/// Per-surface feed so hidden popover/Overview/preview surfaces never do any work on ticks.
@MainActor
final class LiveFeed: ObservableObject {
    @Published private(set) var state = LiveDataState()
    var isVisible: Bool = false

    func update(_ newState: LiveDataState, force: Bool = false) {
        guard force || isVisible else { return }
        state = newState
    }
}

@MainActor
final class SystemMonitor: ObservableObject {
    @Published private(set) var isPaused: Bool = false

    /// Dedicated feeds per UI surface — hidden surfaces receive no updates.
    let popoverFeed = LiveFeed()
    let dashboardFeed = LiveFeed()
    let previewFeed = LiveFeed()

    private(set) var latestState = LiveDataState()

    private struct CollectFlags: Sendable {
        var includeProcesses: Bool
        var includeDiskThroughput: Bool
        var includeGPU: Bool
        var includeSMC: Bool
    }

    private final class CollectorEngine: @unchecked Sendable {
        let cpuCollector = CPUCollector()
        let memoryCollector = MemoryCollector()
        let diskCollector = DiskCollector()
        let networkCollector = NetworkCollector()
        let batteryCollector = BatteryCollector()
        let thermalCollector = ThermalCollector()
        let processCollector = ProcessCollector()
        let macModel: String
        let hostName: String

        init(macModel: String, hostName: String) {
            self.macModel = macModel
            self.hostName = hostName
        }

        func resetBaselines() {
            diskCollector.resetBaseline()
            networkCollector.resetBaseline()
            processCollector.resetBaseline()
        }

        func collectSnapshot(flags: CollectFlags) -> (SystemSnapshot, (topCPU: [ProcessSample], topMemory: [ProcessSample], hasCPUDeltas: Bool)?) {
            let cpu = cpuCollector.collect()
            let memory = memoryCollector.collect()
            let disk = diskCollector.collect(includeThroughput: flags.includeDiskThroughput)
            let network = networkCollector.collect()
            let battery = batteryCollector.collect()
            let thermal = thermalCollector.collect(includeGPU: flags.includeGPU, includeSMC: flags.includeSMC)
            let procs = flags.includeProcesses ? processCollector.sample(limit: 20) : nil

            let snap = SystemSnapshot(
                timestamp: Date(),
                cpu: cpu,
                memory: memory,
                disk: disk,
                network: network,
                battery: battery,
                thermal: thermal,
                uptimeSeconds: ProcessInfo.processInfo.systemUptime,
                hostName: hostName,
                macModel: macModel
            )
            return (snap, procs)
        }

        func sampleProcesses() -> (topCPU: [ProcessSample], topMemory: [ProcessSample], hasCPUDeltas: Bool) {
            processCollector.sample(limit: 20)
        }
    }

    private let engine: CollectorEngine
    private let workQueue = DispatchQueue(label: "dev.erca.skala.collector", qos: .utility)
    private var timer: Timer?
    private var refreshInterval: TimeInterval = 2.0
    private var activeConfig: SkalaConfigData = SkalaConfigData()
    private var isPopoverOpen = false
    private var isPopoverShowingProcesses = false
    private var isDashboardOpen = false
    private var isPreviewVisible = false
    private var isScreenAsleep = false
    private var isSessionInactive = false
    private var isCollecting = false
    private var lastProcessSampleAt: Date = .distantPast
    private var followUpProcessWork: DispatchWorkItem?
    private var iconCache: [String: NSImage] = [:]
    private var sleepObservers: [NSObjectProtocol] = []
    private var defaultObservers: [NSObjectProtocol] = []

    var onSnapshotUpdate: ((SystemSnapshot, MetricHistory) -> Void)?

    init(initialInterval: TimeInterval = 2.0) {
        let model = Self.detectMacModel()
        let host = Self.detectComputerName()
        self.engine = CollectorEngine(macModel: model, hostName: host)
        self.refreshInterval = max(1.0, min(10.0, initialInterval))
        self.latestState.snapshot.hostName = host
        self.latestState.snapshot.macModel = model

        installPowerAndSessionObservers()

        // Prime delta collectors quickly so the menu bar shows real numbers immediately.
        collectNow(forceProcesses: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            self?.collectNow(forceProcesses: false)
        }
        restartTimer()
    }

    deinit {
        timer?.invalidate()
        followUpProcessWork?.cancel()
        for observer in sleepObservers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        for observer in defaultObservers {
            NotificationCenter.default.removeObserver(observer)
        }
    }

    func updateConfig(_ config: SkalaConfigData) {
        activeConfig = config
        updateInterval(config.refreshInterval)
    }

    func updateInterval(_ interval: TimeInterval) {
        let clamped = max(1.0, min(10.0, interval))
        guard abs(clamped - refreshInterval) > 0.01 else { return }
        refreshInterval = clamped
        if shouldPoll {
            restartTimer()
        }
    }

    private var effectiveInterval: TimeInterval {
        if ProcessInfo.processInfo.isLowPowerModeEnabled {
            return max(5.0, refreshInterval)
        }
        return refreshInterval
    }

    private var shouldPoll: Bool {
        !isPaused && !isScreenAsleep && !isSessionInactive
    }

    private var wantsProcesses: Bool {
        isDashboardOpen || (isPopoverOpen && isPopoverShowingProcesses)
    }

    private var shouldCollectProcessesThisTick: Bool {
        guard wantsProcesses else { return false }
        return Date().timeIntervalSince(lastProcessSampleAt) >= max(3.0, effectiveInterval * 1.5)
    }

    func setPopoverOpen(_ open: Bool) {
        isPopoverOpen = open
        popoverFeed.isVisible = open
        if open {
            popoverFeed.update(latestState, force: true)
            if wantsProcesses {
                triggerProcessRefreshWithFollowUp()
            } else {
                collectNow(forceProcesses: false)
            }
        }
    }

    func setPopoverShowingProcesses(_ showing: Bool) {
        isPopoverShowingProcesses = showing
        if showing && isPopoverOpen {
            triggerProcessRefreshWithFollowUp()
        }
    }

    func setDashboardOpen(_ open: Bool) {
        guard isDashboardOpen != open || dashboardFeed.isVisible != open else { return }
        isDashboardOpen = open
        dashboardFeed.isVisible = open
        if open {
            dashboardFeed.update(latestState, force: true)
            triggerProcessRefreshWithFollowUp()
        } else {
            followUpProcessWork?.cancel()
            followUpProcessWork = nil
        }
    }

    func setPreviewVisible(_ visible: Bool) {
        isPreviewVisible = visible
        previewFeed.isVisible = visible
        if visible {
            previewFeed.update(latestState, force: true)
        }
    }

    func refreshManually() {
        collectNow(forceProcesses: wantsProcesses)
    }

    /// Captures a one-shot fresh snapshot (including process deltas) for Diagnostics.
    func captureFreshState(completion: @escaping (LiveDataState) -> Void) {
        let engine = self.engine
        workQueue.async { [weak self] in
            let first = engine.sampleProcesses()
            if !first.hasCPUDeltas {
                Thread.sleep(forTimeInterval: 0.3)
            }
            let flags = CollectFlags(includeProcesses: true, includeDiskThroughput: true, includeGPU: true, includeSMC: true)
            let (snap, procs) = engine.collectSnapshot(flags: flags)
            Task { @MainActor in
                guard let self else { return }
                var state = self.latestState
                state.snapshot = snap
                if let procs {
                    state.topCPUProcesses = procs.topCPU
                    state.topMemoryProcesses = procs.topMemory
                }
                self.latestState = state
                completion(state)
            }
        }
    }

    /// Captures a fresh snapshot including processes and copies a diagnostic prompt to the clipboard.
    func copyDiagnosticPrompt(
        options: DiagnosticPromptOptions = DiagnosticPromptOptions(),
        temperatureUnit: TemperatureUnit
    ) {
        captureFreshState { state in
            let text = DiagnosticPromptBuilder.build(state: state, options: options, temperatureUnit: temperatureUnit)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }

    func togglePause() {
        isPaused.toggle()
        latestState.isPaused = isPaused
        pushToVisibleFeeds()
        if shouldPoll {
            restartTimer()
        } else {
            stopTimer()
        }
    }

    func icon(for process: ProcessSample) -> NSImage {
        let cacheKey = process.pid == ProcessInfo.processInfo.processIdentifier
            ? "__skala_self__"
            : process.executablePath
        if let cached = iconCache[cacheKey] {
            return cached
        }
        if iconCache.count > 120 {
            iconCache.removeAll(keepingCapacity: true)
        }
        let image: NSImage
        if process.pid == ProcessInfo.processInfo.processIdentifier {
            image = .skalaSymbol("waveform.path.ecg", size: 13, weight: .medium, color: .textColor)
                ?? Self.thumbnail(NSWorkspace.shared.icon(forFile: process.executablePath))
        } else if let appRange = process.executablePath.range(of: ".app/") {
            let bundlePath = String(process.executablePath[..<appRange.upperBound]).dropLast()
            image = Self.thumbnail(NSWorkspace.shared.icon(forFile: String(bundlePath)))
        } else if let app = NSRunningApplication(processIdentifier: process.pid), let appIcon = app.icon {
            image = Self.thumbnail(appIcon)
        } else {
            let symbol = process.executablePath.contains("/System/") ? "gearshape" : "terminal"
            image = .skalaSymbol(symbol, size: 13, weight: .regular, color: .textColor)
                ?? Self.thumbnail(NSWorkspace.shared.icon(forFile: process.executablePath))
        }
        iconCache[cacheKey] = image
        return image
    }

    /// Bakes an app icon down to row size so the cache never retains full multi-resolution icons.
    private static func thumbnail(_ icon: NSImage) -> NSImage {
        let size = NSSize(width: 17, height: 17)
        guard let rep = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: 34, pixelsHigh: 34, bitsPerSample: 8, samplesPerPixel: 4,
            hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
        ) else { return icon }
        // Must precede the context, which derives its 2x scale from the rep's point size.
        rep.size = size
        guard let context = NSGraphicsContext(bitmapImageRep: rep) else { return icon }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        icon.draw(in: NSRect(origin: .zero, size: size))
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    private func computeFlags(forceProcesses: Bool) -> CollectFlags {
        let anyDashboard = isDashboardOpen || isPopoverOpen
        let menuNeedsDisk = activeConfig.menuBarItems.contains { $0.isEnabled && $0.module == .disk && $0.style == .stackedRates }
        let menuNeedsThermal = activeConfig.menuBarItems.contains { $0.isEnabled && $0.module == .thermal }
        let wantsProcs = forceProcesses ? wantsProcesses : shouldCollectProcessesThisTick
        return CollectFlags(
            includeProcesses: wantsProcs,
            includeDiskThroughput: anyDashboard || menuNeedsDisk,
            includeGPU: anyDashboard || menuNeedsThermal,
            includeSMC: anyDashboard || menuNeedsThermal
        )
    }

    private func restartTimer() {
        stopTimer()
        let interval = effectiveInterval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.shouldPoll else { return }
                self.collectNow(forceProcesses: false)
            }
        }
        t.tolerance = interval * 0.25
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    private func installPowerAndSessionObservers() {
        let nc = NSWorkspace.shared.notificationCenter
        let lowPowerObserver = NotificationCenter.default.addObserver(
            forName: .NSProcessInfoPowerStateDidChange,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.shouldPoll else { return }
                self.restartTimer()
            }
        }
        defaultObservers.append(lowPowerObserver)

        sleepObservers.append(nc.addObserver(
            forName: NSWorkspace.screensDidSleepNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isScreenAsleep = true
                self?.stopTimer()
            }
        })

        sleepObservers.append(nc.addObserver(
            forName: NSWorkspace.screensDidWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isScreenAsleep = false
                self.handleResumeFromSleep()
            }
        })

        sleepObservers.append(nc.addObserver(
            forName: NSWorkspace.sessionDidResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.isSessionInactive = true
                self?.stopTimer()
            }
        })

        sleepObservers.append(nc.addObserver(
            forName: NSWorkspace.sessionDidBecomeActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isSessionInactive = false
                self.handleResumeFromSleep()
            }
        })
    }

    private func handleResumeFromSleep() {
        guard shouldPoll else { return }
        let engine = self.engine
        workQueue.async {
            engine.resetBaselines()
        }
        lastProcessSampleAt = .distantPast
        collectNow(forceProcesses: false)
        restartTimer()
    }

    private func pushToVisibleFeeds() {
        popoverFeed.update(latestState)
        dashboardFeed.update(latestState)
        previewFeed.update(latestState)
    }

    private func triggerProcessRefreshWithFollowUp() {
        let age = Date().timeIntervalSince(lastProcessSampleAt)
        let needsFreshBaseline = age > 10.0 || latestState.topCPUProcesses.isEmpty
        if needsFreshBaseline {
            latestState.isSamplingProcesses = true
            pushToVisibleFeeds()
        }
        collectProcessesAsync(scheduleFollowUpIfNoDelta: needsFreshBaseline)
    }

    private func collectNow(forceProcesses: Bool) {
        guard !isCollecting else { return }
        isCollecting = true

        let engine = self.engine
        let flags = computeFlags(forceProcesses: forceProcesses)
        workQueue.async { [weak self] in
            let (snap, procs) = engine.collectSnapshot(flags: flags)

            Task { @MainActor in
                guard let self else { return }
                self.latestState.snapshot = snap
                self.latestState.history.append(snap)
                if let procs {
                    self.lastProcessSampleAt = Date()
                    if procs.hasCPUDeltas {
                        self.latestState.topCPUProcesses = procs.topCPU
                        self.latestState.topMemoryProcesses = procs.topMemory
                        self.latestState.isSamplingProcesses = false
                    } else if self.latestState.topMemoryProcesses.isEmpty {
                        self.latestState.topMemoryProcesses = procs.topMemory
                    }
                }
                self.isCollecting = false
                self.pushToVisibleFeeds()
                self.onSnapshotUpdate?(snap, self.latestState.history)
            }
        }
    }

    private func collectProcessesAsync(scheduleFollowUpIfNoDelta: Bool) {
        followUpProcessWork?.cancel()
        followUpProcessWork = nil

        let engine = self.engine
        workQueue.async { [weak self] in
            let procs = engine.sampleProcesses()
            Task { @MainActor in
                guard let self else { return }
                self.lastProcessSampleAt = Date()
                self.latestState.topCPUProcesses = procs.topCPU
                self.latestState.topMemoryProcesses = procs.topMemory
                if procs.hasCPUDeltas {
                    self.latestState.isSamplingProcesses = false
                    self.pushToVisibleFeeds()
                } else if scheduleFollowUpIfNoDelta && self.wantsProcesses {
                    self.pushToVisibleFeeds()
                    let work = DispatchWorkItem { [weak self] in
                        guard let self, self.wantsProcesses else { return }
                        self.collectProcessesAsync(scheduleFollowUpIfNoDelta: false)
                    }
                    self.followUpProcessWork = work
                    // Wait 1.0s so the first CPU delta reflects steady-state instead of window-open burst.
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.0, execute: work)
                } else {
                    self.latestState.isSamplingProcesses = false
                    self.pushToVisibleFeeds()
                }
            }
        }
    }

    private static func detectMacModel() -> String {
        var size: size_t = 0
        if sysctlbyname("hw.model", nil, &size, nil, 0) == 0, size > 1 {
            var buffer = [CChar](repeating: 0, count: size)
            if sysctlbyname("hw.model", &buffer, &size, nil, 0) == 0 {
                return String(cString: buffer)
            }
        }
        return "Mac"
    }

    private static func detectComputerName() -> String {
        if let name = SCDynamicStoreCopyComputerName(nil, nil) as String?, !name.isEmpty {
            return name
        }
        return "Mac"
    }
}
