import Foundation
import IOKit
import IOKit.ps

final class BatteryCollector {
    private var cachedDetails = BatteryDetails()
    private var lastDetailsCheck: Date = .distantPast
    private let detailsRefreshInterval: TimeInterval = 30.0

    private struct BatteryDetails {
        var cycleCount: Int?
        var healthPercent: Double?
        var maxCapacityMAh: Int?
        var designCapacityMAh: Int?
        var powerWatts: Double?
        var temperatureCelsius: Double?
    }

    func collect(forceDetails: Bool = false) -> BatteryMetrics {
        var metrics = BatteryMetrics()

        if let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
           let sources = IOPSCopyPowerSourcesList(snapshot)?.takeRetainedValue() as? [CFTypeRef] {
            for source in sources {
                guard let info = IOPSGetPowerSourceDescription(snapshot, source)?.takeUnretainedValue() as? [String: Any],
                      let type = info[kIOPSTypeKey] as? String,
                      type == kIOPSInternalBatteryType else {
                    continue
                }

                metrics.isPresent = true
                let current = (info[kIOPSCurrentCapacityKey] as? NSNumber)?.doubleValue ?? 0
                let maxCap = (info[kIOPSMaxCapacityKey] as? NSNumber)?.doubleValue ?? 100
                metrics.percentage = maxCap > 0 ? min(100, max(0, (current / maxCap) * 100.0)) : 0

                let powerState = info[kIOPSPowerSourceStateKey] as? String
                metrics.isPluggedIn = (powerState == kIOPSACPowerValue)
                metrics.isCharging = (info[kIOPSIsChargingKey] as? Bool) ?? false
                metrics.isFullyCharged = (info[kIOPSIsChargedKey] as? Bool) ?? (metrics.isPluggedIn && metrics.percentage >= 99.5)

                if metrics.isCharging,
                   let toFull = (info[kIOPSTimeToFullChargeKey] as? NSNumber)?.intValue,
                   toFull > 0 {
                    metrics.timeRemainingMinutes = toFull
                } else if !metrics.isPluggedIn,
                          let toEmpty = (info[kIOPSTimeToEmptyKey] as? NSNumber)?.intValue,
                          toEmpty > 0 {
                    metrics.timeRemainingMinutes = toEmpty
                }
                break
            }
        }

        guard metrics.isPresent else { return metrics }

        let now = Date()
        if forceDetails || now.timeIntervalSince(lastDetailsCheck) >= detailsRefreshInterval {
            lastDetailsCheck = now
            cachedDetails = Self.readSmartBatteryDetails()
        } else {
            // Keep live wattage fresh cheaply with single-key reads.
            if let liveWatts = Self.readLivePowerWatts() {
                cachedDetails.powerWatts = liveWatts
            }
        }

        metrics.cycleCount = cachedDetails.cycleCount
        metrics.healthPercent = cachedDetails.healthPercent
        metrics.maxCapacityMAh = cachedDetails.maxCapacityMAh
        metrics.designCapacityMAh = cachedDetails.designCapacityMAh
        metrics.powerWatts = cachedDetails.powerWatts
        metrics.temperatureCelsius = cachedDetails.temperatureCelsius
        return metrics
    }

    private static func readLivePowerWatts() -> Double? {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }

        guard let voltageNum = readNumber(service, key: "Voltage"),
              let ampNum = readNumber(service, key: "InstantAmperage") ?? readNumber(service, key: "Amperage") else {
            return nil
        }
        let watts = (voltageNum.doubleValue * Double(ampNum.int64Value)) / 1_000_000.0
        return watts.isFinite ? watts : nil
    }

    private static func readSmartBatteryDetails() -> BatteryDetails {
        var details = BatteryDetails()
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSmartBattery"))
        guard service != 0 else { return details }
        defer { IOObjectRelease(service) }

        if let cycles = readNumber(service, key: "CycleCount")?.intValue {
            details.cycleCount = cycles
        }

        let design = readNumber(service, key: "DesignCapacity")?.intValue
        let rawMax = readNumber(service, key: "AppleRawMaxCapacity")?.intValue
        let nominalMax = readNumber(service, key: "NominalChargeCapacity")?.intValue
        let reportedMax = readNumber(service, key: "MaxCapacity")?.intValue

        let actualMax: Int?
        if let rawMax, rawMax > 200 {
            actualMax = rawMax
        } else if let nominalMax, nominalMax > 200 {
            actualMax = nominalMax
        } else if let reportedMax, reportedMax > 200 {
            actualMax = reportedMax
        } else {
            actualMax = nil
        }

        details.designCapacityMAh = design
        details.maxCapacityMAh = actualMax
        if let design, design > 0, let actualMax {
            details.healthPercent = min(100, max(0, (Double(actualMax) / Double(design)) * 100.0))
        } else if let reportedMax, reportedMax <= 100, reportedMax > 0 {
            details.healthPercent = Double(reportedMax)
        }

        if let voltageNum = readNumber(service, key: "Voltage"),
           let ampNum = readNumber(service, key: "InstantAmperage") ?? readNumber(service, key: "Amperage") {
            let watts = (voltageNum.doubleValue * Double(ampNum.int64Value)) / 1_000_000.0
            if watts.isFinite {
                details.powerWatts = watts
            }
        }

        // AppleSmartBattery Temperature is in tenths of a Kelvin (deci-Kelvin) on Intel (e.g., 3116 = 38.45°C).
        if let tempRaw = readNumber(service, key: "Temperature")?.doubleValue {
            let celsius = (tempRaw / 10.0) - 273.15
            if celsius > 0 && celsius < 90 {
                details.temperatureCelsius = celsius
            }
        }

        return details
    }

    private static func readNumber(_ service: io_service_t, key: String) -> NSNumber? {
        IORegistryEntryCreateCFProperty(service, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue() as? NSNumber
    }
}
