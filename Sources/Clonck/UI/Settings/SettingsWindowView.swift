import SwiftUI

enum SettingsTab: String, CaseIterable, Identifiable {
    case general = "General"
    case acoustics = "Acoustics"
    case switches = "Switches"
    case stats = "Stats"
    case appRules = "App Rules"

    var id: String { rawValue }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .acoustics: return "waveform"
        case .switches: return "square.grid.2x2"
        case .stats: return "chart.bar"
        case .appRules: return "app.badge.checkmark"
        }
    }
}

struct SettingsWindowView: View {
    @ObservedObject var appState: AppState
    @State private var selectedTab: SettingsTab = .general

    var body: some View {
        VStack(spacing: 0) {
            // Top bar with Clonck identity + tab pills
            HStack(spacing: 14) {
                HStack(spacing: 9) {
                    KeycapEmblemView(letter: "C", size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Clonck")
                            .font(.system(size: 14, weight: .bold))
                        Text(appState.currentSwitch?.name ?? "Satisfying key sounds")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                    }
                }

                Spacer()

                HStack(spacing: 4) {
                    ForEach(SettingsTab.allCases) { tab in
                        Button {
                            selectedTab = tab
                        } label: {
                            HStack(spacing: 5) {
                                Image(systemName: tab.icon)
                                    .font(.system(size: 11))
                                Text(tab.rawValue)
                                    .font(.system(size: 12, weight: selectedTab == tab ? .semibold : .regular))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(selectedTab == tab ? Color(red: 0.16, green: 0.72, blue: 0.68).opacity(0.16) : Color.clear)
                            )
                            .foregroundStyle(selectedTab == tab ? Color.primary : Color.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(3)
                .background(
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 12)

            Divider()

            Group {
                switch selectedTab {
                case .general:
                    GeneralSettingsView(appState: appState)
                case .acoustics:
                    AcousticStudioView(appState: appState)
                case .switches:
                    SwitchGalleryView(appState: appState)
                case .stats:
                    StatsView(appState: appState, stats: appState.statsTracker)
                case .appRules:
                    AppRulesView(appState: appState)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 720, height: 550)
    }
}
