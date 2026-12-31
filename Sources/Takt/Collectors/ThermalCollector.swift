import Foundation
import IOKit

final class ThermalCollector {
    private let smc = SMCReader()

    func collect(includeGPU: Bool = true, includeSMC: Bool = true) -> ThermalMetrics {
        var metrics = ThermalMetrics()
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: metrics.level = .nominal
        case .fair: metrics.level = .fair
        case .serious: metrics.level = .serious
        case .critical: metrics.level = .critical
        @unknown default: metrics.level = .nominal
        }

        if includeGPU {
            metrics.gpuUtilization = Self.gpuUtilization()
        }
        if includeSMC {
            metrics.cpuTemperatureCelsius = smc.readCPUTemperature()
        }
        return metrics
    }

    private static func gpuUtilization() -> Double? {
        var iterator: io_iterator_t = 0
        guard let matching = IOServiceMatching("IOAccelerator"),
              IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return nil
        }
        defer { IOObjectRelease(iterator) }

        var maxUtil: Double?
        var service = IOIteratorNext(iterator)
        while service != 0 {
            defer {
                IOObjectRelease(service)
                service = IOIteratorNext(iterator)
            }
            guard let statsCF = IORegistryEntryCreateCFProperty(service, "PerformanceStatistics" as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue(),
                  let stats = statsCF as? [String: Any] else {
                continue
            }

            let candidateKeys = [
                "Device Utilization %",
                "GPU Activity(%)",
                "Renderer Utilization %"
            ]
            for key in candidateKeys {
                if let num = stats[key] as? NSNumber {
                    let value = min(100, max(0, num.doubleValue))
                    maxUtil = max(maxUtil ?? 0, value)
                    break
                }
            }
        }
        return maxUtil
    }
}

/// Best-effort read-only AppleSMC temperature reader (no root required on Intel Macs).
/// Struct layout matches C's 80-byte `SMCKeyData_t` exactly.
final class SMCReader {
    struct SMCKeyDataVers {
        var major: UInt8 = 0
        var minor: UInt8 = 0
        var build: UInt8 = 0
        var reserved: UInt8 = 0
        var release: UInt16 = 0
    }

    struct SMCKeyDataPLimitData {
        var version: UInt16 = 0
        var length: UInt16 = 0
        var cpuPLimit: UInt32 = 0
        var gpuPLimit: UInt32 = 0
        var memPLimit: UInt32 = 0
    }

    struct SMCKeyDataKeyInfo {
        var dataSize: UInt32 = 0
        var dataType: UInt32 = 0
        var dataAttributes: UInt8 = 0
    }

    struct SMCKeyData {
        var key: UInt32 = 0
        var vers = SMCKeyDataVers()
        var pLimitData = SMCKeyDataPLimitData()
        var keyInfo = SMCKeyDataKeyInfo()
        var padding: UInt16 = 0 // Matches C tail padding so data8 sits at offset 42 and stride == 80.
        var result: UInt8 = 0
        var status: UInt8 = 0
        var data8: UInt8 = 0
        var data32: UInt32 = 0
        var bytes: (
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
            UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
        ) = (
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0,
            0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0
        )
    }

    static let expectedStructStride = 80

    private var connection: io_connect_t = 0
    private var resolvedKey: String?
    private var resolvedKeyInfo: SMCKeyDataKeyInfo?
    private var didProbe = false

    // Prefer CPU die/core sensors over TC0P proximity sensor.
    private let candidateKeys = ["TC0E", "TC0F", "TC0D", "TC0P", "Tp09", "Tp0T", "TC1C", "TC2C"]

    init() {
        assert(MemoryLayout<SMCKeyData>.stride == Self.expectedStructStride, "SMCKeyData stride must be 80 bytes")
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return }
        defer { IOObjectRelease(service) }
        var conn: io_connect_t = 0
        if IOServiceOpen(service, mach_task_self_, 0, &conn) == KERN_SUCCESS {
            self.connection = conn
        }
    }

    deinit {
        if connection != 0 {
            IOServiceClose(connection)
        }
    }

    func readCPUTemperature() -> Double? {
        guard connection != 0 else { return nil }

        if !didProbe {
            didProbe = true
            for key in candidateKeys {
                if let info = fetchKeyInfo(key),
                   let value = readTemperatureKey(key, info: info),
                   value >= 15, value <= 115 {
                    resolvedKey = key
                    resolvedKeyInfo = info
                    return value
                }
            }
            return nil
        }

        guard let key = resolvedKey, let info = resolvedKeyInfo else { return nil }
        guard let value = readTemperatureKey(key, info: info), value >= 15, value <= 115 else {
            return nil
        }
        return value
    }

    private func fetchKeyInfo(_ key: String) -> SMCKeyDataKeyInfo? {
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = Self.fourCharCode(key)
        input.data8 = 9 // kSMCGetKeyInfo
        guard callSMC(&input, &output), output.result == 0, output.keyInfo.dataSize > 0 else {
            return nil
        }
        return output.keyInfo
    }

    private func readTemperatureKey(_ key: String, info: SMCKeyDataKeyInfo) -> Double? {
        var input = SMCKeyData()
        var output = SMCKeyData()
        input.key = Self.fourCharCode(key)
        input.keyInfo.dataSize = info.dataSize
        input.data8 = 5 // kSMCReadKey
        guard callSMC(&input, &output), output.result == 0 else {
            return nil
        }

        let sp78 = Self.fourCharCode("sp78")
        let flt = Self.fourCharCode("flt ")

        if info.dataType == sp78 && info.dataSize == 2 {
            let raw = (Int16(output.bytes.0) << 8) | Int16(output.bytes.1)
            return Double(raw) / 256.0
        } else if info.dataType == flt && info.dataSize == 4 {
            let bits = UInt32(output.bytes.0)
                | (UInt32(output.bytes.1) << 8)
                | (UInt32(output.bytes.2) << 16)
                | (UInt32(output.bytes.3) << 24)
            return Double(Float(bitPattern: bits))
        }
        return nil
    }

    private func callSMC(_ input: inout SMCKeyData, _ output: inout SMCKeyData) -> Bool {
        let inputSize = MemoryLayout<SMCKeyData>.stride
        var outputSize = MemoryLayout<SMCKeyData>.stride
        let kr = IOConnectCallStructMethod(
            connection,
            2, // KERNEL_INDEX_SMC
            &input,
            inputSize,
            &output,
            &outputSize
        )
        return kr == KERN_SUCCESS
    }

    private static func fourCharCode(_ string: String) -> UInt32 {
        var result: UInt32 = 0
        for byte in string.utf8.prefix(4) {
            result = (result << 8) | UInt32(byte)
        }
        return result
    }
}
