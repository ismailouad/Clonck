import AppKit
import SwiftUI

struct SwitchDrawerView: View {
    @ObservedObject var appState: AppState
    var onDone: (() -> Void)? = nil
    @State private var hoveredID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Switch Collection")
                    .font(.system(size: 12.5, weight: .semibold))
                Spacer()
                Text("\(appState.switches.count)")
                    .font(.system(size: 10.5, weight: .medium, design: .rounded))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1.5)
                    .background(Capsule().fill(Color.primary.opacity(0.08)))
            }
            .padding(.horizontal, 13)
            .padding(.top, 11)
            .padding(.bottom, 8)

            Divider().opacity(0.45)

            ScrollView(.vertical, showsIndicators: true) {
                VStack(alignment: .leading, spacing: 11) {
                    ForEach(appState.brandGroups) { group in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(group.brand)
                                .font(.system(size: 11, weight: .medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 6)

                            ForEach(group.switches) { profile in
                                switchRow(profile)
                            }
                        }
                    }
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 9)
            }
            .frame(maxHeight: 330)

            Divider().opacity(0.45)

            HStack {
                Button {
                    importCustomPackPanel()
                } label: {
                    Label("Add Custom Pack…", systemImage: "folder.badge.plus")
                        .font(.system(size: 11))
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)

                Spacer()

                Button("Done") {
                    appState.isSwitchDrawerOpen = false
                    onDone?()
                }
                .buttonStyle(.plain)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Color.accentColor)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
        }
        .frame(width: 266)
        .background(VisualEffectView(material: .popover, blendingMode: .behindWindow))
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.white.opacity(0.14), lineWidth: 0.75)
        )
    }

    private func switchRow(_ profile: SwitchProfile) -> some View {
        let isSelected = profile.id == appState.selectedSwitchID
        let isHovered = hoveredID == profile.id

        return HStack(spacing: 8) {
            SwitchBadgeView(switchProfile: profile, size: 20)

            VStack(alignment: .leading, spacing: 0.5) {
                Text(profile.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Text("\(profile.category.rawValue) • \(profile.pitchCharacter)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isSelected {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Color(red: 0.16, green: 0.72, blue: 0.68))
            }

            Button {
                appState.auditionSwitch(profile)
            } label: {
                Image(systemName: "play.fill")
                    .font(.system(size: 8.5))
                    .foregroundStyle(isHovered ? .primary : .secondary)
                    .frame(width: 22, height: 22)
                    .background(
                        Circle()
                            .fill(Color.primary.opacity(isHovered ? 0.13 : 0.06))
                    )
            }
            .buttonStyle(.plain)
            .help("Preview \(profile.name)")
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.09) : (isHovered ? Color.primary.opacity(0.05) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredID = hovering ? profile.id : (hoveredID == profile.id ? nil : hoveredID)
        }
        .onTapGesture {
            appState.selectSwitch(profile, audition: true)
        }
    }

    private func importCustomPackPanel() {
        let panel = NSOpenPanel()
        panel.title = "Choose Custom Switch Sound Folder"
        panel.message = "Select a folder containing .wav, .caf, or .aiff key sound files (e.g. down_0.wav, up_0.wav)."
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        if panel.runModal() == .OK, let url = panel.url {
            _ = appState.importCustomSoundPack(from: url)
        }
    }
}
