import AppKit
import ApplicationServices
import Carbon
import Foundation

final class KeystrokeMonitor {
    typealias KeyEventCallback = (_ keyCode: UInt16, _ isDown: Bool) -> Void

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var tapRunLoop: CFRunLoop?
    private var tapThread: Thread?

    private var localMonitor: Any?
    private var permissionPollTimer: Timer?

    private(set) var isAccessibilityGranted: Bool = false
    private(set) var isTapActive: Bool = false {
        didSet {
            if isTapActive != oldValue {
                let active = isTapActive
                DispatchQueue.main.async { [weak self] in
                    self?.onTapStateChanged?(active)
                }
            }
        }
    }

    var onKeyEvent: KeyEventCallback?
    var onAccessibilityChanged: ((Bool) -> Void)?
    var onTapStateChanged: ((Bool) -> Void)?

    // Fast atomic-safe state flags read from CGEventTap thread
    private let stateLock = NSLock()
    private var suppressRepeat: Bool = true
    private var isTemporarilySuppressedByAppRule: Bool = false
    private var suppressSystemBeepInKeyWindow: Bool = false
    private var pressedKeyMask = [Bool](repeating: false, count: 256)

    init() {
        isAccessibilityGranted = Self.checkAccessibility(prompt: false)
    }

    deinit {
        stop()
    }

    static func checkPermission(prompt: Bool) -> (axTrusted: Bool, listenTrusted: Bool) {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: prompt] as CFDictionary
        let ax = AXIsProcessTrustedWithOptions(options)
        // CGPreflightListenEventAccess queries tccd live without AXIsProcessTrusted's in-process false cache
        // and covers both Input Monitoring and Accessibility (via composed authorization).
        let listen = CGPreflightListenEventAccess()
        return (ax, listen)
    }

    static func checkAccessibility(prompt: Bool) -> Bool {
        let res = checkPermission(prompt: prompt)
        return res.axTrusted || res.listenTrusted
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    static func openInputMonitoringSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent") {
            NSWorkspace.shared.open(url)
        }
    }

    static func revealAppInFinder() {
        NSWorkspace.shared.activateFileViewerSelecting([Bundle.main.bundleURL])
    }

    func updateConfig(suppressRepeat: Bool, suppressedByAppRule: Bool) {
        stateLock.lock()
        self.suppressRepeat = suppressRepeat
        self.isTemporarilySuppressedByAppRule = suppressedByAppRule
        if suppressedByAppRule {
            pressedKeyMask = [Bool](repeating: false, count: 256)
        }
        stateLock.unlock()
    }

    func start() {
        refreshAccessibilityAndTap()
        startPermissionPollingIfNeeded()
        if !(isAccessibilityGranted && isTapActive) {
            installLocalMonitorIfNeeded()
        }
    }

    func stop() {
        permissionPollTimer?.invalidate()
        permissionPollTimer = nil
        removeLocalFallbackMonitor()
        teardownEventTap()
    }

    func requestAccessibilityPermission() {
        _ = Self.checkAccessibility(prompt: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Self.openAccessibilitySettings()
        }
        startPermissionPollingIfNeeded()
    }

    func requestInputMonitoringPermission() {
        _ = CGRequestListenEventAccess()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            Self.openInputMonitoringSettings()
        }
        startPermissionPollingIfNeeded()
    }

    func setSuppressSystemBeepInKeyWindow(_ suppress: Bool) {
        stateLock.lock()
        suppressSystemBeepInKeyWindow = suppress
        stateLock.unlock()
        if suppress {
            installLocalMonitorIfNeeded()
        } else if isAccessibilityGranted && isTapActive {
            removeLocalFallbackMonitor()
        }
    }

    func refreshAccessibilityAndTap() {
        if let tap = eventTap {
            if !CFMachPortIsValid(tap) {
                teardownEventTap()
            } else if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
                if !CGEvent.tapIsEnabled(tap: tap) {
                    teardownEventTap()
                }
            }
        }

        let perm = Self.checkPermission(prompt: false)
        let granted = perm.axTrusted || perm.listenTrusted

        // Only attach CGEventTap when TCC trusts this binary. Never use CGEvent.tapCreate
        // return values as proof of permission: .listenOnly can yield a silent zombie port.
        if granted {
            if !isTapActive {
                setupEventTap()
            }
        } else if eventTap != nil || isTapActive {
            teardownEventTap()
        }

        if granted != isAccessibilityGranted {
            isAccessibilityGranted = granted
            DispatchQueue.main.async { [weak self] in
                self?.onAccessibilityChanged?(granted)
            }
        }

        if granted && isTapActive {
            stateLock.lock()
            let keepForBeep = suppressSystemBeepInKeyWindow
            stateLock.unlock()
            if !keepForBeep {
                removeLocalFallbackMonitor()
            }
            permissionPollTimer?.invalidate()
            permissionPollTimer = nil
        } else {
            installLocalMonitorIfNeeded()
            startPermissionPollingIfNeeded()
        }
    }

    private func startPermissionPollingIfNeeded() {
        guard !isAccessibilityGranted || !isTapActive else { return }
        guard permissionPollTimer == nil else { return }
        let timer = Timer(timeInterval: 0.75, repeats: true) { [weak self] _ in
            self?.refreshAccessibilityAndTap()
        }
        RunLoop.main.add(timer, forMode: .common)
        permissionPollTimer = timer
    }

    private func installLocalMonitorIfNeeded() {
        guard localMonitor == nil else { return }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            guard let self else { return event }
            if !self.isTapActive {
                self.handleLocalNSEvent(event)
            }
            if event.type == .keyDown {
                self.stateLock.lock()
                let swallow = self.suppressSystemBeepInKeyWindow
                self.stateLock.unlock()
                if swallow,
                   event.modifierFlags.intersection([.command, .control, .option]).isEmpty,
                   !(NSApp.keyWindow?.firstResponder is NSTextView) {
                    return nil
                }
            }
            return event
        }
    }

    private func removeLocalFallbackMonitor() {
        if let monitor = localMonitor {
            NSEvent.removeMonitor(monitor)
            localMonitor = nil
        }
    }

    private func handleLocalNSEvent(_ event: NSEvent) {
        let code = event.keyCode
        switch event.type {
        case .keyDown:
            if event.isARepeat && currentSuppressRepeat() { return }
            dispatchKey(keyCode: code, isDown: true)
        case .keyUp:
            dispatchKey(keyCode: code, isDown: false)
        case .flagsChanged:
            let rawFlags = event.cgEvent?.flags.rawValue ?? UInt64(event.modifierFlags.rawValue)
            if let isDown = resolveModifierTransition(keyCode: code, rawFlags: rawFlags) {
                dispatchKey(keyCode: code, isDown: isDown)
            }
        default:
            break
        }
    }

    private func setupEventTap() {
        guard eventTap == nil else { return }

        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue) |
            (1 << CGEventType.keyUp.rawValue) |
            (1 << CGEventType.flagsChanged.rawValue)

        let selfPtr = Unmanaged.passUnretained(self).toOpaque()
        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let monitor = Unmanaged<KeystrokeMonitor>.fromOpaque(refcon).takeUnretainedValue()
                monitor.handleCGEvent(type: type, event: event)
                return Unmanaged.passUnretained(event)
            },
            userInfo: selfPtr
        ) else {
            isTapActive = false
            return
        }

        self.eventTap = tap
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        self.runLoopSource = source

        let sem = DispatchSemaphore(value: 0)
        let thread = Thread { [weak self] in
            guard let self else { sem.signal(); return }
            let rl = CFRunLoopGetCurrent()
            self.tapRunLoop = rl
            if let source = self.runLoopSource {
                CFRunLoopAddSource(rl, source, .commonModes)
            }
            CGEvent.tapEnable(tap: tap, enable: true)
            self.isTapActive = true
            sem.signal()
            CFRunLoopRun()
        }
        thread.name = "com.ismail.clonck.keystrokeTap"
        thread.qualityOfService = .userInteractive
        self.tapThread = thread
        thread.start()
        _ = sem.wait(timeout: .now() + 1.0)
        if !isTapActive {
            teardownEventTap()
        }
    }

    private func teardownEventTap() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let rl = tapRunLoop {
            if let source = runLoopSource {
                CFRunLoopRemoveSource(rl, source, .commonModes)
            }
            CFRunLoopStop(rl)
        }
        eventTap = nil
        runLoopSource = nil
        tapRunLoop = nil
        tapThread = nil
        isTapActive = false
    }

    private func handleCGEvent(type: CGEventType, event: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            stateLock.lock()
            pressedKeyMask = [Bool](repeating: false, count: 256)
            stateLock.unlock()
            return
        }

        let keyCode = UInt16(event.getIntegerValueField(.keyboardEventKeycode))

        switch type {
        case .keyDown:
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            if isRepeat && currentSuppressRepeat() {
                return
            }
            if !isRepeat && keyCode < 256 {
                var alreadyPressed = false
                stateLock.lock()
                alreadyPressed = pressedKeyMask[Int(keyCode)]
                pressedKeyMask[Int(keyCode)] = true
                stateLock.unlock()
                if alreadyPressed && currentSuppressRepeat() {
                    return
                }
            }
            dispatchKey(keyCode: keyCode, isDown: true)

        case .keyUp:
            if keyCode < 256 {
                stateLock.lock()
                let wasPressed = pressedKeyMask[Int(keyCode)]
                pressedKeyMask[Int(keyCode)] = false
                stateLock.unlock()
                // Only emit upstroke if we saw a downstroke or if key isn't stuck
                _ = wasPressed
            }
            dispatchKey(keyCode: keyCode, isDown: false)

        case .flagsChanged:
            if let isDown = resolveModifierTransition(keyCode: keyCode, rawFlags: event.flags.rawValue) {
                dispatchKey(keyCode: keyCode, isDown: isDown)
            }

        default:
            break
        }
    }

    private func currentSuppressRepeat() -> Bool {
        stateLock.lock()
        let v = suppressRepeat
        stateLock.unlock()
        return v
    }

    private func dispatchKey(keyCode: UInt16, isDown: Bool) {
        stateLock.lock()
        let suppressed = isTemporarilySuppressedByAppRule
        stateLock.unlock()
        guard !suppressed else { return }
        onKeyEvent?(keyCode, isDown)
    }

    private func resolveModifierTransition(keyCode: UInt16, rawFlags: UInt64) -> Bool? {
        guard keyCode < 256 else { return nil }

        // Caps Lock (57) emits flagsChanged on press/toggle; treat toggle cleanly
        if keyCode == 57 {
            let capsOn = (rawFlags & UInt64(CGEventFlags.maskAlphaShift.rawValue)) != 0
            stateLock.lock()
            let prev = pressedKeyMask[Int(keyCode)]
            pressedKeyMask[Int(keyCode)] = capsOn
            stateLock.unlock()
            if capsOn != prev {
                return true
            }
            return nil
        }

        // Device-dependent bitmasks from IOKit/IOLLEvent.h distinguish left vs right modifiers
        let mask: UInt64
        switch keyCode {
        case 56: mask = 0x00000002 // L Shift
        case 60: mask = 0x00000004 // R Shift
        case 59: mask = 0x00000001 // L Control
        case 62: mask = 0x00002000 // R Control
        case 58: mask = 0x00000020 // L Option
        case 61: mask = 0x00000040 // R Option
        case 55: mask = 0x00000008 // L Command
        case 54: mask = 0x00000010 // R Command
        case 63: mask = UInt64(CGEventFlags.maskSecondaryFn.rawValue) // Fn
        default: return nil
        }

        let isNowDown = (rawFlags & mask) != 0
        stateLock.lock()
        let prev = pressedKeyMask[Int(keyCode)]
        pressedKeyMask[Int(keyCode)] = isNowDown
        stateLock.unlock()

        if isNowDown == prev {
            return nil
        }
        return isNowDown
    }
}
