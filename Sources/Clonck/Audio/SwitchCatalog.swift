import Foundation
import SwiftUI

enum SwitchCategory: String, Codable, CaseIterable {
    case linear = "Linear"
    case tactile = "Tactile"
    case clicky = "Clicky"
    case capacitive = "Capacitive"
}

struct SwitchProfile: Identifiable, Hashable {
    let id: String
    let brand: String
    let name: String
    let category: SwitchCategory
    let tagline: String
    let housingColorHex: String
    let stemColorHex: String
    let pitchCharacter: String
    let directoryURL: URL
    let isCustom: Bool

    var housingColor: Color { Color(hex: housingColorHex) }
    var stemColor: Color { Color(hex: stemColorHex) }
}

struct SwitchBrandGroup: Identifiable {
    var id: String { brand }
    let brand: String
    let switches: [SwitchProfile]
}

final class SwitchCatalog {
    static let defaultSwitchID = "cherrymx_black_pbt"

    static func builtInSoundsRoot() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        if let resURL = Bundle.main.resourceURL {
            candidates.append(resURL.appendingPathComponent("Sounds", isDirectory: true))
        }
        let execDir = URL(fileURLWithPath: CommandLine.arguments.first ?? "").deletingLastPathComponent()
        candidates.append(execDir.appendingPathComponent("../Resources/Sounds", isDirectory: true))
        candidates.append(execDir.appendingPathComponent("Resources/Sounds", isDirectory: true))

        // Source-tree relative fallback for `swift run` / `swift test`
        let fileDir = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent() // Audio
            .deletingLastPathComponent() // Clonck
            .deletingLastPathComponent() // Sources
            .deletingLastPathComponent() // repo root
        candidates.append(fileDir.appendingPathComponent("Resources/Sounds", isDirectory: true))
        candidates.append(URL(fileURLWithPath: fm.currentDirectoryPath).appendingPathComponent("Resources/Sounds", isDirectory: true))

        for url in candidates {
            let std = url.standardizedFileURL
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: std.path, isDirectory: &isDir), isDir.boolValue {
                return std
            }
        }
        return nil
    }

    static func customPacksRoot() -> URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("Clonck/Switches", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    static func loadAllSwitches() -> [SwitchProfile] {
        var result: [SwitchProfile] = []
        let soundsRoot = builtInSoundsRoot()

        let builtInMeta: [(id: String, brand: String, name: String, cat: SwitchCategory, tag: String, house: String, stem: String, tone: String)] = [
            ("cherrymx_black_pbt", "Cherry MX™", "Black PBT", .linear,
             "Deep, solid, muted PBT heavy linear", "#2B2D33", "#18191D", "Deep & Solid"),
            ("mxblack_travel", "Cherry MX™", "Black", .linear,
             "Crisp, full-travel heavy linear clack", "#27272A", "#52525B", "Crisp Linear"),
            ("mxbrown_travel", "Cherry MX™", "Brown", .tactile,
             "Warm, balanced everyday tactile bump", "#4A3A30", "#7B4F37", "Balanced"),
            ("mxblue_travel", "Cherry MX™", "Blue", .clicky,
             "Classic crisp click-jacket tactile", "#1E3A5F", "#38BDF8", "Classic Clicky"),
            ("everglide_crystal_purple", "Everglide™", "Crystal Purple", .clicky,
             "Crisp, full-bodied polycarbonate click", "#6F42C1", "#C084FC", "Lively Crisp"),
            ("everglide_oreo", "Everglide™", "Oreo", .tactile,
             "Snappy, clean, high-contrast tactile pop", "#27272A", "#F4F4F5", "Snappy Pop"),
            ("novelkeys_cream", "NovelKeys™", "Cream", .linear,
             "Rich all-POM signature creamy clack", "#D6CFC2", "#F5EFE6", "Creamy Clack"),
            ("holy_pandas", "Enthusiast", "Holy Panda", .tactile,
             "Iconic rounded tactile bump and thock", "#F5EDE0", "#EA580C", "Warm Thock"),
            ("turquoise", "Enthusiast", "Turquoise", .linear,
             "Smooth, bright, glassy boutique linear", "#0F766E", "#2DD4BF", "Bright Smooth"),
            ("topre_purple_hybrid_pbt", "Topre™", "Purple Hybrid PBT", .capacitive,
             "Silky electrostatic capacitive PBT thock", "#3B3154", "#A78BFA", "Velvet Thock")
        ]

        if let root = soundsRoot {
            for item in builtInMeta {
                let dir = root.appendingPathComponent(item.id, isDirectory: true)
                if FileManager.default.fileExists(atPath: dir.path) {
                    result.append(SwitchProfile(
                        id: item.id,
                        brand: item.brand,
                        name: item.name,
                        category: item.cat,
                        tagline: item.tag,
                        housingColorHex: item.house,
                        stemColorHex: item.stem,
                        pitchCharacter: item.tone,
                        directoryURL: dir,
                        isCustom: false
                    ))
                }
            }
        }

        // Scan custom user sound packs
        let customRoot = customPacksRoot()
        if let contents = try? FileManager.default.contentsOfDirectory(at: customRoot, includingPropertiesForKeys: [.isDirectoryKey], options: [.skipsHiddenFiles]) {
            for folder in contents.sorted(by: { $0.lastPathComponent < $1.lastPathComponent }) {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: folder.path, isDirectory: &isDir), isDir.boolValue else { continue }
                let hasAudio = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil))?.contains {
                    let ext = $0.pathExtension.lowercased()
                    return ext == "wav" || ext == "caf" || ext == "aif" || ext == "aiff"
                } ?? false
                guard hasAudio else { continue }

                var displayName = folder.lastPathComponent.replacingOccurrences(of: "_", with: " ").capitalized
                var brandName = "Custom Packs"
                var tagline = "User custom sound pack"
                let metaURL = folder.appendingPathComponent("pack.json")
                if let data = try? Data(contentsOf: metaURL),
                   let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
                    if let n = json["name"] as? String, !n.isEmpty { displayName = n }
                    if let b = json["brand"] as? String, !b.isEmpty { brandName = b }
                    if let t = json["tagline"] as? String, !t.isEmpty { tagline = t }
                }
                result.append(SwitchProfile(
                    id: "custom_\(folder.lastPathComponent)",
                    brand: brandName,
                    name: displayName,
                    category: .linear,
                    tagline: tagline,
                    housingColorHex: "#3B82F6",
                    stemColorHex: "#93C5FD",
                    pitchCharacter: "Custom",
                    directoryURL: folder,
                    isCustom: true
                ))
            }
        }

        return result
    }

    static func groupedSwitches(_ switches: [SwitchProfile]) -> [SwitchBrandGroup] {
        var order: [String] = []
        var map: [String: [SwitchProfile]] = [:]
        for sw in switches {
            if map[sw.brand] == nil {
                order.append(sw.brand)
                map[sw.brand] = []
            }
            map[sw.brand]?.append(sw)
        }
        return order.compactMap { brand in
            guard let items = map[brand], !items.isEmpty else { return nil }
            return SwitchBrandGroup(brand: brand, switches: items)
        }
    }
}

extension Color {
    init(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: cleaned).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255.0
        let g = Double((int >> 8) & 0xFF) / 255.0
        let b = Double(int & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}
