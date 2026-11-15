import AppKit
import Carbon
import SwiftUI

struct GeneralSettingsView: View {
    @ObservedObject var appState: AppState
    @State private var isRecordingHotkey = false
    @State private var keyMonitor: Any?
    @State private var copiedURL: String?

    var body: some View {
        Form {
            Section {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Enable Keystroke Sounds")
                            .font(.body.weight(.medium))
                        Text("Play synthesized mechanical switch sounds globally as you type.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Toggle("", isOn: Binding(
                        get: { appState.isEnabled },
                        set: { val in
                            if val != appState.isEnabled { appState.toggleEnabled() }
                        }
                    ))
                    .labelsHidden()
                    .toggleStyle(.switch)
                    .tint(Color(red: 0.16, green: 0.72, blue: 0.68))
                }

                Toggle("Launch Clonck at Login", isOn: Binding(
                    get: { appState.settings.launchAtLogin },
                    set: { appState.setLaunchAtLogin($0) }
                ))
            } header: {
                Text("General")
            }

            Section {
                Toggle("Global Toggle Shortcut", isOn: $appState.settings.hotkeyEnabled)

                if appState.settings.hotkeyEnabled {
                    HStack {
                        Text("Shortcut")
                        Spacer()
                        Button {
                            toggleRecorder()
                        } label: {
                            Text(isRecordingHotkey ? "Press keys…" : appState.toggleHotkey.displayString)
                                .font(.system(size: 12, weight: .medium, design: .rounded))
                                .padding(.horizontal, 10)
                                .padding(.vertical, 4)
                                .background(
                                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                                        .fill(isRecordingHotkey ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.08))
                                        .overlay(
                                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                                .strokeBorder(isRecordingHotkey ? Color.accentColor : Color.clear, lineWidth: 1)
                                        )
                                )
                        }
                        .buttonStyle(.plain)

                        if appState.toggleHotkey != .defaultToggle {
                            Button("Reset") {
                                appState.toggleHotkey = .defaultToggle
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            } header: {
                Text("Keyboard Shortcut")
            }

            Section {
                Toggle("Play Key-Up (Release) Sounds", isOn: $appState.settings.playUpstrokes)
                Toggle("Suppress Repeated Keys When Held Down", isOn: $appState.settings.suppressKeyRepeat)
                Toggle("Mute Automatically on Sleep or Screen Lock", isOn: $appState.settings.muteOnSleep)
                Toggle("Show Today's Keystroke Count in Popover", isOn: $appState.settings.showTodayCountInPopover)
            } header: {
                Text("Typing Behavior")
            }

            Section {
                let captureActive = appState.isAccessibilityGranted && appState.isEventTapActive
                let tapBlocked = appState.isAccessibilityGranted && !appState.isEventTapActive
                HStack(spacing: 10) {
                    Image(systemName: captureActive ? "checkmark.shield.fill" : "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(captureActive ? Color.green : Color.orange)

                    VStack(alignment: .leading, spacing: 2) {
                        Text(captureActive
                             ? "Global Keystroke Access Active"
                             : (tapBlocked ? "Keystroke Listener Blocked by macOS" : "Accessibility Access Required"))
                            .font(.body.weight(.medium))
                        Text(captureActive
                             ? "Clonck only observes key timing and key location for spatial audio. Zero typed text is ever captured, logged, or transmitted."
                             : "Enable Clonck in Accessibility (or Input Monitoring). If it's already ON after an update, click '−' to remove the stale entry and '+' to re-add Clonck.app.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }

                    Spacer()

                    if captureActive {
                        Button("Open Settings") {
                            KeystrokeMonitor.openAccessibilitySettings()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    } else {
                        HStack(spacing: 6) {
                            if tapBlocked {
                                Button("Input Monitoring") {
                                    appState.requestInputMonitoring()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            } else {
                                Button("Grant Access") {
                                    appState.requestAccessibility()
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                            }
                            Button("Reveal App") {
                                appState.revealAppInFinder()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                            Button("Check Now") {
                                appState.refreshAccessibility()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                }
            } header: {
                Text("Privacy & Permissions")
            }

            Section {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Control Clonck from Shortcuts, Raycast, Alfred, or Terminal:")
                        .font(.caption)
                        .foregroundStyle(.secondary)

                    ForEach(["clonck://toggle", "clonck://mute", "clonck://switch/crystal_purple", "clonck://volume/80"], id: \.self) { urlStr in
                        HStack {
                            Text(urlStr)
                                .font(.system(size: 11.5, design: .monospaced))
                                .foregroundStyle(.primary)
                            Spacer()
                            Button(copiedURL == urlStr ? "Copied" : "Copy") {
                                NSPasteboard.general.clearContents()
                                NSPasteboard.general.setString(urlStr, forType: .string)
                                copiedURL = urlStr
                                DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                    if copiedURL == urlStr { copiedURL = nil }
                                }
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                }
            } header: {
                Text("Automation & URL Scheme")
            }
        }
        .formStyle(.grouped)
        .onDisappear {
            stopRecording()
        }
    }

    private func toggleRecorder() {
        if isRecordingHotkey {
            stopRecording()
        } else {
            startRecording()
        }
    }

    private func startRecording() {
        isRecordingHotkey = true
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            if event.keyCode == 53 { // Esc cancels
                stopRecording()
                return nil
            }
            let carbonMods = HotkeyBinding.carbonModifiers(from: event.modifierFlags.rawValue)
            guard carbonMods != 0 else { return nil }
            appState.toggleHotkey = HotkeyBinding(
                keyCode: UInt32(event.keyCode),
                modifiers: carbonMods
            )
            stopRecording()
            return nil
        }
    }

    private func stopRecording() {
        isRecordingHotkey = false
        if let m = keyMonitor {
            NSEvent.removeMonitor(m)
            keyMonitor = nil
        }
    }
}
