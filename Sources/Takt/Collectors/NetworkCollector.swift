import Darwin
import Foundation
import SystemConfiguration

final class NetworkCollector {
    private struct InterfaceCounters {
        var rx: UInt32
        var tx: UInt32
    }

    private var lastCounters: [String: InterfaceCounters] = [:]
    private var lastTimestamp: Date?
    private var sessionRx: UInt64 = 0
    private var sessionTx: UInt64 = 0
    private var cachedPrimaryInterface: String?
    private var lastPrimaryCheck: Date = .distantPast

    func resetBaseline() {
        lastCounters.removeAll(keepingCapacity: true)
        lastTimestamp = nil
    }

    func collect() -> NetworkMetrics {
        var metrics = NetworkMetrics()
        let now = Date()

        var ifaddrPtr: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&ifaddrPtr) == 0, let firstAddr = ifaddrPtr else {
            return metrics
        }
        defer { freeifaddrs(ifaddrPtr) }

        var currentCounters: [String: InterfaceCounters] = [:]
        var interfaceIPv4s: [String: String] = [:]
        var upInterfaces: Set<String> = []

        var cursor: UnsafeMutablePointer<ifaddrs>? = firstAddr
        while let addr = cursor {
            defer { cursor = addr.pointee.ifa_next }
            guard let sockAddr = addr.pointee.ifa_addr else { continue }
            let name = String(cString: addr.pointee.ifa_name)
            let flags = Int32(addr.pointee.ifa_flags)
            let isUp = (flags & IFF_UP) != 0
            let isLoopback = (flags & IFF_LOOPBACK) != 0
            guard isUp && !isLoopback else { continue }

            guard name.hasPrefix("en") || name.hasPrefix("pdp_ip") else { continue }
            upInterfaces.insert(name)

            let family = Int32(sockAddr.pointee.sa_family)
            if family == AF_LINK, let data = addr.pointee.ifa_data {
                let networkData = data.assumingMemoryBound(to: if_data.self).pointee
                currentCounters[name] = InterfaceCounters(
                    rx: networkData.ifi_ibytes,
                    tx: networkData.ifi_obytes
                )
            } else if family == AF_INET {
                var hostname = [CChar](repeating: 0, count: Int(NI_MAXHOST))
                if getnameinfo(
                    sockAddr,
                    socklen_t(sockAddr.pointee.sa_len),
                    &hostname,
                    socklen_t(hostname.count),
                    nil,
                    0,
                    NI_NUMERICHOST
                ) == 0 {
                    let ip = String(cString: hostname)
                    if !ip.hasPrefix("169.254.") {
                        interfaceIPv4s[name] = ip
                    }
                }
            }
        }

        if now.timeIntervalSince(lastPrimaryCheck) >= 5.0 || cachedPrimaryInterface == nil {
            lastPrimaryCheck = now
            cachedPrimaryInterface = Self.primaryInterfaceName()
        }

        let activeInterface: String?
        if let primary = cachedPrimaryInterface, upInterfaces.contains(primary) {
            activeInterface = primary
        } else {
            activeInterface = interfaceIPv4s.keys.sorted().first ?? upInterfaces.sorted().first
        }

        metrics.interfaceName = activeInterface ?? "Offline"
        metrics.localIP = activeInterface.flatMap { interfaceIPv4s[$0] }
        metrics.isConnected = activeInterface != nil

        // Per-interface delta with wrapping UInt32 subtraction prevents spikes on reconnect and 32-bit wrap glitches.
        if let prevTime = lastTimestamp {
            let dt = now.timeIntervalSince(prevTime)
            if dt > 0.05 {
                var deltaRx: UInt64 = 0
                var deltaTx: UInt64 = 0
                for (name, curr) in currentCounters {
                    guard let prev = lastCounters[name] else { continue }
                    deltaRx &+= UInt64(curr.rx &- prev.rx)
                    deltaTx &+= UInt64(curr.tx &- prev.tx)
                }
                metrics.downloadBytesPerSec = Double(deltaRx) / dt
                metrics.uploadBytesPerSec = Double(deltaTx) / dt
                sessionRx &+= deltaRx
                sessionTx &+= deltaTx
            }
        }

        lastCounters = currentCounters
        lastTimestamp = now
        metrics.sessionDownloadBytes = sessionRx
        metrics.sessionUploadBytes = sessionTx
        return metrics
    }

    private static func primaryInterfaceName() -> String? {
        guard let store = SCDynamicStoreCreate(nil, "dev.takt.monitor" as CFString, nil, nil) else {
            return nil
        }
        for key in ["State:/Network/Global/IPv4", "State:/Network/Global/IPv6"] {
            if let dict = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
               let iface = dict["PrimaryInterface"] as? String,
               !iface.isEmpty {
                return iface
            }
        }
        return nil
    }
}
