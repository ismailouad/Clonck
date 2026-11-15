import SwiftUI

struct AcousticStudioView: View {
    @ObservedObject var appState: AppState

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let sw = appState.currentSwitch {
                    HStack(spacing: 12) {
                        SwitchBadgeView(switchProfile: sw, size: 32)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 6) {
                                Text(sw.name)
                                    .font(.headline)
                                Text(sw.category.rawValue)
                                    .font(.caption2.weight(.semibold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.primary.opacity(0.08)))
                            }
                            Text("\(sw.brand) • \(sw.tagline)")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button {
                            appState.auditionSwitch(sw)
                        } label: {
                            Label("Audition", systemImage: "play.fill")
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Button("Reset Tuning") {
                            appState.resetAcousticDefaults()
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }
                    .padding(12)
                    .background(
                        RoundedRectangle(cornerRadius: 10, style: .continuous)
                            .fill(Color.primary.opacity(0.04))
                    )
                }

                // Live Acoustic Parameter Sliders
                VStack(spacing: 12) {
                    acousticSliderRow(
                        title: "Master Volume",
                        valueText: "\(Int((appState.settings.masterVolume * 100).rounded()))%",
                        value: $appState.settings.masterVolume,
                        range: 0.0...1.25
                    )
                    acousticSliderRow(
                        title: "Pitch Tuning",
                        valueText: String(format: "%+.1f st", appState.settings.pitchOffsetSemitones),
                        value: $appState.settings.pitchOffsetSemitones,
                        range: -6.0...6.0
                    )
                    acousticSliderRow(
                        title: "Randomized Pitching",
                        valueText: "±\(Int((appState.settings.randomPitchAmount * 100).rounded()))%",
                        value: $appState.settings.randomPitchAmount,
                        range: 0.0...0.12
                    )
                    acousticSliderRow(
                        title: "Key-Up Balance",
                        valueText: "\(Int((appState.settings.upstrokeVolume * 100).rounded()))%",
                        value: $appState.settings.upstrokeVolume,
                        range: 0.0...1.0
                    )
                    acousticSliderRow(
                        title: "Spatial Stereo Width",
                        valueText: "\(Int((appState.settings.spatialWidth * 100).rounded()))%",
                        value: $appState.settings.spatialWidth,
                        range: 0.0...1.0
                    )
                    acousticSliderRow(
                        title: "Desk Room Ambience",
                        valueText: "\(Int((appState.settings.roomAmbience * 100).rounded()))%",
                        value: $appState.settings.roomAmbience,
                        range: 0.0...1.0
                    )
                    acousticSliderRow(
                        title: "Spacebar & Modifier Depth",
                        valueText: "\(Int((appState.settings.largeKeyDepth * 100).rounded()))%",
                        value: $appState.settings.largeKeyDepth,
                        range: 0.0...1.0
                    )
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )

                // Interactive Spatial Key Tester
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Live Spatial Keyboard Tester")
                            .font(.subheadline.weight(.semibold))
                        Spacer()

                        // Stereo pan readout
                        HStack(spacing: 6) {
                            Text("L")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                            GeometryReader { geo in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.10))
                                    let norm = CGFloat((appState.lastTestedPan * Float(appState.settings.spatialWidth) + 1.0) * 0.5)
                                    Circle()
                                        .fill(Color(red: 0.16, green: 0.72, blue: 0.68))
                                        .frame(width: 8, height: 8)
                                        .offset(x: max(0, min(geo.size.width - 8, norm * (geo.size.width - 8))))
                                }
                            }
                            .frame(width: 56, height: 8)
                            Text("R")
                                .font(.caption2.weight(.bold))
                                .foregroundStyle(.secondary)
                        }

                        Text(appState.lastTestedKeyLabel)
                            .font(.system(size: 11, weight: .medium, design: .rounded))
                            .foregroundStyle(.secondary)
                            .frame(minWidth: 75, alignment: .trailing)
                    }

                    // Peak level meter
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            RoundedRectangle(cornerRadius: 3)
                                .fill(Color.primary.opacity(0.07))
                            RoundedRectangle(cornerRadius: 3)
                                .fill(
                                    LinearGradient(
                                        colors: [Color(red: 0.16, green: 0.72, blue: 0.68), .green, .orange],
                                        startPoint: .leading,
                                        endPoint: .trailing
                                    )
                                )
                                .frame(width: max(0, min(geo.size.width, geo.size.width * CGFloat(appState.livePeakLevel))))
                                .animation(.linear(duration: 0.04), value: appState.livePeakLevel)
                        }
                    }
                    .frame(height: 5)

                    // Mini physical keyboard
                    VStack(spacing: 4) {
                        ForEach(Array(KeyLayoutMap.miniKeyboardRows.enumerated()), id: \.offset) { _, row in
                            HStack(spacing: 4) {
                                ForEach(row) { spec in
                                    let isPressed = appState.pressedVisualKeys.contains(spec.keyCode)
                                    Button {
                                        appState.triggerVirtualKey(spec.keyCode)
                                    } label: {
                                        Text(spec.label)
                                            .font(.system(size: 10.5, weight: .medium, design: .rounded))
                                            .frame(maxWidth: .infinity)
                                            .frame(height: 28)
                                            .background(
                                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                                    .fill(isPressed
                                                          ? Color(red: 0.16, green: 0.72, blue: 0.68)
                                                          : Color.primary.opacity(0.08))
                                            )
                                            .foregroundStyle(isPressed ? Color.white : Color.primary)
                                            .scaleEffect(isPressed ? 0.94 : 1.0)
                                    }
                                    .buttonStyle(.plain)
                                    .frame(width: CGFloat(spec.widthUnits) * 32.0)
                                }
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding(14)
                .background(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.primary.opacity(0.04))
                )
            }
            .padding(18)
        }
        .onAppear { appState.setLiveTesterActive(true) }
        .onDisappear { appState.setLiveTesterActive(false) }
    }

    private func acousticSliderRow(
        title: String,
        valueText: String,
        value: Binding<Double>,
        range: ClosedRange<Double>
    ) -> some View {
        HStack(spacing: 12) {
            Text(title)
                .font(.system(size: 12.5))
                .frame(width: 185, alignment: .leading)
            Slider(value: value, in: range)
                .tint(Color(red: 0.16, green: 0.72, blue: 0.68))
            Text(valueText)
                .font(.system(size: 11.5, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 58, alignment: .trailing)
        }
    }
}
