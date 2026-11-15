import Foundation

struct DailyTypingEntry: Codable, Identifiable, Equatable {
    var id: String { dateKey }
    let dateKey: String // yyyy-MM-dd
    var count: Int
}

struct TypingStatsSnapshot: Codable, Equatable {
    var totalKeystrokes: Int = 0
    var todayDateKey: String = TypingStatsTracker.currentDateKey()
    var todayCount: Int = 0
    var hourlyToday: [Int] = Array(repeating: 0, count: 24)
    var dailyHistory: [DailyTypingEntry] = []
    var peakWPM: Int = 0
    var perSwitchCounts: [String: Int] = [:]
}

final class TypingStatsTracker: ObservableObject {
    @Published private(set) var snapshot: TypingStatsSnapshot
    @Published private(set) var liveWPM: Int = 0

    private var recentTimestamps: [CFAbsoluteTime] = []
    private let fileURL: URL
    private var isDirty = false
    private var saveTimer: Timer?

    init(storageURL: URL? = nil) {
        if let custom = storageURL {
            self.fileURL = custom
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            let dir = appSupport.appendingPathComponent("Clonck", isDirectory: true)
            try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            self.fileURL = dir.appendingPathComponent("typing_stats.json")
        }

        if let data = try? Data(contentsOf: fileURL),
           let loaded = try? JSONDecoder().decode(TypingStatsSnapshot.self, from: data) {
            self.snapshot = loaded
        } else {
            self.snapshot = TypingStatsSnapshot()
        }
        rolloverIfNeeded()

        saveTimer = Timer.scheduledTimer(withTimeInterval: 8.0, repeats: true) { [weak self] _ in
            self?.flushIfNeeded()
        }
    }

    deinit {
        saveTimer?.invalidate()
        flushIfNeeded()
    }

    static func currentDateKey(for date: Date = Date()) -> String {
        let fmt = DateFormatter()
        fmt.calendar = Calendar(identifier: .gregorian)
        fmt.locale = Locale(identifier: "en_US_POSIX")
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: date)
    }

    func recordKeystroke(switchId: String, now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
        rolloverIfNeeded()

        snapshot.totalKeystrokes += 1
        snapshot.todayCount += 1
        let hour = Calendar.current.component(.hour, from: Date())
        if hour >= 0 && hour < 24 {
            snapshot.hourlyToday[hour] += 1
        }
        snapshot.perSwitchCounts[switchId, default: 0] += 1

        updateDailyHistory(dateKey: snapshot.todayDateKey, count: snapshot.todayCount)

        // Live cadence WPM over rolling 4.5-second window (5 chars per word)
        recentTimestamps.append(now)
        let cutoff = now - 4.5
        recentTimestamps.removeAll { $0 < cutoff }
        if recentTimestamps.count >= 4, let first = recentTimestamps.first {
            let span = max(0.8, now - first)
            let wpm = Int(((Double(recentTimestamps.count - 1) / 5.0) / (span / 60.0)).rounded())
            liveWPM = min(280, max(0, wpm))
            if liveWPM > snapshot.peakWPM {
                snapshot.peakWPM = liveWPM
            }
        }
        isDirty = true
    }

    func decayLiveWPMIfIdle(now: CFAbsoluteTime = CFAbsoluteTimeGetCurrent()) {
        let cutoff = now - 4.5
        recentTimestamps.removeAll { $0 < cutoff }
        if recentTimestamps.count < 3 && liveWPM != 0 {
            liveWPM = 0
        }
    }

    func resetAll() {
        snapshot = TypingStatsSnapshot(todayDateKey: Self.currentDateKey())
        recentTimestamps.removeAll()
        liveWPM = 0
        isDirty = true
        flushIfNeeded()
    }

    func flushIfNeeded() {
        guard isDirty else { return }
        isDirty = false
        let copy = snapshot
        let url = fileURL
        DispatchQueue.global(qos: .utility).async {
            if let data = try? JSONEncoder().encode(copy) {
                try? data.write(to: url, options: .atomic)
            }
        }
    }

    private func rolloverIfNeeded() {
        let today = Self.currentDateKey()
        if snapshot.todayDateKey != today {
            updateDailyHistory(dateKey: snapshot.todayDateKey, count: snapshot.todayCount)
            snapshot.todayDateKey = today
            snapshot.todayCount = 0
            snapshot.hourlyToday = Array(repeating: 0, count: 24)
            isDirty = true
        }
    }

    private func updateDailyHistory(dateKey: String, count: Int) {
        if let idx = snapshot.dailyHistory.firstIndex(where: { $0.dateKey == dateKey }) {
            snapshot.dailyHistory[idx].count = count
        } else {
            snapshot.dailyHistory.append(DailyTypingEntry(dateKey: dateKey, count: count))
            if snapshot.dailyHistory.count > 30 {
                snapshot.dailyHistory.removeFirst(snapshot.dailyHistory.count - 30)
            }
        }
    }
}
