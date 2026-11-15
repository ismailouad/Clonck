#!/usr/bin/env swift

import AVFoundation
import Foundation

let sampleRate = 48_000.0

struct Biquad {
    private var b0: Double, b1: Double, b2: Double, a1: Double, a2: Double
    private var x1: Double = 0, x2: Double = 0, y1: Double = 0, y2: Double = 0

    static func highpass(freq: Double, q: Double = 0.7071, fs: Double = sampleRate) -> Biquad {
        let w0 = 2.0 * .pi * freq / fs
        let alpha = sin(w0) / (2.0 * q)
        let cosW = cos(w0)
        let a0 = 1.0 + alpha
        return Biquad(
            b0: ((1.0 + cosW) / 2.0) / a0, b1: -(1.0 + cosW) / a0, b2: ((1.0 + cosW) / 2.0) / a0,
            a1: (-2.0 * cosW) / a0, a2: (1.0 - alpha) / a0
        )
    }

    static func lowpass(freq: Double, q: Double = 0.7071, fs: Double = sampleRate) -> Biquad {
        let w0 = 2.0 * .pi * min(freq, fs * 0.46) / fs
        let alpha = sin(w0) / (2.0 * q)
        let cosW = cos(w0)
        let a0 = 1.0 + alpha
        return Biquad(
            b0: ((1.0 - cosW) / 2.0) / a0, b1: (1.0 - cosW) / a0, b2: ((1.0 - cosW) / 2.0) / a0,
            a1: (-2.0 * cosW) / a0, a2: (1.0 - alpha) / a0
        )
    }

    static func lowShelf(freq: Double, gainDB: Double, slope: Double = 0.7, fs: Double = sampleRate) -> Biquad {
        let A = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * .pi * freq / fs
        let cosW = cos(w0)
        let sinW = sin(w0)
        let alpha = sinW / 2.0 * sqrt((A + 1.0 / A) * (1.0 / slope - 1.0) + 2.0)
        let twoSqrtAAlpha = 2.0 * sqrt(A) * alpha
        let a0 = (A + 1.0) + (A - 1.0) * cosW + twoSqrtAAlpha
        return Biquad(
            b0: (A * ((A + 1.0) - (A - 1.0) * cosW + twoSqrtAAlpha)) / a0,
            b1: (2.0 * A * ((A - 1.0) - (A + 1.0) * cosW)) / a0,
            b2: (A * ((A + 1.0) - (A - 1.0) * cosW - twoSqrtAAlpha)) / a0,
            a1: (-2.0 * ((A - 1.0) + (A + 1.0) * cosW)) / a0,
            a2: ((A + 1.0) + (A - 1.0) * cosW - twoSqrtAAlpha) / a0
        )
    }

    static func peaking(freq: Double, q: Double, gainDB: Double, fs: Double = sampleRate) -> Biquad {
        let A = pow(10.0, gainDB / 40.0)
        let w0 = 2.0 * .pi * freq / fs
        let alpha = sin(w0) / (2.0 * q)
        let cosW = cos(w0)
        let a0 = 1.0 + alpha / A
        return Biquad(
            b0: (1.0 + alpha * A) / a0,
            b1: (-2.0 * cosW) / a0,
            b2: (1.0 - alpha * A) / a0,
            a1: (-2.0 * cosW) / a0,
            a2: (1.0 - alpha / A) / a0
        )
    }

    mutating func process(_ x: Double) -> Double {
        let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
        x2 = x1; x1 = x; y2 = y1; y1 = y
        return y
    }
}

struct EQProfile {
    let lowShelfDB: Double
    let glareCutDB: Double
    let lowpassHz: Double
}

func loadMono48k(url: URL) throws -> [Float] {
    let f = try AVAudioFile(forReading: url)
    let len = Int(f.length)
    let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: f.fileFormat.channelCount, interleaved: false)!
    let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(len))!
    try f.read(into: buf)
    let n = Int(buf.frameLength)
    let ch = Int(fmt.channelCount)
    guard let chData = buf.floatChannelData else { return [] }
    var mono = [Float](repeating: 0, count: n)
    if ch == 1 {
        let p = chData[0]
        for i in 0..<n { mono[i] = p[i] }
    } else {
        let inv = 1.0 / Float(ch)
        for c in 0..<ch {
            let p = chData[c]
            for i in 0..<n { mono[i] += p[i] * inv }
        }
    }
    return mono
}

func applyMasteringEQ(_ samples: [Float], eq: EQProfile) -> [Float] {
    var hp = Biquad.highpass(freq: 45.0)
    var ls = Biquad.lowShelf(freq: 520.0, gainDB: eq.lowShelfDB, slope: 0.72)
    var pk = Biquad.peaking(freq: 2550.0, q: 0.85, gainDB: eq.glareCutDB)
    var lp = Biquad.lowpass(freq: eq.lowpassHz, q: 0.7071)

    return samples.map { s in
        var y = Double(s)
        y = hp.process(y)
        y = ls.process(y)
        y = pk.process(y)
        y = lp.process(y)
        return Float(y)
    }
}

func alignAndTrim(samples: [Float], maxDurationMs: Double) -> [Float] {
    guard samples.count > 480 else { return samples }
    var pk: Float = 0
    var pkIdx = 0
    for i in 0..<samples.count {
        let a = abs(samples[i])
        if a > pk { pk = a; pkIdx = i }
    }
    guard pk > 1e-5 else { return samples }

    let searchBack = max(0, pkIdx - Int(0.012 * sampleRate))
    var onsetIdx = pkIdx
    for i in searchBack...pkIdx {
        if abs(samples[i]) >= pk * 0.18 {
            onsetIdx = i
            break
        }
    }

    let startIdx = max(0, onsetIdx - 28) // 0.58ms before transient onset
    let maxSamples = Int((maxDurationMs / 1000.0) * sampleRate)
    let endIdx = min(samples.count, startIdx + maxSamples)
    guard endIdx - startIdx > 600 else { return samples }

    var out = Array(samples[startIdx..<endIdx])

    // 0.25ms smooth start fade-in
    let fadeIn = min(12, out.count / 8)
    for i in 0..<fadeIn {
        let w = Float(0.5 * (1.0 - cos(.pi * Double(i) / Double(max(1, fadeIn)))))
        out[i] *= w
    }

    // Smooth 22ms tail fade-out to zero (keeps natural room body intact until the end)
    let fadeOut = min(out.count / 2, Int(0.022 * sampleRate))
    for i in 0..<fadeOut {
        let idx = out.count - 1 - i
        let w = Float(0.5 * (1.0 - cos(.pi * Double(i) / Double(max(1, fadeOut)))))
        out[idx] *= w
    }
    out[out.count - 1] = 0
    return out
}

func peakOf(_ s: [Float]) -> Float {
    var pk: Float = 0
    for x in s { pk = max(pk, abs(x)) }
    return pk
}

func writeWAV24(_ samples: [Float], scale: Float, to url: URL) throws {
    let scaled = samples.map { s -> Float in
        let v = s * scale
        // Transparent safety ceiling only above 0.94
        if abs(v) <= 0.94 { return v }
        let sign: Float = v >= 0 ? 1 : -1
        return sign * (0.94 + 0.05 * Float(tanh(Double(abs(v) - 0.94) / 0.15)))
    }

    let fmt = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: sampleRate, channels: 1, interleaved: false)!
    let buf = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: AVAudioFrameCount(scaled.count))!
    buf.frameLength = AVAudioFrameCount(scaled.count)
    if let p = buf.floatChannelData?[0] {
        for i in 0..<scaled.count { p[i] = scaled[i] }
    }
    let settings: [String: Any] = [
        AVFormatIDKey: kAudioFormatLinearPCM,
        AVSampleRateKey: sampleRate,
        AVNumberOfChannelsKey: 1,
        AVLinearPCMBitDepthKey: 24,
        AVLinearPCMIsFloatKey: false,
        AVLinearPCMIsBigEndianKey: false,
        AVLinearPCMIsNonInterleaved: false
    ]
    let file = try AVAudioFile(forWriting: url, settings: settings, commonFormat: .pcmFormatFloat32, interleaved: false)
    try file.write(from: buf)
}

func extractWindow(_ audio: [Float], t0Ms: Double, t1Ms: Double, padBeforeMs: Double = 6.0, padAfterMs: Double = 24.0) -> [Float] {
    let lo = max(0, Int((t0Ms - padBeforeMs) / 1000.0 * sampleRate))
    let hi = min(audio.count, Int((t1Ms + padAfterMs) / 1000.0 * sampleRate))
    guard hi > lo else { return [] }
    return Array(audio[lo..<hi])
}

let thomasRoot = URL(fileURLWithPath: CommandLine.arguments[1])
let mvRoot     = URL(fileURLWithPath: CommandLine.arguments[2])
let outRoot    = URL(fileURLWithPath: CommandLine.arguments[3])

let fm = FileManager.default
// Preserve LICENSE files while refreshing switch folders
let existingLicenses = ["LICENSE_MECHVIBES.txt", "LICENSE_THOMAS_LAI.txt"]
var savedLicenses: [(String, Data)] = []
for lic in existingLicenses {
    if let data = try? Data(contentsOf: outRoot.appendingPathComponent(lic)) {
        savedLicenses.append((lic, data))
    }
}
try? fm.removeItem(at: outRoot)
try fm.createDirectory(at: outRoot, withIntermediateDirectories: true)
for (lic, data) in savedLicenses {
    try data.write(to: outRoot.appendingPathComponent(lic))
}

// MARK: - 1. Process Thomas Lai MIT Full-Travel Studio Packs

struct ThomasPackSpec {
    let src: String
    let dst: String
    let eq: EQProfile
}

let thomasPacks: [ThomasPackSpec] = [
    ThomasPackSpec(src: "mxblack-travel", dst: "mxblack_travel", eq: EQProfile(lowShelfDB: 5.5, glareCutDB: -4.0, lowpassHz: 7200)),
    ThomasPackSpec(src: "cream-travel",   dst: "novelkeys_cream",eq: EQProfile(lowShelfDB: 5.0, glareCutDB: -3.5, lowpassHz: 7400)),
    ThomasPackSpec(src: "holy-pandas",    dst: "holy_pandas",    eq: EQProfile(lowShelfDB: 4.5, glareCutDB: -3.0, lowpassHz: 7500)),
    ThomasPackSpec(src: "turquoise",      dst: "turquoise",      eq: EQProfile(lowShelfDB: 5.0, glareCutDB: -3.5, lowpassHz: 7200)),
    ThomasPackSpec(src: "mxbrown-travel", dst: "mxbrown_travel", eq: EQProfile(lowShelfDB: 4.5, glareCutDB: -3.0, lowpassHz: 7600)),
    ThomasPackSpec(src: "mxblue-travel",  dst: "mxblue_travel",  eq: EQProfile(lowShelfDB: 3.5, glareCutDB: -2.0, lowpassHz: 9400))
]

for spec in thomasPacks {
    let sDir = thomasRoot.appendingPathComponent(spec.src)
    let pressDir = sDir.appendingPathComponent("press")
    let relDir = sDir.appendingPathComponent("release")
    let dstDir = outRoot.appendingPathComponent(spec.dst)
    try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)

    var alphaDowns: [[Float]] = []
    for i in 0...4 {
        let u = pressDir.appendingPathComponent("GENERIC_R\(i).wav")
        if fm.fileExists(atPath: u.path) {
            let raw = applyMasteringEQ(try loadMono48k(url: u), eq: spec.eq)
            alphaDowns.append(alignAndTrim(samples: raw, maxDurationMs: 110))
        }
    }
    let sortedAlphaPeaks = alphaDowns.map { peakOf($0) }.sorted()
    let refPeak = max(0.01, sortedAlphaPeaks[sortedAlphaPeaks.count / 2])
    let packScale = Float(0.68) / refPeak

    for (i, buf) in alphaDowns.enumerated() {
        try writeWAV24(buf, scale: packScale, to: dstDir.appendingPathComponent("down_\(i).wav"))
    }

    // Press special keys
    for (srcName, dstPrefix, maxDur) in [("SPACE", "space_down", 165.0), ("ENTER", "enter_down", 130.0), ("BACKSPACE", "backspace_down", 120.0)] {
        let u = pressDir.appendingPathComponent("\(srcName).wav")
        if fm.fileExists(atPath: u.path) {
            let raw = applyMasteringEQ(try loadMono48k(url: u), eq: spec.eq)
            let trimmed = alignAndTrim(samples: raw, maxDurationMs: maxDur)
            let pk = max(0.01, peakOf(trimmed))
            let target: Float = srcName == "SPACE" ? 0.76 : 0.71
            let s = min(packScale * 1.4, target / pk)
            try writeWAV24(trimmed, scale: s, to: dstDir.appendingPathComponent("\(dstPrefix)_0.wav"))
        }
    }

    // Release keys (keep genuine upstroke lightness: ~0.34 peak max)
    let relGenericURL = relDir.appendingPathComponent("GENERIC.wav")
    if fm.fileExists(atPath: relGenericURL.path) {
        let raw = applyMasteringEQ(try loadMono48k(url: relGenericURL), eq: spec.eq)
        let trimmed = alignAndTrim(samples: raw, maxDurationMs: 85)
        let pk = max(0.01, peakOf(trimmed))
        let upScale = min(packScale, Float(0.36) / pk)
        try writeWAV24(trimmed, scale: upScale, to: dstDir.appendingPathComponent("up_0.wav"))
    }

    for (srcName, dstName) in [("SPACE", "space_up_0.wav"), ("ENTER", "enter_up_0.wav"), ("BACKSPACE", "modifier_up_0.wav")] {
        let u = relDir.appendingPathComponent("\(srcName).wav")
        if fm.fileExists(atPath: u.path) {
            let raw = applyMasteringEQ(try loadMono48k(url: u), eq: spec.eq)
            let trimmed = alignAndTrim(samples: raw, maxDurationMs: 95)
            let pk = max(0.01, peakOf(trimmed))
            let upScale = min(packScale, Float(0.38) / pk)
            try writeWAV24(trimmed, scale: upScale, to: dstDir.appendingPathComponent(dstName))
        }
    }
    print("Mastered Thomas Lai pack: \(spec.dst)")
}

// MARK: - 2. Process Best Mechvibes MIT Packs (with Mac-Speaker Warm Mastering)

struct MVPackSpec {
    let src: String
    let dst: String
    let eq: EQProfile
}

let mvPacks: [MVPackSpec] = [
    MVPackSpec(src: "cherrymx-black-pbt",      dst: "cherrymx_black_pbt",       eq: EQProfile(lowShelfDB: 6.0, glareCutDB: -4.2, lowpassHz: 6800)),
    MVPackSpec(src: "eg-crystal-purple",       dst: "everglide_crystal_purple", eq: EQProfile(lowShelfDB: 2.5, glareCutDB: -1.5, lowpassHz: 8800)),
    MVPackSpec(src: "eg-oreo",                 dst: "everglide_oreo",           eq: EQProfile(lowShelfDB: 4.5, glareCutDB: -3.2, lowpassHz: 7000)),
    MVPackSpec(src: "topre-purple-hybrid-pbt", dst: "topre_purple_hybrid_pbt",  eq: EQProfile(lowShelfDB: 2.5, glareCutDB: -1.5, lowpassHz: 6600))
]

let alphaKeys = [
    "KeyA", "KeyS", "KeyD", "KeyF", "KeyG", "KeyH", "KeyJ", "KeyK", "KeyL",
    "KeyQ", "KeyW", "KeyE", "KeyR", "KeyT", "KeyY", "KeyU", "KeyI", "KeyO", "KeyP"
]

for spec in mvPacks {
    let sDir = mvRoot.appendingPathComponent(spec.src)
    let json = try JSONSerialization.jsonObject(with: Data(contentsOf: sDir.appendingPathComponent("config.json"))) as! [String: Any]
    let defs = json["definitions"] as! [String: [String: Any]]
    let audio = try loadMono48k(url: sDir.appendingPathComponent("audio.wav"))
    let dstDir = outRoot.appendingPathComponent(spec.dst)
    try fm.createDirectory(at: dstDir, withIntermediateDirectories: true)

    var rawDowns: [[Float]] = []
    var rawUps: [[Float]] = []
    for k in alphaKeys {
        guard let t = defs[k]?["timing"] as? [[Double]], t.count >= 2 else { continue }
        let dSlice = applyMasteringEQ(extractWindow(audio, t0Ms: t[0][0], t1Ms: t[0][1], padBeforeMs: 6, padAfterMs: 18), eq: spec.eq)
        let uSlice = applyMasteringEQ(extractWindow(audio, t0Ms: t[1][0], t1Ms: t[1][1], padBeforeMs: 2, padAfterMs: 22), eq: spec.eq)
        let dTrim = alignAndTrim(samples: dSlice, maxDurationMs: 85)
        let uTrim = alignAndTrim(samples: uSlice, maxDurationMs: 65)
        if peakOf(dTrim) > 0.01 { rawDowns.append(dTrim) }
        if peakOf(uTrim) > 0.008 { rawUps.append(uTrim) }
    }

    let sortedPeaks = rawDowns.map { peakOf($0) }.sorted()
    let medPeak = max(0.01, sortedPeaks[sortedPeaks.count / 2])
    let cleanDowns = Array(rawDowns.filter { peakOf($0) >= medPeak * 0.55 && peakOf($0) <= medPeak * 1.75 }.prefix(8))
    let finalDowns = cleanDowns.isEmpty ? Array(rawDowns.prefix(6)) : cleanDowns

    let packScale = Float(0.68) / medPeak
    for (i, buf) in finalDowns.enumerated() {
        try writeWAV24(buf, scale: packScale, to: dstDir.appendingPathComponent("down_\(i).wav"))
    }

    let cleanUps = Array(rawUps.filter { peakOf($0) >= medPeak * 0.14 && peakOf($0) <= medPeak * 0.85 }.prefix(6))
    let finalUps = cleanUps.isEmpty ? Array(rawUps.prefix(4)) : cleanUps
    for (i, buf) in finalUps.enumerated() {
        let upPeak = max(0.01, peakOf(buf))
        let s = min(packScale, Float(0.35) / upPeak)
        try writeWAV24(buf, scale: s, to: dstDir.appendingPathComponent("up_\(i).wav"))
    }

    for (key, prefix, dur, tgt) in [("Space", "space", 120.0, Float(0.76)), ("Enter", "enter", 95.0, Float(0.71)), ("Backspace", "backspace", 85.0, Float(0.69))] {
        guard let t = defs[key]?["timing"] as? [[Double]], t.count >= 2 else { continue }
        let d = alignAndTrim(samples: applyMasteringEQ(extractWindow(audio, t0Ms: t[0][0], t1Ms: t[0][1], padBeforeMs: 6, padAfterMs: 35), eq: spec.eq), maxDurationMs: dur)
        if peakOf(d) > medPeak * 0.06 {
            try writeWAV24(d, scale: min(packScale * 2.5, tgt / peakOf(d)), to: dstDir.appendingPathComponent("\(prefix)_down_0.wav"))
        }
        if prefix != "backspace" {
            let u = alignAndTrim(samples: applyMasteringEQ(extractWindow(audio, t0Ms: t[1][0], t1Ms: t[1][1], padBeforeMs: 2, padAfterMs: 25), eq: spec.eq), maxDurationMs: 70)
            if peakOf(u) > medPeak * 0.04 {
                try writeWAV24(u, scale: min(packScale * 1.5, Float(0.38) / peakOf(u)), to: dstDir.appendingPathComponent("\(prefix)_up_0.wav"))
            }
        }
    }

    print("Mastered Mechvibes pack: \(spec.dst)")
}
