import SwiftUI

struct MenuBarPopoverView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var stats: TypingStatsTracker
    var onToggleSwitchDrawer: () -> Void
    var onOpenSettings: () -> Void
    var onQuit: () -> Void

    @State private var hoveredSwitchID: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            headerSection
                .padding(.horizontal, 14)
                .padding(.top, 12)
                .padding(.bottom, 10)

            if !(appState.isAccessibilityGranted && appState.isEventTapActive) {
                accessibilityBanner
                    .padding(.horizontal, 12)
                    .padding(.bottom, 10)
            }

            if appState.isSuppressedByExcludedApp, let appName = appState.activeExcludedAppName {
                excludedAppBanner(appName: appName)
                    .padding(.horizontal, 12)
                    .padding(.bottom, 8)
            }

            Divider().opacity(0.45)

            soundSection
                .padding(.horizontal, 14)
                .padding(.vertical, 10)

            Divider().opacity(0.45)

            switchesSection
                .padding(.horizontal, 10)
                .padding(.vertical, 10)

            Divider().opacity(0.45)

            footerSection
                .padding(.horizontal, 10)
                .padding(.top, 8)
                .padding(.bottom, 10)
        }
        .frame(width: 274)
        .background(VisualEffectView(material: .popover, blendingMode: .behindWindow))
    }

    private var headerSection: some View {
        HStack(spacing: 9) {
            KeycapEmblemView(letter: "C", size: 22)
                .opacity(appState.isEnabled ? 1.0 : 0.55)

            VStack(alignment: .leading, spacing: 1) {
                Text("Clonck")
                    .font(.system(size: 13.5, weight: .semibold))
                let captureActive = appState.isAccessibilityGranted && appState.isEventTapActive
                let statusText = !captureActive
                    ? "Needs Access"
                    : (appState.isEnabled ? "Active" : "Muted")
                if appState.settings.hotkeyEnabled {
                    Text("\(statusText) • \(appState.toggleHotkey.displayString)")
                        .font(.system(size: 10))
                        .foregroundStyle(captureActive ? AnyShapeStyle(.secondary) : AnyShapeStyle(.orange))
                } else if !captureActive {
                    Text(statusText)
                        .font(.system(size: 10))
                        .foregroundStyle(.orange)
                }
            }

            Spacer()

            Toggle("", isOn: Binding(
                get: { appState.isEnabled },
                set: { newValue in
                    if newValue != appState.isEnabled {
                        appState.toggleEnabled()
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
            .tint(Color(red: 0.16, green: 0.72, blue: 0.68))
        }
    }

    private var accessibilityBanner: some View {
        let tapBlocked = appState.isAccessibilityGranted && !appState.isEventTapActive
        return VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
                Text(tapBlocked ? "Keystroke listener blocked" : "Accessibility permission needed")
                    .font(.system(size: 11, weight: .semibold))
            }
            Text(tapBlocked
                 ? "macOS blocked the global keystroke listener. Enable Clonck in Input Monitoring, or remove ('−') any old Clonck entry and re-add ('+') Clonck.app in Accessibility."
                 : "Enable Clonck in Accessibility. Already listed from an earlier build? Click '−' to remove the old entry, then '+' to re-add Clonck.app.")
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 6) {
                if tapBlocked {
                    Button("Input Monitoring") {
                        appState.requestInputMonitoring()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                } else {
                    Button("Grant Access") {
                        appState.requestAccessibility()
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.mini)
                }

                Button("Reveal App") {
                    appState.revealAppInFinder()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)

                Button("Check") {
                    appState.refreshAccessibility()
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.orange.opacity(0.11))
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Color.orange.opacity(0.28), lineWidth: 0.75)
                )
        )
    }

    private func excludedAppBanner(appName: String) -> some View {
        HStack(spacing: 6) {
            Image(systemName: "speaker.slash.circle.fill")
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
            Text("Auto-muted while \(appName) is active")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 5)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    private var soundSection: some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text("Sound")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("\(Int((appState.settings.masterVolume * 100).rounded()))%")
                    .font(.system(size: 11, weight: .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                Button {
                    appState.toggleEnabled()
                } label: {
                    Image(systemName: volumeIconName)
                        .font(.system(size: 12))
                        .foregroundStyle(appState.isEnabled ? .primary : .secondary)
                        .frame(width: 16)
                }
                .buttonStyle(.plain)
                .help(appState.isEnabled ? "Mute Clonck" : "Unmute Clonck")

                Slider(
                    value: Binding(
                        get: { appState.settings.masterVolume },
                        set: { appState.settings.masterVolume = $0 }
                    ),
                    in: 0.0...1.25
                )
                .controlSize(.small)
                .tint(Color(red: 0.16, green: 0.72, blue: 0.68))
            }
        }
    }

    private var volumeIconName: String {
        if !appState.isEnabled || appState.settings.masterVolume < 0.02 {
            return "speaker.slash.fill"
        } else if appState.settings.masterVolume < 0.45 {
            return "speaker.wave.1.fill"
        } else if appState.settings.masterVolume < 0.85 {
            return "speaker.wave.2.fill"
        } else {
            return "speaker.wave.3.fill"
        }
    }

    private var switchesSection: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text("Switches")
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.leading, 4)

                Spacer()

                Button {
                    onToggleSwitchDrawer()
                } label: {
                    HStack(spacing: 3) {
                        Text(appState.isSwitchDrawerOpen ? "Hide All" : "All Switches (\(appState.switches.count))")
                            .font(.system(size: 10.5, weight: .medium))
                        Image(systemName: appState.isSwitchDrawerOpen ? "chevron.left" : "chevron.right")
                            .font(.system(size: 9, weight: .semibold))
                    }
                    .foregroundStyle(appState.isSwitchDrawerOpen ? Color.accentColor : Color.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(appState.isSwitchDrawerOpen ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.05))
                    )
                }
                .buttonStyle(.plain)
            }

            VStack(spacing: 2) {
                ForEach(appState.quickSwitchList) { profile in
                    quickSwitchRow(profile)
                }
            }
        }
    }

    private func quickSwitchRow(_ profile: SwitchProfile) -> some View {
        let isSelected = profile.id == appState.selectedSwitchID
        let isHovered = hoveredSwitchID == profile.id

        return HStack(spacing: 8) {
            SwitchBadgeView(switchProfile: profile, size: 19)

            VStack(alignment: .leading, spacing: 0.5) {
                Text(profile.name)
                    .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    .lineLimit(1)
                Text("\(profile.brand) • \(profile.category.rawValue)")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 4)

            if isHovered {
                Button {
                    appState.auditionSwitch(profile)
                } label: {
                    Image(systemName: "play.fill")
                        .font(.system(size: 8.5))
                        .foregroundStyle(.secondary)
                        .frame(width: 20, height: 20)
                        .background(Circle().fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .help("Preview \(profile.name)")
            }

            if isSelected {
                Image(systemName: "checkmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(Color(red: 0.16, green: 0.72, blue: 0.68))
                    .frame(width: 14)
            } else {
                Spacer().frame(width: 14)
            }
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 5)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(isSelected ? Color.primary.opacity(0.08) : (isHovered ? Color.primary.opacity(0.045) : Color.clear))
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            hoveredSwitchID = hovering ? profile.id : (hoveredSwitchID == profile.id ? nil : hoveredSwitchID)
        }
        .onTapGesture {
            appState.selectSwitch(profile, audition: true)
        }
    }

    private var footerSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Version 1.0")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)
                Spacer()
                if appState.settings.showTodayCountInPopover {
                    Text("\(stats.snapshot.todayCount.formatted()) keys today")
                        .font(.system(size: 10.5, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 4)
            .padding(.bottom, 2)

            PopoverMenuActionRow(title: "Clonck Settings…", shortcut: "⌘,", keyEquivalent: ",", icon: "slider.horizontal.3") {
                onOpenSettings()
            }
            PopoverMenuActionRow(title: "Quit Clonck", shortcut: "⌘Q", keyEquivalent: "q", icon: "power") {
                onQuit()
            }
        }
    }
}

private struct PopoverMenuActionRow: View {
    let title: String
    let shortcut: String
    let keyEquivalent: KeyEquivalent
    let icon: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                Image(systemName: icon)
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
                    .frame(width: 14)
                Text(title)
                    .font(.system(size: 12.5))
                Spacer()
                Text(shortcut)
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(isHovered ? Color.accentColor.opacity(0.16) : Color.clear)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .keyboardShortcut(keyEquivalent, modifiers: .command)
        .onHover { isHovered = $0 }
    }
}
