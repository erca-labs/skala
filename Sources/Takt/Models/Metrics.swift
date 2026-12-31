import Foundation

struct CPUMetrics: Sendable {
    var totalUsage: Double = 0
    var userUsage: Double = 0
    var systemUsage: Double = 0
    var idleUsage: Double = 100
    var coreUsages: [Double] = []
    var loadAverage: (one: Double, five: Double, fifteen: Double) = (0, 0, 0)
    var physicalCores: Int = 0
    var logicalCores: Int = 0
    var modelName: String = "Mac"
}

enum MemoryPressure: String, Sendable {
    case normal = "Normal"
    case warning = "Elevated"
    case critical = "Critical"
}

struct MemoryMetrics: Sendable {
    var totalBytes: UInt64 = 0
    var appBytes: UInt64 = 0
    var wiredBytes: UInt64 = 0
    var compressedBytes: UInt64 = 0
    var cachedBytes: UInt64 = 0
    var swapUsedBytes: UInt64 = 0
    var swapTotalBytes: UInt64 = 0
    var pressure: MemoryPressure = .normal

    var usedBytes: UInt64 {
        min(totalBytes, appBytes &+ wiredBytes &+ compressedBytes)
    }

    var freeBytes: UInt64 {
        totalBytes > usedBytes ? totalBytes - usedBytes : 0
    }

    var usageFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    var usagePercent: Double {
        usageFraction * 100.0
    }
}

struct DiskMetrics: Sendable {
    var volumeName: String = "Macintosh HD"
    var totalBytes: UInt64 = 0
    var usedBytes: UInt64 = 0
    var availableBytes: UInt64 = 0
    var readBytesPerSec: Double = 0
    var writeBytesPerSec: Double = 0

    var usageFraction: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(usedBytes) / Double(totalBytes)))
    }

    var usagePercent: Double {
        usageFraction * 100.0
    }
}

struct NetworkMetrics: Sendable {
    var interfaceName: String = "—"
    var localIP: String? = nil
    var downloadBytesPerSec: Double = 0
    var uploadBytesPerSec: Double = 0
    var sessionDownloadBytes: UInt64 = 0
    var sessionUploadBytes: UInt64 = 0
    var isConnected: Bool = false
}

struct BatteryMetrics: Sendable {
    var isPresent: Bool = false
    var percentage: Double = 0
    var isCharging: Bool = false
    var isPluggedIn: Bool = false
    var isFullyCharged: Bool = false
    var timeRemainingMinutes: Int? = nil
    var cycleCount: Int? = nil
    var healthPercent: Double? = nil
    var maxCapacityMAh: Int? = nil
    var designCapacityMAh: Int? = nil
    var powerWatts: Double? = nil
    var temperatureCelsius: Double? = nil
}

enum ThermalLevel: String, Sendable {
    case nominal = "Nominal"
    case fair = "Warm"
    case serious = "High"
    case critical = "Critical"
}

struct ThermalMetrics: Sendable {
    var level: ThermalLevel = .nominal
    var gpuUtilization: Double? = nil
    var cpuTemperatureCelsius: Double? = nil
}

struct ProcessSample: Identifiable, Sendable, Equatable {
    var id: Int32 { pid }
    var pid: Int32
    var name: String
    var subtitle: String? = nil
    var executablePath: String
    var appBundlePath: String? = nil
    var processCount: Int = 1
    var startSec: UInt64 = 0
    var startUsec: UInt64 = 0
    /// Per-core CPU % (Activity Monitor scale, 0…100 × logicalCores).
    var cpuPercent: Double
    /// Total Mac CPU % (0…100, matching the CPU card).
    var normalizedCPUPercent: Double = 0
    var memoryBytes: UInt64
}

struct SystemSnapshot: Sendable {
    var timestamp: Date = Date()
    var cpu: CPUMetrics = CPUMetrics()
    var memory: MemoryMetrics = MemoryMetrics()
    var disk: DiskMetrics = DiskMetrics()
    var network: NetworkMetrics = NetworkMetrics()
    var battery: BatteryMetrics = BatteryMetrics()
    var thermal: ThermalMetrics = ThermalMetrics()
    var uptimeSeconds: TimeInterval = 0
    var hostName: String = ""
    var macModel: String = "Mac"
}

struct MetricHistory: Sendable {
    let capacity: Int
    private(set) var cpuTotal: [Double] = []
    private(set) var cpuUser: [Double] = []
    private(set) var cpuSystem: [Double] = []
    private(set) var memoryPercent: [Double] = []
    private(set) var diskRead: [Double] = []
    private(set) var diskWrite: [Double] = []
    private(set) var netDown: [Double] = []
    private(set) var netUp: [Double] = []
    private(set) var gpu: [Double] = []

    init(capacity: Int = 60) {
        self.capacity = capacity
    }

    mutating func append(_ snapshot: SystemSnapshot) {
        push(&cpuTotal, snapshot.cpu.totalUsage)
        push(&cpuUser, snapshot.cpu.userUsage)
        push(&cpuSystem, snapshot.cpu.systemUsage)
        push(&memoryPercent, snapshot.memory.usagePercent)
        push(&diskRead, snapshot.disk.readBytesPerSec)
        push(&diskWrite, snapshot.disk.writeBytesPerSec)
        push(&netDown, snapshot.network.downloadBytesPerSec)
        push(&netUp, snapshot.network.uploadBytesPerSec)
        if let gpuUtil = snapshot.thermal.gpuUtilization {
            push(&gpu, gpuUtil)
        }
    }

    private func push(_ buffer: inout [Double], _ value: Double) {
        buffer.append(value.isFinite ? max(0, value) : 0)
        if buffer.count > capacity {
            buffer.removeFirst(buffer.count - capacity)
        }
    }
}
