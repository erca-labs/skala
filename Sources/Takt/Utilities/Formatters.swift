import Foundation

enum Formatters {
    static func percent(_ value: Double, decimals: Int = 0) -> String {
        let clamped = max(0, min(100, value.isFinite ? value : 0))
        if decimals == 0 {
            return "\(Int(clamped.rounded()))%"
        }
        return String(format: "%.\(decimals)f%%", clamped)
    }

    static func compactPercent(_ value: Double) -> String {
        let clamped = max(0, min(100, value.isFinite ? value : 0))
        return "\(Int(clamped.rounded()))"
    }

    static func bytes(_ bytes: UInt64, decimals: Int = 1) -> String {
        let value = Double(bytes)
        let gb = 1_073_741_824.0
        let tb = gb * 1024.0
        let mb = 1_048_576.0
        let kb = 1024.0

        if value >= tb {
            return String(format: "%.\(decimals)f TB", value / tb)
        } else if value >= gb {
            return String(format: "%.\(decimals)f GB", value / gb)
        } else if value >= mb {
            return String(format: "%.\(decimals == 0 ? 0 : 0)f MB", value / mb)
        } else if value >= kb {
            return String(format: "%.0f KB", value / kb)
        } else {
            return "\(bytes) B"
        }
    }

    static func diskBytes(_ bytes: UInt64) -> String {
        let value = Double(bytes)
        let tb = 1_000_000_000_000.0
        let gb = 1_000_000_000.0
        let mb = 1_000_000.0

        if value >= tb {
            return String(format: "%.2f TB", value / tb)
        } else if value >= gb {
            return String(format: "%.0f GB", value / gb)
        } else {
            return String(format: "%.0f MB", value / mb)
        }
    }

    static func bytesPerSecond(_ bps: Double, compact: Bool = false) -> String {
        let v = max(0, bps.isFinite ? bps : 0)
        let gb = 1_073_741_824.0
        let mb = 1_048_576.0
        let kb = 1024.0

        if v >= gb {
            return String(format: compact ? "%.1fG" : "%.1f GB/s", v / gb)
        } else if v >= mb {
            let fmt = v >= 10 * mb ? "%.0f" : "%.1f"
            return String(format: compact ? "\(fmt)M" : "\(fmt) MB/s", v / mb)
        } else if v >= kb {
            return String(format: compact ? "%.0fK" : "%.0f KB/s", v / kb)
        } else if compact {
            return v < 10 ? "0K" : String(format: "%.0fB", v)
        } else {
            return String(format: "%.0f B/s", v)
        }
    }

    static func duration(minutes: Int) -> String {
        guard minutes >= 0 else { return "Calculating" }
        let h = minutes / 60
        let m = minutes % 60
        if h > 0 {
            return String(format: "%d:%02d", h, m)
        }
        return "\(m)m"
    }

    static func uptime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 {
            return "\(days)d \(hours)h"
        } else if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    static func temperature(_ celsius: Double, unit: TemperatureUnit) -> String {
        switch unit {
        case .celsius:
            return String(format: "%.0f°C", celsius)
        case .fahrenheit:
            return String(format: "%.0f°F", celsius * 9.0 / 5.0 + 32.0)
        }
    }

    static func watts(_ watts: Double) -> String {
        String(format: "%.1f W", abs(watts))
    }
}
