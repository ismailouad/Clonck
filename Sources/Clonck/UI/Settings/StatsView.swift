import SwiftUI

struct StatsView: View {
    @ObservedObject var appState: AppState
    @ObservedObject var stats: TypingStatsTracker

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 12) {
                    metricCard(title: "Today", value: stats.snapshot.todayCount.formatted(), subtitle: "keystrokes")
                    metricCard(title: "All-Time", value: stats.snapshot.totalKeystrokes.formatted(), subtitle: "total strokes")
                    metricCard(title: "Peak Speed", value: "\(stats.snapshot.peakWPM)", subtitle: "WPM burst")
                    metricCard(title: "Favorite", value: favoriteSwitchName, subtitle: "most used")
                }

                // Today's hourly bar chart
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Today by Hour")
                            .font(.subheadline.weight(.semibold))
                        Spacer()
                        if stats.liveWPM > 0 {
                            Text("Live: \(stats.liveWPM) WPM")
                                .font(.caption.weight(.medium))
                                .foregroundStyle(Color(red: 0.16, green: 0.72, blue: 0.68))
                        }
                    }

                    let maxHour = max(1, stats.snapshot.hourlyToday.max() ?? 1)
                    HStack(alignment: .bottom, spacing: 4) {
                        ForEach(0..<24, id: \.self) { hour in
                            let val = stats.snapshot.hourlyToday[hour]
                            let frac = CGFloat(val) / CGFloat(maxHour)
                            VStack(spacing: 4) {
                                RoundedRectangle(cornerRadius: 2.5, style: .continuous)
                                    .fill(val > 0 ? Color(red: 0.16, green: 0.72, blue: 0.68) : Color.primary.opacity(0.07))
                                    .frame(height: max(4, frac * 86))
                                if hour % 6 == 0 {
                                    Text(String(format: "%02d", hour))
                                        .font(.system(size: 9))
                                        .foregroundStyle(.secondary)
                                } else {
                                    Text(" ")
                                        .font(.system(size: 9))
                                }
                            }
                            .frame(maxWidth: .infinity)
                            .help("\(String(format: "%02d:00", hour)) — \(val.formatted()) keystrokes")
                        }
                    }
                    .frame(height: 112, alignment: .bottom)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )

                // Recent daily history
                if !stats.snapshot.dailyHistory.isEmpty {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Recent Days")
                            .font(.subheadline.weight(.semibold))

                        let recent = Array(stats.snapshot.dailyHistory.suffix(14))
                        let maxDay = max(1, recent.map(\.count).max() ?? 1)
                        VStack(spacing: 6) {
                            ForEach(recent.reversed()) { entry in
                                HStack(spacing: 10) {
                                    Text(entry.dateKey)
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundStyle(.secondary)
                                        .frame(width: 84, alignment: .leading)

                                    GeometryReader { geo in
                                        RoundedRectangle(cornerRadius: 3)
                                            .fill(Color(red: 0.16, green: 0.72, blue: 0.68).opacity(0.85))
                                            .frame(width: max(4, geo.size.width * CGFloat(entry.count) / CGFloat(maxDay)))
                                    }
                                    .frame(height: 10)

                                    Text(entry.count.formatted())
                                        .font(.system(size: 11, weight: .medium, design: .rounded))
                                        .monospacedDigit()
                                        .frame(width: 60, alignment: .trailing)
                                }
                            }
                        }
                    }
                    .padding(14)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }

                HStack {
                    Text("Stats are stored strictly locally on this Mac and never record what keys were pressed.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Reset Stats", role: .destructive) {
                        stats.resetAll()
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
            }
            .padding(18)
        }
    }

    private var favoriteSwitchName: String {
        guard let topID = stats.snapshot.perSwitchCounts.max(by: { $0.value < $1.value })?.key else {
            return appState.currentSwitch?.name ?? "—"
        }
        return appState.switches.first(where: { $0.id == topID })?.name ?? topID
    }

    private func metricCard(title: String, value: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(value)
                .font(.system(size: 19, weight: .bold, design: .rounded))
                .lineLimit(1)
                .minimumScaleFactor(0.65)
            Text(subtitle)
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
    }
}
