import AppKit
import Combine
import Foundation
import ServiceManagement

@MainActor
final class AppState: ObservableObject {
    @Published var isEnabled: Bool {
        didSet {
            UserDefaults.standard.set(isEnabled, forKey: Keys.isEnabled)
            syncAudioAndMonitor()
            onStatusIconNeedsUpdate?()
        }
    }

    @Published var selectedSwitchID: String {
        didSet {
            UserDefaults.standard.set(selectedSwitchID, forKey: Keys.selectedSwitchID)
            loadSelectedSwitch()
        }
    }

    @Published var settings: AcousticSettings {
        didSet {
            saveJSON(settings, key: Keys.settings)
            syncAudioAndMonitor()
            syncHotkey()
        }
    }

    @Published var toggleHotkey: HotkeyBinding {
        didSet {
            saveJSON(toggleHotkey, key: Keys.toggleHotkey)
            syncHotkey()
        }
    }

    @Published var excludedApps: [ExcludedAppRule] {
        didSet {
            saveJSON(excludedApps, key: Keys.excludedApps)
            evaluateFrontmostAppRule()
        }
    }

    @Published private(set) var switches: [SwitchProfile] = []
    @Published private(set) var brandGroups: [SwitchBrandGroup] = []
    @Published private(set) var isAccessibilityGranted: Bool = false
    @Published private(set) var isEventTapActive: Bool = false
    @Published private(set) var isSuppressedByExcludedApp: Bool = false
    @Published private(set) var activeExcludedAppName: String?
    @Published var isSwitchDrawerOpen: Bool = false

    // Live interactive keyboard tester state (active only when Studio/Settings is open)
    @Published var isLiveTesterVisible: Bool = false
    @Published var pressedVisualKeys: Set<UInt16> = []
    @Published var lastTestedKeyLabel: String = "Type anywhere or click keys"
    @Published var lastTestedPan: Float = 0.0
    @Published var livePeakLevel: Float = 0.0

    nonisolated let soundEngine = SoundEngine()
    let statsTracker = TypingStatsTracker()
    private let keystrokeMonitor = KeystrokeMonitor()
    private lazy var hotkeyManager = GlobalHotkeyManager { [weak self] in
        self?.toggleEnabled()
    }

    private var wasEnabledBeforeSleep = false
    private var telemetryTimer: Timer?
    var onStatusIconNeedsUpdate: (() -> Void)?
    var onOpenSettingsRequested: (() -> Void)?

    private enum Keys {
        static let isEnabled = "clonck.isEnabled"
        static let selectedSwitchID = "clonck.selectedSwitchID"
        static let settings = "clonck.acousticSettings"
        static let toggleHotkey = "clonck.toggleHotkey"
        static let excludedApps = "clonck.excludedApps"
    }

    init() {
        let ud = UserDefaults.standard
        if ud.object(forKey: Keys.isEnabled) == nil {
            self.isEnabled = true
        } else {
            self.isEnabled = ud.bool(forKey: Keys.isEnabled)
        }
        self.selectedSwitchID = ud.string(forKey: Keys.selectedSwitchID) ?? SwitchCatalog.defaultSwitchID
        self.settings = Self.loadJSON(AcousticSettings.self, key: Keys.settings) ?? .default
        self.toggleHotkey = Self.loadJSON(HotkeyBinding.self, key: Keys.toggleHotkey) ?? .defaultToggle
        self.excludedApps = Self.loadJSON([ExcludedAppRule].self, key: Keys.excludedApps) ?? []

        reloadSwitchCatalog()
        setupCallbacks()
        setupWorkspaceObservers()

        loadSelectedSwitch()
        syncAudioAndMonitor()
        syncHotkey()
        keystrokeMonitor.start()
        isAccessibilityGranted = keystrokeMonitor.isAccessibilityGranted
        isEventTapActive = keystrokeMonitor.isTapActive
        evaluateFrontmostAppRule()

        if isEnabled {
            soundEngine.start()
        }

        // Sync Launch at Login actual system status
        if SMAppService.mainApp.status == .enabled {
            settings.launchAtLogin = true
        }
    }

    var currentSwitch: SwitchProfile? {
        switches.first { $0.id == selectedSwitchID } ?? switches.first
    }

    /// Top 4 quick-access switches shown directly inside the menu bar popover
    var quickSwitchList: [SwitchProfile] {
        let preferredIDs = [
            "cherrymx_black_pbt",
            "holy_pandas",
            "everglide_crystal_purple",
            "topre_purple_hybrid_pbt"
        ]
        var list: [SwitchProfile] = []
        if let active = currentSwitch {
            list.append(active)
        }
        for id in preferredIDs {
            if list.count >= 4 { break }
            if let sw = switches.first(where: { $0.id == id }), !list.contains(sw) {
                list.append(sw)
            }
        }
        for sw in switches where list.count < 4 && !list.contains(sw) {
            list.append(sw)
        }
        return list
    }

    func toggleEnabled() {
        isEnabled.toggle()
        if isEnabled {
            soundEngine.start()
            // Play a subtle confirmation click so user hears it turned on
            soundEngine.triggerKey(keyCode: 40, isDown: true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.055) { [weak self] in
                self?.soundEngine.triggerKey(keyCode: 40, isDown: false)
            }
        } else {
            soundEngine.pause()
        }
    }

    func selectSwitch(_ profile: SwitchProfile, audition: Bool = false) {
        selectedSwitchID = profile.id
        if audition {
            soundEngine.auditionSwitch(profile)
        }
    }

    func auditionSwitch(_ profile: SwitchProfile) {
        soundEngine.auditionSwitch(profile)
    }

    func triggerVirtualKey(_ keyCode: UInt16) {
        soundEngine.start()
        soundEngine.triggerKey(keyCode: keyCode, isDown: true)
        pressedVisualKeys.insert(keyCode)
        lastTestedKeyLabel = KeyLayoutMap.displayName(for: keyCode)
        lastTestedPan = KeyLayoutMap.stereoPan(for: keyCode)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.065) { [weak self] in
            self?.soundEngine.triggerKey(keyCode: keyCode, isDown: false)
            self?.pressedVisualKeys.remove(keyCode)
        }
    }

    func reloadSwitchCatalog() {
        switches = SwitchCatalog.loadAllSwitches()
        brandGroups = SwitchCatalog.groupedSwitches(switches)
        if !switches.contains(where: { $0.id == selectedSwitchID }), let first = switches.first {
            selectedSwitchID = first.id
        }
    }

    func importCustomSoundPack(from folderURL: URL) -> Bool {
        let destRoot = SwitchCatalog.customPacksRoot()
        let folderName = folderURL.lastPathComponent
        let dest = destRoot.appendingPathComponent(folderName, isDirectory: true)
        let fm = FileManager.default
        do {
            if fm.fileExists(atPath: dest.path) {
                try fm.removeItem(at: dest)
            }
            try fm.copyItem(at: folderURL, to: dest)
            reloadSwitchCatalog()
            if let imported = switches.first(where: { $0.directoryURL.standardizedFileURL == dest.standardizedFileURL }) {
                selectSwitch(imported, audition: true)
            }
            return true
        } catch {
            return false
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        settings.launchAtLogin = enabled
        do {
            if enabled {
                if SMAppService.mainApp.status != .enabled {
                    try SMAppService.mainApp.register()
                }
            } else {
                if SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            }
        } catch {
            // Note: fails gracefully if running raw unbundled swift binary; succeeds in Clonck.app
        }
    }

    func requestAccessibility() {
        keystrokeMonitor.requestAccessibilityPermission()
    }

    func requestInputMonitoring() {
        keystrokeMonitor.requestInputMonitoringPermission()
    }

    func revealAppInFinder() {
        KeystrokeMonitor.revealAppInFinder()
    }

    func refreshAccessibility() {
        keystrokeMonitor.refreshAccessibilityAndTap()
        isAccessibilityGranted = keystrokeMonitor.isAccessibilityGranted
        isEventTapActive = keystrokeMonitor.isTapActive
    }

    func resetAcousticDefaults() {
        let keepLaunch = settings.launchAtLogin
        let keepSleep = settings.muteOnSleep
        let keepRepeat = settings.suppressKeyRepeat
        let keepHotkey = settings.hotkeyEnabled
        var fresh = AcousticSettings.default
        fresh.launchAtLogin = keepLaunch
        fresh.muteOnSleep = keepSleep
        fresh.suppressKeyRepeat = keepRepeat
        fresh.hotkeyEnabled = keepHotkey
        settings = fresh
    }

    func setLiveTesterActive(_ active: Bool) {
        isLiveTesterVisible = active
        keystrokeMonitor.setSuppressSystemBeepInKeyWindow(active)
        telemetryTimer?.invalidate()
        telemetryTimer = nil
        if active {
            telemetryTimer = Timer.scheduledTimer(withTimeInterval: 1.0 / 30.0, repeats: true) { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    self.livePeakLevel = self.soundEngine.currentTelemetry().peak
                    self.statsTracker.decayLiveWPMIfIdle()
                }
            }
        } else {
            pressedVisualKeys.removeAll()
            livePeakLevel = 0
        }
    }

    func handleURL(_ url: URL) {
        guard url.scheme?.lowercased() == "clonck" else { return }
        let host = url.host?.lowercased() ?? ""
        let pathParts = url.pathComponents.filter { $0 != "/" }

        switch host {
        case "toggle":
            toggleEnabled()
        case "mute", "off":
            isEnabled = false
            soundEngine.pause()
        case "unmute", "on":
            isEnabled = true
            soundEngine.start()
        case "settings":
            onOpenSettingsRequested?()
        case "switch":
            if let id = pathParts.first?.lowercased(),
               let match = switches.first(where: {
                   $0.id.lowercased() == id || $0.name.lowercased().replacingOccurrences(of: " ", with: "_") == id
               }) {
                selectSwitch(match, audition: true)
            }
        case "volume":
            if let raw = pathParts.first, let val = Double(raw) {
                let normalized = val > 1.5 ? min(1.5, val / 100.0) : max(0.0, val)
                settings.masterVolume = normalized
            }
        default:
            break
        }
    }

    // MARK: - Private

    private func setupCallbacks() {
        keystrokeMonitor.onAccessibilityChanged = { [weak self] granted in
            self?.isAccessibilityGranted = granted
        }
        keystrokeMonitor.onTapStateChanged = { [weak self] active in
            self?.isEventTapActive = active
        }

        // Capture SoundEngine directly so keystrokes hit the lock-free C DSP immediately off the main actor.
        let engine = self.soundEngine
        keystrokeMonitor.onKeyEvent = { [weak self] keyCode, isDown in
            engine.triggerKey(keyCode: keyCode, isDown: isDown)

            DispatchQueue.main.async { [weak self] in
                guard let self else { return }
                if isDown && self.isEnabled && !self.isSuppressedByExcludedApp {
                    self.statsTracker.recordKeystroke(switchId: self.selectedSwitchID)
                }
                if self.isLiveTesterVisible {
                    if isDown {
                        self.pressedVisualKeys.insert(keyCode)
                        self.lastTestedKeyLabel = KeyLayoutMap.displayName(for: keyCode)
                        self.lastTestedPan = KeyLayoutMap.stereoPan(for: keyCode)
                    } else {
                        self.pressedVisualKeys.remove(keyCode)
                    }
                }
            }
        }
    }

    private func setupWorkspaceObservers() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        wsCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.settings.muteOnSleep else { return }
                self.wasEnabledBeforeSleep = self.isEnabled
                self.soundEngine.pause()
            }
        }
        wsCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.keystrokeMonitor.refreshAccessibilityAndTap()
                if self.settings.muteOnSleep && self.wasEnabledBeforeSleep && self.isEnabled {
                    self.soundEngine.start()
                }
            }
        }
        wsCenter.addObserver(forName: NSWorkspace.screensDidSleepNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.settings.muteOnSleep else { return }
                self.soundEngine.pause()
            }
        }
        wsCenter.addObserver(forName: NSWorkspace.screensDidWakeNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, self.settings.muteOnSleep, self.isEnabled else { return }
                self.soundEngine.start()
            }
        }
        wsCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.evaluateFrontmostAppRule()
                if !self.isAccessibilityGranted || !self.isEventTapActive {
                    self.refreshAccessibility()
                }
            }
        }
    }

    private func evaluateFrontmostAppRule() {
        guard let front = NSWorkspace.shared.frontmostApplication,
              let bid = front.bundleIdentifier else {
            isSuppressedByExcludedApp = false
            activeExcludedAppName = nil
            syncAudioAndMonitor()
            return
        }
        if let rule = excludedApps.first(where: { $0.bundleIdentifier == bid }) {
            isSuppressedByExcludedApp = true
            activeExcludedAppName = rule.appName
        } else {
            isSuppressedByExcludedApp = false
            activeExcludedAppName = nil
        }
        syncAudioAndMonitor()
        onStatusIconNeedsUpdate?()
    }

    private func loadSelectedSwitch() {
        guard let profile = currentSwitch else { return }
        _ = soundEngine.loadSwitch(profile)
    }

    private func syncAudioAndMonitor() {
        let effectiveEnabled = isEnabled && !isSuppressedByExcludedApp
        soundEngine.updateParameters(settings: settings, isEnabled: effectiveEnabled)
        keystrokeMonitor.updateConfig(
            suppressRepeat: settings.suppressKeyRepeat,
            suppressedByAppRule: !effectiveEnabled
        )
    }

    private func syncHotkey() {
        if settings.hotkeyEnabled {
            hotkeyManager.register(binding: toggleHotkey)
        } else {
            hotkeyManager.unregister()
        }
    }

    private static func loadJSON<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = UserDefaults.standard.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(type, from: data)
    }

    private func saveJSON<T: Encodable>(_ value: T, key: String) {
        if let data = try? JSONEncoder().encode(value) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
}
