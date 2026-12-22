import SwiftUI

enum Appearance: String, Choice {
    case system, light, dark
    var label: String {
        switch self {
        case .system: String(localized: "Match my Mac")
        case .light: String(localized: "Light")
        case .dark: String(localized: "Dark")
        }
    }
}

@MainActor @Observable
final class ThemeStore {
    private(set) var custom: [ThemeSpec] = []
    var selectedID: UUID { didSet { defaults.set(selectedID.uuidString, forKey: "theme") } }
    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    /// Shown instead of the saved theme while the editor is open.
    var preview: ThemeSpec?

    private let defaults: UserDefaults
    private let folder: URL

    init(folder: URL, defaults: UserDefaults) {
        self.folder = folder.appending(path: "Themes")
        self.defaults = defaults
        selectedID = defaults.string(forKey: "theme").flatMap(UUID.init) ?? ThemeSpec.miami.id
        appearance = defaults.string(forKey: "appearance").flatMap(Appearance.init) ?? .system
        let files = (try? FileManager.default.contentsOfDirectory(at: self.folder, includingPropertiesForKeys: nil)) ?? []
        custom = files.compactMap { try? JSONDecoder().decode(ThemeSpec.self, from: Data(contentsOf: $0)) }.filter { $0.sky.count == 5 }.sorted { $0.name < $1.name }
    }

    var all: [ThemeSpec] { ThemeSpec.builtIn + custom }
    var current: ThemeSpec { preview ?? all.first { $0.id == selectedID } ?? .miami }
    var scheme: ColorScheme? {
        switch appearance { case .system: nil; case .light: .light; case .dark: .dark }
    }

    func save(_ theme: ThemeSpec) throws {
        let theme = try theme.validated()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try theme.encoded().write(to: file(theme), options: .atomic)
        custom.removeAll { $0.id == theme.id }
        custom.append(theme)
        custom.sort { $0.name < $1.name }
        selectedID = theme.id
    }
    func delete(_ theme: ThemeSpec) {
        try? FileManager.default.removeItem(at: file(theme))
        custom.removeAll { $0.id == theme.id }
        if selectedID == theme.id { selectedID = ThemeSpec.miami.id }
    }
    func eraseAll() {
        custom.forEach { try? FileManager.default.removeItem(at: file($0)) }
        custom = []; preview = nil; selectedID = ThemeSpec.miami.id; appearance = .system
    }
    private func file(_ theme: ThemeSpec) -> URL { folder.appending(path: theme.id.uuidString + ".sunsettheme") }
}
