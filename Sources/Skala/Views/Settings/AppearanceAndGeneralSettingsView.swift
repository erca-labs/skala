import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AppearanceSettingsView: View {
    @ObservedObject var preferences: PreferencesStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                SettingsSectionBox(title: "Theme") {
                    labeledRow("Appearance") {
                        Picker("", selection: $preferences.config.appearance) {
                            ForEach(AppearancePreference.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 240)
                    }

                    Divider().opacity(0.45)

                    labeledRow("Density") {
                        Picker("", selection: $preferences.config.density) {
                            ForEach(DensityMode.allCases) { mode in
                                Text(mode.title).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 240)
                    }
                }

                VStack(alignment: .leading, spacing: 10) {
                    Text("Accent")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 108), spacing: 10)], spacing: 10) {
                        ForEach(AccentPalette.allCases) { palette in
                            let selected = preferences.config.accent == palette
                            let swatchColor = Color(nsColor: SkalaTheme(accent: palette, density: .comfortable).primaryAccent)
                            Button {
                                preferences.config.accent = palette
                            } label: {
                                HStack(spacing: 8) {
                                    Circle()
                                        .fill(swatchColor)
                                        .frame(width: 12, height: 12)
                                        .overlay(
                                            Circle()
                                                .strokeBorder(Color.primary.opacity(0.18), lineWidth: 0.5)
                                        )
                                    Text(palette.title)
                                        .font(.system(size: 12, weight: selected ? .semibold : .medium))
                                    Spacer(minLength: 0)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 8)
                                .background(
                                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                                        .fill(selected ? swatchColor.opacity(0.14) : Color.primary.opacity(0.025))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                                .strokeBorder(selected ? swatchColor.opacity(0.55) : Color.primary.opacity(0.08), lineWidth: selected ? 1.2 : 0.5)
                                        )
                                )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func labeledRow<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .frame(width: 110, alignment: .leading)
            control()
            Spacer()
        }
    }
}

struct GeneralSettingsView: View {
    @ObservedObject var preferences: PreferencesStore
    @State private var configNotice: (text: String, isError: Bool)?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                SettingsSectionBox(title: "Polling") {
                    labeledRow("Update interval") {
                        Picker("", selection: $preferences.config.refreshInterval) {
                            Text("1 second").tag(1.0)
                            Text("2 seconds").tag(2.0)
                            Text("5 seconds").tag(5.0)
                            Text("10 seconds").tag(10.0)
                        }
                        .labelsHidden()
                        .frame(width: 160, alignment: .leading)
                    }
                    Text("Process sampling runs only while Overview or the popover's Processes tab is open. Low Power Mode raises the floor to 5 seconds.")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("Some protected system processes cannot be inspected without elevated privileges.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                SettingsSectionBox(title: "Units & Startup") {
                    labeledRow("Temperature unit") {
                        Picker("", selection: $preferences.config.temperatureUnit) {
                            ForEach(TemperatureUnit.allCases) { unit in
                                Text(unit.title).tag(unit)
                            }
                        }
                        .labelsHidden()
                        .frame(width: 160, alignment: .leading)
                    }

                    Divider().opacity(0.45)

                    Toggle("Launch Skala at login", isOn: Binding(
                        get: { preferences.launchAtLogin },
                        set: { preferences.setLaunchAtLogin($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .font(.system(size: 12.5))

                    Text("Requires running the packaged Skala.app bundle.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }

                SettingsSectionBox(title: "Configuration") {
                    Text("Export or import your menu bar layout, cards, and theme as JSON.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)

                    HStack(spacing: 8) {
                        Button("Copy JSON") {
                            if let json = try? preferences.exportJSON() {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(json, forType: .string)
                                showNotice("Copied to clipboard.")
                            }
                        }

                        Button("Export…") {
                            exportConfigFile()
                        }

                        Button("Import…") {
                            importConfigFile()
                        }

                        Spacer()

                        Button("Reset Defaults") {
                            preferences.resetDefaults()
                        }
                        .foregroundStyle(Color(nsColor: SkalaTheme.criticalColor))
                    }

                    if let configNotice {
                        Text(configNotice.text)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(Color(nsColor: configNotice.isError ? SkalaTheme.criticalColor : SkalaTheme.okColor))
                    }
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text("Skala")
                        .font(.system(size: 12.5, weight: .semibold))
                    Text("Version 0.1.0 · MIT License")
                        .font(.system(size: 11))
                        .foregroundStyle(.secondary)
                    Text("Built with AppKit, SwiftUI, Mach, IOKit, and libproc. No telemetry or external dependencies.")
                        .font(.system(size: 11))
                        .foregroundStyle(.tertiary)
                }
                .padding(.horizontal, 2)
                .padding(.top, 2)
            }
            .padding(20)
        }
    }

    private func labeledRow<Control: View>(_ label: String, @ViewBuilder control: () -> Control) -> some View {
        HStack {
            Text(label)
                .font(.system(size: 12.5))
                .frame(width: 120, alignment: .leading)
            control()
            Spacer()
        }
    }

    private func showNotice(_ message: String, isError: Bool = false) {
        configNotice = (message, isError)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            if configNotice?.text == message {
                configNotice = nil
            }
        }
    }

    private func exportConfigFile() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "skala-config.json"
        if panel.runModal() == .OK, let url = panel.url, let json = try? preferences.exportJSON() {
            do {
                try json.write(to: url, atomically: true, encoding: .utf8)
                showNotice("Saved \(url.lastPathComponent).")
            } catch {
                showNotice("Couldn't save \(url.lastPathComponent).", isError: true)
            }
        }
    }

    private func importConfigFile() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            do {
                let text = try String(contentsOf: url, encoding: .utf8)
                try preferences.importJSON(text)
                showNotice("Imported \(url.lastPathComponent).")
            } catch {
                showNotice("Couldn't read that config file. Your current settings are unchanged.", isError: true)
            }
        }
    }
}

private struct SettingsSectionBox<Content: View>: View {
    let title: String
    @ViewBuilder var content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 10) {
                content()
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(14)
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
