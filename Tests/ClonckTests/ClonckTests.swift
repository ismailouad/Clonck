import ClonckAudioDSP
import Foundation
import XCTest
@testable import Clonck

final class ClonckTests: XCTestCase {

    func testDSPEngineStereoPanningAndMute() {
        let sr = 48_000.0
        guard let engine = clonck_dsp_create(sr) else {
            return XCTFail("Failed to create DSP engine")
        }
        defer { clonck_dsp_destroy(engine) }

        // Build simple impulse-like tone buffer
        let len = 512
        var samples = [Float](repeating: 0, count: len)
        for i in 0..<len {
            samples[i] = Float(sin(2.0 * .pi * 440.0 * Double(i) / sr) * 0.6)
        }

        let bank: UnsafeMutablePointer<ClonckSampleBank>? = samples.withUnsafeBufferPointer { bufPtr in
            var p: UnsafePointer<Float>? = bufPtr.baseAddress
            var l: UInt32 = UInt32(len)
            return clonck_sample_bank_create(&p, &l, 1, sr)
        }
        guard let sampleBank = bank else {
            return XCTFail("Failed to create sample bank")
        }
        _ = clonck_dsp_swap_bank(engine, sampleBank)
        clonck_dsp_set_params(engine, 1.0, 1.0, 0.0, false)

        // Pan hard left (-0.8)
        XCTAssertTrue(clonck_dsp_trigger(engine, 0, 1.0, 1.0, -0.8))
        var outL = [Float](repeating: 0, count: 256)
        var outR = [Float](repeating: 0, count: 256)
        clonck_dsp_render(engine, &outL, &outR, 256)

        let energyL = outL.reduce(0) { $0 + $1 * $1 }
        let energyR = outR.reduce(0) { $0 + $1 * $1 }
        XCTAssertGreaterThan(energyL, energyR * 4.0, "Left-panned key should have much higher left channel energy")

        // Verify silence_all stops active voices
        clonck_dsp_silence_all(engine)
        clonck_dsp_render(engine, &outL, &outR, 256)
        let silencedPeak = max(outL.map { abs($0) }.max() ?? 0, outR.map { abs($0) }.max() ?? 0)
        XCTAssertLessThan(silencedPeak, 1e-6)

        // Pan hard right (+0.8)
        XCTAssertTrue(clonck_dsp_trigger(engine, 0, 1.0, 1.0, 0.8))
        clonck_dsp_render(engine, &outL, &outR, 256)
        let energyL2 = outL.reduce(0) { $0 + $1 * $1 }
        let energyR2 = outR.reduce(0) { $0 + $1 * $1 }
        XCTAssertGreaterThan(energyR2, energyL2 * 4.0, "Right-panned key should have much higher right channel energy")

        // Verify soft limiter keeps massive polyphonic chords bounded in [-1, 1]
        for _ in 0..<24 {
            _ = clonck_dsp_trigger(engine, 0, 1.5, 1.0, 0.0)
        }
        clonck_dsp_render(engine, &outL, &outR, 256)
        let peak = max(outL.map { abs($0) }.max() ?? 0, outR.map { abs($0) }.max() ?? 0)
        XCTAssertLessThanOrEqual(peak, 1.0)

        // Verify mute blocks triggers
        clonck_dsp_set_params(engine, 1.0, 1.0, 0.0, true)
        XCTAssertFalse(clonck_dsp_trigger(engine, 0, 1.0, 1.0, 0.0))
    }

    func testSwitchCatalogAndSoundEngineLoading() {
        let switches = SwitchCatalog.loadAllSwitches()
        let builtIn = switches.filter { !$0.isCustom }
        XCTAssertEqual(builtIn.count, 10, "Expected all 10 built-in switch packs")

        let engine = SoundEngine()
        for sw in builtIn {
            XCTAssertTrue(engine.loadSwitch(sw), "Failed to load sound pack \(sw.id)")
        }

        let groups = SwitchCatalog.groupedSwitches(builtIn)
        XCTAssertEqual(groups.map(\.brand), ["Cherry MX™", "Everglide™", "NovelKeys™", "Enthusiast", "Topre™"])
    }

    func testKeyLayoutMapRolesAndPan() {
        XCTAssertEqual(KeyLayoutMap.role(for: 49), .space)
        XCTAssertEqual(KeyLayoutMap.stereoPan(for: 49), 0.0, accuracy: 0.01)

        XCTAssertEqual(KeyLayoutMap.role(for: 36), .enter)
        XCTAssertEqual(KeyLayoutMap.role(for: 51), .backspace)
        XCTAssertEqual(KeyLayoutMap.role(for: 56), .modifier)
        XCTAssertEqual(KeyLayoutMap.role(for: 0), .alpha)

        // Left side keys < -0.4, right side keys > +0.4
        XCTAssertLessThan(KeyLayoutMap.stereoPan(for: 12), -0.4) // Q
        XCTAssertLessThan(KeyLayoutMap.stereoPan(for: 0), -0.4)  // A
        XCTAssertGreaterThan(KeyLayoutMap.stereoPan(for: 35), 0.4) // P
        XCTAssertGreaterThan(KeyLayoutMap.stereoPan(for: 36), 0.5) // Return
    }

    func testTypingStatsTrackerAndReset() {
        let tempURL = FileManager.default.temporaryDirectory
            .appendingPathComponent("clonck_test_stats_\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: tempURL) }

        let tracker = TypingStatsTracker(storageURL: tempURL)
        tracker.recordKeystroke(switchId: "cherrymx_black_pbt", now: 100.0)
        tracker.recordKeystroke(switchId: "cherrymx_black_pbt", now: 100.1)
        tracker.recordKeystroke(switchId: "everglide_oreo", now: 100.2)

        XCTAssertEqual(tracker.snapshot.todayCount, 3)
        XCTAssertEqual(tracker.snapshot.totalKeystrokes, 3)
        XCTAssertEqual(tracker.snapshot.perSwitchCounts["cherrymx_black_pbt"], 2)

        tracker.resetAll()
        XCTAssertEqual(tracker.snapshot.todayCount, 0)
        XCTAssertEqual(tracker.snapshot.totalKeystrokes, 0)
    }

    func testHotkeyDefaultDisplay() {
        XCTAssertEqual(HotkeyBinding.defaultToggle.displayString, "⇧⌘K")
    }

    func testAcousticSettingsCodableAndMenuBarIcon() throws {
        var settings = AcousticSettings.default
        settings.pitchOffsetSemitones = -2.5
        settings.spatialWidth = 0.9
        let data = try JSONEncoder().encode(settings)
        let decoded = try JSONDecoder().decode(AcousticSettings.self, from: data)
        XCTAssertEqual(decoded, settings)

        let activeImg = MenuBarIconRenderer.makeStatusBarImage(isActive: true)
        let mutedImg = MenuBarIconRenderer.makeStatusBarImage(isActive: false)
        XCTAssertTrue(activeImg.isTemplate)
        XCTAssertTrue(mutedImg.isTemplate)
        XCTAssertEqual(activeImg.size, NSSize(width: 18, height: 18))
    }

    func testDSPEngineRoomAmbienceAndResampling() {
        let sr = 48_000.0
        guard let engine = clonck_dsp_create(sr) else {
            return XCTFail("Failed to create DSP engine")
        }
        defer { clonck_dsp_destroy(engine) }

        var samples = [Float](repeating: 0, count: 256)
        for i in 0..<256 {
            samples[i] = Float(sin(2.0 * .pi * 300.0 * Double(i) / 44_100.0) * 0.5)
        }
        let bank: UnsafeMutablePointer<ClonckSampleBank>? = samples.withUnsafeBufferPointer { bufPtr in
            var p: UnsafePointer<Float>? = bufPtr.baseAddress
            var l: UInt32 = 256
            return clonck_sample_bank_create(&p, &l, 1, 44_100.0)
        }
        guard let sampleBank = bank else { return XCTFail("Failed to create sample bank") }
        _ = clonck_dsp_swap_bank(engine, sampleBank)

        clonck_dsp_set_params(engine, 1.0, 0.8, 0.7, false)
        XCTAssertTrue(clonck_dsp_trigger(engine, 0, 1.0, 0.85, -0.5))

        var outL = [Float](repeating: 0, count: 1024)
        var outR = [Float](repeating: 0, count: 1024)
        clonck_dsp_render(engine, &outL, &outR, 1024)

        let maxL = outL.map { abs($0) }.max() ?? 0
        let maxR = outR.map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(maxL, 0.01)
        XCTAssertGreaterThan(maxR, 0.01)
        XCTAssertGreaterThan(clonck_dsp_get_peak_level(engine), 0.01)
    }

    func testSoundEngineLoadsBuiltInSwitchAndRendersKeystroke() throws {
        let profiles = SwitchCatalog.loadAllSwitches()
        guard let holyPanda = profiles.first(where: { $0.id == "holy_pandas" }) else {
            return XCTFail("Missing built-in holy_pandas switch profile")
        }

        let engine = SoundEngine()
        defer { engine.pause() }
        XCTAssertTrue(engine.loadSwitch(holyPanda))
        engine.updateParameters(settings: .default, isEnabled: true)
        engine.triggerKey(keyCode: 0, isDown: true)

        let rendered = engine.renderMainDSPForTesting(frameCount: 2048)
        let peakL = rendered.left.map { abs($0) }.max() ?? 0
        let peakR = rendered.right.map { abs($0) }.max() ?? 0
        XCTAssertGreaterThan(peakL, 0.01)
        XCTAssertGreaterThan(peakR, 0.01)
        XCTAssertLessThanOrEqual(peakL, 1.0)
        XCTAssertLessThanOrEqual(peakR, 1.0)
    }

    func testKeystrokeMonitorPermissionStateConsistency() {
        let perm = KeystrokeMonitor.checkPermission(prompt: false)
        let monitor = KeystrokeMonitor()
        defer { monitor.stop() }
        monitor.refreshAccessibilityAndTap()

        let expectedGranted = perm.axTrusted || perm.listenTrusted
        XCTAssertEqual(monitor.isAccessibilityGranted, expectedGranted)
        if !expectedGranted {
            XCTAssertFalse(monitor.isTapActive)
        }
    }
}
