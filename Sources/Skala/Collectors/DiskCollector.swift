import Foundation
import IOKit

final class DiskCollector {
    private var lastReadBytes: UInt64?
    private var lastWriteBytes: UInt64?
    private var lastTimestamp: Date?

    private var cachedVolumeName: String = "Macintosh HD"
    private var cachedTotalBytes: UInt64 = 0
    private var cachedAvailableBytes: UInt64 = 0
    private var cachedUsedBytes: UInt64 = 0
    private var lastCapacityCheck: Date = .distantPast
    private let capacityRefreshInterval: TimeInterval = 30.0

    private var dataURL: URL = {
        FileManager.default.fileExists(atPath: "/System/Volumes/Data")
            ? URL(fileURLWithPath: "/System/Volumes/Data")
            : URL(fileURLWithPath: "/")
    }()

    func resetBaseline() {
        lastReadBytes = nil
        lastWriteBytes = nil
        lastTimestamp = nil
    }

    func collect(includeThroughput: Bool = true) -> DiskMetrics {
        var metrics = DiskMetrics()

        let now = Date()
        if now.timeIntervalSince(lastCapacityCheck) >= capacityRefreshInterval {
            lastCapacityCheck = now
            // Clear cached URL resource values so APFS capacity updates reflect real disk changes.
            dataURL.removeAllCachedResourceValues()
            if let values = try? dataURL.resourceValues(forKeys: [
                .volumeNameKey,
                .volumeTotalCapacityKey,
                .volumeAvailableCapacityForImportantUsageKey,
                .volumeAvailableCapacityKey
            ]) {
                cachedVolumeName = values.volumeName ?? "Macintosh HD"
                let total = UInt64(max(0, values.volumeTotalCapacity ?? 0))
                let available: UInt64
                if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 {
                    available = UInt64(important)
                } else {
                    available = UInt64(max(0, values.volumeAvailableCapacity ?? 0))
                }
                cachedTotalBytes = total
                cachedAvailableBytes = min(total, available)
                cachedUsedBytes = total > cachedAvailableBytes ? total - cachedAvailableBytes : 0
            }
        }

        metrics.volumeName = cachedVolumeName
        metrics.totalBytes = cachedTotalBytes
        metrics.availableBytes = cachedAvailableBytes
        metrics.usedBytes = cachedUsedBytes

        if includeThroughput {
            let (readTotal, writeTotal) = Self.ioBlockStorageTotals()

            if let prevRead = lastReadBytes,
               let prevWrite = lastWriteBytes,
               let prevTime = lastTimestamp {
                let dt = now.timeIntervalSince(prevTime)
                if dt > 0.05 {
                    let dRead = readTotal >= prevRead ? readTotal - prevRead : 0
                    let dWrite = writeTotal >= prevWrite ? writeTotal - prevWrite : 0
                    metrics.readBytesPerSec = Double(dRead) / dt
                    metrics.writeBytesPerSec = Double(dWrite) / dt
                }
            }

            lastReadBytes = readTotal
            lastWriteBytes = writeTotal
            lastTimestamp = now
        }

        return metrics
    }

    private static func ioBlockStorageTotals() -> (read: UInt64, write: UInt64) {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOBlockStorageDriver"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return (0, 0)
        }
        defer { IOObjectRelease(iterator) }

        var totalRead: UInt64 = 0
        var totalWrite: UInt64 = 0

        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let statsCF = IORegistryEntryCreateCFProperty(service, "Statistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let stats = statsCF as? [String: Any] else {
                continue
            }
            if let r = stats["Bytes (Read)"] as? NSNumber {
                totalRead &+= r.uint64Value
            }
            if let w = stats["Bytes (Write)"] as? NSNumber {
                totalWrite &+= w.uint64Value
            }
        }

        return (totalRead, totalWrite)
    }
}
