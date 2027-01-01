import Foundation

enum DiagnosticGoal: String, CaseIterable, Identifiable {
    case explainUsage
    case optimize
    case healthCheck

    var id: String { rawValue }

    var title: String {
        switch self {
        case .explainUsage: "Explain CPU & RAM"
        case .optimize: "Find Optimizations"
        case .healthCheck: "Health Check"
        }
    }

    var instructionBlock: String {
        switch self {
        case .explainUsage:
            """
            Analyze the macOS system snapshot below and explain in plain, calm language:
            1. What is currently taking up the most CPU and memory, and why those processes typically behave that way.
            2. Whether memory pressure, swap usage, thermal state, and load average look normal or concerning for this hardware.
            3. Which 1–3 items (if any) are worth closing or restarting first, and which system processes I should leave alone.
            Keep the explanation concise and practical.
            """
        case .optimize:
            """
            Review the macOS system snapshot below and suggest concrete, safe performance optimizations tailored to this machine:
            1. Quick wins I can do right now (rank by expected impact on CPU, RAM, battery, or heat).
            2. Background/startup habits or browser/app settings likely causing overhead based on the top processes.
            3. Any hardware or maintenance notes (disk free space, battery health/cycles, swap, thermals).
            Label each suggestion with risk level (Safe / Caution) and avoid speculative kernel/plist hacks.
            """
        case .healthCheck:
            """
            Give me a concise overall health check for this Mac based on the snapshot below.
            Cover CPU/load, memory pressure and swap, disk space, battery health/power draw, network state, and thermals.
            Start with a one-line verdict (Healthy / Worth Watching / Needs Attention), then flag only what actually stands out.
            """
        }
    }
}

struct DiagnosticPromptOptions: Equatable {
    var goal: DiagnosticGoal = .explainUsage
    var includeProcesses: Bool = true
    var includeLocalIP: Bool = false
    var includeExecutablePaths: Bool = false
    var maxProcessesPerList: Int = 10
}

enum DiagnosticPromptBuilder {
    private static let timestampFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withFullDate, .withTime, .withSpaceBetweenDateAndTime]
        return formatter
    }()

    static func build(
        state: LiveDataState,
        options: DiagnosticPromptOptions,
        temperatureUnit: TemperatureUnit = .celsius
    ) -> String {
        let snap = state.snapshot
        let timestamp = timestampFormatter.string(from: snap.timestamp)

        var lines: [String] = []
        lines.append(options.goal.instructionBlock.trimmingCharacters(in: .whitespacesAndNewlines))
        lines.append("")
        lines.append("---")
        lines.append("")
        lines.append("## System Snapshot (\(timestamp))")
        lines.append("- **Host / Model:** \(snap.hostName.isEmpty ? "Mac" : snap.hostName) (\(snap.macModel))")
        lines.append("- **macOS:** \(ProcessInfo.processInfo.operatingSystemVersionString)")
        lines.append("- **Uptime:** \(Formatters.uptime(snap.uptimeSeconds))")
        lines.append("- **Low Power Mode:** \(ProcessInfo.processInfo.isLowPowerModeEnabled ? "On" : "Off")")
        lines.append("")

        lines.append("### CPU")
        lines.append("- **Chip:** \(snap.cpu.modelName) (\(snap.cpu.physicalCores) physical / \(snap.cpu.logicalCores) logical cores)")
        lines.append("- **Usage:** \(Formatters.percent(snap.cpu.totalUsage)) total (User \(Formatters.percent(snap.cpu.userUsage)), System \(Formatters.percent(snap.cpu.systemUsage)), Idle \(Formatters.percent(snap.cpu.idleUsage)))")
        lines.append(String(format: "- **Load Average (1 / 5 / 15m):** %.2f / %.2f / %.2f", snap.cpu.loadAverage.one, snap.cpu.loadAverage.five, snap.cpu.loadAverage.fifteen))
        if let temp = snap.thermal.cpuTemperatureCelsius {
            lines.append("- **CPU Temperature:** \(Formatters.temperature(temp, unit: temperatureUnit))")
        }
        lines.append("")

        lines.append("### Memory")
        lines.append("- **Used / Total:** \(Formatters.bytes(snap.memory.usedBytes)) / \(Formatters.bytes(snap.memory.totalBytes, decimals: 0)) (\(Formatters.percent(snap.memory.usagePercent)))")
        lines.append("- **Pressure:** \(snap.memory.pressure.rawValue)")
        lines.append("- **Breakdown:** App \(Formatters.bytes(snap.memory.appBytes)), Wired \(Formatters.bytes(snap.memory.wiredBytes)), Compressed \(Formatters.bytes(snap.memory.compressedBytes)), Cached \(Formatters.bytes(snap.memory.cachedBytes)), Free \(Formatters.bytes(snap.memory.freeBytes))")
        if snap.memory.swapTotalBytes > 0 {
            lines.append("- **Swap:** \(Formatters.bytes(snap.memory.swapUsedBytes)) / \(Formatters.bytes(snap.memory.swapTotalBytes, decimals: 0))")
        } else {
            lines.append("- **Swap:** None")
        }
        lines.append("")

        lines.append("### Thermal & GPU")
        lines.append("- **Thermal State:** \(snap.thermal.level.rawValue)")
        if let gpu = snap.thermal.gpuUtilization {
            lines.append("- **GPU Utilization:** \(Formatters.percent(gpu))")
        }
        lines.append("")

        lines.append("### Storage")
        lines.append("- **Volume:** \(snap.disk.volumeName)")
        lines.append("- **Capacity:** \(Formatters.diskBytes(snap.disk.usedBytes)) used / \(Formatters.diskBytes(snap.disk.totalBytes)) total (\(Formatters.diskBytes(snap.disk.availableBytes)) free, \(Formatters.percent(snap.disk.usagePercent)) used)")
        lines.append("- **Throughput:** Read \(Formatters.bytesPerSecond(snap.disk.readBytesPerSec)), Write \(Formatters.bytesPerSecond(snap.disk.writeBytesPerSec))")
        lines.append("")

        if snap.battery.isPresent {
            lines.append("### Battery & Power")
            let powerState: String
            if snap.battery.isFullyCharged && snap.battery.isPluggedIn {
                powerState = "Fully charged on AC"
            } else if snap.battery.isCharging {
                powerState = snap.battery.timeRemainingMinutes.map { "Charging (\($0) min to full)" } ?? "Charging"
            } else if snap.battery.isPluggedIn {
                powerState = "On AC power"
            } else {
                powerState = snap.battery.timeRemainingMinutes.map { "On battery (\($0) min remaining)" } ?? "On battery"
            }
            lines.append("- **Charge:** \(Formatters.percent(snap.battery.percentage)) — \(powerState)")
            var extras: [String] = []
            if let watts = snap.battery.powerWatts { extras.append("Power \(Formatters.watts(watts))") }
            if let cycles = snap.battery.cycleCount { extras.append("Cycles \(cycles)") }
            if let health = snap.battery.healthPercent { extras.append("Health \(Formatters.percent(health))") }
            if let bTemp = snap.battery.temperatureCelsius { extras.append("Temp \(Formatters.temperature(bTemp, unit: temperatureUnit))") }
            if !extras.isEmpty {
                lines.append("- **Details:** \(extras.joined(separator: ", "))")
            }
            lines.append("")
        }

        lines.append("### Network")
        var netParts = ["Interface \(snap.network.interfaceName)", snap.network.isConnected ? "Connected" : "Offline"]
        if options.includeLocalIP, let ip = snap.network.localIP {
            netParts.append("Local IP \(ip)")
        }
        lines.append("- **Status:** \(netParts.joined(separator: ", "))")
        lines.append("- **Throughput:** Down \(Formatters.bytesPerSecond(snap.network.downloadBytesPerSec)), Up \(Formatters.bytesPerSecond(snap.network.uploadBytesPerSec))")
        lines.append("")

        if options.includeProcesses {
            let cpuProcs = Array(state.topCPUProcesses.prefix(options.maxProcessesPerList))
            let memProcs = Array(state.topMemoryProcesses.prefix(options.maxProcessesPerList))

            if !cpuProcs.isEmpty {
                lines.append("### Top Apps & Processes by CPU")
                for proc in cpuProcs {
                    let metric = String(format: "%.1f%% total (%.1f%% per-core)", proc.normalizedCPUPercent, proc.cpuPercent)
                    lines.append(processLine(proc, metric: metric, includePath: options.includeExecutablePaths))
                }
                lines.append("")
            }

            if !memProcs.isEmpty {
                lines.append("### Top Apps & Processes by Memory (Physical Footprint)")
                for proc in memProcs {
                    lines.append(processLine(proc, metric: Formatters.bytes(proc.memoryBytes, decimals: 1), includePath: options.includeExecutablePaths))
                }
                lines.append("")
            }
        }

        return lines.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines) + "\n"
    }

    private static func processLine(_ proc: ProcessSample, metric: String, includePath: Bool) -> String {
        let label = proc.processCount > 1
            ? "\(proc.name) (\(proc.processCount) processes)"
            : (proc.subtitle.map { "\(proc.name) (\($0))" } ?? proc.name)
        if includePath {
            let path = proc.appBundlePath ?? proc.executablePath
            return "- \(label): \(metric) — PID \(proc.pid) — `\(path)`"
        }
        return "- \(label): \(metric)"
    }
}
