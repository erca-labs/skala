import AppKit
import Combine
import ServiceManagement

enum SkalaConstants {
    static let minPopoverWidth: Double = 320
    static let maxPopoverWidth: Double = 440
    static let minRefreshInterval: Double = 1.0
    static let maxRefreshInterval: Double = 10.0
    static let minMenuBarSpacing: Double = 4.0
    static let maxMenuBarSpacing: Double = 16.0
    static let currentConfigSchemaVersion = 1
}

enum MetricModule: String, Codable, CaseIterable, Identifiable {
    case cpu
    case memory
    case network
    case disk
    case battery
    case thermal

    var id: String { rawValue }

    var title: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "Memory"
        case .network: "Network"
        case .disk: "Disk"
        case .battery: "Battery"
        case .thermal: "Thermal & GPU"
        }
    }

    var shortLabel: String {
        switch self {
        case .cpu: "CPU"
        case .memory: "MEM"
        case .network: "NET"
        case .disk: "DSK"
        case .battery: "BAT"
        case .thermal: "THM"
        }
    }

    var symbolName: String {
        switch self {
        case .cpu: "cpu"
        case .memory: "memorychip"
        case .network: "network"
        case .disk: "internaldrive"
        case .battery: "battery.75percent"
        case .thermal: "thermometer.medium"
        }
    }

    var availableMenuBarStyles: [MenuBarDisplayStyle] {
        switch self {
        case .network:
            return [.stackedRates, .compactDown, .iconAndValue]
        case .disk:
            return [.iconAndValue, .valueOnly, .bar, .stackedRates]
        case .thermal:
            return [.iconAndValue, .valueOnly, .dotOnly]
        case .battery:
            return [.iconAndValue, .valueOnly, .bar]
        case .cpu, .memory:
            return [.iconAndValue, .valueOnly, .sparklineAndValue, .sparklineOnly, .bar]
        }
    }
}

enum MenuBarDisplayStyle: String, Codable, CaseIterable, Identifiable {
    case iconAndValue
    case valueOnly
    case sparklineAndValue
    case sparklineOnly
    case bar
    case stackedRates
    case compactDown
    case dotOnly

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iconAndValue: "Icon + Value"
        case .valueOnly: "Value Only"
        case .sparklineAndValue: "Graph + Value"
        case .sparklineOnly: "Graph Only"
        case .bar: "Mini Bar"
        case .stackedRates: "Stacked ↓/↑"
        case .compactDown: "Download Only"
        case .dotOnly: "Status Dot"
        }
    }
}

struct MenuBarItemConfig: Codable, Identifiable, Equatable {
    var module: MetricModule
    var isEnabled: Bool
    var style: MenuBarDisplayStyle

    var id: MetricModule { module }
}

struct DashboardCardConfig: Codable, Identifiable, Equatable {
    var module: MetricModule
    var isEnabled: Bool
    var isExpandedByDefault: Bool

    var id: MetricModule { module }
}

enum AccentPalette: String, Codable, CaseIterable, Identifiable {
    case monochrome
    case cobalt
    case mint
    case amber
    case rose
    case indigo

    var id: String { rawValue }

    var title: String {
        switch self {
        case .monochrome: "Graphite"
        case .cobalt: "Blue"
        case .mint: "Mint"
        case .amber: "Amber"
        case .rose: "Rose"
        case .indigo: "Indigo"
        }
    }
}

enum DensityMode: String, Codable, CaseIterable, Identifiable {
    case compact
    case comfortable

    var id: String { rawValue }

    var title: String {
        switch self {
        case .compact: "Compact"
        case .comfortable: "Comfortable"
        }
    }
}

enum AppearancePreference: String, Codable, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var nsAppearance: NSAppearance? {
        switch self {
        case .system: nil
        case .light: NSAppearance(named: .aqua)
        case .dark: NSAppearance(named: .darkAqua)
        }
    }
}

enum TemperatureUnit: String, Codable, CaseIterable, Identifiable {
    case celsius
    case fahrenheit

    var id: String { rawValue }

    var title: String {
        switch self {
        case .celsius: "Celsius (°C)"
        case .fahrenheit: "Fahrenheit (°F)"
        }
    }
}

enum SkalaPreset: String, CaseIterable, Identifiable {
    case minimal
    case balanced
    case powerUser

    var id: String { rawValue }

    var title: String {
        switch self {
        case .minimal: "Minimal"
        case .balanced: "Balanced"
        case .powerUser: "Power User"
        }
    }

    var summary: String {
        switch self {
        case .minimal: "Quiet CPU % and battery"
        case .balanced: "CPU, Memory, and Network"
        case .powerUser: "Sparklines, RAM, Net, and Battery"
        }
    }
}

struct SkalaConfigData: Codable, Equatable {
    var schemaVersion: Int = SkalaConstants.currentConfigSchemaVersion
    var refreshInterval: Double = 2.0
    var accent: AccentPalette = .cobalt
    var colorizeMenuBar: Bool = false
    var showMenuBarUnits: Bool = true
    var menuBarSpacing: Double = 8.0
    var density: DensityMode = .comfortable
    var appearance: AppearancePreference = .system
    var temperatureUnit: TemperatureUnit = .celsius
    var showProcessIcons: Bool = true
    var popoverWidth: Double = 360.0
    var menuBarItems: [MenuBarItemConfig] = SkalaConfigData.balancedMenuBarItems
    var dashboardCards: [DashboardCardConfig] = SkalaConfigData.defaultDashboardCards

    init() {}

    /// Resilient decoding so adding/removing future keys never wipes user preferences.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        schemaVersion = (try? c.decodeIfPresent(Int.self, forKey: .schemaVersion)) ?? SkalaConstants.currentConfigSchemaVersion
        refreshInterval = (try? c.decodeIfPresent(Double.self, forKey: .refreshInterval)) ?? 2.0
        accent = (try? c.decodeIfPresent(AccentPalette.self, forKey: .accent)) ?? .cobalt
        colorizeMenuBar = (try? c.decodeIfPresent(Bool.self, forKey: .colorizeMenuBar)) ?? false
        showMenuBarUnits = (try? c.decodeIfPresent(Bool.self, forKey: .showMenuBarUnits)) ?? true
        menuBarSpacing = (try? c.decodeIfPresent(Double.self, forKey: .menuBarSpacing)) ?? 8.0
        density = (try? c.decodeIfPresent(DensityMode.self, forKey: .density)) ?? .comfortable
        appearance = (try? c.decodeIfPresent(AppearancePreference.self, forKey: .appearance)) ?? .system
        temperatureUnit = (try? c.decodeIfPresent(TemperatureUnit.self, forKey: .temperatureUnit)) ?? .celsius
        showProcessIcons = (try? c.decodeIfPresent(Bool.self, forKey: .showProcessIcons)) ?? true
        popoverWidth = (try? c.decodeIfPresent(Double.self, forKey: .popoverWidth)) ?? 360.0
        menuBarItems = (try? c.decodeIfPresent([MenuBarItemConfig].self, forKey: .menuBarItems)) ?? Self.balancedMenuBarItems
        dashboardCards = (try? c.decodeIfPresent([DashboardCardConfig].self, forKey: .dashboardCards)) ?? Self.defaultDashboardCards
    }

    /// Pure validator/normalizer preventing malformed imports from crashing or breaking ForEach identity.
    func sanitized() -> SkalaConfigData {
        var copy = self
        copy.schemaVersion = SkalaConstants.currentConfigSchemaVersion

        copy.refreshInterval = Self.clampFinite(
            copy.refreshInterval,
            fallback: 2.0,
            min: SkalaConstants.minRefreshInterval,
            max: SkalaConstants.maxRefreshInterval
        )
        copy.menuBarSpacing = Self.clampFinite(
            copy.menuBarSpacing,
            fallback: 8.0,
            min: SkalaConstants.minMenuBarSpacing,
            max: SkalaConstants.maxMenuBarSpacing
        )
        copy.popoverWidth = Self.clampFinite(
            copy.popoverWidth,
            fallback: 360.0,
            min: SkalaConstants.minPopoverWidth,
            max: SkalaConstants.maxPopoverWidth
        )

        // Deduplicate menu bar items and coerce unsupported styles.
        var seenMenu: Set<MetricModule> = []
        var cleanMenu: [MenuBarItemConfig] = []
        for var item in copy.menuBarItems {
            guard !seenMenu.contains(item.module) else { continue }
            seenMenu.insert(item.module)
            if !item.module.availableMenuBarStyles.contains(item.style) {
                item.style = item.module.availableMenuBarStyles.first ?? .iconAndValue
            }
            cleanMenu.append(item)
        }
        for module in MetricModule.allCases where !seenMenu.contains(module) {
            cleanMenu.append(
                MenuBarItemConfig(
                    module: module,
                    isEnabled: false,
                    style: module.availableMenuBarStyles.first ?? .iconAndValue
                )
            )
        }
        copy.menuBarItems = cleanMenu

        // Deduplicate dashboard cards.
        var seenCards: Set<MetricModule> = []
        var cleanCards: [DashboardCardConfig] = []
        for card in copy.dashboardCards {
            guard !seenCards.contains(card.module) else { continue }
            seenCards.insert(card.module)
            cleanCards.append(card)
        }
        for module in MetricModule.allCases where !seenCards.contains(module) {
            cleanCards.append(DashboardCardConfig(module: module, isEnabled: true, isExpandedByDefault: false))
        }
        copy.dashboardCards = cleanCards

        return copy
    }

    private static func clampFinite(_ value: Double, fallback: Double, min lo: Double, max hi: Double) -> Double {
        guard value.isFinite else { return fallback }
        return Swift.min(hi, Swift.max(lo, value))
    }

    static let balancedMenuBarItems: [MenuBarItemConfig] = [
        MenuBarItemConfig(module: .cpu, isEnabled: true, style: .valueOnly),
        MenuBarItemConfig(module: .battery, isEnabled: true, style: .iconAndValue),
        MenuBarItemConfig(module: .memory, isEnabled: false, style: .bar),
        MenuBarItemConfig(module: .network, isEnabled: false, style: .stackedRates),
        MenuBarItemConfig(module: .disk, isEnabled: false, style: .iconAndValue),
        MenuBarItemConfig(module: .thermal, isEnabled: false, style: .dotOnly),
    ]

    static let minimalMenuBarItems: [MenuBarItemConfig] = [
        MenuBarItemConfig(module: .cpu, isEnabled: true, style: .valueOnly),
        MenuBarItemConfig(module: .battery, isEnabled: true, style: .iconAndValue),
        MenuBarItemConfig(module: .memory, isEnabled: false, style: .iconAndValue),
        MenuBarItemConfig(module: .network, isEnabled: false, style: .stackedRates),
        MenuBarItemConfig(module: .disk, isEnabled: false, style: .iconAndValue),
        MenuBarItemConfig(module: .thermal, isEnabled: false, style: .dotOnly),
    ]

    static let powerUserMenuBarItems: [MenuBarItemConfig] = [
        MenuBarItemConfig(module: .cpu, isEnabled: true, style: .sparklineAndValue),
        MenuBarItemConfig(module: .memory, isEnabled: true, style: .sparklineAndValue),
        MenuBarItemConfig(module: .network, isEnabled: true, style: .stackedRates),
        MenuBarItemConfig(module: .disk, isEnabled: true, style: .bar),
        MenuBarItemConfig(module: .battery, isEnabled: true, style: .iconAndValue),
        MenuBarItemConfig(module: .thermal, isEnabled: true, style: .iconAndValue),
    ]

    static let defaultDashboardCards: [DashboardCardConfig] = [
        DashboardCardConfig(module: .cpu, isEnabled: true, isExpandedByDefault: false),
        DashboardCardConfig(module: .memory, isEnabled: true, isExpandedByDefault: false),
        DashboardCardConfig(module: .network, isEnabled: true, isExpandedByDefault: false),
        DashboardCardConfig(module: .disk, isEnabled: true, isExpandedByDefault: false),
        DashboardCardConfig(module: .battery, isEnabled: true, isExpandedByDefault: false),
        DashboardCardConfig(module: .thermal, isEnabled: true, isExpandedByDefault: false),
    ]
}

@MainActor
final class PreferencesStore: ObservableObject {
    private static let storageKey = "dev.erca.skala.preferences.v1"

    @Published var config: SkalaConfigData {
        didSet {
            scheduleSave()
            onChange?(config)
        }
    }

    @Published var launchAtLogin: Bool = false

    var onChange: ((SkalaConfigData) -> Void)?
    private var saveWorkItem: DispatchWorkItem?

    init() {
        if let data = UserDefaults.standard.data(forKey: Self.storageKey),
           let decoded = try? JSONDecoder().decode(SkalaConfigData.self, from: data) {
            self.config = decoded.sanitized()
        } else {
            self.config = SkalaConfigData().sanitized()
        }
        self.refreshLaunchAtLoginStatus()
    }

    private func scheduleSave() {
        saveWorkItem?.cancel()
        let snapshot = config
        let work = DispatchWorkItem {
            if let data = try? JSONEncoder().encode(snapshot) {
                UserDefaults.standard.set(data, forKey: Self.storageKey)
            }
        }
        saveWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25, execute: work)
    }

    func flushSave() {
        saveWorkItem?.cancel()
        saveWorkItem = nil
        if let data = try? JSONEncoder().encode(config) {
            UserDefaults.standard.set(data, forKey: Self.storageKey)
        }
    }

    func apply(preset: SkalaPreset) {
        var next = config
        switch preset {
        case .minimal:
            next.menuBarItems = SkalaConfigData.minimalMenuBarItems
            next.colorizeMenuBar = false
            next.density = .compact
        case .balanced:
            next.menuBarItems = SkalaConfigData.balancedMenuBarItems
            next.density = .comfortable
        case .powerUser:
            next.menuBarItems = SkalaConfigData.powerUserMenuBarItems
            next.colorizeMenuBar = true
            next.density = .compact
        }
        config = next.sanitized()
    }

    func resetDefaults() {
        config = SkalaConfigData().sanitized()
    }

    func moveMenuBarItem(from index: Int, direction: Int) {
        let target = index + direction
        guard config.menuBarItems.indices.contains(index),
              config.menuBarItems.indices.contains(target) else { return }
        config.menuBarItems.swapAt(index, target)
    }

    func moveDashboardCard(from index: Int, direction: Int) {
        let target = index + direction
        guard config.dashboardCards.indices.contains(index),
              config.dashboardCards.indices.contains(target) else { return }
        config.dashboardCards.swapAt(index, target)
    }

    func exportJSON() throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config.sanitized())
        return String(data: data, encoding: .utf8) ?? "{}"
    }

    func importJSON(_ json: String) throws {
        guard let data = json.data(using: .utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        let decoded = try JSONDecoder().decode(SkalaConfigData.self, from: data)
        config = decoded.sanitized()
    }

    func refreshLaunchAtLoginStatus() {
        if #available(macOS 13.0, *) {
            launchAtLogin = SMAppService.mainApp.status == .enabled
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        guard #available(macOS 13.0, *) else { return }
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginStatus()
        } catch {
            refreshLaunchAtLoginStatus()
        }
    }
}
