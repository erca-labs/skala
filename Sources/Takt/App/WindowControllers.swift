import AppKit
import Combine

/// Owns the unified Takt window. The window and its whole view tree exist only while open.
@MainActor
final class WindowControllers: NSObject, NSWindowDelegate {
    private static let frameName = "TaktMainWindowV3"

    private var mainWindow: NSWindow?
    private var mainView: MainWindowView?
    private let monitor: SystemMonitor
    private let preferences: PreferencesStore
    private var cancellables: Set<AnyCancellable> = []

    init(monitor: SystemMonitor, preferences: PreferencesStore) {
        self.monitor = monitor
        self.preferences = preferences
        super.init()

        preferences.$config
            .map(\.appearance)
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] appearance in
                self?.mainWindow?.appearance = appearance.nsAppearance
            }
            .store(in: &cancellables)
    }

    func showDashboard() {
        show(section: .overview)
    }

    func showSettings() {
        show(section: .menuBar)
    }

    func show(section: AppSection) {
        let window: NSWindow
        if let existing = mainWindow {
            window = existing
            mainView?.show(section)
        } else {
            window = makeWindow(section: section)
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
        updateFeedVisibility()
    }

    private func makeWindow(section: AppSection) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 1060, height: 640),
            styleMask: [.titled, .closable, .miniaturizable, .resizable],
            backing: .buffered,
            defer: true
        )
        window.title = "Takt"
        window.depthLimit = .twentyfourBitRGB
        window.minSize = NSSize(width: 900, height: 560)
        // ARC owns the window; `windowWillClose` drops it.
        window.isReleasedWhenClosed = false
        window.appearance = preferences.config.appearance.nsAppearance
        window.center()
        window.setFrameAutosaveName(Self.frameName)

        let view = MainWindowView(section: section, monitor: monitor, preferences: preferences) { [weak self] in
            self?.updateFeedVisibility()
        }
        window.contentView = view
        window.delegate = self
        mainWindow = window
        mainView = view
        return window
    }

    private func updateFeedVisibility() {
        guard let window = mainWindow, let view = mainView else {
            monitor.setDashboardOpen(false)
            monitor.setPreviewVisible(false)
            return
        }
        let isShown = window.isVisible && !window.isMiniaturized && window.occlusionState.contains(.visible)
        monitor.setDashboardOpen(isShown && (view.section == .overview || view.section == .diagnostics))
        monitor.setPreviewVisible(isShown && view.section == .menuBar)
    }

    func windowWillClose(_ notification: Notification) {
        guard let window = mainWindow, notification.object as? NSWindow === window else { return }
        window.saveFrame(usingName: Self.frameName)
        // Free the autosave name so a window opened right away can claim it.
        window.setFrameAutosaveName("")
        window.delegate = nil
        mainWindow = nil
        mainView = nil
        updateFeedVisibility()

        // Let the close animation finish with its content intact, then drop the view tree and hand
        // the freed heap pages back to the system.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) {
            window.contentView = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                malloc_zone_pressure_relief(nil, 0)
            }
        }
    }

    func windowDidMiniaturize(_ notification: Notification) {
        updateFeedVisibility()
    }

    func windowDidDeminiaturize(_ notification: Notification) {
        updateFeedVisibility()
    }

    func windowDidChangeOcclusionState(_ notification: Notification) {
        updateFeedVisibility()
    }
}
