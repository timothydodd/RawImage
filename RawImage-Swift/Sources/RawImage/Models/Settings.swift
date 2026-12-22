import Foundation

/// Preferences in `UserDefaults`. The window frame is saved by SwiftUI itself.
enum Settings {
    private static let historyLimit = 30
    private static var defaults: UserDefaults { .standard }

    static var showFileBrowser: Bool {
        get { defaults.object(forKey: "showFileBrowser") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showFileBrowser") }
    }

    static var showInfoPanel: Bool {
        get { defaults.object(forKey: "showInfoPanel") as? Bool ?? true }
        set { defaults.set(newValue, forKey: "showInfoPanel") }
    }

    static var filterMode: FilterMode {
        get { defaults.string(forKey: "filterMode").flatMap(FilterMode.init) ?? .auto }
        set { defaults.set(newValue.rawValue, forKey: "filterMode") }
    }

    /// Recently opened files that still exist, newest first.
    static var history: [URL] {
        (defaults.stringArray(forKey: "history") ?? [])
            .filter { FileManager.default.fileExists(atPath: $0) }
            .map { URL(filePath: $0) }
    }

    static func addToHistory(_ url: URL) {
        var paths = defaults.stringArray(forKey: "history") ?? []
        paths.removeAll { $0 == url.path }
        paths.insert(url.path, at: 0)
        defaults.set(Array(paths.prefix(historyLimit)), forKey: "history")
    }
}
