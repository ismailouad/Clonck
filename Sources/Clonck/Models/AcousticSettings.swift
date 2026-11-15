import Foundation

struct AcousticSettings: Codable, Equatable {
    var masterVolume: Double = 0.78
    var pitchOffsetSemitones: Double = 0.0
    var randomPitchAmount: Double = 0.045
    var upstrokeVolume: Double = 0.85
    var spatialWidth: Double = 0.72
    var roomAmbience: Double = 0.22
    var largeKeyDepth: Double = 0.50

    var playUpstrokes: Bool = true
    var suppressKeyRepeat: Bool = true
    var muteOnSleep: Bool = true
    var launchAtLogin: Bool = false
    var hotkeyEnabled: Bool = true
    var showTodayCountInPopover: Bool = true

    static let `default` = AcousticSettings()
}

struct ExcludedAppRule: Codable, Identifiable, Equatable, Hashable {
    var id: String { bundleIdentifier }
    let bundleIdentifier: String
    let appName: String
}
