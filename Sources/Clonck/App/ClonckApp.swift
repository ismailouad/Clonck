import AppKit
import Combine
import SwiftUI

@main
struct ClonckMain {
    static func main() {
        let app = NSApplication.shared
        let delegate = ClonckAppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class ClonckAppDelegate: NSObject, NSApplicationDelegate, NSPopoverDelegate, NSWindowDelegate {
    private var appState: AppState!
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var drawerPanel: NSPanel?
    private var settingsWindow: NSWindow?
    private var cancellables: Set<AnyCancellable> = []
    private var globalOutsideClickMonitor: Any?
    private var localOutsideClickMonitor: Any?
    private var localKeyDownMonitor: Any?
    private var resignActiveObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupAppMenu()

        appState = AppState()
        appState.onStatusIconNeedsUpdate = { [weak self] in
            self?.updateStatusItemIcon()
        }
        appState.onOpenSettingsRequested = { [weak self] in
            self?.openSettings()
        }

        setupStatusBar()
        setupPopover()

        appState.$isSwitchDrawerOpen
            .dropFirst()
            .removeDuplicates()
            .sink { [weak self] isOpen in
                guard let self else { return }
                if isOpen {
                    if self.popover.isShown && self.drawerPanel?.isVisible != true {
                        self.showSwitchDrawer()
                    }
                } else {
                    self.hideSwitchDrawer()
                }
            }
            .store(in: &cancellables)

        // If global keystroke capture isn't active yet on launch, surface the popover to guide setup.
        if !(appState.isAccessibilityGranted && appState.isEventTapActive) {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
                self?.showPopover()
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        closePopover()
        appState?.statsTracker.flushIfNeeded()
        appState?.soundEngine.pause()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls {
            appState?.handleURL(url)
        }
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag {
            showPopover()
        }
        return true
    }

    // MARK: - Status Bar & Popover

    private func setupStatusBar() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Clonck — Click to open, Right-click to mute/unmute"
        }
        updateStatusItemIcon()
    }

    private func updateStatusItemIcon() {
        guard let button = statusItem?.button, let appState else { return }
        let active = appState.isEnabled && !appState.isSuppressedByExcludedApp
        button.image = MenuBarIconRenderer.makeStatusBarImage(isActive: active)
        button.appearsDisabled = !active
    }

    @objc private func handleStatusBarClick(_ sender: NSStatusBarButton) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            appState.toggleEnabled()
            return
        }
        if popover.isShown {
            closePopover()
        } else {
            showPopover()
        }
    }

    private func setupPopover() {
        popover = NSPopover()
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self

        let contentView = MenuBarPopoverView(
            appState: appState,
            stats: appState.statsTracker,
            onToggleSwitchDrawer: { [weak self] in
                self?.toggleSwitchDrawer()
            },
            onOpenSettings: { [weak self] in
                self?.closePopover()
                self?.openSettings()
            },
            onQuit: {
                NSApp.terminate(nil)
            }
        )
        let hosting = NSHostingController(rootView: contentView)
        popover.contentViewController = hosting
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        appState.refreshAccessibility()
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
        installPopoverDismissMonitors()

        if appState.isSwitchDrawerOpen {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.popover.isShown, self.appState.isSwitchDrawerOpen else { return }
                self.showSwitchDrawer()
            }
        }
    }

    private func closePopover() {
        removePopoverDismissMonitors()
        appState.isSwitchDrawerOpen = false
        hideSwitchDrawer()
        if popover.isShown {
            popover.performClose(nil)
        }
        if popover.isShown {
            popover.close()
        }
    }

    func popoverWillClose(_ notification: Notification) {
        removePopoverDismissMonitors()
        appState.isSwitchDrawerOpen = false
        hideSwitchDrawer()
    }

    func popoverDidClose(_ notification: Notification) {
        removePopoverDismissMonitors()
        appState.isSwitchDrawerOpen = false
        hideSwitchDrawer()
    }

    private func installPopoverDismissMonitors() {
        removePopoverDismissMonitors()

        globalOutsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                guard let self, NSApp.modalWindow == nil else { return }
                if self.popover.isShown || self.drawerPanel?.isVisible == true {
                    self.closePopover()
                }
            }
        }

        localOutsideClickMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self else { return event }
            guard NSApp.modalWindow == nil else { return event }
            guard self.popover.isShown || self.drawerPanel?.isVisible == true else { return event }

            let clickedWin = event.window
            let popWin = self.popover.contentViewController?.view.window
            let drawerWin = (self.drawerPanel?.isVisible == true) ? self.drawerPanel : nil
            let statusWin = self.statusItem.button?.window

            if clickedWin === popWin || clickedWin === drawerWin || clickedWin === statusWin {
                return event
            }

            self.closePopover()
            return event
        }

        localKeyDownMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            guard NSApp.modalWindow == nil else { return event }
            if event.keyCode == 53 && (self.popover.isShown || self.drawerPanel?.isVisible == true) {
                self.closePopover()
                return nil
            }
            return event
        }

        resignActiveObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, NSApp.modalWindow == nil else { return }
                if self.popover.isShown || self.drawerPanel?.isVisible == true {
                    self.closePopover()
                }
            }
        }
    }

    private func removePopoverDismissMonitors() {
        if let monitor = globalOutsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalOutsideClickMonitor = nil
        }
        if let monitor = localOutsideClickMonitor {
            NSEvent.removeMonitor(monitor)
            localOutsideClickMonitor = nil
        }
        if let monitor = localKeyDownMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyDownMonitor = nil
        }
        if let observer = resignActiveObserver {
            NotificationCenter.default.removeObserver(observer)
            resignActiveObserver = nil
        }
    }

    // MARK: - Floating Switch Browser Drawer

    private func toggleSwitchDrawer() {
        appState.isSwitchDrawerOpen.toggle()
        if appState.isSwitchDrawerOpen {
            showSwitchDrawer()
        } else {
            hideSwitchDrawer()
        }
    }

    private func closeSwitchDrawer() {
        appState.isSwitchDrawerOpen = false
        hideSwitchDrawer()
    }

    private func showSwitchDrawer() {
        guard popover.isShown, let popWin = popover.contentViewController?.view.window else { return }

        if drawerPanel == nil {
            let panel = NSPanel(
                contentRect: NSRect(x: 0, y: 0, width: 266, height: 390),
                styleMask: [.borderless, .nonactivatingPanel],
                backing: .buffered,
                defer: false
            )
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.hasShadow = true
            panel.isReleasedWhenClosed = false
            panel.hidesOnDeactivate = false
            panel.level = .popUpMenu
            panel.collectionBehavior = [.transient, .moveToActiveSpace]

            let hosting = NSHostingController(rootView: SwitchDrawerView(appState: appState) { [weak self] in
                self?.closeSwitchDrawer()
            })
            panel.contentViewController = hosting
            drawerPanel = panel
        }

        guard let panel = drawerPanel else { return }
        panel.contentViewController?.view.layoutSubtreeIfNeeded()
        let fitting = panel.contentViewController?.view.fittingSize ?? NSSize(width: 266, height: 380)
        let drawerSize = NSSize(width: 266, height: min(410, max(240, fitting.height)))

        let popFrame = popWin.frame
        let screenFrame = popWin.screen?.visibleFrame ?? NSScreen.main?.visibleFrame ?? .zero

        // Prefer opening to the left of the popover (matches Klack's dual-panel look); flip right if tight.
        var originX = popFrame.minX - drawerSize.width - 10
        if originX < screenFrame.minX + 8 {
            originX = popFrame.maxX + 10
        }
        var originY = popFrame.maxY - drawerSize.height
        if originY < screenFrame.minY + 8 {
            originY = screenFrame.minY + 8
        }

        panel.level = NSWindow.Level(rawValue: max(popWin.level.rawValue, NSWindow.Level.popUpMenu.rawValue))
        panel.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: drawerSize), display: true)
        panel.orderFront(nil)
    }

    private func hideSwitchDrawer() {
        if let panel = drawerPanel, panel.isVisible {
            panel.orderOut(nil)
        }
    }

    // MARK: - Settings Window

    private func openSettings() {
        if settingsWindow == nil {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 720, height: 550),
                styleMask: [.titled, .closable, .miniaturizable],
                backing: .buffered,
                defer: false
            )
            window.title = "Clonck Settings"
            window.center()
            window.isReleasedWhenClosed = false
            window.delegate = self
            window.contentViewController = NSHostingController(rootView: SettingsWindowView(appState: appState))
            settingsWindow = window
        }

        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let win = notification.object as? NSWindow, win == settingsWindow {
            appState.setLiveTesterActive(false)
            DispatchQueue.main.async {
                if self.settingsWindow?.isVisible != true {
                    NSApp.setActivationPolicy(.accessory)
                }
            }
        }
    }

    private func setupAppMenu() {
        let mainMenu = NSMenu()
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)

        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Settings…", action: #selector(openSettingsFromMenu), keyEquivalent: ",")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Close Window", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        appMenu.addItem(.separator())
        appMenu.addItem(withTitle: "Quit Clonck", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appMenuItem.submenu = appMenu

        NSApp.mainMenu = mainMenu
    }

    @objc private func openSettingsFromMenu() {
        closePopover()
        openSettings()
    }
}
