import Darwin
import Foundation

/// Pure native libproc process sampler (no `/bin/ps` subprocess spawning).
/// Groups helper processes under their outer `.app` bundle and computes both per-core
/// and normalized total-Mac CPU percentages.
final class ProcessCollector {
    private struct ProcEntry {
        let totalTimeNs: UInt64
        let startSec: UInt64
        let startUsec: UInt64
        let path: String
        let name: String
        let subtitle: String?
        let appBundlePath: String?
    }

    private var previousEntries: [Int32: ProcEntry] = [:]
    private var lastSampleTime: UInt64 = 0
    private let timebaseNumer: UInt64
    private let timebaseDenom: UInt64
    private let logicalCores: Double
    private let maxBaselineAgeNs: Double = 10_000_000_000 // Discard stale baselines > 10s

    init() {
        var info = mach_timebase_info_data_t()
        mach_timebase_info(&info)
        self.timebaseNumer = UInt64(info.numer)
        self.timebaseDenom = UInt64(max(1, info.denom))
        self.logicalCores = Double(max(1, ProcessInfo.processInfo.processorCount))
    }

    func resetBaseline() {
        previousEntries.removeAll(keepingCapacity: true)
        lastSampleTime = 0
    }

    static func processStartTime(pid: Int32) -> (sec: UInt64, usec: UInt64)? {
        var bsd = proc_bsdinfo()
        let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
        guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else {
            return nil
        }
        return (bsd.pbi_start_tvsec, bsd.pbi_start_tvusec)
    }

    func sample(limit: Int = 20) -> (topCPU: [ProcessSample], topMemory: [ProcessSample], hasCPUDeltas: Bool) {
        let estimatedCount = proc_listallpids(nil, 0)
        guard estimatedCount > 0 else { return ([], [], false) }

        let capacity = Int(estimatedCount) + 64
        var pids = [pid_t](repeating: 0, count: capacity)
        // proc_listallpids returns a PID COUNT (not bytes) on macOS.
        let pidCount = Int(proc_listallpids(&pids, Int32(capacity * MemoryLayout<pid_t>.stride)))
        guard pidCount > 0 else { return ([], [], false) }
        let count = min(pidCount, pids.count)

        let nowTicks = mach_absolute_time()
        let rawElapsedNs: Double = lastSampleTime > 0
            ? Double((nowTicks &- lastSampleTime) &* timebaseNumer / timebaseDenom)
            : 0
        let hasValidBaseline = rawElapsedNs > 10_000_000 && rawElapsedNs <= maxBaselineAgeNs

        var newEntries: [Int32: ProcEntry] = [:]
        newEntries.reserveCapacity(count)

        var rawSamples: [ProcessSample] = []
        rawSamples.reserveCapacity(count)

        var pathBuffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))

        for i in 0..<count {
            let pid = pids[i]
            guard pid > 0 else { continue }

            var taskInfo = proc_taskinfo()
            let taskSize = Int32(MemoryLayout<proc_taskinfo>.stride)
            guard proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &taskInfo, taskSize) == taskSize else {
                continue
            }

            let totalCpuNs = (taskInfo.pti_total_user &+ taskInfo.pti_total_system) &* timebaseNumer / timebaseDenom

            // Prefer Activity Monitor-matching physical footprint via proc_pid_rusage, fallback to resident size.
            var memoryBytes = taskInfo.pti_resident_size
            var rusage = rusage_info_v4()
            let rusageResult = withUnsafeMutablePointer(to: &rusage) { ptr in
                ptr.withMemoryRebound(to: rusage_info_t?.self, capacity: 1) { rPtr in
                    proc_pid_rusage(pid, RUSAGE_INFO_V4, rPtr)
                }
            }
            if rusageResult == 0 && rusage.ri_phys_footprint > 0 {
                memoryBytes = rusage.ri_phys_footprint
            }

            var bsd = proc_bsdinfo()
            let bsdSize = Int32(MemoryLayout<proc_bsdinfo>.stride)
            guard proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &bsd, bsdSize) == bsdSize else {
                continue
            }
            let startSec = bsd.pbi_start_tvsec
            let startUsec = bsd.pbi_start_tvusec

            let entry: ProcEntry
            if let cached = previousEntries[pid],
               cached.startSec == startSec,
               cached.startUsec == startUsec {
                entry = ProcEntry(
                    totalTimeNs: totalCpuNs,
                    startSec: startSec,
                    startUsec: startUsec,
                    path: cached.path,
                    name: cached.name,
                    subtitle: cached.subtitle,
                    appBundlePath: cached.appBundlePath
                )
            } else {
                let path: String
                let len = proc_pidpath(pid, &pathBuffer, UInt32(pathBuffer.count))
                if len > 0 {
                    path = String(cString: pathBuffer)
                } else {
                    path = withUnsafePointer(to: &bsd.pbi_name) {
                        $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXCOMLEN)) {
                            String(cString: $0)
                        }
                    }
                }
                let (name, subtitle, bundlePath) = Self.displayParts(from: path)
                entry = ProcEntry(
                    totalTimeNs: totalCpuNs,
                    startSec: startSec,
                    startUsec: startUsec,
                    path: path,
                    name: name,
                    subtitle: subtitle,
                    appBundlePath: bundlePath
                )
            }

            newEntries[pid] = entry

            var cpuPercent = 0.0
            if hasValidBaseline,
               let prev = previousEntries[pid],
               prev.startSec == startSec,
               prev.startUsec == startUsec,
               totalCpuNs >= prev.totalTimeNs {
                let deltaNs = Double(totalCpuNs - prev.totalTimeNs)
                cpuPercent = max(0, (deltaNs / rawElapsedNs) * 100.0)
            }

            rawSamples.append(ProcessSample(
                pid: pid,
                name: entry.name,
                subtitle: entry.subtitle,
                executablePath: entry.path,
                appBundlePath: entry.appBundlePath,
                processCount: 1,
                startSec: startSec,
                startUsec: startUsec,
                cpuPercent: cpuPercent,
                normalizedCPUPercent: min(100, cpuPercent / logicalCores),
                memoryBytes: memoryBytes
            ))
        }

        previousEntries = newEntries
        lastSampleTime = nowTicks

        let grouped = Self.groupByApplication(rawSamples, logicalCores: logicalCores)
        let topCPU = Array(grouped.sorted {
            if abs($0.normalizedCPUPercent - $1.normalizedCPUPercent) > 0.05 {
                return $0.normalizedCPUPercent > $1.normalizedCPUPercent
            }
            return $0.memoryBytes > $1.memoryBytes
        }.prefix(limit))
        let topMemory = Array(grouped.sorted { $0.memoryBytes > $1.memoryBytes }.prefix(limit))
        return (topCPU, topMemory, hasValidBaseline)
    }

    private static func groupByApplication(_ samples: [ProcessSample], logicalCores: Double) -> [ProcessSample] {
        var groups: [String: (main: ProcessSample, totalCPU: Double, totalMem: UInt64, count: Int)] = [:]
        var standalone: [ProcessSample] = []
        standalone.reserveCapacity(samples.count / 2)

        for sample in samples {
            guard let bundlePath = sample.appBundlePath else {
                standalone.append(sample)
                continue
            }

            if var existing = groups[bundlePath] {
                existing.totalCPU += sample.cpuPercent
                existing.totalMem &+= sample.memoryBytes
                existing.count += 1
                if isBetterMainProcess(sample, than: existing.main) {
                    existing.main = sample
                }
                groups[bundlePath] = existing
            } else {
                groups[bundlePath] = (main: sample, totalCPU: sample.cpuPercent, totalMem: sample.memoryBytes, count: 1)
            }
        }

        var result = standalone
        result.reserveCapacity(standalone.count + groups.count)
        for (_, group) in groups {
            var item = group.main
            item.cpuPercent = group.totalCPU
            item.normalizedCPUPercent = min(100, group.totalCPU / logicalCores)
            item.memoryBytes = group.totalMem
            item.processCount = group.count
            item.subtitle = group.count > 1 ? "\(group.count) processes" : group.main.subtitle
            result.append(item)
        }
        return result
    }

    /// Prefer the main `.app/Contents/MacOS/<AppName>` executable over helper/framework subprocesses.
    private static func isBetterMainProcess(_ candidate: ProcessSample, than current: ProcessSample) -> Bool {
        let candidateIsMain = candidate.subtitle == nil && !candidate.executablePath.contains("/Frameworks/")
        let currentIsMain = current.subtitle == nil && !current.executablePath.contains("/Frameworks/")
        if candidateIsMain != currentIsMain {
            return candidateIsMain
        }
        return candidate.executablePath.count < current.executablePath.count
    }

    private static func displayParts(from command: String) -> (name: String, subtitle: String?, appBundlePath: String?) {
        let exeName = (command as NSString).lastPathComponent
        // Group by the OUTERMOST `.app/` so helper apps under `Contents/Frameworks/` merge into the parent app.
        if let appRange = command.range(of: ".app/") {
            let bundlePath = String(command[..<appRange.upperBound].dropLast())
            let before = command[..<appRange.lowerBound]
            if let lastSlash = before.lastIndex(of: "/") {
                let appName = String(before[before.index(after: lastSlash)...])
                if !appName.isEmpty {
                    let subtitle = (exeName != appName && !exeName.isEmpty) ? exeName : nil
                    return (appName, subtitle, bundlePath)
                }
            }
        }
        return (exeName, nil, nil)
    }
}
