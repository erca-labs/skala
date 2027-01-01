import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Static snapshot prompt builder. Intentionally does NOT subscribe to the 2s live feed,
/// avoiding constant CoreText re-typesetting CPU burn and keeping text selection stable.
struct DiagnosticsView: View {
    let monitor: SystemMonitor
    @ObservedObject var preferences: PreferencesStore

    @State private var capturedState: LiveDataState
    @State private var options = DiagnosticPromptOptions()
    @State private var promptText = ""
    @State private var notice: (text: String, isError: Bool)?

    init(monitor: SystemMonitor, preferences: PreferencesStore) {
        self.monitor = monitor
        self.preferences = preferences
        _capturedState = State(initialValue: monitor.latestState)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            controlsBar
            previewArea
            actionBar
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onAppear {
            rebuildPrompt()
            if capturedState.topCPUProcesses.isEmpty {
                captureFreshSnapshot(showConfirmation: false)
            }
        }
        .onChange(of: options) { _, _ in rebuildPrompt() }
        .onChange(of: preferences.config.temperatureUnit) { _, _ in rebuildPrompt() }
    }

    private func rebuildPrompt() {
        promptText = DiagnosticPromptBuilder.build(
            state: capturedState,
            options: options,
            temperatureUnit: preferences.config.temperatureUnit
        )
    }

    private func captureFreshSnapshot(showConfirmation: Bool) {
        monitor.captureFreshState { state in
            capturedState = state
            rebuildPrompt()
            if showConfirmation {
                showNotice("Snapshot updated.")
            }
        }
    }

    private var controlsBar: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                Text("Goal")
                    .font(.system(size: 12.5))
                    .frame(width: 44, alignment: .leading)

                Picker("", selection: $options.goal) {
                    ForEach(DiagnosticGoal.allCases) { goal in
                        Text(goal.title).tag(goal)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 420)

                Spacer()
            }

            HStack(spacing: 18) {
                Toggle("Include top processes", isOn: $options.includeProcesses)
                    .toggleStyle(.checkbox)
                Toggle("Include local IP", isOn: $options.includeLocalIP)
                    .toggleStyle(.checkbox)
                Toggle("Include file paths", isOn: $options.includeExecutablePaths)
                    .toggleStyle(.checkbox)
                    .disabled(!options.includeProcesses)
                Spacer()
            }
            .font(.system(size: 12))
            .padding(.leading, 56)
        }
    }

    private var previewArea: some View {
        ScrollView {
            Text(promptText)
                .font(.system(size: 11.5, weight: .regular, design: .monospaced))
                .foregroundStyle(.primary.opacity(0.92))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color(nsColor: SkalaTheme.cardSurface))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(Color(nsColor: SkalaTheme.cardBorder), lineWidth: 0.75)
                )
        )
    }

    private var actionBar: some View {
        HStack(spacing: 10) {
            Button("Copy Prompt") {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString(promptText, forType: .string)
                showNotice("Copied to clipboard.")
            }
            .buttonStyle(.borderedProminent)

            Button("Save Markdown…") {
                saveMarkdown()
            }

            Button("Capture Fresh Snapshot") {
                captureFreshSnapshot(showConfirmation: true)
            }

            Spacer()

            if let notice {
                Text(notice.text)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color(nsColor: notice.isError ? SkalaTheme.criticalColor : SkalaTheme.okColor))
            } else {
                Text("Nothing leaves your Mac until you paste it.")
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private func showNotice(_ text: String, isError: Bool = false) {
        notice = (text, isError)
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) {
            if notice?.text == text {
                notice = nil
            }
        }
    }

    private func saveMarkdown() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = "skala-diagnostics.md"
        if panel.runModal() == .OK, let url = panel.url {
            do {
                try promptText.write(to: url, atomically: true, encoding: .utf8)
                showNotice("Saved \(url.lastPathComponent).")
            } catch {
                showNotice("Couldn't save \(url.lastPathComponent).", isError: true)
            }
        }
    }
}
