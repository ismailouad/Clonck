import AppKit
import SwiftUI

struct SwitchGalleryView: View {
    @ObservedObject var appState: AppState
    @State private var selectedCategoryFilter: SwitchCategory?

    private let columns = [
        GridItem(.flexible(), spacing: 12),
        GridItem(.flexible(), spacing: 12)
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Picker("Filter", selection: $selectedCategoryFilter) {
                        Text("All").tag(SwitchCategory?.none)
                        ForEach(SwitchCategory.allCases, id: \.self) { cat in
                            Text(cat.rawValue).tag(SwitchCategory?.some(cat))
                        }
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(maxWidth: 340)

                    Spacer()

                    Button {
                        importFolder()
                    } label: {
                        Label("Import Pack…", systemImage: "folder.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Button {
                        NSWorkspace.shared.open(SwitchCatalog.customPacksRoot())
                    } label: {
                        Image(systemName: "folder")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("Open Custom Packs Folder in Finder")
                }

                ForEach(filteredGroups) { group in
                    VStack(alignment: .leading, spacing: 8) {
                        Text(group.brand)
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(.secondary)

                        LazyVGrid(columns: columns, spacing: 10) {
                            ForEach(group.switches) { profile in
                                switchCard(profile)
                            }
                        }
                    }
                }
            }
            .padding(18)
        }
    }

    private var filteredGroups: [SwitchBrandGroup] {
        guard let filter = selectedCategoryFilter else { return appState.brandGroups }
        return appState.brandGroups.compactMap { group in
            let matches = group.switches.filter { $0.category == filter }
            return matches.isEmpty ? nil : SwitchBrandGroup(brand: group.brand, switches: matches)
        }
    }

    private func switchCard(_ profile: SwitchProfile) -> some View {
        let isSelected = profile.id == appState.selectedSwitchID

        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                SwitchBadgeView(switchProfile: profile, size: 28)

                VStack(alignment: .leading, spacing: 1.5) {
                    HStack(spacing: 5) {
                        Text(profile.name)
                            .font(.system(size: 13, weight: .semibold))
                            .lineLimit(1)
                        if isSelected {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.system(size: 12))
                                .foregroundStyle(Color(red: 0.16, green: 0.72, blue: 0.68))
                        }
                    }
                    Text("\(profile.category.rawValue) • \(profile.pitchCharacter)")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }

                Spacer()

                Button {
                    appState.auditionSwitch(profile)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 10))
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Preview \(profile.name)")
            }

            Text(profile.tagline)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isSelected ? Color(red: 0.16, green: 0.72, blue: 0.68).opacity(0.11) : Color.primary.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(isSelected ? Color(red: 0.16, green: 0.72, blue: 0.68).opacity(0.65) : Color.primary.opacity(0.08), lineWidth: 1)
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            appState.selectSwitch(profile, audition: true)
        }
    }

    private func importFolder() {
        let panel = NSOpenPanel()
        panel.title = "Import Custom Switch Sound Pack"
        panel.message = "Select a folder containing .wav, .caf, or .aiff key sounds."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        if panel.runModal() == .OK, let url = panel.url {
            _ = appState.importCustomSoundPack(from: url)
        }
    }
}
