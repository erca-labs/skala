import Darwin
import Foundation

final class CPUCollector {
    private let hostPort: mach_port_t = mach_host_self()
    private var previousTicks: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)] = []
    private let modelName: String
    private let physicalCores: Int
    private let logicalCores: Int

    init() {
        self.modelName = Self.sysctlString("machdep.cpu.brand_string")
            ?? Self.sysctlString("hw.model")
            ?? "Mac"
        self.physicalCores = Self.sysctlInt("hw.physicalcpu").map(Int.init) ?? 1
        self.logicalCores = Self.sysctlInt("hw.logicalcpu").map(Int.init) ?? ProcessInfo.processInfo.processorCount
    }

    deinit {
        mach_port_deallocate(mach_task_self_, hostPort)
    }

    func collect() -> CPUMetrics {
        var numCPUs: natural_t = 0
        var cpuInfo: processor_info_array_t?
        var numCPUInfo: mach_msg_type_number_t = 0

        let result = host_processor_info(
            hostPort,
            PROCESSOR_CPU_LOAD_INFO,
            &numCPUs,
            &cpuInfo,
            &numCPUInfo
        )

        var metrics = CPUMetrics()
        metrics.modelName = modelName
        metrics.physicalCores = physicalCores
        metrics.logicalCores = logicalCores
        metrics.loadAverage = Self.loadAverage()

        guard result == KERN_SUCCESS, let cpuInfo else {
            return metrics
        }

        defer {
            let size = vm_size_t(numCPUInfo) * vm_size_t(MemoryLayout<integer_t>.stride)
            vm_deallocate(mach_task_self_, vm_address_t(bitPattern: cpuInfo), size)
        }

        var currentTicks: [(user: UInt64, system: UInt64, idle: UInt64, nice: UInt64)] = []
        currentTicks.reserveCapacity(Int(numCPUs))

        for i in 0..<Int(numCPUs) {
            let offset = i * Int(CPU_STATE_MAX)
            let user = UInt64(UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_USER)]))
            let system = UInt64(UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_SYSTEM)]))
            let idle = UInt64(UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_IDLE)]))
            let nice = UInt64(UInt32(bitPattern: cpuInfo[offset + Int(CPU_STATE_NICE)]))
            currentTicks.append((user: user, system: system, idle: idle, nice: nice))
        }

        if previousTicks.count == currentTicks.count && !previousTicks.isEmpty {
            var totalUser: Double = 0
            var totalSys: Double = 0
            var totalIdle: Double = 0
            var totalAll: Double = 0
            var perCore: [Double] = []
            perCore.reserveCapacity(currentTicks.count)

            for i in 0..<currentTicks.count {
                let dUser = currentTicks[i].user >= previousTicks[i].user ? currentTicks[i].user - previousTicks[i].user : 0
                let dNice = currentTicks[i].nice >= previousTicks[i].nice ? currentTicks[i].nice - previousTicks[i].nice : 0
                let dSys = currentTicks[i].system >= previousTicks[i].system ? currentTicks[i].system - previousTicks[i].system : 0
                let dIdle = currentTicks[i].idle >= previousTicks[i].idle ? currentTicks[i].idle - previousTicks[i].idle : 0

                let userSum = Double(dUser + dNice)
                let sysSum = Double(dSys)
                let idleSum = Double(dIdle)
                let all = userSum + sysSum + idleSum

                totalUser += userSum
                totalSys += sysSum
                totalIdle += idleSum
                totalAll += all

                let coreUsage = all > 0 ? ((userSum + sysSum) / all) * 100.0 : 0
                perCore.append(min(100, max(0, coreUsage)))
            }

            if totalAll > 0 {
                metrics.userUsage = (totalUser / totalAll) * 100.0
                metrics.systemUsage = (totalSys / totalAll) * 100.0
                metrics.idleUsage = (totalIdle / totalAll) * 100.0
                metrics.totalUsage = min(100, max(0, metrics.userUsage + metrics.systemUsage))
            }
            metrics.coreUsages = perCore
        } else {
            metrics.coreUsages = Array(repeating: 0, count: currentTicks.count)
        }

        previousTicks = currentTicks
        return metrics
    }

    private static func loadAverage() -> (Double, Double, Double) {
        var averages = [Double](repeating: 0, count: 3)
        let count = getloadavg(&averages, 3)
        if count == 3 {
            return (averages[0], averages[1], averages[2])
        }
        return (0, 0, 0)
    }

    static func sysctlString(_ name: String) -> String? {
        var size: size_t = 0
        guard sysctlbyname(name, nil, &size, nil, 0) == 0, size > 1 else { return nil }
        var buffer = [CChar](repeating: 0, count: size)
        guard sysctlbyname(name, &buffer, &size, nil, 0) == 0 else { return nil }
        let trimmed = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func sysctlInt(_ name: String) -> Int64? {
        var value: Int64 = 0
        var size = MemoryLayout<Int64>.size
        if sysctlbyname(name, &value, &size, nil, 0) == 0 {
            return value
        }
        var value32: Int32 = 0
        var size32 = MemoryLayout<Int32>.size
        if sysctlbyname(name, &value32, &size32, nil, 0) == 0 {
            return Int64(value32)
        }
        return nil
    }
}
