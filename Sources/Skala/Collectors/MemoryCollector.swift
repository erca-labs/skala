import Darwin
import Foundation

final class MemoryCollector {
    private let hostPort: mach_port_t = mach_host_self()
    private let totalMemory: UInt64 = ProcessInfo.processInfo.physicalMemory
    private let pageSize: UInt64

    init() {
        var pSize: vm_size_t = 0
        host_page_size(hostPort, &pSize)
        self.pageSize = UInt64(pSize)
    }

    deinit {
        mach_port_deallocate(mach_task_self_, hostPort)
    }

    func collect() -> MemoryMetrics {
        var metrics = MemoryMetrics()
        metrics.totalBytes = totalMemory

        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64_data_t>.stride / MemoryLayout<integer_t>.stride)

        let kr = withUnsafeMutablePointer(to: &vmStats) { ptr in
            ptr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }

        if kr == KERN_SUCCESS {
            let internalPages = UInt64(vmStats.internal_page_count)
            let purgeablePages = UInt64(vmStats.purgeable_count)
            let externalPages = UInt64(vmStats.external_page_count)
            let appPages = internalPages > purgeablePages ? internalPages - purgeablePages : 0

            metrics.appBytes = appPages &* pageSize
            metrics.wiredBytes = UInt64(vmStats.wire_count) &* pageSize
            metrics.compressedBytes = UInt64(vmStats.compressor_page_count) &* pageSize
            metrics.cachedBytes = (externalPages &+ purgeablePages) &* pageSize
        }

        var swap = xsw_usage()
        var swapSize = MemoryLayout<xsw_usage>.size
        if sysctlbyname("vm.swapusage", &swap, &swapSize, nil, 0) == 0 {
            metrics.swapTotalBytes = swap.xsu_total
            metrics.swapUsedBytes = swap.xsu_used
        }

        metrics.pressure = Self.memoryPressure(fallbackUsage: metrics.usagePercent)
        return metrics
    }

    private static func memoryPressure(fallbackUsage: Double) -> MemoryPressure {
        var level: Int32 = 0
        var size = MemoryLayout<Int32>.size
        if sysctlbyname("kern.memorystatus_vm_pressure_level", &level, &size, nil, 0) == 0 {
            switch level {
            case 4: return .critical
            case 2: return .warning
            default: return .normal
            }
        }
        if fallbackUsage >= 90 { return .critical }
        if fallbackUsage >= 78 { return .warning }
        return .normal
    }
}
