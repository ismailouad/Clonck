import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct AppRulesView: View {
    @ObservedObject var appState: AppState
    @State private var runningApps: [ExcludedAppRule] = []

    var body: some View {
        Form {
            Section {
                if appState.excludedApps.isEmpty {
                    Text("No apps added yet. Clonck will automatically mute while any app listed here is in focus (useful for video calls, DAWs, or games).")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                } else {
                    ForEach(appState.excludedApps) { rule in
                        HStack {
                            Image(systemName: "speaker.slash.fill")
                                .foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 1) {
                                Text(rule.appName)
                                Text(rule.bundleIdentifier)
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                            }
                            Spacer()
                            Button(role: .destructive) {
                                appState.excludedApps.removeAll { $0.bundleIdentifier == rule.bundleIdentifier }
                            } label: {
                                Image(systemName: "trash")
                            }
                            .buttonStyle(.plain)
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                HStack {
                    Button {
                        browseAppBundle()
                    } label: {
                        Label("Choose Application…", systemImage: "plus")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)

                    Spacer()

                    Button("Refresh Running Apps") {
                        refreshRunningApps()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            } header: {
                Text("Auto-Mute When Active")
            }

            Section {
                ForEach(runningApps) { candidate in
                    let isAdded = appState.excludedApps.contains(candidate)
                    HStack {
                        Text(candidate.appName)
                        Spacer()
                        Button(isAdded ? "Added" : "Add") {
                            if !isAdded {
                                appState.excludedApps.append(candidate)
                            }
                        }
                        .disabled(isAdded)
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                    }
                }
            } header: {
                Text("Quick-Add Running Apps")
            }
        }
        .formStyle(.grouped)
        .onAppear { refreshRunningApps() }
    }

    private func refreshRunningApps() {
        let ownID = Bundle.main.bundleIdentifier
        let apps = NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular }
            .compactMap { app -> ExcludedAppRule? in
                guard let bid = app.bundleIdentifier, bid != ownID,
                      let name = app.localizedName else { return nil }
                return ExcludedAppRule(bundleIdentifier: bid, appName: name)
            }
            .sorted { $0.appName.localizedCaseInsensitiveCompare($1.appName) == .orderedAscending }
        // Deduplicate
        var seen = Set<String>()
        runningApps = apps.filter { seen.insert($0.bundleIdentifier).inserted }
    }

    private func browseAppBundle() {
        let panel = NSOpenPanel()
        panel.title = "Choose Application to Auto-Mute"
        panel.allowedContentTypes = [.application]
        panel.directoryURL = URL(fileURLWithPath: "/Applications")
        if panel.runModal() == .OK, let url = panel.url,
           let bundle = Bundle(url: url),
           let bid = bundle.bundleIdentifier {
            let name = (bundle.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String)
                ?? (bundle.object(forInfoDictionaryKey: "CFBundleName") as? String)
                ?? url.deletingPathExtension().lastPathComponent
            let rule = ExcludedAppRule(bundleIdentifier: bid, appName: name)
            if !appState.excludedApps.contains(rule) {
                appState.excludedApps.append(rule)
            }
        }
    }
}
