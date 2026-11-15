import Foundation

enum KeyAcousticRole {
    case alpha
    case space
    case enter
    case backspace
    case modifier
}

struct VisualKeySpec: Identifiable {
    var id: UInt16 { keyCode }
    let keyCode: UInt16
    let label: String
    let widthUnits: Double
    let pan: Float
}

enum KeyLayoutMap {
    static let modifierKeyCodes: Set<UInt16> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    static func role(for keyCode: UInt16) -> KeyAcousticRole {
        switch keyCode {
        case 49:
            return .space
        case 36, 76:
            return .enter
        case 51, 117:
            return .backspace
        case 54, 55, 56, 57, 58, 59, 60, 61, 62, 63, 48, 53:
            return .modifier
        default:
            return .alpha
        }
    }

    static func stereoPan(for keyCode: UInt16) -> Float {
        if let pan = panTable[keyCode] {
            return pan
        }
        // Keypad range (65..92) sits on far right
        if keyCode >= 65 && keyCode <= 92 {
            return 0.65
        }
        return 0.0
    }

    static func displayName(for keyCode: UInt16) -> String {
        if let name = labelTable[keyCode] {
            return name
        }
        return "Key \(keyCode)"
    }

    private static let panTable: [UInt16: Float] = [
        // Row 0: Esc & Function keys
        53: -0.68, 122: -0.58, 120: -0.48, 99: -0.38, 118: -0.28, 96: -0.18, 97: -0.08,
        98: 0.04, 100: 0.14, 101: 0.24, 109: 0.34, 103: 0.46, 111: 0.56,
        // Row 1: Number row
        50: -0.68, 18: -0.58, 19: -0.48, 20: -0.38, 21: -0.27, 23: -0.16, 22: -0.05,
        26: 0.06, 28: 0.17, 25: 0.27, 29: 0.37, 27: 0.47, 24: 0.56, 51: 0.68,
        // Row 2: Top alpha row
        48: -0.65, 12: -0.52, 13: -0.41, 14: -0.30, 15: -0.19, 17: -0.08, 16: 0.03,
        32: 0.14, 34: 0.25, 31: 0.36, 35: 0.47, 33: 0.56, 30: 0.63, 42: 0.70,
        // Row 3: Home row
        57: -0.66, 0: -0.50, 1: -0.39, 2: -0.28, 3: -0.17, 5: -0.05, 4: 0.06,
        38: 0.17, 40: 0.28, 37: 0.39, 41: 0.49, 39: 0.58, 36: 0.68,
        // Row 4: Bottom alpha row
        56: -0.64, 6: -0.45, 7: -0.34, 8: -0.23, 9: -0.12, 11: 0.00, 45: 0.11,
        46: 0.22, 43: 0.33, 47: 0.44, 44: 0.54, 60: 0.66,
        // Row 5: Bottom modifier & Spacebar row
        63: -0.68, 59: -0.56, 58: -0.44, 55: -0.31, 49: 0.0,
        54: 0.31, 61: 0.44, 62: 0.52,
        123: 0.56, 126: 0.63, 125: 0.63, 124: 0.70, 117: 0.68
    ]

    private static let labelTable: [UInt16: String] = [
        53: "esc", 50: "`", 18: "1", 19: "2", 20: "3", 21: "4", 23: "5", 22: "6",
        26: "7", 28: "8", 25: "9", 29: "0", 27: "-", 24: "=", 51: "delete",
        48: "tab", 12: "Q", 13: "W", 14: "E", 15: "R", 17: "T", 16: "Y",
        32: "U", 34: "I", 31: "O", 35: "P", 33: "[", 30: "]", 42: "\\",
        57: "caps", 0: "A", 1: "S", 2: "D", 3: "F", 5: "G", 4: "H",
        38: "J", 40: "K", 37: "L", 41: ";", 39: "'", 36: "return",
        56: "shift", 6: "Z", 7: "X", 8: "C", 9: "V", 11: "B", 45: "N",
        46: "M", 43: ",", 47: ".", 44: "/", 60: "shift",
        63: "fn", 59: "ctrl", 58: "opt", 55: "cmd", 49: "space",
        54: "cmd", 61: "opt", 123: "◀", 126: "▲", 125: "▼", 124: "▶",
        117: "fwd del", 76: "enter"
    ]

    static let miniKeyboardRows: [[VisualKeySpec]] = [
        [
            VisualKeySpec(keyCode: 50, label: "`", widthUnits: 1.0, pan: -0.68),
            VisualKeySpec(keyCode: 18, label: "1", widthUnits: 1.0, pan: -0.58),
            VisualKeySpec(keyCode: 19, label: "2", widthUnits: 1.0, pan: -0.48),
            VisualKeySpec(keyCode: 20, label: "3", widthUnits: 1.0, pan: -0.38),
            VisualKeySpec(keyCode: 21, label: "4", widthUnits: 1.0, pan: -0.27),
            VisualKeySpec(keyCode: 23, label: "5", widthUnits: 1.0, pan: -0.16),
            VisualKeySpec(keyCode: 22, label: "6", widthUnits: 1.0, pan: -0.05),
            VisualKeySpec(keyCode: 26, label: "7", widthUnits: 1.0, pan: 0.06),
            VisualKeySpec(keyCode: 28, label: "8", widthUnits: 1.0, pan: 0.17),
            VisualKeySpec(keyCode: 25, label: "9", widthUnits: 1.0, pan: 0.27),
            VisualKeySpec(keyCode: 29, label: "0", widthUnits: 1.0, pan: 0.37),
            VisualKeySpec(keyCode: 27, label: "-", widthUnits: 1.0, pan: 0.47),
            VisualKeySpec(keyCode: 24, label: "=", widthUnits: 1.0, pan: 0.56),
            VisualKeySpec(keyCode: 51, label: "⌫", widthUnits: 1.65, pan: 0.68)
        ],
        [
            VisualKeySpec(keyCode: 48, label: "⇥", widthUnits: 1.45, pan: -0.65),
            VisualKeySpec(keyCode: 12, label: "Q", widthUnits: 1.0, pan: -0.52),
            VisualKeySpec(keyCode: 13, label: "W", widthUnits: 1.0, pan: -0.41),
            VisualKeySpec(keyCode: 14, label: "E", widthUnits: 1.0, pan: -0.30),
            VisualKeySpec(keyCode: 15, label: "R", widthUnits: 1.0, pan: -0.19),
            VisualKeySpec(keyCode: 17, label: "T", widthUnits: 1.0, pan: -0.08),
            VisualKeySpec(keyCode: 16, label: "Y", widthUnits: 1.0, pan: 0.03),
            VisualKeySpec(keyCode: 32, label: "U", widthUnits: 1.0, pan: 0.14),
            VisualKeySpec(keyCode: 34, label: "I", widthUnits: 1.0, pan: 0.25),
            VisualKeySpec(keyCode: 31, label: "O", widthUnits: 1.0, pan: 0.36),
            VisualKeySpec(keyCode: 35, label: "P", widthUnits: 1.0, pan: 0.47),
            VisualKeySpec(keyCode: 33, label: "[", widthUnits: 1.0, pan: 0.56),
            VisualKeySpec(keyCode: 30, label: "]", widthUnits: 1.0, pan: 0.63),
            VisualKeySpec(keyCode: 42, label: "\\", widthUnits: 1.2, pan: 0.70)
        ],
        [
            VisualKeySpec(keyCode: 57, label: "⇪", widthUnits: 1.75, pan: -0.66),
            VisualKeySpec(keyCode: 0,  label: "A", widthUnits: 1.0, pan: -0.50),
            VisualKeySpec(keyCode: 1,  label: "S", widthUnits: 1.0, pan: -0.39),
            VisualKeySpec(keyCode: 2,  label: "D", widthUnits: 1.0, pan: -0.28),
            VisualKeySpec(keyCode: 3,  label: "F", widthUnits: 1.0, pan: -0.17),
            VisualKeySpec(keyCode: 5,  label: "G", widthUnits: 1.0, pan: -0.05),
            VisualKeySpec(keyCode: 4,  label: "H", widthUnits: 1.0, pan: 0.06),
            VisualKeySpec(keyCode: 38, label: "J", widthUnits: 1.0, pan: 0.17),
            VisualKeySpec(keyCode: 40, label: "K", widthUnits: 1.0, pan: 0.28),
            VisualKeySpec(keyCode: 37, label: "L", widthUnits: 1.0, pan: 0.39),
            VisualKeySpec(keyCode: 41, label: ";", widthUnits: 1.0, pan: 0.49),
            VisualKeySpec(keyCode: 39, label: "'", widthUnits: 1.0, pan: 0.58),
            VisualKeySpec(keyCode: 36, label: "⏎", widthUnits: 1.9, pan: 0.68)
        ],
        [
            VisualKeySpec(keyCode: 56, label: "⇧", widthUnits: 2.25, pan: -0.64),
            VisualKeySpec(keyCode: 6,  label: "Z", widthUnits: 1.0, pan: -0.45),
            VisualKeySpec(keyCode: 7,  label: "X", widthUnits: 1.0, pan: -0.34),
            VisualKeySpec(keyCode: 8,  label: "C", widthUnits: 1.0, pan: -0.23),
            VisualKeySpec(keyCode: 9,  label: "V", widthUnits: 1.0, pan: -0.12),
            VisualKeySpec(keyCode: 11, label: "B", widthUnits: 1.0, pan: 0.00),
            VisualKeySpec(keyCode: 45, label: "N", widthUnits: 1.0, pan: 0.11),
            VisualKeySpec(keyCode: 46, label: "M", widthUnits: 1.0, pan: 0.22),
            VisualKeySpec(keyCode: 43, label: ",", widthUnits: 1.0, pan: 0.33),
            VisualKeySpec(keyCode: 47, label: ".", widthUnits: 1.0, pan: 0.44),
            VisualKeySpec(keyCode: 44, label: "/", widthUnits: 1.0, pan: 0.54),
            VisualKeySpec(keyCode: 60, label: "⇧", widthUnits: 2.4, pan: 0.66)
        ],
        [
            VisualKeySpec(keyCode: 63, label: "fn", widthUnits: 1.0, pan: -0.68),
            VisualKeySpec(keyCode: 59, label: "⌃", widthUnits: 1.0, pan: -0.56),
            VisualKeySpec(keyCode: 58, label: "⌥", widthUnits: 1.0, pan: -0.44),
            VisualKeySpec(keyCode: 55, label: "⌘", widthUnits: 1.35, pan: -0.31),
            VisualKeySpec(keyCode: 49, label: "space", widthUnits: 5.5, pan: 0.0),
            VisualKeySpec(keyCode: 54, label: "⌘", widthUnits: 1.35, pan: 0.31),
            VisualKeySpec(keyCode: 61, label: "⌥", widthUnits: 1.0, pan: 0.44),
            VisualKeySpec(keyCode: 123, label: "◀", widthUnits: 0.85, pan: 0.56),
            VisualKeySpec(keyCode: 125, label: "▼", widthUnits: 0.85, pan: 0.63),
            VisualKeySpec(keyCode: 124, label: "▶", widthUnits: 0.85, pan: 0.70)
        ]
    ]
}
