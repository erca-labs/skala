import SwiftUI

struct DashboardSettingsView: View {
    @ObservedObject var preferences: PreferencesStore

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Cards")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    Text("Choose which cards appear in the popover and Overview, their order, and default state.")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.tertiary)

                    VStack(spacing: 0) {
                        ForEach(Array(preferences.config.dashboardCards.enumerated()), id: \.element.id) { index, card in
                            cardRow(index: index, card: card)
                            if index < preferences.config.dashboardCards.count - 1 {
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

                VStack(alignment: .leading, spacing: 8) {
                    Text("Popover & Lists")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Popover width")
                            Spacer()
                            Slider(value: $preferences.config.popoverWidth, in: SkalaConstants.minPopoverWidth...SkalaConstants.maxPopoverWidth, step: 10)
                                .frame(width: 150)
                            Text("\(Int(preferences.config.popoverWidth.rounded())) pt")
                                .font(.system(size: 11.5, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                                .frame(width: 44, alignment: .trailing)
                        }

                        Divider()
                            .opacity(0.45)

                        Toggle("Show app icons in process list", isOn: $preferences.config.showProcessIcons)
                            .toggleStyle(.checkbox)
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
            .padding(20)
        }
    }

    private func cardRow(index: Int, card: DashboardCardConfig) -> some View {
        HStack(spacing: 10) {
            Toggle(
                "",
                isOn: Binding(
                    get: { preferences.config.dashboardCards[index].isEnabled },
                    set: { preferences.config.dashboardCards[index].isEnabled = $0 }
                )
            )
            .labelsHidden()
            .toggleStyle(.checkbox)

            Image(systemName: card.module.symbolName)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(card.isEnabled ? Color.primary : Color.secondary.opacity(0.5))
                .frame(width: 18)

            Text(card.module.title)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(card.isEnabled ? .primary : .secondary)

            Spacer()

            Toggle(
                "Expanded",
                isOn: Binding(
                    get: { preferences.config.dashboardCards[index].isExpandedByDefault },
                    set: { preferences.config.dashboardCards[index].isExpandedByDefault = $0 }
                )
            )
            .toggleStyle(.switch)
            .controlSize(.mini)
            .disabled(!card.isEnabled)

            HStack(spacing: 2) {
                Button {
                    preferences.moveDashboardCard(from: index, direction: -1)
                } label: {
                    Image(systemName: "chevron.up")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .accessibilityLabel("Move \(card.module.title) up")

                Button {
                    preferences.moveDashboardCard(from: index, direction: 1)
                } label: {
                    Image(systemName: "chevron.down")
                        .font(.system(size: 10, weight: .semibold))
                        .frame(width: 20, height: 20)
                }
                .buttonStyle(.borderless)
                .disabled(index == preferences.config.dashboardCards.count - 1)
                .accessibilityLabel("Move \(card.module.title) down")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
