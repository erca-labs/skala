import AppKit
import SwiftUI

/// Shows exactly what the real status item draws.
private struct LiveMenuBarPreview: View {
    @ObservedObject var feed: LiveFeed
    let config: SkalaConfigData
    let isDarkMenuBar: Bool

    var body: some View {
        Image(nsImage: MenuBarImageRenderer.image(for: MenuBarImageRenderer.displayList(
            snapshot: feed.state.snapshot,
            history: feed.state.history,
            config: config,
            isDarkMenuBar: isDarkMenuBar
        )))
        .foregroundStyle(.primary)
        .padding(.horizontal, 5)
        .accessibilityLabel("Menu bar preview")
    }
}

/// Lightweight label button that builds an `NSMenu` only on click — avoids creating
/// six slow AppKit `NSPopUpButton` controls during initial tab layout.
private struct StyleMenuButton: View {
    let current: MenuBarDisplayStyle
    let options: [MenuBarDisplayStyle]
    let isEnabled: Bool
    let onSelect: (MenuBarDisplayStyle) -> Void

    var body: some View {
        MenuButtonRepresentable(
            title: current.title,
            options: options,
            current: current,
            isEnabled: isEnabled,
            onSelect: onSelect
        )
        .frame(width: 128, height: 22)
    }
}

private struct MenuButtonRepresentable: NSViewRepresentable {
    let title: String
    let options: [MenuBarDisplayStyle]
    let current: MenuBarDisplayStyle
    let isEnabled: Bool
    let onSelect: (MenuBarDisplayStyle) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(options: options, onSelect: onSelect)
    }

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(title: title, target: context.coordinator, action: #selector(Coordinator.openMenu(_:)))
        button.bezelStyle = .rounded
        button.controlSize = .small
        button.font = NSFont.systemFont(ofSize: 11.5, weight: .regular)
        button.alignment = .left
        button.image = NSImage(systemSymbolName: "chevron.up.chevron.down", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 8.5, weight: .semibold))
        button.imagePosition = .imageTrailing
        button.isEnabled = isEnabled
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.options = options
        context.coordinator.current = current
        context.coordinator.onSelect = onSelect
        if button.title != title {
            button.title = title
        }
        button.isEnabled = isEnabled
    }

    final class Coordinator: NSObject {
        var options: [MenuBarDisplayStyle]
        var current: MenuBarDisplayStyle = .iconAndValue
        var onSelect: (MenuBarDisplayStyle) -> Void

        init(options: [MenuBarDisplayStyle], onSelect: @escaping (MenuBarDisplayStyle) -> Void) {
            self.options = options
            self.onSelect = onSelect
        }

        @objc func openMenu(_ sender: NSButton) {
            let menu = NSMenu()
            for style in options {
                let item = NSMenuItem(title: style.title, action: #selector(pick(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = style.rawValue
                item.state = (style == current) ? .on : .off
                menu.addItem(item)
            }
            menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.height + 2), in: sender)
        }

        @objc func pick(_ sender: NSMenuItem) {
            guard let raw = sender.representedObject as? String,
                  let style = MenuBarDisplayStyle(rawValue: raw) else { return }
            onSelect(style)
        }
    }
}

struct MenuBarSettingsView: View {
    @ObservedObject var preferences: PreferencesStore
    let monitor: SystemMonitor
    @Environment(\.colorScheme) private var colorScheme

    private var accentColor: Color {
        Color(nsColor: SkalaTheme(config: preferences.config).primaryAccent)
    }

    private func isPresetActive(_ preset: SkalaPreset) -> Bool {
        switch preset {
        case .minimal: preferences.config.menuBarItems == SkalaConfigData.minimalMenuBarItems
        case .balanced: preferences.config.menuBarItems == SkalaConfigData.balancedMenuBarItems
        case .powerUser: preferences.config.menuBarItems == SkalaConfigData.powerUserMenuBarItems
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                previewCard
                presetStrip
                moduleListCard
                optionsCard
            }
            .padding(20)
        }
    }

    private var previewCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Preview")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack {
                Spacer()
                HStack(spacing: 12) {
                    LiveMenuBarPreview(
                        feed: monitor.previewFeed,
                        config: preferences.config,
                        isDarkMenuBar: colorScheme == .dark
                    )
                    .padding(.vertical, 2)

                    HStack(spacing: 10) {
                        Image(systemName: "wifi")
                        Image(systemName: "magnifyingglass")
                        Image(systemName: "switch.2")
                        Text("10:05")
                            .font(.system(size: 12, weight: .medium, design: .rounded))
                    }
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary.opacity(0.65))
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.06) : Color.black.opacity(0.035))
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
            )
        }
    }

    private var presetStrip: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Presets")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            HStack(spacing: 10) {
                ForEach(SkalaPreset.allCases) { preset in
                    let active = isPresetActive(preset)
                    Button {
                        preferences.apply(preset: preset)
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(preset.title)
                                .font(.system(size: 12, weight: active ? .semibold : .medium))
                                .foregroundStyle(.primary)
                            Text(preset.summary)
                                .font(.system(size: 10.5))
                                .foregroundStyle(.secondary)
                                .lineLimit(2)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(active ? accentColor.opacity(0.12) : Color.primary.opacity(0.025))
                                .overlay(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .strokeBorder(active ? accentColor.opacity(0.5) : Color.primary.opacity(0.08), lineWidth: active ? 1 : 0.5)
                                )
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private var moduleListCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Modules")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(spacing: 0) {
                ForEach(Array(preferences.config.menuBarItems.enumerated()), id: \.element.id) { index, item in
                    menuBarRow(index: index, item: item)
                    if index < preferences.config.menuBarItems.count - 1 {
                        Divider()
                            .padding(.leading, 38)
                            .opacity(0.45)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.025))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
            )
        }
    }

    private func menuBarRow(index: Int, item: MenuBarItemConfig) -> some View {
        HStack(spacing: 10) {
            Toggle(
                "",
                isOn: Binding(
                    get: { preferences.config.menuBarItems[index].isEnabled },
                    set: { preferences.config.menuBarItems[index].isEnabled = $0 }
                )
            )
            .labelsHidden()
            .toggleStyle(.checkbox)

            Image(systemName: item.module.symbolName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(item.isEnabled ? Color.primary : Color.secondary.opacity(0.5))
                .frame(width: 18)

            Text(item.module.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(item.isEnabled ? .primary : .secondary)

            Spacer()

            StyleMenuButton(
                current: item.style,
                options: item.module.availableMenuBarStyles,
                isEnabled: item.isEnabled
            ) { selectedStyle in
                preferences.config.menuBarItems[index].style = selectedStyle
            }

            HStack(spacing: 2) {
                Button {
                    preferences.moveMenuBarItem(from: index, direction: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .accessibilityLabel("Move \(item.module.title) up")

                Button {
                    preferences.moveMenuBarItem(from: index, direction: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index == preferences.config.menuBarItems.count - 1)
                .accessibilityLabel("Move \(item.module.title) down")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private var optionsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Display")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                Toggle("Show units (% symbol)", isOn: $preferences.config.showMenuBarUnits)
                    .toggleStyle(.checkbox)
                Toggle("Colorize values with accent & status colors", isOn: $preferences.config.colorizeMenuBar)
                    .toggleStyle(.checkbox)

                Divider()
                    .opacity(0.45)

                HStack {
                    Text("Item spacing")
                    Spacer()
                    Slider(value: $preferences.config.menuBarSpacing, in: SkalaConstants.minMenuBarSpacing...SkalaConstants.maxMenuBarSpacing, step: 1)
                        .frame(width: 150)
                    Text("\(Int(preferences.config.menuBarSpacing.rounded())) pt")
                        .font(.system(size: 11.5, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 36, alignment: .trailing)
                }
            }
            .font(.system(size: 12.5))
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(0.025))
                    .overlay(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
            )
        }
    }
}
