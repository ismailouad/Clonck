import SwiftUI

struct SwitchBadgeView: View {
    let switchProfile: SwitchProfile
    var size: CGFloat = 20

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            switchProfile.housingColor.opacity(0.95),
                            switchProfile.housingColor.opacity(0.70)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.20), lineWidth: 0.75)
                )

            if switchProfile.category == .capacitive {
                Circle()
                    .strokeBorder(switchProfile.stemColor, lineWidth: max(1.5, size * 0.11))
                    .frame(width: size * 0.50, height: size * 0.50)
            } else {
                // Signature mechanical '+' cross stem
                ZStack {
                    RoundedRectangle(cornerRadius: size * 0.04)
                        .fill(switchProfile.stemColor)
                        .frame(width: size * 0.52, height: max(2.0, size * 0.14))
                    RoundedRectangle(cornerRadius: size * 0.04)
                        .fill(switchProfile.stemColor)
                        .frame(width: max(2.0, size * 0.14), height: size * 0.52)
                }
                .shadow(color: Color.black.opacity(0.28), radius: 0.5, x: 0, y: 0.5)
            }
        }
        .frame(width: size, height: size)
    }
}
