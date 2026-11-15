import AVFoundation
import ClonckAudioDSP
import Foundation
import os

private final class LoadedRoleSlots {
    var alphaDown: [UInt32] = []
    var alphaUp: [UInt32] = []
    var spaceDown: [UInt32] = []
    var spaceUp: [UInt32] = []
    var enterDown: [UInt32] = []
    var enterUp: [UInt32] = []
    var backspaceDown: [UInt32] = []
    var modifierDown: [UInt32] = []
    var modifierUp: [UInt32] = []

    var syntheticUpFallback = false
    var syntheticLargeKeyFallback = false
}

private struct RuntimeTriggerConfig {
    var settings: AcousticSettings = .default
    var isEnabled: Bool = true
    var isEngineStarted: Bool = false
    var slots: LoadedRoleSlots = LoadedRoleSlots()
}

final class SoundEngine {
    private let audioEngine = AVAudioEngine()
    private var mainSourceNode: AVAudioSourceNode?
    private var previewSourceNode: AVAudioSourceNode?

    private let mainDSP: OpaquePointer
    private let previewDSP: OpaquePointer

    private let configLock = OSAllocatedUnfairLock(initialState: RuntimeTriggerConfig())
    private var lastVariantByBucket: [String: Int] = [:]
    private let variantLock = NSLock()

    // Delayed reclamation list so in-flight audio callbacks never see freed sample banks
    private var retiredBanks: [UnsafeMutablePointer<ClonckSampleBank>] = []
    private var previewWorkItems: [DispatchWorkItem] = []

    private var activeSwitchProfile: SwitchProfile?
    private var engineSampleRate: Double = 48_000.0
    private var isEngineRunning = false

    init() {
        let initialSR = audioEngine.outputNode.outputFormat(forBus: 0).sampleRate
        let validSR = initialSR > 8000 ? initialSR : 48_000.0
        self.engineSampleRate = validSR
        self.mainDSP = clonck_dsp_create(validSR)
        self.previewDSP = clonck_dsp_create(validSR)

        setupAudioGraph(sampleRate: validSR)

        NotificationCenter.default.addObserver(
            self,
            selector: #selector(handleEngineConfigChange(_:)),
            name: .AVAudioEngineConfigurationChange,
            object: audioEngine
        )
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
        cancelPreview()
        audioEngine.stop()
        clonck_dsp_destroy(mainDSP)
        clonck_dsp_destroy(previewDSP)
        for bank in retiredBanks {
            clonck_sample_bank_destroy(bank)
        }
    }

    private func setupAudioGraph(sampleRate: Double) {
        audioEngine.stop()
        if let node = mainSourceNode { audioEngine.detach(node) }
        if let node = previewSourceNode { audioEngine.detach(node) }

        let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: 2)!

        let dspPtr = mainDSP
        let mainNode = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let outL = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let outR = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            clonck_dsp_render(dspPtr, outL, outR, frameCount)
            return noErr
        }

        let prevPtr = previewDSP
        let prevNode = AVAudioSourceNode(format: format) { _, _, frameCount, audioBufferList -> OSStatus in
            let abl = UnsafeMutableAudioBufferListPointer(audioBufferList)
            guard abl.count >= 2,
                  let outL = abl[0].mData?.assumingMemoryBound(to: Float.self),
                  let outR = abl[1].mData?.assumingMemoryBound(to: Float.self) else {
                return noErr
            }
            clonck_dsp_render(prevPtr, outL, outR, frameCount)
            return noErr
        }

        mainSourceNode = mainNode
        previewSourceNode = prevNode

        audioEngine.attach(mainNode)
        audioEngine.attach(prevNode)
        audioEngine.connect(mainNode, to: audioEngine.mainMixerNode, format: format)
        audioEngine.connect(prevNode, to: audioEngine.mainMixerNode, format: format)
        audioEngine.mainMixerNode.outputVolume = 1.0
        audioEngine.prepare()

        clonck_dsp_set_sample_rate(mainDSP, sampleRate)
        clonck_dsp_set_sample_rate(previewDSP, sampleRate)
        self.engineSampleRate = sampleRate
    }

    func start() {
        if audioEngine.isRunning {
            isEngineRunning = true
            configLock.withLock { $0.isEngineStarted = true }
            return
        }
        do {
            audioEngine.prepare()
            try audioEngine.start()
            isEngineRunning = true
            configLock.withLock { $0.isEngineStarted = true }
        } catch {
            isEngineRunning = false
            configLock.withLock { $0.isEngineStarted = false }
        }
    }

    func pause() {
        clonck_dsp_silence_all(mainDSP)
        clonck_dsp_silence_all(previewDSP)
        if audioEngine.isRunning {
            audioEngine.pause()
        }
        isEngineRunning = false
        configLock.withLock { $0.isEngineStarted = false }
    }

    @objc private func handleEngineConfigChange(_ notification: Notification) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.isEngineRunning = false
            self.configLock.withLock { $0.isEngineStarted = false }
            let newSR = self.audioEngine.outputNode.outputFormat(forBus: 0).sampleRate
            let validSR = newSR > 8000 ? newSR : 48_000.0
            self.audioEngine.stop()
            self.audioEngine.reset()
            self.setupAudioGraph(sampleRate: validSR)
            if self.configLock.withLock({ $0.isEnabled }) {
                self.start()
            }
        }
    }

    func updateParameters(settings: AcousticSettings, isEnabled: Bool) {
        configLock.withLock { state in
            state.settings = settings
            state.isEnabled = isEnabled
        }
        let muted = !isEnabled
        clonck_dsp_set_params(
            mainDSP,
            Float(settings.masterVolume),
            Float(settings.spatialWidth),
            Float(settings.roomAmbience),
            muted
        )
        // Preview engine remains audible even when global typing is muted so user can test switches
        clonck_dsp_set_params(
            previewDSP,
            Float(max(0.25, settings.masterVolume)),
            Float(settings.spatialWidth),
            Float(settings.roomAmbience),
            false
        )

        if isEnabled && !audioEngine.isRunning {
            start()
        }
    }

    @discardableResult
    func loadSwitch(_ profile: SwitchProfile) -> Bool {
        guard let (bank, slots) = buildSampleBank(from: profile.directoryURL) else {
            return false
        }
        activeSwitchProfile = profile
        configLock.withLock { state in
            state.slots = slots
        }
        if let oldBank = clonck_dsp_swap_bank(mainDSP, bank) {
            retireBankLater(oldBank)
        }
        return true
    }

    func triggerKey(keyCode: UInt16, isDown: Bool) {
        let snapshot = configLock.withLock { $0 }
        guard snapshot.isEnabled else { return }
        if !isDown && !snapshot.settings.playUpstrokes { return }

        if !snapshot.isEngineStarted {
            DispatchQueue.main.async { [weak self] in self?.start() }
        }

        let role = KeyLayoutMap.role(for: keyCode)
        let pan = KeyLayoutMap.stereoPan(for: keyCode)

        guard let selection = pickBufferAndModulation(
            role: role,
            isDown: isDown,
            slots: snapshot.slots,
            settings: snapshot.settings
        ) else { return }

        // Organic randomized pitch & subtle micro-velocity humanization
        let randRange = snapshot.settings.randomPitchAmount
        let randPitch = randRange > 0.0001
            ? Float.random(in: Float(1.0 - randRange)...Float(1.0 + randRange))
            : 1.0
        let semitoneFactor = Float(pow(2.0, snapshot.settings.pitchOffsetSemitones / 12.0))
        let randGain = Float.random(in: 0.92...1.04)

        let finalPitch = selection.pitchMultiplier * semitoneFactor * randPitch
        let finalGain = selection.gainMultiplier * randGain

        _ = clonck_dsp_trigger(mainDSP, selection.bufferIndex, finalGain, finalPitch, pan)
    }

    /// Plays a natural 5-keystroke cadence ("clonck ") on the preview engine without disrupting active switch.
    func auditionSwitch(_ profile: SwitchProfile) {
        cancelPreview()
        if !audioEngine.isRunning {
            start()
        }
        guard let (bank, slots) = buildSampleBank(from: profile.directoryURL) else { return }
        if let oldBank = clonck_dsp_swap_bank(previewDSP, bank) {
            retireBankLater(oldBank)
        }

        let settings = configLock.withLock { $0.settings }
        clonck_dsp_set_params(
            previewDSP,
            Float(max(0.30, settings.masterVolume)),
            Float(settings.spatialWidth),
            Float(settings.roomAmbience),
            false
        )

        // Play 5 crisp keystrokes (down + up pairs) across the stereo keyboard ending with Spacebar
        let sequence: [(delay: TimeInterval, role: KeyAcousticRole, pan: Float, isDown: Bool)] = [
            (0.000, .alpha, -0.23, true),
            (0.055, .alpha, -0.23, false),
            (0.095, .alpha,  0.39, true),
            (0.150, .alpha,  0.39, false),
            (0.185, .alpha,  0.36, true),
            (0.240, .alpha,  0.36, false),
            (0.280, .alpha,  0.11, true),
            (0.335, .alpha,  0.11, false),
            (0.385, .space,  0.00, true),
            (0.455, .space,  0.00, false)
        ]

        for step in sequence {
            if !step.isDown && !settings.playUpstrokes { continue }
            let item = DispatchWorkItem { [weak self] in
                guard let self else { return }
                guard let sel = self.pickBufferAndModulation(
                    role: step.role,
                    isDown: step.isDown,
                    slots: slots,
                    settings: settings
                ) else { return }
                let semitone = Float(pow(2.0, settings.pitchOffsetSemitones / 12.0))
                let randP = Float.random(in: 0.965...1.035)
                _ = clonck_dsp_trigger(
                    self.previewDSP,
                    sel.bufferIndex,
                    sel.gainMultiplier,
                    sel.pitchMultiplier * semitone * randP,
                    step.pan
                )
            }
            previewWorkItems.append(item)
            DispatchQueue.main.asyncAfter(deadline: .now() + step.delay, execute: item)
        }
    }

    func cancelPreview() {
        for item in previewWorkItems { item.cancel() }
        previewWorkItems.removeAll()
    }

    func currentTelemetry() -> (peak: Float, activeVoices: UInt32) {
        (clonck_dsp_get_peak_level(mainDSP), clonck_dsp_get_active_voices(mainDSP))
    }

    // MARK: - Private Helpers

    private func pickBufferAndModulation(
        role: KeyAcousticRole,
        isDown: Bool,
        slots: LoadedRoleSlots,
        settings: AcousticSettings
    ) -> (bufferIndex: UInt32, gainMultiplier: Float, pitchMultiplier: Float)? {
        let bucketKey: String
        let candidates: [UInt32]
        var gainMul: Float = 1.0
        var pitchMul: Float = 1.0

        let depthScale = Float(1.0 - (settings.largeKeyDepth - 0.5) * 0.24) // deeper pitch when largeKeyDepth > 0.5

        switch (role, isDown) {
        case (.alpha, true):
            bucketKey = "alpha_d"
            candidates = slots.alphaDown
        case (.alpha, false):
            bucketKey = "alpha_u"
            if !slots.alphaUp.isEmpty {
                candidates = slots.alphaUp
            } else {
                candidates = slots.alphaDown
                gainMul *= 0.45
                pitchMul *= 1.25
            }
            gainMul *= Float(settings.upstrokeVolume)

        case (.space, true):
            bucketKey = "space_d"
            if !slots.spaceDown.isEmpty {
                candidates = slots.spaceDown
                pitchMul *= depthScale
            } else {
                candidates = slots.alphaDown
                pitchMul *= 0.76 * depthScale
                gainMul *= 1.12
            }
        case (.space, false):
            bucketKey = "space_u"
            if !slots.spaceUp.isEmpty {
                candidates = slots.spaceUp
                pitchMul *= depthScale
            } else if !slots.alphaUp.isEmpty {
                candidates = slots.alphaUp
                pitchMul *= 0.80 * depthScale
            } else {
                candidates = slots.alphaDown
                pitchMul *= 0.96
                gainMul *= 0.48
            }
            gainMul *= Float(settings.upstrokeVolume)

        case (.enter, true):
            bucketKey = "enter_d"
            if !slots.enterDown.isEmpty {
                candidates = slots.enterDown
                pitchMul *= (0.5 + 0.5 * depthScale)
            } else {
                candidates = slots.alphaDown
                pitchMul *= 0.85 * depthScale
                gainMul *= 1.06
            }
        case (.enter, false):
            bucketKey = "enter_u"
            if !slots.enterUp.isEmpty {
                candidates = slots.enterUp
            } else {
                candidates = slots.alphaUp.isEmpty ? slots.alphaDown : slots.alphaUp
                if slots.alphaUp.isEmpty { gainMul *= 0.46; pitchMul *= 1.1 }
            }
            gainMul *= Float(settings.upstrokeVolume)

        case (.backspace, true):
            bucketKey = "bs_d"
            if !slots.backspaceDown.isEmpty {
                candidates = slots.backspaceDown
                pitchMul *= (0.5 + 0.5 * depthScale)
            } else {
                candidates = slots.alphaDown
                pitchMul *= 0.90
            }
        case (.backspace, false):
            bucketKey = "bs_u"
            candidates = slots.alphaUp.isEmpty ? slots.alphaDown : slots.alphaUp
            if slots.alphaUp.isEmpty { gainMul *= 0.45; pitchMul *= 1.15 }
            gainMul *= Float(settings.upstrokeVolume)

        case (.modifier, true):
            bucketKey = "mod_d"
            if !slots.modifierDown.isEmpty {
                candidates = slots.modifierDown
            } else {
                candidates = slots.alphaDown
                pitchMul *= 0.90
                gainMul *= 0.94
            }
        case (.modifier, false):
            bucketKey = "mod_u"
            if !slots.modifierUp.isEmpty {
                candidates = slots.modifierUp
            } else {
                candidates = slots.alphaUp.isEmpty ? slots.alphaDown : slots.alphaUp
                if slots.alphaUp.isEmpty { gainMul *= 0.42; pitchMul *= 1.12 }
            }
            gainMul *= Float(settings.upstrokeVolume)
        }

        guard !candidates.isEmpty else { return nil }
        let idx = chooseNonRepeatingIndex(count: candidates.count, bucket: bucketKey)
        return (candidates[idx], gainMul, pitchMul)
    }

    private func chooseNonRepeatingIndex(count: Int, bucket: String) -> Int {
        if count <= 1 { return 0 }
        variantLock.lock()
        defer { variantLock.unlock() }
        let last = lastVariantByBucket[bucket] ?? -1
        var pick = Int.random(in: 0..<count)
        if pick == last {
            pick = (pick + Int.random(in: 1..<count)) % count
        }
        lastVariantByBucket[bucket] = pick
        return pick
    }

    private func retireBankLater(_ oldBank: UnsafeMutablePointer<ClonckSampleBank>) {
        retiredBanks.append(oldBank)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
            guard let self else {
                clonck_sample_bank_destroy(oldBank)
                return
            }
            self.retiredBanks.removeAll { $0 == oldBank }
            clonck_sample_bank_destroy(oldBank)
        }
    }

    private func buildSampleBank(from directory: URL) -> (UnsafeMutablePointer<ClonckSampleBank>, LoadedRoleSlots)? {
        let fm = FileManager.default
        guard let urls = try? fm.contentsOfDirectory(
            at: directory,
            includingPropertiesForKeys: nil,
            options: [.skipsHiddenFiles]
        ) else {
            return nil
        }

        let audioExts: Set<String> = ["wav", "caf", "aif", "aiff"]
        let audioFiles = urls
            .filter { audioExts.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }

        guard !audioFiles.isEmpty else { return nil }

        var rawBuffers: [[Float]] = []
        var detectedSR: Double = 48_000.0
        let slots = LoadedRoleSlots()
        var fallbackAll: [UInt32] = []

        for url in audioFiles {
            guard rawBuffers.count < Int(CLONCK_MAX_SLOTS) else { break }
            guard let (samples, sr) = readMonoFloatSamples(from: url) else { continue }
            if rawBuffers.isEmpty { detectedSR = sr }

            let slotIdx = UInt32(rawBuffers.count)
            rawBuffers.append(samples)
            fallbackAll.append(slotIdx)

            let name = url.deletingPathExtension().lastPathComponent.lowercased()
            if name.hasPrefix("space_down") {
                slots.spaceDown.append(slotIdx)
            } else if name.hasPrefix("space_up") {
                slots.spaceUp.append(slotIdx)
            } else if name.hasPrefix("enter_down") || name.hasPrefix("return_down") {
                slots.enterDown.append(slotIdx)
            } else if name.hasPrefix("enter_up") || name.hasPrefix("return_up") {
                slots.enterUp.append(slotIdx)
            } else if name.hasPrefix("backspace_down") || name.hasPrefix("delete_down") {
                slots.backspaceDown.append(slotIdx)
            } else if name.hasPrefix("modifier_down") || name.hasPrefix("mod_down") {
                slots.modifierDown.append(slotIdx)
            } else if name.hasPrefix("modifier_up") || name.hasPrefix("mod_up") {
                slots.modifierUp.append(slotIdx)
            } else if name.hasPrefix("up") {
                slots.alphaUp.append(slotIdx)
            } else if name.hasPrefix("down") {
                slots.alphaDown.append(slotIdx)
            }
        }

        if slots.alphaDown.isEmpty {
            slots.alphaDown = fallbackAll
        }
        guard !slots.alphaDown.isEmpty else { return nil }

        // Build C sample bank safely via contiguous pointer arrays
        let count = rawBuffers.count
        var ptrs: [UnsafePointer<Float>?] = Array(repeating: nil, count: count)
        let lengths: [UInt32] = rawBuffers.map { UInt32($0.count) }

        // Pin array buffers for the duration of clonck_sample_bank_create (which copies internally)
        func createWithPinned(index: Int) -> UnsafeMutablePointer<ClonckSampleBank>? {
            if index == count {
                return ptrs.withUnsafeBufferPointer { ptrBuf in
                    lengths.withUnsafeBufferPointer { lenBuf in
                        clonck_sample_bank_create(ptrBuf.baseAddress, lenBuf.baseAddress, UInt32(count), detectedSR)
                    }
                }
            }
            return rawBuffers[index].withUnsafeBufferPointer { buf in
                ptrs[index] = buf.baseAddress
                return createWithPinned(index: index + 1)
            }
        }

        guard let bank = createWithPinned(index: 0) else { return nil }
        return (bank, slots)
    }

    private func readMonoFloatSamples(from url: URL) -> ([Float], Double)? {
        guard let file = try? AVAudioFile(forReading: url) else { return nil }
        let fileFormat = file.processingFormat
        let frameCount = AVAudioFrameCount(file.length)
        guard frameCount > 0 else { return nil }

        let targetSR = fileFormat.sampleRate > 8000 ? fileFormat.sampleRate : 48_000.0
        guard let monoFloatFormat = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: targetSR,
            channels: 1,
            interleaved: false
        ) else { return nil }

        guard let srcBuffer = AVAudioPCMBuffer(pcmFormat: fileFormat, frameCapacity: frameCount) else {
            return nil
        }
        do {
            try file.read(into: srcBuffer)
        } catch {
            return nil
        }

        if fileFormat.channelCount == 1 && fileFormat.commonFormat == .pcmFormatFloat32 {
            guard let data = srcBuffer.floatChannelData?[0] else { return nil }
            let count = Int(srcBuffer.frameLength)
            return (Array(UnsafeBufferPointer(start: data, count: count)), targetSR)
        }

        // Mix down multi-channel or convert non-float PCM to mono float32
        let count = Int(srcBuffer.frameLength)
        if fileFormat.commonFormat == .pcmFormatFloat32, let chData = srcBuffer.floatChannelData {
            let chCount = Int(fileFormat.channelCount)
            var mono = [Float](repeating: 0, count: count)
            let inv = 1.0 / Float(max(1, chCount))
            for ch in 0..<chCount {
                let ptr = chData[ch]
                for i in 0..<count {
                    mono[i] += ptr[i] * inv
                }
            }
            return (mono, targetSR)
        }

        guard let converter = AVAudioConverter(from: fileFormat, to: monoFloatFormat),
              let dstBuffer = AVAudioPCMBuffer(pcmFormat: monoFloatFormat, frameCapacity: frameCount) else {
            return nil
        }
        var consumed = false
        var convError: NSError?
        converter.convert(to: dstBuffer, error: &convError) { _, outStatus in
            if consumed {
                outStatus.pointee = .endOfStream
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return srcBuffer
        }
        guard convError == nil, let ptr = dstBuffer.floatChannelData?[0] else { return nil }
        return (Array(UnsafeBufferPointer(start: ptr, count: Int(dstBuffer.frameLength))), targetSR)
    }

    /// Renders PCM frames directly from the main DSP graph (used in unit tests).
    func renderMainDSPForTesting(frameCount: Int) -> (left: [Float], right: [Float]) {
        var left = [Float](repeating: 0, count: frameCount)
        var right = [Float](repeating: 0, count: frameCount)
        left.withUnsafeMutableBufferPointer { lBuf in
            right.withUnsafeMutableBufferPointer { rBuf in
                clonck_dsp_render(mainDSP, lBuf.baseAddress, rBuf.baseAddress, UInt32(frameCount))
            }
        }
        return (left, right)
    }
}
