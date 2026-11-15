import AppKit
import SwiftUI

struct KeycapEmblemView: View {
    var letter: String = "C"
    var size: CGFloat = 28

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.22), Color(white: 0.08)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.24, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75)
                )

            RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [Color(white: 0.14), Color(white: 0.09)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.18, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.10), lineWidth: 0.5)
                )
                .padding(.horizontal, size * 0.13)
                .padding(.top, size * 0.10)
                .padding(.bottom, size * 0.18)

            Text(letter)
                .font(.system(size: size * 0.40, weight: .bold, design: .rounded))
                .foregroundStyle(Color(white: 0.95))
                .offset(y: -size * 0.04)
        }
        .frame(width: size, height: size)
    }
}

enum MenuBarIconRenderer {
    static func makeStatusBarImage(isActive: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            let outer = rect.insetBy(dx: 1.5, dy: 1.5)
            let outerPath = NSBezierPath(roundedRect: outer, xRadius: 3.8, yRadius: 3.8)

            let font = NSFont.systemFont(ofSize: 9.5, weight: .bold)
            let attrs: [NSAttributedString.Key: Any] = [
                .font: font,
                .foregroundColor: NSColor.black
            ]
            let letter = NSAttributedString(string: "C", attributes: attrs)
            let textSize = letter.size()
            let textPoint = NSPoint(
                x: rect.midX - textSize.width / 2.0,
                y: rect.midY - textSize.height / 2.0 + 0.35
            )

            if isActive {
                // Solid keycap silhouette with punched-out transparent 'C'
                NSColor.black.setFill()
                outerPath.fill()

                // Inner subtle top keycap dish cutout rim
                NSGraphicsContext.saveGraphicsState()
                NSGraphicsContext.current?.compositingOperation = .destinationOut
                letter.draw(at: textPoint)
                NSGraphicsContext.restoreGraphicsState()
            } else {
                // Hollow outlined keycap with subtle 'C' for muted state
                NSColor.black.withAlphaComponent(0.65).setStroke()
                outerPath.lineWidth = 1.35
                outerPath.stroke()

                let mutedAttrs: [NSAttributedString.Key: Any] = [
                    .font: font,
                    .foregroundColor: NSColor.black.withAlphaComponent(0.65)
                ]
                NSAttributedString(string: "C", attributes: mutedAttrs).draw(at: textPoint)
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}
